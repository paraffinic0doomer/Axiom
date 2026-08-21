class_name LogViewer
extends CanvasLayer
## Shows the player what they just found, and lets them read it again later.
##
## Two modes, and the difference between them is the whole design:
##
## **The card.** A log recovered in play slides up at the bottom of the screen
## and **stays there until the player presses Enter**. It does not pause the game
## and does not stop them walking away mid-sentence — it just refuses to take
## itself away while they are still reading. A card that vanished on a timer was
## unreadable for anyone who did not already know what it said, which is everyone
## the first time.
##
## **The archive.** Held open on demand, this one *does* pause, because browsing
## is not playing. Entries the player has not found are shown as redacted rules
## rather than hidden, so the archive says how much is missing without saying
## what.
##
## It listens to [signal StoryState.log_discovered] rather than being told by
## whatever found the log, so every route in — a terminal, a rule core, a scripted
## beat — shows the same card without knowing this exists. Cards queue: two logs
## found in the same second are read one after the other rather than on top of
## each other.

signal card_shown(story_log: StoryLog)
signal card_finished()
signal archive_opened()
signal archive_closed()

## Shortest time a card is up before it will accept a dismissal, so the press
## that opened a terminal cannot also close the card it just raised.
@export var card_minimum: float = 0.4
## Seconds before the card starts hinting that it wants a key.
@export var hint_after: float = 2.0
@export var slide_seconds: float = 0.22

@export_group("Audio placeholders")
@export var sfx_recovered: AudioStream
@export var sfx_page: AudioStream

@onready var _card: Control = $Card
@onready var _card_title: Label = $Card/Panel/Title
@onready var _card_body: Label = $Card/Panel/Body
@onready var _card_counter: Label = $Card/Panel/Counter
@onready var _card_hint: Label = $Card/Panel/Hint

@onready var _archive: Control = $Archive
@onready var _archive_list: GridContainer = $Archive/Panel/List
@onready var _archive_body: Label = $Archive/Panel/Body
@onready var _archive_title: Label = $Archive/Panel/Title
@onready var _archive_counter: Label = $Archive/Panel/Counter

var _database: LogDatabase = null
var _queue: Array[StoryLog] = []
var _showing: bool = false
var _dismissable: bool = false
var _dismiss_requested: bool = false
var _archive_open: bool = false
var _selected: int = 0
var _entries: Array[StoryLog] = []


func _ready() -> void:
	# Runs while paused, because it is the thing doing the pausing.
	process_mode = Node.PROCESS_MODE_ALWAYS

	_database = LogDatabase.load_default()
	_card.visible = false
	_archive.visible = false

	StoryState.log_discovered.connect(_on_log_discovered)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"open_logs"):
		toggle_archive()
		get_viewport().set_input_as_handled()
		return

	# A card up and asking to be dismissed takes the key before anything else can
	# use it — otherwise the same press walks the player into the next terminal.
	# Recorded even before the card will accept it. A press during the first
	# fraction of a second used to be dropped entirely, so mashing Enter through
	# two queued cards dismissed one and swallowed the key meant for the other.
	if _showing and _is_confirm_pressed(event):
		_dismiss_requested = true
		get_viewport().set_input_as_handled()
		return

	if not _archive_open:
		return

	if event.is_action_pressed(&"interact") or event.is_action_pressed(&"ui_cancel"):
		close_archive()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"move_left"):
		_select(_selected - 1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"move_right"):
		_select(_selected + 1)
		get_viewport().set_input_as_handled()


# --- the card ------------------------------------------------------------------

func is_showing_card() -> bool:
	return _showing


func get_queue_size() -> int:
	return _queue.size()


## Queues a log to be shown. Safe to call with a log already queued or showing.
func show_log(story_log: StoryLog) -> void:
	if story_log == null or not story_log.is_valid():
		return

	_queue.append(story_log)
	if not _showing:
		_run_queue()


func _run_queue() -> void:
	_showing = true

	while not _queue.is_empty():
		var story_log: StoryLog = _queue.pop_front()
		_card_title.text = story_log.title.to_upper()
		_card_body.text = story_log.body
		_card_counter.text = _counter_text()
		_card_hint.text = ""
		_play(sfx_recovered, "log")

		card_shown.emit(story_log)
		_dismiss_requested = false
		await _slide(_card, true)
		await _hold_card()
		await _slide(_card, false)

	_showing = false
	card_finished.emit()


# --- the archive ---------------------------------------------------------------

func is_archive_open() -> bool:
	return _archive_open


func get_selected_log() -> StoryLog:
	if _selected < 0 or _selected >= _entries.size():
		return null
	return _entries[_selected]


func toggle_archive() -> void:
	if _archive_open:
		close_archive()
	else:
		open_archive()


## Whether the full-screen archive is up. Callers that own the keyboard — the
## main menu, chiefly — need to stand down while it is.
func is_showing_archive() -> bool:
	return _archive_open


func open_archive() -> void:
	if _archive_open or _database == null:
		return

	_archive_open = true
	_entries = _database.in_order()
	_rebuild_list()
	_select(_first_discovered())

	_archive.visible = true
	get_tree().paused = true
	archive_opened.emit()
	DebugLog.info("story", "Archive open (%d of %d recovered)" % [
		_database.get_discovered_count(), _database.total()])


func close_archive() -> void:
	if not _archive_open:
		return

	_archive_open = false
	_archive.visible = false
	get_tree().paused = false
	archive_closed.emit()


func _rebuild_list() -> void:
	for child in _archive_list.get_children():
		child.queue_free()

	for index in _entries.size():
		var entry := _entries[index]
		var found := StoryState.has_discovered_log(entry.id)

		# A numbered tile rather than a titled row.
		#
		# Twelve rows of readable text do not fit on a 180-pixel screen — at the
		# smallest size this font renders words at, the list ran off the bottom and
		# the entries past the ninth could not be reached at all. Twelve tiles fit
		# in three rows of four with room to spare, the title moves into the
		# reading pane below where it has the full width, and how much of the
		# archive is still missing stays legible at a glance.
		var tile := Label.new()
		tile.custom_minimum_size = Vector2(20, 11)
		tile.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.text = "%02d" % (index + 1)
		tile.modulate = Color(0.87, 0.85, 0.75) if found else Color(0.30, 0.32, 0.38)
		_archive_list.add_child(tile)

	_archive_counter.text = _counter_text()


func _select(index: int) -> void:
	if _entries.is_empty():
		return

	_selected = wrapi(index, 0, _entries.size())
	_play(sfx_page, "page")

	var entry := _entries[_selected]
	var found := StoryState.has_discovered_log(entry.id)

	_archive_title.text = entry.title.to_upper() if found else "NOT RECOVERED"
	_archive_body.text = entry.body if found else \
		"This entry has not been recovered."

	var tiles := _archive_list.get_children()
	for index_tile in tiles.size():
		var tile := tiles[index_tile] as Label
		if tile == null:
			continue
		var is_selected := index_tile == _selected
		var is_found := StoryState.has_discovered_log(_entries[index_tile].id)
		# The selection has to read without colour alone: brackets around the
		# number say "this one" even where the blue and the bone white look alike.
		tile.text = ("[%02d]" % (index_tile + 1)) if is_selected else ("%02d" % (index_tile + 1))
		tile.modulate = Color(0.42, 0.82, 1.0) if is_selected 			else (Color(0.87, 0.85, 0.75) if is_found else Color(0.30, 0.32, 0.38))


func _first_discovered() -> int:
	for index in _entries.size():
		if StoryState.has_discovered_log(_entries[index].id):
			return index
	return 0


# --- internals -----------------------------------------------------------------

func _on_log_discovered(log_id: StringName, _count: int) -> void:
	if _database == null:
		return
	show_log(_database.get_by_id(log_id))


func _counter_text() -> String:
	if _database == null:
		return ""
	return "LOGS  %d / %d" % [_database.get_discovered_count(), _database.total()]


## Holds the card up until the player says they are done with it.
##
## The hint only appears after a couple of seconds: showing "ENTER" immediately
## invites the player to dismiss the card before they have read a word of it.
func _hold_card() -> void:
	# Deliberately *not* cleared here. The flag is reset as the card is raised, so
	# a press that lands during the slide-in still counts — clearing it at the top
	# of the hold threw away exactly the key a player mashing through two queued
	# cards had already pressed.
	_dismissable = false

	var elapsed := 0.0
	while true:
		await get_tree().process_frame
		elapsed += get_process_delta_time()

		if elapsed >= card_minimum:
			_dismissable = true
		if elapsed >= hint_after and _card_hint.text.is_empty():
			_card_hint.text = "ENTER"

		if _dismiss_requested and _dismissable:
			break

	_dismiss_requested = false
	_dismissable = false
	_card_hint.text = ""


func _is_confirm_pressed(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"interact")


## Slides the card in or out. Position rather than opacity: at this resolution a
## fading panel reads as a rendering fault, and a moving one reads as a card.
func _slide(target: Control, entering: bool) -> void:
	target.visible = true
	var hidden_at := 40.0
	var from := hidden_at if entering else 0.0
	var to := 0.0 if entering else hidden_at

	var elapsed := 0.0
	while elapsed < slide_seconds:
		await get_tree().process_frame
		elapsed += get_process_delta_time()
		var t := clampf(elapsed / maxf(slide_seconds, 0.001), 0.0, 1.0)
		target.position.y = lerpf(from, to, t * t if entering else t)

	target.position.y = to
	target.visible = entering


## Real seconds, unaffected by a Time field or by the game being paused: a card
## is a piece of interface, not part of the simulation.
func _wait(seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		await get_tree().process_frame
		elapsed += get_process_delta_time()


func _play(stream: AudioStream, label: String) -> void:
	if stream == null:
		DebugLog.debug("story", "(no %s sound assigned)" % label)
		return
	AudioManager.play_sfx(stream)

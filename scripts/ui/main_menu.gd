class_name MainMenu
extends Control
## The first screen: the key art, and four choices laid over it.
##
## It exists for two reasons beyond looking finished. The obvious one is that a
## game that drops the player straight into a cinematic gives them no way back
## out of it and no way to reach the archive without playing again. The less
## obvious one is that it is where the controls are stated: AXIOM's whole verb
## set is four number keys and Q, and nowhere in the ship does anything say so
## in one place.
##
##     W / S  or  arrows    move the selection
##     ENTER  or  SPACE     take it
##
## The key art carries the title, the subtitle and the four rule icons already,
## so the menu draws none of them: it lays the four choices over a scrim at the
## bottom of the painting and gets out of the way. A drawn title on top of a
## painted one is two titles.

## Emitted instead of changing scene, when something else owns the transition.
## Nothing uses it yet; it is what a "back to menu" flow would hang off.
signal start_requested

const GAME_SCENE := "res://scenes/main/main.tscn"

## One entry per line of the menu. `id` is what [method _activate] switches on.
const ITEMS: Array[Dictionary] = [
	{"id": &"start", "label": "BEGIN DESCENT"},
	{"id": &"archive", "label": "SHIP ARCHIVE"},
	{"id": &"fullscreen", "label": "FULLSCREEN"},
	{"id": &"quit", "label": "ABANDON SHIP"},
]

@onready var _items: VBoxContainer = $Layout/Items
@onready var _hint: Label = $Hint

var _selected: int = 0
var _log_viewer: LogViewer = null
var _busy: bool = false


func _ready() -> void:
	_build_items()
	_select(0)

	# The archive is the same viewer the ship uses, so a log read from the menu
	# and a log read in a corridor are the same screen. It is added here rather
	# than instanced into the scene because it pauses the tree when it opens and
	# has to outlive nothing.
	var packed := load("res://ui/LogViewer.tscn") as PackedScene
	if packed != null:
		_log_viewer = packed.instantiate() as LogViewer
		add_child(_log_viewer)
		if _log_viewer.has_signal("archive_closed"):
			_log_viewer.archive_closed.connect(_on_archive_closed)


func _unhandled_input(event: InputEvent) -> void:
	if _busy or (_log_viewer != null and _log_viewer.is_showing_archive()):
		return

	if event.is_action_pressed("ui_down") or event.is_action_pressed("move_right"):
		_select(_selected + 1)
	elif event.is_action_pressed("ui_up") or event.is_action_pressed("move_left"):
		_select(_selected - 1)
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("interact"):
		_activate(ITEMS[_selected]["id"])
	else:
		return
	get_viewport().set_input_as_handled()


# --- the menu itself -----------------------------------------------------------

func _build_items() -> void:
	for child in _items.get_children():
		child.queue_free()

	for entry in ITEMS:
		var label := Label.new()
		label.text = entry["label"]
		label.add_theme_font_size_override("font_size", 8)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_items.add_child(label)


func _select(index: int) -> void:
	_selected = wrapi(index, 0, ITEMS.size())
	var rows := _items.get_children()
	for row_index in rows.size():
		var row := rows[row_index] as Label
		if row == null:
			continue
		var is_selected := row_index == _selected
		# Chevrons, not colour alone. The selection has to survive a washed-out
		# projector and a colour-blind player.
		row.text = ("> %s <" % ITEMS[row_index]["label"]) if is_selected \
			else String(ITEMS[row_index]["label"])
		row.modulate = Color(0.42, 0.82, 1.0) if is_selected else Color(0.55, 0.58, 0.66)


func _activate(id: StringName) -> void:
	match id:
		&"start":
			_begin()
		&"archive":
			if _log_viewer != null:
				_log_viewer.open_archive()
		&"fullscreen":
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full \
				else DisplayServer.WINDOW_MODE_FULLSCREEN)
		&"quit":
			get_tree().quit()


func _begin() -> void:
	if _busy:
		return
	_busy = true
	_hint.text = "SPINNING UP"
	# A beat of black before the cinematic, so the menu does not cut straight
	# into the opening's first line.
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.35)
	await tween.finished
	start_requested.emit()
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_archive_closed() -> void:
	# The viewer pauses the tree while it is up; leaving it paused would freeze
	# every key press and leave the menu inert.
	get_tree().paused = false

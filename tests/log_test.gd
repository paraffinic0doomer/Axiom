extends Node
## Behaviour test for the collectible log system.
##
##     godot --headless --path . res://tests/log_test.tscn
##
## Three things have to be true and none of them can be checked by reading the
## code: the writing is short enough to read at a glance, every log is reachable
## in the ship, and none of them is required to finish it. A log the player must
## read is not optional, and a log nobody can reach is not a collectible.

const MAIN_PATH := "res://scenes/main/main.tscn"
const ROOMS: Array[StringName] = [
	&"CrewQuarters", &"Engineering", &"TemporalResearch", &"ThermalLaboratory",
	&"CryogenicChamber", &"AxiomContainment", &"CoreReactor", &"CommandDeck",
	&"CustodianChamber",
]

## The brief: one to three sentences each.
const MAX_SENTENCES := 3
## Long enough to be a sentence, short enough to be a glance.
const MAX_CHARACTERS := 260

var _main: Node
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(["story", "scene", "rules", "boot", "door"])

	await _test_database()
	await _test_writing()
	await _test_placement()
	await _test_optional()
	await _test_viewer()
	await _test_archive()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- 1. the database ------------------------------------------------------------

func _test_database() -> void:
	_section("1. the database")

	var database := LogDatabase.load_default()
	_check("it loads", database != null, LogDatabase.DEFAULT_PATH)
	if database == null:
		return

	_check("it holds eight to twelve logs",
		database.total() >= 8 and database.total() <= 12,
		"%d logs" % database.total())
	_check("with no authoring problems", database.find_problems().is_empty(),
		str(database.find_problems()))
	_check("every log can be found by id",
		database.get_by_id(&"mission_order") != null
		and database.get_by_id(&"final_warning") != null, "")
	_check("and an unknown id returns nothing",
		database.get_by_id(&"no_such_log") == null, "")
	_check("it is shared rather than reloaded",
		LogDatabase.load_default() == database, "one instance for the whole game")

	# Ordering is by chapter, so the archive reads in the order the ship does.
	var ordered := database.in_order()
	_check("it orders by chapter", ordered.size() == database.total(),
		"%d entries" % ordered.size())
	var sorted := true
	for index in range(1, ordered.size()):
		if ordered[index].chapter < ordered[index - 1].chapter:
			sorted = false
	_check("and never backwards", sorted, "")


# --- 2. the writing --------------------------------------------------------------

func _test_writing() -> void:
	_section("2. the writing")

	var database := LogDatabase.load_default()
	if database == null:
		return

	var longest := 0
	var wordiest := ""
	for entry in database.logs:
		var sentences := _count_sentences(entry.body)
		if sentences > longest:
			longest = sentences
			wordiest = String(entry.id)

	_check("every log is three sentences or fewer", longest <= MAX_SENTENCES,
		"worst is %s at %d" % [wordiest, longest])

	var over: Array[String] = []
	for entry in database.logs:
		if entry.body.length() > MAX_CHARACTERS:
			over.append("%s (%d)" % [entry.id, entry.body.length()])
	_check("and short enough to read at a glance", over.is_empty(), str(over))

	var untitled: Array[String] = []
	for entry in database.logs:
		if entry.title.strip_edges().is_empty():
			untitled.append(String(entry.id))
	_check("every log has a title", untitled.is_empty(), str(untitled))

	# The eight things the logs are for. Checked by id rather than by reading the
	# prose, so this stays a coverage check and not a critic.
	var themes := {
		"the mission": &"mission_order",
		"the discovery": &"containment_notice",
		"the signal": &"temporal_research",
		"the experiments": &"thermal_lab_04",
		"the crew falling out": &"crew_quarters",
		"navigation failing": &"engineering_gravity",
		"the Custodian": &"custodian_notice",
		"the final warning": &"final_warning",
	}
	for theme in themes:
		_check("something covers %s" % theme, database.has(themes[theme]),
			String(themes[theme]))

	# And what they must not do.
	var forbidden := ["planet", "planetary"]
	var explains: Array[String] = []
	for entry in database.logs:
		for word in forbidden:
			if entry.body.to_lower().contains(word):
				explains.append(String(entry.id))
	_check("no log explains the planet", explains.is_empty(), str(explains))


# --- 3. where they are -----------------------------------------------------------

func _test_placement() -> void:
	_section("3. every log is somewhere in the ship")

	var database := LogDatabase.load_default()
	if database == null:
		return

	var placed: Array[StringName] = []
	var rooms_with_logs := 0

	for key in ROOMS:
		var room := (load("res://scenes/levels/%s.tscn" % key) as PackedScene).instantiate()
		var here := 0
		for child in room.get_children():
			if child is LogTerminal:
				var entry := (child as LogTerminal).story_log
				if entry != null and entry.is_valid():
					here += 1
					if not (entry.id in placed):
						placed.append(entry.id)
		if here > 0:
			rooms_with_logs += 1
		room.free()

	_check("every log in the database is placed", placed.size() == database.total(),
		"%d of %d placed" % [placed.size(), database.total()])

	var missing: Array[String] = []
	for entry in database.logs:
		if not (entry.id in placed):
			missing.append(String(entry.id))
	_check("none is unreachable", missing.is_empty(), str(missing))

	_check("they are spread across the ship", rooms_with_logs >= 8,
		"%d of %d rooms hold one" % [rooms_with_logs, ROOMS.size()])

	# A rule core is mandatory, so it must not be the only way to get a log.
	var on_cores: Array[String] = []
	for key in ROOMS:
		var room := (load("res://scenes/levels/%s.tscn" % key) as PackedScene).instantiate()
		for child in room.get_children():
			if child is RuleCore and (child as RuleCore).story_log != null:
				on_cores.append(String(key))
		room.free()
	_check("no log is bolted to a mandatory pickup", on_cores.is_empty(), str(on_cores))


# --- 4. optional ------------------------------------------------------------------

func _test_optional() -> void:
	_section("4. the game can be finished without reading one")

	var gated: Array[String] = []
	for key in ROOMS:
		var room := (load("res://scenes/levels/%s.tscn" % key) as PackedScene).instantiate()
		for child in room.get_children():
			for grandchild in child.get_children():
				if grandchild is RuleLock and not (grandchild as RuleLock).required_log.is_empty():
					gated.append("%s: %s" % [key, (grandchild as RuleLock).required_log])
		room.free()

	_check("no door in the ship requires a log", gated.is_empty(), str(gated))

	# Reading one must not be needed to be *offered* the rest of the game either.
	var database := LogDatabase.load_default()
	StoryState.reset()
	_check("progression starts with none of them",
		StoryState.get_discovered_log_count() == 0, "")
	_check("and the story does not begin locked behind one",
		database != null and not database.is_complete(),
		"%d of %d" % [database.get_discovered_count(), database.total()])


# --- 5. the card ------------------------------------------------------------------

func _test_viewer() -> void:
	_section("5. the card")
	StoryState.reset()

	await _boot()
	var viewer := _main.logs as LogViewer
	_check("Main carries a viewer", viewer != null, "")
	if viewer == null:
		await _teardown()
		return

	_check("nothing is showing to begin with", not viewer.is_showing_card(), "")

	var shown: Array = []
	viewer.card_shown.connect(func(entry: StoryLog) -> void: shown.append(entry.id))

	# Discovered through StoryState, the way a terminal does it. The viewer is
	# never told directly by anything.
	StoryState.discover_log(&"crew_quarters")
	await _step(4)

	_check("recovering a log raises a card", viewer.is_showing_card(), "")
	_check("the right one", shown == [&"crew_quarters"], str(shown))
	_check("it does not pause the game", not get_tree().paused, "")
	_check("and it does not hold the player still",
		_main.player == null or _main.player.is_control_enabled(), "")

	# Two at once queue rather than stack.
	StoryState.discover_log(&"engineering_gravity")
	await _step(2)
	_check("a second log queues behind the first", viewer.get_queue_size() >= 1,
		"%d waiting" % viewer.get_queue_size())

	await _step(90)
	_check("the card stays until confirmation", viewer.is_showing_card(), "")
	_press_enter()
	await _await(func() -> bool: return viewer.get_queue_size() == 0, 300)
	_check("the first card dismisses", viewer.is_showing_card(), "the queued card is now showing")
	_press_enter()
	var cleared := await _await(func() -> bool: return not viewer.is_showing_card(), 300)
	_check("Enter dismisses the queued cards", cleared, "")
	_check("both were shown", shown.size() == 2, str(shown))

	await _teardown()


# --- 6. the archive ---------------------------------------------------------------

func _test_archive() -> void:
	_section("6. the archive")
	StoryState.reset()
	StoryState.discover_log(&"crew_quarters")
	StoryState.discover_log(&"mission_order")

	await _boot()
	var viewer := _main.logs as LogViewer
	if viewer == null:
		await _teardown()
		return

	# Let the two cards from the pre-seeded discoveries clear first.
	await _await(func() -> bool: return not viewer.is_showing_card(), 2600)

	viewer.open_archive()
	await _step(2)

	_check("it opens", viewer.is_archive_open(), "")
	_check("and pauses the game, because browsing is not playing",
		get_tree().paused, "")
	_check("it starts on something recovered",
		viewer.get_selected_log() != null
		and StoryState.has_discovered_log(viewer.get_selected_log().id),
		viewer.get_selected_log().id if viewer.get_selected_log() != null else "none")

	var first := viewer.get_selected_log()
	viewer._select(1)
	await _step(2)
	_check("browsing moves the selection", viewer.get_selected_log() != first,
		viewer.get_selected_log().id if viewer.get_selected_log() != null else "none")

	# Undiscovered entries are listed but not readable.
	var database := LogDatabase.load_default()
	var hidden: StoryLog = null
	for entry in database.in_order():
		if not StoryState.has_discovered_log(entry.id):
			hidden = entry
			break
	_check("unfound logs are still counted",
		hidden != null and database.total() > database.get_discovered_count(),
		"%d of %d" % [database.get_discovered_count(), database.total()])

	viewer.close_archive()
	await _step(2)
	_check("it closes", not viewer.is_archive_open(), "")
	_check("and the game runs again", not get_tree().paused, "")

	await _teardown()


# --- harness -----------------------------------------------------------------------

func _boot() -> void:
	_main = (load(MAIN_PATH) as PackedScene).instantiate()
	_main.opening_cinematic = null
	get_tree().root.add_child(_main)
	await _step(8)


func _teardown() -> void:
	if _main != null and is_instance_valid(_main):
		get_tree().paused = false
		get_tree().root.remove_child(_main)
		_main.free()
	_main = null
	await _step(4)


## Counts sentence-enders, which is close enough to judge a log by and does not
## need a parser.
func _count_sentences(text: String) -> int:
	var count := 0
	for character in text:
		if character == "." or character == "?" or character == "!":
			count += 1
	return count


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _press_enter() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ENTER
	event.pressed = true
	Input.parse_input_event(event)


func _await(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if predicate.call():
			return true
	return false


func _section(title: String) -> void:
	print("\n== %s" % title)


func _check(what: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("   %s %-52s %s" % ["ok  " if ok else "FAIL", what, detail])

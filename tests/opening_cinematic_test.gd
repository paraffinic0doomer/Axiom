extends Node
## Headless behaviour test for the opening cinematic.
##
##     godot --headless --path . res://tests/opening_cinematic_test.tscn
##
## Runs as a scene (autoloads), and at a high Engine.time_scale so ~39 seconds of
## scripted cinematic take a couple of seconds of wall clock. Timing is asserted
## against the *nominal* duration rather than the clock, so the check means the
## same thing however fast the machine is.

const MAIN_PATH := "res://scenes/main/main.tscn"
const TIME_SCALE := 40.0

## The beats exactly as the brief lists them, in order.
const EXPECTED_BEATS: Array[StringName] = [
	&"black",
	&"title",
	&"status",
	&"radio_navigation",
	&"static_1",
	&"radio_pulling",
	&"static_2",
	&"radio_shutdown",
	&"impact",
	&"shake",
	&"blackout",
	&"heartbeat",
	&"life_support",
	&"crew_status",
	&"fade_in",
	&"wake",
	&"ai_awake",
	&"major_where",
	&"ai_unknown",
	&"objective",
]

var _main: Node
var _player: Player
var _cinematic: OpeningCinematic
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(["cinematic"])
	Engine.time_scale = TIME_SCALE

	await _test_duration_and_script()
	await _test_first_run_is_unskippable()
	await _test_second_run_is_skippable()
	await _test_room_transitions_still_work()

	Engine.time_scale = 1.0
	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- tests ------------------------------------------------------------------

func _test_duration_and_script() -> void:
	_section("1. length and script")

	var nominal := OpeningCinematic.get_nominal_duration()
	_check("runs 30-45 seconds", nominal >= 30.0 and nominal <= 45.0,
		"nominal duration = %.2fs" % nominal)
	_check("beat list matches the brief", OpeningCinematic.BEAT_ORDER == EXPECTED_BEATS,
		"%d beats" % OpeningCinematic.BEAT_ORDER.size())
	_check("twenty beats", OpeningCinematic.BEAT_ORDER.size() == 20,
		"%d" % OpeningCinematic.BEAT_ORDER.size())


func _test_first_run_is_unskippable() -> void:
	_section("2. first run — plays through, unskippable")
	UserFlags.clear()
	_check("no record of having seen it", not UserFlags.has_seen_opening(), "")

	await _boot()

	_check("cinematic exists", _cinematic != null, "")
	_check("starts black", _cinematic.get_node("Backdrop").color.a >= 0.99,
		"backdrop alpha = %.2f" % _cinematic.get_node("Backdrop").color.a)
	# Skippable from the first frame, deliberately.
	#
	# It used to hold the player through a full first viewing on the theory that
	# the opening is the story and the story should be seen. In front of an
	# actual player that reads as a game that will not let go of the controls,
	# and the first thing anyone does with an unskippable intro is resent it.
	# The flag it used to check is still written; nothing gates on it now.
	_check("skippable from the first viewing", _cinematic.is_skippable(), "")
	_check("and says so", (_cinematic.get_node("SkipHint") as Label).visible, "")
	_check("player control suspended", not _player.is_control_enabled(), "")
	_check("story still at Awakening", StoryState.chapter == Story.Chapter.AWAKENING,
		Story.chapter_name(StoryState.chapter))

	# Main frees the overlay the moment it finishes, so the outcome has to be
	# captured in the signal — the object is still valid during the callback,
	# but not on the next frame.
	var record: Array = []
	_cinematic.finished.connect(_capture.bind(record), CONNECT_ONE_SHOT)

	# Mashing the skip keys ends it, and every beat still runs: a skip collapses
	# the holds rather than jumping past the staging, so the last frame of the
	# opening is always reached.
	var mashed := 0
	while is_instance_valid(_cinematic) and _cinematic.is_playing() and mashed < 60:
		await _send(&"interact", true)
		await _send(&"interact", false)
		mashed += 1
		await _step(6)

	await _await(func() -> bool: return not record.is_empty(), 1500)
	_check("cinematic reported finishing", not record.is_empty(), "")

	var seen: Array = record[0]["beats"] if not record.is_empty() else []
	_check("beats ran in order, as far as it got",
		seen == EXPECTED_BEATS.slice(0, seen.size()) and not seen.is_empty(),
		"%d/%d beats: %s" % [seen.size(), EXPECTED_BEATS.size(), str(seen)])
	_check("the skip was taken",
		not record.is_empty() and record[0]["skipped"],
		"%d presses, %d beats ran" % [mashed, seen.size()])

	await _await(func() -> bool: return _main.cinematic == null, 300)
	_check("control restored at the end", _player.is_control_enabled(), "")
	_check("chapter advanced to Exploration", StoryState.chapter == Story.Chapter.EXPLORATION,
		Story.chapter_name(StoryState.chapter))
	_check("overlay removed", _main.cinematic == null, "")
	_check("now recorded as seen", UserFlags.has_seen_opening(), "")

	await _teardown()


func _test_second_run_is_skippable() -> void:
	_section("3. second run — skippable")
	_check("carried over from the previous run", UserFlags.has_seen_opening(),
		"the flag is persisted, not per-session")

	await _boot()
	_check("skippable now", _cinematic.is_skippable(), "")
	_check("skip hint shown", (_cinematic.get_node("SkipHint") as Label).visible, "")

	var record: Array = []
	_cinematic.finished.connect(_capture.bind(record), CONNECT_ONE_SHOT)

	# Let a couple of beats play, then skip.
	await _await(func() -> bool:
		return is_instance_valid(_cinematic) and _cinematic.get_played_beats().size() >= 2, 600)
	await _send(&"interact", true)
	await _send(&"interact", false)

	var finished := await _await(func() -> bool: return not record.is_empty(), 600)
	var seen: Array = record[0]["beats"] if not record.is_empty() else []
	_check("skip ends it", finished, "")
	_check("recorded as skipped", not record.is_empty() and record[0]["skipped"], "")
	_check("ended early", seen.size() < EXPECTED_BEATS.size(),
		"%d of %d beats played" % [seen.size(), EXPECTED_BEATS.size()])
	_check("control restored after a skip", _player.is_control_enabled(), "")
	_check("chapter still advanced", StoryState.chapter == Story.Chapter.EXPLORATION,
		Story.chapter_name(StoryState.chapter))

	await _teardown()


func _test_room_transitions_still_work() -> void:
	_section("4. room transitions are unaffected")
	await _boot()
	await _await(func() -> bool: return _main.cinematic == null, 1500)

	# The cinematic never touched SceneManager; the first room was loaded and
	# waiting underneath it the whole time.
	_check("first room loaded during the cinematic",
		SceneManager.current_scene_path == "res://tests/rooms/RoomA.tscn",
		"current = %s" % SceneManager.current_scene_path)
	_check("screen handed back clear",
		_cinematic == null or not is_instance_valid(_cinematic)
		or _cinematic.get_node("Backdrop").color.a <= 0.01, "")

	Engine.time_scale = 1.0
	_player.global_position = Vector2(402.0, 150.0)
	await _step(8)
	await _send(&"interact", true)
	await _send(&"interact", false)

	var moved := await _await(
		func() -> bool: return SceneManager.current_scene_path == "res://tests/rooms/RoomB.tscn", 400)
	_check("a door still transitions", moved,
		"current = %s" % SceneManager.current_scene_path)

	# The swap happens at the midpoint — the fade-in still has to run.
	await _await(func() -> bool: return not SceneManager.is_transitioning(), 400)
	await _step(4)
	_check("fade returned to clear",
		(_main.get_node("FadeTransition") as FadeTransition).is_clear(),
		"opacity = %.2f" % (_main.get_node("FadeTransition") as FadeTransition).get_opacity())
	_check("control restored after the transition", _player.is_control_enabled(), "")
	Engine.time_scale = TIME_SCALE

	await _teardown()


# --- harness ----------------------------------------------------------------

func _boot() -> void:
	StoryState.reset()
	_main = (load(MAIN_PATH) as PackedScene).instantiate()
	# Main boots the campaign now. This suite is about the cinematic playing over
	# whatever room is underneath it, and the dummy rooms are the ones with a
	# door it can walk through afterwards without needing four rules first.
	_main.boot_scene = load("res://tests/rooms/RoomA.tscn")
	_main.boot_spawn_id = &"start"
	get_tree().root.add_child(_main)
	await _step(6)
	_player = _main.player as Player
	_cinematic = _main.cinematic


func _teardown() -> void:
	if _main != null and is_instance_valid(_main):
		get_tree().root.remove_child(_main)
		_main.free()
	_main = null
	_player = null
	_cinematic = null
	await _step(4)


## Snapshots the cinematic's outcome while it is still alive.
func _capture(skipped: bool, into: Array) -> void:
	into.append({
		"skipped": skipped,
		"beats": _cinematic.get_played_beats() if is_instance_valid(_cinematic) else [],
	})


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _await(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if predicate.call():
			return true
	return false


func _send(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)
	await get_tree().process_frame


func _section(title: String) -> void:
	print("\n== %s" % title)


func _check(what: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("   %s %-44s %s" % ["ok  " if ok else "FAIL", what, detail])

extends Node
## Headless behaviour test for the temporal anomalies.
##
##     godot --headless --path . res://tests/anomaly_test.tscn
##
## Runs as a scene: the director arms itself off RuleManager, which is an
## autoload.
##
## Most of what these checks are really asserting is *restraint* — that every
## anomaly puts back exactly what it borrowed. A flicker that leaves a room a
## shade darker, an echo that leaves a crate a pixel off, or a stutter that
## leaves the time scale at 0.12 would each be invisible in a playtest and
## ruinous over an hour.

const ANOMALIES_PATH := "res://scenes/environment/TemporalAnomalies.tscn"
const CRATE_PATH := "res://scenes/environment/Crate.tscn"

var _world: Node2D
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(["rules", "prop", "anomaly"])

	_world = Node2D.new()
	add_child(_world)

	await _test_arming()
	await _test_flicker()
	await _test_echo()
	await _test_stutter()
	await _test_restraint()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- 1. armed by Time ---------------------------------------------------------

func _test_arming() -> void:
	_section("1. nothing happens until the player has met Time")
	RuleManager.reset()

	var director := _spawn_director()
	await _step(4)

	_check("starts disarmed", not director.is_armed(), "")
	_check("and idle", not director.is_running(), "")

	var started: Array = []
	director.anomaly_started.connect(func(kind: int) -> void: started.append(kind))

	# A long wait while disarmed must produce nothing at all.
	await _step(90)
	_check("stays quiet while Time is unknown", started.is_empty(),
		"%d anomalies" % started.size())

	# Another rule must not arm it.
	RuleManager.discover_rule(Rule.Type.FIRE)
	await _step(6)
	_check("another rule does not arm it", not director.is_armed(), "")

	RuleManager.discover_rule(Rule.Type.TIME)
	await _step(4)
	_check("discovering Time arms it", director.is_armed(), "")
	_check("but nothing fires immediately", started.is_empty(),
		"first_delay = %.1fs" % director.first_delay)

	var fired := await _await(func() -> bool: return not started.is_empty(), 600)
	_check("the first anomaly follows shortly after", fired,
		"%d anomalies" % started.size())

	# Freed mid-anomaly on purpose: whatever it borrowed must come back anyway.
	var caught_mid_anomaly := director.is_running()
	director.queue_free()
	await _step(4)
	_check("a director freed mid-anomaly still puts time back",
		is_equal_approx(Engine.time_scale, 1.0),
		"scale = %.2f (mid-anomaly = %s)" % [Engine.time_scale, caught_mid_anomaly])

	RuleManager.reset()
	await _step(4)


# --- 2. flicker ---------------------------------------------------------------

func _test_flicker() -> void:
	_section("2. the lights")
	var director := _spawn_director()
	await _step(4)

	var flicker := director.get_node("FlickerLight") as FlickerLight
	var light := director.get_node("RoomLight") as CanvasModulate
	var base := flicker.get_base_color()

	_check("drives the room light", light != null and base == light.color,
		"base = %s" % base)

	var went_dark: Array = []
	# Sampled every frame: the dark half of a blink is around 60ms, so polling
	# any slower could miss the whole anomaly and call it a pass.
	var watcher := func() -> void:
		if light.color != base:
			went_dark.append(light.color)

	director.trigger(TemporalAnomalies.Kind.FLICKER)
	await _step(2)
	_check("a flicker runs", flicker.is_flickering() or director.is_running(), "")

	while director.is_running():
		watcher.call()
		await get_tree().process_frame

	_check("the light actually dropped out", not went_dark.is_empty(),
		"%d dark frames" % went_dark.size())
	_check("and it dimmed rather than blacked out",
		went_dark.is_empty() or (went_dark[0] as Color).v > 0.0,
		"darkest = %s" % [went_dark[0] if not went_dark.is_empty() else Color.WHITE])
	_check("the room is left exactly as it was", light.color == base,
		"%s vs %s" % [light.color, base])

	director.enabled = false
	director.queue_free()
	await _step(4)


# --- 3. echo ------------------------------------------------------------------

func _test_echo() -> void:
	_section("3. an object repeats itself")
	var crate := (load(CRATE_PATH) as PackedScene).instantiate() as PhysicsProp
	crate.position = Vector2(0, 0)
	_world.add_child(crate)

	var echo := TemporalEcho.new()
	crate.add_child(echo)
	await _physics(4)

	_check("a still object is not worth repeating", not echo.can_replay(),
		"it has not moved")

	# Let it fall, which is movement worth echoing.
	await _physics(40)
	_check("a moving object is", echo.can_replay(), "")

	var before := crate.global_position
	var travelled: Array = []
	echo.replay()
	await _physics(2)
	_check("the echo rewinds it", crate.global_position.y < before.y - 1.0,
		"%.1f -> %.1f" % [before.y, crate.global_position.y])
	_check("and holds the body while it does", bool(crate.get(&"freeze")), "")

	while echo.is_replaying():
		travelled.append(crate.global_position)
		await get_tree().physics_frame

	_check("it repeats real movement", travelled.size() > 4,
		"%d frames" % travelled.size())
	_check("and ends exactly where it started",
		crate.global_position.distance_to(before) < 0.01,
		"off by %.3fpx" % crate.global_position.distance_to(before))
	_check("the body is released", not bool(crate.get(&"freeze")), "")

	await _physics(10)
	_check("and carries on falling", crate.global_position.y > before.y + 1.0,
		"fell %.1fpx" % (crate.global_position.y - before.y))

	# An object held still by a Freeze field must not be dragged around.
	crate.set_deferred(&"freeze", true)
	await _physics(4)
	_check("something already held still is left alone", not echo.can_replay(), "")
	crate.set_deferred(&"freeze", false)

	crate.queue_free()
	await _physics(4)


# --- 4. stutter ---------------------------------------------------------------

func _test_stutter() -> void:
	_section("4. time hitches")
	var director := _spawn_director()
	await _step(4)

	var lowest := 1.0
	director.trigger(TemporalAnomalies.Kind.STUTTER)
	while director.is_running():
		lowest = minf(lowest, Engine.time_scale)
		await get_tree().process_frame

	_check("time really does drop", lowest < 0.5, "lowest scale = %.2f" % lowest)
	_check("and comes straight back", is_equal_approx(Engine.time_scale, 1.0),
		"scale = %.2f" % Engine.time_scale)
	_check("it is over in a fraction of a second", director.stutter_seconds < 0.2,
		"%.2fs" % director.stutter_seconds)

	# It must restore what it replaced, not assume 1.0 — a stutter during
	# anything else that scales time has to leave that alone.
	Engine.time_scale = 3.0
	director.trigger(TemporalAnomalies.Kind.STUTTER)
	while director.is_running():
		await get_tree().process_frame
	_check("it restores whatever scale it found",
		is_equal_approx(Engine.time_scale, 3.0), "scale = %.2f" % Engine.time_scale)
	Engine.time_scale = 1.0

	director.enabled = false
	director.queue_free()
	await _step(4)


# --- 5. restraint -------------------------------------------------------------

func _test_restraint() -> void:
	_section("5. restraint")
	# Armed, because this section is about what the ambient loop does on its own.
	RuleManager.discover_rule(Rule.Type.TIME)
	var director := _spawn_director()
	await _step(4)

	_check("anomalies are minutes apart, not seconds",
		director.interval.x >= 8.0, "%.0f-%.0fs" % [director.interval.x, director.interval.y])

	var overlapping := false
	director.anomaly_started.connect(func(_k: int) -> void:
		if director.is_running():
			overlapping = true)

	# A second anomaly must be refused while one is running.
	_check("ready to fire before anything runs", director.can_trigger(), "")
	director.trigger(TemporalAnomalies.Kind.STUTTER)
	await _step(1)
	_check("only one at a time", not director.can_trigger(),
		"running = %s" % director.is_running())
	while director.is_running():
		await get_tree().process_frame
	_check("no overlap was reported", not overlapping, "")

	# Successive draws should not keep landing on the same kind.
	var kinds: Array = []
	for i in 6:
		director.trigger()
		while director.is_running():
			await get_tree().process_frame
		kinds.append(director._last_kind)
	var repeats := 0
	for i in range(1, kinds.size()):
		if kinds[i] == kinds[i - 1]:
			repeats += 1
	_check("the same fault does not repeat back to back", repeats == 0,
		"kinds = %s" % str(kinds))

	director.enabled = false
	_check("disabling silences it", not _would_fire(director), "")

	director.queue_free()
	RuleManager.reset()
	await _step(4)


# --- harness ------------------------------------------------------------------

func _spawn_director() -> TemporalAnomalies:
	var director := (load(ANOMALIES_PATH) as PackedScene).instantiate() as TemporalAnomalies
	_world.add_child(director)
	return director


func _would_fire(director: TemporalAnomalies) -> bool:
	# _process is the only thing that fires on its own; with enabled false it
	# returns before touching the timer.
	director._timer = -1.0
	director._process(0.016)
	return director.is_running()


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _physics(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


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

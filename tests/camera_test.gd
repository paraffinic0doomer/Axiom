extends SceneTree
## Headless behaviour test for the camera.
##
##     godot --headless --path . --script res://tests/camera_test.gd
##
## Room A bounds Rect2(0, -60, 640, 400)  -> camera x clamped to [160, 480]
## Room B bounds Rect2(640, -60, 320, 400) -> exactly one screen wide, x pinned

const LEVEL_PATH := "res://tests/camera_test_level.tscn"

const GROUND_Y := 150.0
const ROOM_A := Rect2(0, -60, 640, 400)
const ROOM_B := Rect2(640, -60, 320, 400)

var _player: Player
var _camera: CameraController
var _effects: CameraEffects
var _failures: int = 0
var _checks: int = 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false

	var level: Node = (load(LEVEL_PATH) as PackedScene).instantiate()
	root.add_child(level)

	_player = level.get_node("Player") as Player
	_camera = _player.get_node("Camera2D") as CameraController
	_effects = _camera.get_node("CameraEffects") as CameraEffects

	await _step(4)

	await _test_setup()
	await _test_spawn_snap()
	await _test_player_movement()
	await _test_dead_zone()
	await _test_horizontal_follow()
	await _test_jump_does_not_pan()
	await _test_long_fall_follows()
	await _test_room_boundaries()
	await _test_room_transition()
	await _test_small_room()
	await _test_no_jitter()
	await _test_shake()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


# --- tests ------------------------------------------------------------------

func _test_setup() -> void:
	_section("0. setup")
	var half := _camera.get_half_view()
	_check("view is 320x180", half == Vector2(160, 90), "half view = %s" % half)
	_check("camera is top level", _camera.top_level, "top_level = %s" % _camera.top_level)
	_check("built-in smoothing off", not _camera.position_smoothing_enabled,
		"position_smoothing_enabled = %s" % _camera.position_smoothing_enabled)
	_check("effects component found", _camera.effects == _effects, "effects = %s" % _camera.effects)
	_check("room A claimed on spawn", _camera.get_room_bounds() == ROOM_A,
		"bounds = %s" % _camera.get_room_bounds())


func _test_spawn_snap() -> void:
	_section("1. spawn snap (no pan-in from origin)")
	# The level was only just added, so this is the camera's first few frames.
	var expected := _player.global_position + _camera.follow_offset
	_check("camera is already on the player", _camera.global_position.distance_to(expected) <= 1.0,
		"camera %s vs expected %s" % [_camera.global_position, expected])
	_check("camera is not at the origin", _camera.global_position != Vector2.ZERO,
		"position = %s" % _camera.global_position)


func _test_player_movement() -> void:
	_section("2. player movement still works")
	# x>=340 is clear of the Ledge (x 276..324), whose underside the player's
	# head collides with.
	await _place(Vector2(340.0, GROUND_Y))

	var start := _player.global_position.x
	Input.action_press(&"move_right")
	await _step(30)
	_check("player walks", _player.global_position.x > start + 30.0,
		"travelled %.1f px" % (_player.global_position.x - start))
	_check("reaches top speed", is_equal_approx(_player.velocity.x, _player.movement.max_speed),
		"velocity.x = %.1f" % _player.velocity.x)

	Input.action_release(&"move_right")
	await _step(20)
	_check("player stops", absf(_player.velocity.x) <= 1.0, "velocity.x = %.2f" % _player.velocity.x)

	await _place(Vector2(240.0, GROUND_Y))
	await _send(&"jump", true)
	var lifted := await _await(func() -> bool: return _player.velocity.y < 0.0, 10)
	await _send(&"jump", false)
	_check("player jumps", lifted, "velocity.y = %.1f" % _player.velocity.y)
	await _await(func() -> bool: return _player.is_grounded(), 200)


func _test_dead_zone() -> void:
	_section("3. dead zone (no chasing small movement)")
	await _place(Vector2(240.0, GROUND_Y))
	var before := _camera.global_position

	# Well inside the horizontal dead zone half-extent.
	_player.global_position.x += _camera.dead_zone.x - 6.0
	await _step(20)

	_check("small move does not pan camera", _camera.global_position == before,
		"camera %s -> %s (player moved %.0f px)" % [before, _camera.global_position, _camera.dead_zone.x - 6.0])

	# And a small vertical step is ignored too.
	await _place(Vector2(240.0, GROUND_Y))
	before = _camera.global_position
	_player.global_position.y -= _camera.dead_zone.y - 5.0
	await _step(20)
	_check("small vertical step ignored", _camera.global_position.y == before.y,
		"camera y %.0f -> %.0f" % [before.y, _camera.global_position.y])


func _test_horizontal_follow() -> void:
	_section("4. horizontal follow is smooth")
	await _place(Vector2(240.0, GROUND_Y))
	var before := _camera.global_position.x

	_player.global_position.x += 90.0
	await _step(1)
	var after_one := _camera.global_position.x
	_check("moves toward the target", after_one > before, "%.0f -> %.0f" % [before, after_one])
	_check("does not teleport", after_one < before + 90.0 - _camera.dead_zone.x,
		"moved %.1f px in one frame" % (after_one - before))

	await _step(90)
	# Once settled the target sits on the dead-zone edge it pushed.
	var expected := _player.global_position.x + _camera.follow_offset.x - _camera.dead_zone.x
	_check("settles on the dead-zone edge", absf(_camera.global_position.x - expected) <= 1.0,
		"camera x %.1f vs expected %.1f" % [_camera.global_position.x, expected])


func _test_jump_does_not_pan() -> void:
	_section("5. jump does not pan the camera")
	await _place(Vector2(240.0, GROUND_Y))
	await _step(20)
	var resting_y := _camera.global_position.y

	await _send(&"jump", true)
	await _await(func() -> bool: return _player.velocity.y < 0.0, 10)

	var max_drift := 0.0
	var peak_rise := 0.0
	while not _player.is_grounded():
		await physics_frame
		max_drift = maxf(max_drift, absf(_camera.global_position.y - resting_y))
		peak_rise = maxf(peak_rise, GROUND_Y - _player.global_position.y)
	await _send(&"jump", false)

	_check("player actually left the ground", peak_rise > 40.0, "peak rise %.1f px" % peak_rise)
	_check("camera y never moved", max_drift == 0.0, "max drift %.1f px" % max_drift)
	_check("release band exceeds jump height", _camera.vertical_release > peak_rise,
		"release %.0f > jump %.1f" % [_camera.vertical_release, peak_rise])


func _test_long_fall_follows() -> void:
	_section("6. long fall does pan the camera")
	await _place(Vector2(240.0, GROUND_Y))
	await _step(20)
	var resting_y := _camera.global_position.y

	# Drop from far above: excursion well past the release band.
	_player.global_position = Vector2(240.0, GROUND_Y - 220.0)
	_player.velocity = Vector2.ZERO
	await _step(6)

	_check("camera rises to follow a big excursion", _camera.global_position.y < resting_y,
		"camera y %.0f -> %.0f" % [resting_y, _camera.global_position.y])

	await _await(func() -> bool: return _player.is_grounded(), 300)
	await _step(90)
	_check("camera recentres after landing", absf(_camera.global_position.y - resting_y) <= 1.0,
		"camera y %.0f (resting %.0f)" % [_camera.global_position.y, resting_y])


func _test_room_boundaries() -> void:
	_section("7. never shows outside the room")
	await _place(Vector2(240.0, GROUND_Y))

	var breaches := 0
	var worst := ""

	# Walk hard into the left wall, then all the way to the right of room A.
	Input.action_press(&"move_left")
	for i in 200:
		await physics_frame
		if not _check_contained():
			breaches += 1
			worst = "%s not inside %s" % [_camera.get_view_rect(), _camera.get_room_bounds()]
	Input.action_release(&"move_left")

	_check("player reached the left wall", _player.global_position.x < 30.0,
		"player x = %.1f" % _player.global_position.x)
	_check("camera clamped at the left edge",
		absf(_camera.global_position.x - (ROOM_A.position.x + 160.0)) <= 0.5,
		"camera x = %.1f (limit %.1f)" % [_camera.global_position.x, ROOM_A.position.x + 160.0])
	_check("no boundary breach walking left", breaches == 0, "%d breaches %s" % [breaches, worst])

	breaches = 0
	Input.action_press(&"move_right")
	for i in 200:
		await physics_frame
		if not _check_contained():
			breaches += 1
	Input.action_release(&"move_right")
	await _step(30)
	_check("no boundary breach walking right", breaches == 0, "%d breaches" % breaches)


func _test_room_transition() -> void:
	_section("8. room transition")
	await _place(Vector2(560.0, GROUND_Y))
	await _step(30)
	_check("still in room A", _camera.get_room_bounds() == ROOM_A,
		"bounds = %s" % _camera.get_room_bounds())

	var breaches := 0
	var switched := false
	Input.action_press(&"move_right")
	for i in 240:
		await physics_frame
		if _camera.get_room_bounds() == ROOM_B:
			switched = true
		if not _check_contained():
			breaches += 1
	Input.action_release(&"move_right")
	await _step(60)

	_check("room B claimed the camera", switched and _camera.get_room_bounds() == ROOM_B,
		"bounds = %s" % _camera.get_room_bounds())
	_check("no breach during transition", breaches == 0, "%d breaches" % breaches)
	# Room B is exactly one screen wide, so x is pinned to its centre.
	_check("pinned in a screen-wide room",
		absf(_camera.global_position.x - ROOM_B.get_center().x) <= 0.5,
		"camera x = %.1f (room centre %.1f)" % [_camera.global_position.x, ROOM_B.get_center().x])

	# Walking back must hand control to room A again, not leave B latched.
	breaches = 0
	Input.action_press(&"move_left")
	for i in 240:
		await physics_frame
		if not _check_contained():
			breaches += 1
	Input.action_release(&"move_left")
	_check("room A reclaimed on the way back", _camera.get_room_bounds() == ROOM_A,
		"bounds = %s" % _camera.get_room_bounds())
	_check("no breach transitioning back", breaches == 0, "%d breaches" % breaches)


func _test_small_room() -> void:
	_section("9. room smaller than the screen")
	var tiny := Rect2(0, 0, 200, 120)
	_camera.set_room_bounds(tiny)
	await _step(30)

	_check("centres instead of clamping", _camera.global_position == tiny.get_center().round(),
		"camera %s vs room centre %s" % [_camera.global_position, tiny.get_center()])

	_camera.clear_room_bounds()
	_check("bounds can be cleared", not _camera.has_room_bounds(),
		"has_room_bounds = %s" % _camera.has_room_bounds())

	# Hand the level back to its own rooms.
	_camera.set_room_bounds(ROOM_A, true)
	await _place(Vector2(240.0, GROUND_Y))
	await _step(20)


func _test_no_jitter() -> void:
	_section("10. no jitter")
	await _place(Vector2(240.0, GROUND_Y))
	await _step(40)

	var settled := _camera.global_position
	var moved := 0
	for i in 90:
		await physics_frame
		if _camera.global_position != settled:
			moved += 1
	_check("stationary camera does not move", moved == 0,
		"%d of 90 frames differed from %s" % [moved, settled])
	_check("camera sits on whole pixels",
		settled == settled.round(), "position = %s" % settled)

	# During a steady walk the camera must advance monotonically. A camera that
	# oscillates by a pixel reads as shimmer even though it is "following".
	var reversals := 0
	var fractional := 0
	var previous := _camera.global_position.x
	Input.action_press(&"move_right")
	for i in 120:
		await physics_frame
		var x := _camera.global_position.x
		if x < previous - 0.001:
			reversals += 1
		if x != roundf(x):
			fractional += 1
		previous = x
	Input.action_release(&"move_right")

	_check("no reversals while walking", reversals == 0, "%d reversals in 120 frames" % reversals)
	_check("always pixel aligned", fractional == 0, "%d fractional frames" % fractional)


func _test_shake() -> void:
	_section("11. screen shake")
	await _place(Vector2(240.0, GROUND_Y))
	await _step(40)
	var resting := _camera.global_position

	_check("idle offset is zero", _effects.offset == Vector2.ZERO, "offset = %s" % _effects.offset)

	var finished: Array = []
	_effects.shake_finished.connect(func() -> void: finished.append(true), CONNECT_ONE_SHOT)

	_camera.shake(1.0)
	_check("trauma applied", _effects.is_shaking(), "trauma = %.2f" % _effects.get_trauma())

	var peak := Vector2.ZERO
	var displaced := 0
	for i in 20:
		await physics_frame
		peak.x = maxf(peak.x, absf(_effects.offset.x))
		peak.y = maxf(peak.y, absf(_effects.offset.y))
		if _camera.global_position != resting:
			displaced += 1

	_check("camera actually shakes", displaced > 0, "%d of 20 frames displaced" % displaced)
	_check("offset stays within max",
		peak.x <= _effects.max_offset.x + 0.001 and peak.y <= _effects.max_offset.y + 0.001,
		"peak %s vs max %s" % [peak, _effects.max_offset])

	await _await(func() -> bool: return not _effects.is_shaking(), 240)
	await _step(4)

	_check("shake decays to nothing", _effects.offset == Vector2.ZERO, "offset = %s" % _effects.offset)
	_check("emits shake_finished", finished.size() == 1, "emitted %d times" % finished.size())
	_check("camera returns to its framing", _camera.global_position == resting,
		"camera %s vs %s" % [_camera.global_position, resting])

	# Shake must not be able to punch the view outside the room.
	await _place(Vector2(10.0, GROUND_Y))
	await _step(40)
	_camera.shake(1.0)
	var breaches := 0
	for i in 40:
		await physics_frame
		if not _check_contained():
			breaches += 1
	_check("shake respects room bounds at an edge", breaches == 0, "%d breaches" % breaches)
	_effects.stop()


# --- harness ----------------------------------------------------------------

func _check_contained() -> bool:
	if not _camera.has_room_bounds():
		return true
	return _camera.get_room_bounds().encloses(_camera.get_view_rect())


func _place(position: Vector2) -> void:
	Input.action_release(&"move_left")
	Input.action_release(&"move_right")
	_player.global_position = position
	_player.velocity = Vector2.ZERO
	await _step(2)
	_camera.snap_to_target()
	await _step(2)


func _step(frames: int) -> void:
	for i in frames:
		await physics_frame


func _await(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await physics_frame
		if predicate.call():
			return true
	return false


func _send(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)
	await process_frame


func _section(title: String) -> void:
	print("\n== %s" % title)


func _check(what: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("   %s %-38s %s" % ["ok  " if ok else "FAIL", what, detail])

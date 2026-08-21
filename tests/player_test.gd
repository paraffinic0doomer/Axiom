extends SceneTree
## Headless behaviour test for the player controller.
##
##     godot --headless --path . --script res://tests/player_test.gd
##
## Drives real input through the real physics loop rather than calling methods
## directly, so it exercises the same path a player does — including the
## _unhandled_input edges that jump buffering and interaction depend on.

const LEVEL_PATH := "res://tests/player_test_level.tscn"

const GROUND_Y := 150.0
const LEDGE_LOW_TOP := Vector2(70.0, 106.0)
const CRATE_X := 150.0

var _player: Player
var _crate: Node
var _move: PlayerMovement
var _failures: int = 0
var _checks: int = 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false

	var level: Node = (load(LEVEL_PATH) as PackedScene).instantiate()
	root.add_child(level)

	_player = level.get_node("Player") as Player
	_crate = level.get_node("Crate")
	_move = _player.movement

	await _settle()

	await _test_walking()
	await _test_stopping()
	await _test_jumping()
	await _test_falling()
	await _test_changing_direction()
	await _test_interacting()
	await _test_coyote_time()
	await _test_jump_buffering()
	await _test_animation_fallback()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	quit(1 if _failures > 0 else 0)


# --- tests ------------------------------------------------------------------

func _test_walking() -> void:
	_section("1. walking")
	# x>=110 is the clear stretch of ground; LedgeLow occupies x 56..104 at a
	# height the player's head collides with.
	await _place(Vector2(110.0, GROUND_Y))

	var start_x := _player.global_position.x
	Input.action_press(&"move_right")
	await _step(30)

	_check("reaches top speed", is_equal_approx(_player.velocity.x, _move.max_speed),
		"velocity.x = %.1f (max %.1f)" % [_player.velocity.x, _move.max_speed])
	_check("moves right", _player.global_position.x > start_x + 30.0,
		"travelled %.1f px" % (_player.global_position.x - start_x))
	_check("stays grounded", _player.is_grounded(), "on_floor = %s" % _player.is_grounded())
	_check("faces right", _player.facing == 1, "facing = %d" % _player.facing)
	_check("plays walk", _player_anim() == "walk", "animation = %s" % _player_anim())


func _test_stopping() -> void:
	_section("2. stopping")
	Input.action_release(&"move_right")

	var frames := 0
	while absf(_player.velocity.x) > 1.0 and frames < 60:
		await physics_frame
		frames += 1

	_check("stops", absf(_player.velocity.x) <= 1.0, "velocity.x = %.2f" % _player.velocity.x)
	_check("stops quickly", frames <= 8, "took %d frames (%.0f ms)" % [frames, frames / 60.0 * 1000.0])
	await _step(2)
	_check("returns to idle", _player_anim() == "idle", "animation = %s" % _player_anim())


func _test_jumping() -> void:
	_section("3. jumping")
	await _place(Vector2(40.0, GROUND_Y))

	await _send(&"jump", true)
	var launched := await _await_liftoff()

	_check("leaves the ground", launched, "velocity.y = %.1f" % _player.velocity.y)
	_check("plays jump", _player_anim() == "jump", "animation = %s" % _player_anim())

	# Track the apex against the configured jump height.
	var peak := _player.global_position.y
	var frames := 0
	while _player.velocity.y < 0.0 and frames < 120:
		await physics_frame
		peak = minf(peak, _player.global_position.y)
		frames += 1
	await _send(&"jump", false)

	var height := GROUND_Y - peak
	_check("reaches configured height", absf(height - _move.jump_height) <= 4.0,
		"peak %.1f px (configured %.1f)" % [height, _move.jump_height])
	_check("rise time matches config", absf(frames / 60.0 - _move.jump_rise_time) <= 0.05,
		"rise %.3f s (configured %.3f)" % [frames / 60.0, _move.jump_rise_time])

	# Variable height: releasing early must produce a materially lower hop.
	await _place(Vector2(40.0, GROUND_Y))
	await _send(&"jump", true)
	await _step(4)
	await _send(&"jump", false)
	var hop_peak := _player.global_position.y
	while _player.velocity.y < 0.0:
		await physics_frame
		hop_peak = minf(hop_peak, _player.global_position.y)
	var hop := GROUND_Y - hop_peak
	_check("early release shortens jump", hop < height * 0.7,
		"hop %.1f px vs full %.1f px" % [hop, height])


func _test_falling() -> void:
	_section("4. falling")
	await _place(Vector2(40.0, 60.0))
	await _step(1)

	_check("accelerates downward", _player.velocity.y > 0.0, "velocity.y = %.1f" % _player.velocity.y)

	var before := _player.velocity.y
	await _step(5)
	_check("keeps accelerating", _player.velocity.y > before,
		"%.1f -> %.1f" % [before, _player.velocity.y])
	_check("falls faster than it rises",
		_move.get_fall_gravity() > _move.get_rise_gravity(),
		"fall g %.0f > rise g %.0f" % [_move.get_fall_gravity(), _move.get_rise_gravity()])
	_check("plays jump while airborne", _player_anim() == "jump", "animation = %s" % _player_anim())

	# GDScript lambdas capture locals by value, so the flag has to live in a
	# shared object for the assignment to be visible out here.
	var landing: Array = []
	_player.landed.connect(func(speed: float) -> void: landing.append(speed), CONNECT_ONE_SHOT)

	var peak_fall := 0.0
	var frames := 0
	while not _player.is_grounded() and frames < 300:
		peak_fall = maxf(peak_fall, _player.velocity.y)
		await physics_frame
		frames += 1

	_check("lands on the ground", _player.is_grounded(), "on_floor after %d frames" % frames)
	_check("emits landed", landing.size() == 1, "landed payload = %s" % [landing])
	_check("landed reports impact speed", landing.size() == 1 and landing[0] > 100.0,
		"fall_speed = %.1f" % (landing[0] if landing.size() == 1 else -1.0))
	_check("terminal velocity respected", peak_fall <= _move.max_fall_speed + 1.0,
		"peak fall %.1f (cap %.1f)" % [peak_fall, _move.max_fall_speed])


func _test_changing_direction() -> void:
	_section("5. changing direction")
	await _place(Vector2(160.0, GROUND_Y))

	Input.action_press(&"move_right")
	await _step(30)
	_check("at full right speed", _player.velocity.x > 0.0, "velocity.x = %.1f" % _player.velocity.x)

	Input.action_release(&"move_right")
	Input.action_press(&"move_left")

	var frames := 0
	while _player.velocity.x >= 0.0 and frames < 60:
		await physics_frame
		frames += 1

	_check("reverses direction", _player.velocity.x < 0.0, "velocity.x = %.1f" % _player.velocity.x)
	_check("turn is snappy", frames <= 6, "took %d frames (%.0f ms)" % [frames, frames / 60.0 * 1000.0])

	await _step(4)
	_check("flips to face left", _player.facing == -1, "facing = %d" % _player.facing)
	_check("visual mirrors", _player.get_node("Visual").scale.x < 0.0,
		"Visual.scale.x = %.1f" % _player.get_node("Visual").scale.x)

	Input.action_release(&"move_left")
	await _step(15)


func _test_interacting() -> void:
	_section("6. interacting")
	await _place(Vector2(CRATE_X + 60.0, GROUND_Y))

	_check("no target when out of range", _player.get_interaction_target() == null,
		"target = %s" % _player.get_interaction_target())
	await _send(&"interact", true)
	await _step(2)
	await _send(&"interact", false)
	_check("out-of-range press does nothing", _crate.use_count == 0,
		"use_count = %d" % _crate.use_count)

	await _place(Vector2(CRATE_X, GROUND_Y))
	_check("finds target in range", _player.get_interaction_target() == _crate,
		"target = %s" % _player.get_interaction_target())

	var signalled: Array[Node] = []
	_player.interacted.connect(func(t: Node) -> void: signalled.append(t), CONNECT_ONE_SHOT)

	await _send(&"interact", true)
	await _step(2)
	await _send(&"interact", false)

	_check("calls interact() on target", _crate.use_count == 1, "use_count = %d" % _crate.use_count)
	_check("emits interacted", signalled.size() == 1 and signalled[0] == _crate,
		"signal payload = %s" % [signalled])


func _test_coyote_time() -> void:
	_section("7. coyote time")
	await _place(LEDGE_LOW_TOP)

	Input.action_press(&"move_right")
	var frames := 0
	while _player.is_grounded() and frames < 120:
		await physics_frame
		frames += 1
	Input.action_release(&"move_right")

	_check("walked off the ledge", not _player.is_grounded(), "on_floor = %s" % _player.is_grounded())
	_check("grace window still open", _player.can_jump(), "can_jump = %s" % _player.can_jump())

	await _send(&"jump", true)
	await _step(2)
	await _send(&"jump", false)
	_check("jumps after leaving ground", _player.velocity.y < 0.0,
		"velocity.y = %.1f" % _player.velocity.y)

	# And the window must actually close.
	await _place(Vector2(40.0, 60.0))
	await _step(int(_move.coyote_time * 60.0) + 6)
	_check("grace window expires", not _player.can_jump(), "can_jump = %s" % _player.can_jump())
	await _send(&"jump", true)
	await _step(2)
	await _send(&"jump", false)
	_check("no mid-air jump once expired", _player.velocity.y > 0.0,
		"velocity.y = %.1f" % _player.velocity.y)


func _test_jump_buffering() -> void:
	_section("8. jump buffering")
	await _place(Vector2(40.0, GROUND_Y - 40.0))

	# Press jump while still falling, ~5 frames before touching down.
	var pressed := false
	var frames := 0
	while not _player.is_grounded() and frames < 300:
		if not pressed and _player.velocity.y > 0.0 and GROUND_Y - _player.global_position.y < 8.0:
			await _send(&"jump", true)
			pressed = true
		await physics_frame
		frames += 1

	_check("pressed jump before landing", pressed, "pressed = %s" % pressed)

	var jumped := false
	for i in 6:
		await physics_frame
		if _player.velocity.y < -50.0:
			jumped = true
			break
	await _send(&"jump", false)

	_check("buffered jump fires on landing", jumped, "velocity.y = %.1f" % _player.velocity.y)


func _test_animation_fallback() -> void:
	_section("9. animation fallback")
	var sprite := _player.get_node("Visual/Sprite") as AnimatedSprite2D
	var frames: SpriteFrames = sprite.sprite_frames

	_check("has idle", frames.has_animation(&"idle"), "frames = %d" % frames.get_frame_count(&"idle"))
	_check("has walk", frames.has_animation(&"walk"), "frames = %d" % frames.get_frame_count(&"walk"))
	_check("has jump", frames.has_animation(&"jump"), "frames = %d" % frames.get_frame_count(&"jump"))
	_check("jump does not loop", not frames.get_animation_loop(&"jump"),
		"loop = %s" % frames.get_animation_loop(&"jump"))

	# Strip an animation and confirm the controller degrades instead of erroring.
	var stripped := SpriteFrames.new()
	stripped.add_animation(&"idle")
	stripped.add_frame(&"idle", frames.get_frame_texture(&"idle", 0))
	stripped.remove_animation(&"default")
	sprite.sprite_frames = stripped

	await _place(Vector2(40.0, 60.0))
	await _step(3)
	_check("substitutes when jump is missing", sprite.animation == &"idle",
		"animation = %s" % sprite.animation)

	sprite.sprite_frames = frames


# --- harness ----------------------------------------------------------------

func _place(position: Vector2) -> void:
	Input.action_release(&"move_left")
	Input.action_release(&"move_right")
	_player.global_position = position
	_player.velocity = Vector2.ZERO
	await _step(2)


func _settle() -> void:
	await _step(20)


func _step(frames: int) -> void:
	for i in frames:
		await physics_frame


## Real InputEvent rather than Input.action_press: only a parsed event reaches
## _unhandled_input, which is where jump buffering and interaction listen.
## Awaits a frame because a parsed event is delivered on the next input flush,
## not synchronously.
func _send(action: StringName, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	Input.parse_input_event(event)
	await process_frame


func _await_liftoff(max_frames: int = 10) -> bool:
	for i in max_frames:
		await physics_frame
		if _player.velocity.y < 0.0:
			return true
	return false


func _player_anim() -> String:
	return String((_player.get_node("Visual/Sprite") as AnimatedSprite2D).animation)


func _section(title: String) -> void:
	print("\n== %s" % title)


func _check(what: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("   %s %-34s %s" % ["ok  " if ok else "FAIL", what, detail])

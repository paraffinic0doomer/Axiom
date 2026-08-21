extends Node
## Headless behaviour test for the room transition system.
##
##     godot --headless --path . res://tests/room_transition_test.tscn
##
## Runs as a *scene*, not via --script. Replacing the main loop with a custom
## SceneTree skips autoload registration entirely — root ends up with no
## children and SceneManager does not exist — so anything touching an autoload
## has to boot the engine normally.
##
## Runs the real Main.tscn rather than a fixture, so it exercises the actual
## boot path: persistent player, fade layer, prompt wiring and SceneManager.
##
## Rooms form a cycle — A -> B -> C -> A — which is the case a PackedScene
## export could not express without a circular resource dependency.

const MAIN_PATH := "res://scenes/main/main.tscn"

const ROOM_A := "res://tests/rooms/RoomA.tscn"
const ROOM_B := "res://tests/rooms/RoomB.tscn"
const ROOM_C := "res://tests/rooms/RoomC.tscn"

const DOOR_X := 432.0
const GROUND_Y := 150.0

var _main: Node
var _player: Player
var _fade: FadeTransition
var _prompt: InteractionPrompt
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false

	_main = (load(MAIN_PATH) as PackedScene).instantiate()
	# This suite isolates the transition system. Main plays the opening cinematic
	# on a fresh run, which holds player control for ~39s; clearing the export
	# before _ready runs skips it. The cinematic suite covers the two together.
	_main.opening_cinematic = null
	# Main boots the campaign now. This suite is about the transition machinery,
	# not about the ship, so it points itself at its own dummy rooms rather than
	# riding on whatever the game happens to start with.
	_main.boot_scene = load(ROOM_A)
	_main.boot_spawn_id = &"start"
	get_tree().root.add_child(_main)
	await _step(6)

	_player = _main.player as Player
	_fade = _main.get_node("FadeTransition") as FadeTransition
	_prompt = _main.get_node("ActorRoot/InteractionPrompt") as InteractionPrompt

	await _test_boot()
	await _test_door_data()
	await _test_prompt()
	await _test_transition_sequence()
	await _test_spawn_placement()
	await _test_full_cycle()
	await _test_reentrancy()
	await _test_missing_spawn_fallback()
	await _test_locked_door()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- tests ------------------------------------------------------------------

func _test_boot() -> void:
	_section("1. boot")
	_check("player is persistent, not in the room", _player != null
		and _player.get_parent() == _main.get_node("ActorRoot"),
		"parent = %s" % (_player.get_parent().name if _player else "<none>"))
	_check("room A loaded", SceneManager.current_scene_path == ROOM_A,
		"current = %s" % SceneManager.current_scene_path)
	_check("room contains no player of its own",
		_current_room().find_child("Player", true, false) == null,
		"rooms supply geometry and spawns only")
	_check("player placed at the boot spawn",
		absf(_player.global_position.x - 100.0) <= 1.0,
		"player x = %.1f (spawn 'start' at 100)" % _player.global_position.x)
	_check("fade starts clear", _fade.is_clear(), "opacity = %.2f" % _fade.get_opacity())
	_check("control starts enabled", _player.is_control_enabled(),
		"control_enabled = %s" % _player.is_control_enabled())


func _test_door_data() -> void:
	_section("2. door is data, not code")
	var door := _current_room().get_node("Door") as Door
	_check("has a destination scene", door.destination_scene == ROOM_B,
		"destination_scene = %s" % door.destination_scene)
	_check("has a destination spawn id", door.destination_spawn_id == &"from_a",
		"destination_spawn_id = %s" % door.destination_spawn_id)
	_check("destination is a path, not a PackedScene",
		typeof(door.destination_scene) == TYPE_STRING,
		"a PackedScene export would make A->B->C->A a circular dependency")

	# No room name may appear in Door.gd: the cycle must be pure level data.
	var source := FileAccess.get_file_as_string("res://scripts/environment/Door.gd")
	var hardcoded := 0
	for room_name in ["RoomA", "RoomB", "RoomC"]:
		if source.contains(room_name):
			hardcoded += 1
	_check("no room names hardcoded in Door.gd", hardcoded == 0,
		"%d room names found in source" % hardcoded)

	# An interaction point, not a physical door: it must not be able to block.
	_check("door is on the interactable layer", door.collision_layer == 8,
		"collision_layer = %d" % door.collision_layer)
	_check("door detects nothing itself", door.collision_mask == 0,
		"collision_mask = %d" % door.collision_mask)
	_check("barrier is on the world layer",
		(door.get_node("Blocker") as StaticBody2D).collision_layer == 1,
		"Blocker layer = %d" % (door.get_node("Blocker") as StaticBody2D).collision_layer)

	# Behavioural proof: walk hard into the end of the room. The player must be
	# stopped by the door itself, at its face — standing *inside* the opening
	# reads as being in a void rather than at a door.
	_place(Vector2(DOOR_X - 80.0, GROUND_Y))
	await _step(4)
	Input.action_press(&"move_right")
	await _step(80)
	Input.action_release(&"move_right")

	var stopped_by_door := false
	for i in _player.get_slide_collision_count():
		if _player.get_slide_collision(i).get_collider() == door.get_node("Blocker"):
			stopped_by_door = true
	_check("door stops the player", stopped_by_door,
		"%d slide collisions, the door barrier among them" % _player.get_slide_collision_count())

	# Opening spans 416..448; the player is 14 wide, so its centre rests at 409.
	var opening_left := DOOR_X - door.size.x * 0.5
	_check("player halts at the door face, not inside it",
		absf(_player.global_position.x - (opening_left - 7.0)) <= 1.0,
		"player x = %.1f, opening starts at %.1f" % [_player.global_position.x, opening_left])
	_check("player never enters the opening",
		_player.global_position.x + 7.0 <= opening_left + 0.5,
		"player right edge %.1f vs opening %.1f" % [_player.global_position.x + 7.0, opening_left])

	# The door is seated on the ground, at the end of the room.
	_check("door stands on the ground line",
		absf(door.global_position.y - GROUND_Y) <= 0.5,
		"door y = %.1f (ground %.1f)" % [door.global_position.y, GROUND_Y])
	_check("doorway is at the end of the room",
		absf(door.global_position.x - 432.0) <= 0.5,
		"opening centred at x = %.1f, end wall at 464" % door.global_position.x)
	_check("door has no sprite of its own",
		door.get_node_or_null("Sprite") == null,
		"the doorway is wall geometry, not a prop")

	# The frame must read as architecture but never block the opening.
	for jamb_name in ["DoorwayRecess", "DoorwayLintel", "DoorwayJambRight"]:
		var piece := _current_room().get_node(jamb_name) as StaticBlock
		_check("%s is decoration only" % jamb_name, not piece.solid,
			"solid = %s, shape disabled = %s" % [piece.solid,
				(piece.get_node("CollisionShape2D") as CollisionShape2D).disabled])

	# The recess is decoration so it cannot block, but the solid door behind it
	# must push the player back out of the opening if anything puts them there.
	var recess := _current_room().get_node("DoorwayRecess") as StaticBlock
	_check("recess is visible, not black-on-black",
		recess.modulate != Color.WHITE and recess.visible,
		"modulate = %s — the opening was invisible against the room background" % recess.modulate)

	_place(Vector2(432.0, GROUND_Y))
	await _step(30)
	_check("player is pushed clear of the opening",
		_player.global_position.x + 7.0 <= 416.5,
		"player right edge = %.1f, opening starts at 416" % (_player.global_position.x + 7.0))
	await _step(10)


func _test_prompt() -> void:
	_section("3. interaction prompt")
	_place(Vector2(200.0, GROUND_Y))
	await _step(6)

	_check("hidden when out of range", not _prompt.is_showing(),
		"showing = %s" % _prompt.is_showing())

	_place(Vector2(DOOR_X - 30.0, GROUND_Y))
	await _step(6)

	_check("appears in range", _prompt.is_showing(), "showing = %s" % _prompt.is_showing())
	_check("reads ENTER", _prompt.get_text() == "ENTER", "text = '%s'" % _prompt.get_text())
	var door := _current_room().get_node("Door") as Door

	# The prompt no longer hangs over the object. It used to, and it drifted
	# around the screen, sat at a different height for every interactable and
	# needed clamping whenever the target was near an edge. It now holds one
	# place — centred, just above the rule slots — while the reticle says which
	# thing is targeted.
	var camera_2d := _player.get_node("Camera2D") as CameraController
	var band := camera_2d.get_view_rect()
	_check("holds its place in the interface band",
		absf(_prompt.global_position.x - band.get_center().x) <= 1.0
		and absf(_prompt.global_position.y - (band.end.y - 44.0)) <= 1.0,
		"prompt at %s, view %s" % [_prompt.global_position, band])

	# The failure the screenshot showed: a label attached to something at the
	# end of a room running off the side of the screen.
	var camera := _player.get_node("Camera2D") as CameraController
	var view := camera.get_view_rect()
	var half_label: Vector2 = (_prompt.get_node("Label") as Label).size * 0.5
	_check("label stays fully on screen",
		_prompt.global_position.x - half_label.x >= view.position.x
		and _prompt.global_position.x + half_label.x <= view.end.x,
		"label spans %.1f..%.1f, view %.1f..%.1f" % [
			_prompt.global_position.x - half_label.x, _prompt.global_position.x + half_label.x,
			view.position.x, view.end.x])

	# Taller art must need no scene edit: swap the texture and refit. This is
	# the check that the door is genuinely size-agnostic rather than just
	# happening to match the current 32x32 art.
	var original_size := door.size
	door.size = Vector2(48.0, 96.0)
	await _step(2)
	var refit := (door.get_node("CollisionShape2D").shape as RectangleShape2D).size
	_check("opening resizes with the level geometry", refit == Vector2(48.0, 96.0),
		"shape %s" % refit)
	_check("stays seated on the ground line",
		absf((door.get_node("CollisionShape2D") as CollisionShape2D).position.y + 48.0) <= 0.5,
		"collision y = %.1f for a 96-tall opening" % (door.get_node("CollisionShape2D") as CollisionShape2D).position.y)
	door.size = original_size
	await _step(2)

	_place(Vector2(200.0, GROUND_Y))
	await _step(6)
	_check("hides again when leaving", not _prompt.is_showing(),
		"showing = %s" % _prompt.is_showing())


func _test_transition_sequence() -> void:
	_section("4. transition sequence")
	_place(Vector2(DOOR_X - 30.0, GROUND_Y))
	await _step(6)

	var events: Array = []
	SceneManager.transition_started.connect(
		func(p: String, _s: StringName) -> void: events.append("started:" + p.get_file()),
		CONNECT_ONE_SHOT)
	SceneManager.transition_finished.connect(
		func(p: String, _s: StringName) -> void: events.append("finished:" + p.get_file()),
		CONNECT_ONE_SHOT)

	# Press interact for real, through the input system.
	await _send(&"interact", true)
	await _send(&"interact", false)

	# 1. control off, before anything else is observable
	var suspended := await _await(func() -> bool: return not _player.is_control_enabled(), 20)
	_check("control disabled on interact", suspended,
		"control_enabled = %s" % _player.is_control_enabled())
	_check("transition flagged", SceneManager.is_transitioning(),
		"is_transitioning = %s" % SceneManager.is_transitioning())

	# 2. input is genuinely ignored while suspended
	Input.action_press(&"move_right")
	var frozen_x := _player.global_position.x
	await _step(8)
	var moved := absf(_player.global_position.x - frozen_x)
	Input.action_release(&"move_right")
	_check("player cannot move while suspended", moved <= 0.5,
		"moved %.2f px while control was off" % moved)

	# 3. screen actually reaches black
	var covered := await _await(func() -> bool: return _fade.is_covered(), 120)
	_check("fades to full black", covered, "opacity = %.2f" % _fade.get_opacity())

	# 4. and comes back
	var finished := await _await(func() -> bool: return not SceneManager.is_transitioning(), 240)
	_check("transition completes", finished, "is_transitioning = %s" % SceneManager.is_transitioning())
	_check("fades back in", _fade.is_clear(), "opacity = %.2f" % _fade.get_opacity())
	_check("control restored", _player.is_control_enabled(),
		"control_enabled = %s" % _player.is_control_enabled())
	_check("emitted start then finish", events == ["started:RoomB.tscn", "finished:RoomB.tscn"],
		"events = %s" % [events])
	_check("room B is loaded", SceneManager.current_scene_path == ROOM_B,
		"current = %s" % SceneManager.current_scene_path)
	_check("room A was freed", _current_room().name == "RoomB",
		"world root holds %s" % _current_room().name)


func _test_spawn_placement() -> void:
	_section("5. spawn placement")
	var spawn := SceneManager.find_spawn_point(&"from_a")
	_check("destination spawn exists in room B", spawn != null,
		"spawn = %s" % (spawn.spawn_id if spawn else "<none>"))
	_check("player is standing on it",
		spawn != null and _player.global_position.distance_to(spawn.global_position) <= 1.0,
		"player %s, spawn %s" % [_player.global_position,
			spawn.global_position if spawn else Vector2.ZERO])
	_check("player is the same instance", is_instance_valid(_player)
		and _player == _main.player,
		"the persistent player survived the room change")
	_check("arrives facing into the room", _player.facing == 1, "facing = %d" % _player.facing)
	_check("arrives at rest", _player.velocity.length() < 1.0,
		"velocity = %s" % _player.velocity)


func _test_full_cycle() -> void:
	_section("6. full cycle A -> B -> C -> A")
	# Already in B. Two more doors returns us to A.
	var visited: Array[String] = [SceneManager.current_scene_path.get_file()]

	for i in 2:
		await _walk_through_door()
		visited.append(SceneManager.current_scene_path.get_file())

	_check("B -> C -> A", visited == ["RoomB.tscn", "RoomC.tscn", "RoomA.tscn"],
		"visited %s" % [visited])
	_check("cycle closes back on room A", SceneManager.current_scene_path == ROOM_A,
		"current = %s" % SceneManager.current_scene_path)
	_check("arrived at room A's 'from_c' spawn",
		absf(_player.global_position.x - 60.0) <= 1.0,
		"player x = %.1f (spawn 'from_c' at 60)" % _player.global_position.x)
	_check("player still the same instance across the cycle", _player == _main.player,
		"rules carried between rooms would survive this")

	# A fourth trip proves nothing is single-use.
	await _walk_through_door()
	_check("cycle repeats", SceneManager.current_scene_path == ROOM_B,
		"current = %s" % SceneManager.current_scene_path)


func _test_reentrancy() -> void:
	_section("7. re-entrancy guard")
	_place(Vector2(DOOR_X - 30.0, GROUND_Y))
	await _step(6)

	var starts: Array = []
	var counter := func(p: String, _s: StringName) -> void: starts.append(p.get_file())
	SceneManager.transition_started.connect(counter)

	# Hammer interact — a second press mid-transition must be dropped, not queued.
	for i in 5:
		await _send(&"interact", true)
		await _send(&"interact", false)
		await _step(2)

	await _await(func() -> bool: return not SceneManager.is_transitioning(), 300)
	await _step(10)
	SceneManager.transition_started.disconnect(counter)

	_check("only one transition ran", starts.size() == 1, "%d starts: %s" % [starts.size(), starts])
	_check("landed in exactly one room", SceneManager.current_scene_path == ROOM_C,
		"current = %s" % SceneManager.current_scene_path)


func _test_missing_spawn_fallback() -> void:
	_section("8. missing spawn falls back")
	var found := SceneManager.find_spawn_point(&"does_not_exist")
	_check("returns a fallback rather than null", found != null,
		"fallback = %s" % (found.spawn_id if found else "<none>"))

	var before := _player.global_position
	var placed := SceneManager.move_player_to_spawn(_player, &"does_not_exist")
	_check("player is still placed somewhere valid", placed,
		"moved from %s to %s" % [before, _player.global_position])
	_check("not dumped at the world origin", _player.global_position != Vector2.ZERO,
		"position = %s" % _player.global_position)


func _test_locked_door() -> void:
	_section("9. locked door")
	var door := _current_room().get_node("Door") as Door
	door.locked = true

	_place(Vector2(DOOR_X - 30.0, GROUND_Y))
	await _step(6)

	_check("prompt shows the locked text", _prompt.get_text() == "LOCKED",
		"text = '%s'" % _prompt.get_text())

	var before := SceneManager.current_scene_path
	await _send(&"interact", true)
	await _send(&"interact", false)
	await _step(20)

	_check("locked door does not travel", SceneManager.current_scene_path == before,
		"current = %s" % SceneManager.current_scene_path)
	_check("control never suspended", _player.is_control_enabled(),
		"control_enabled = %s" % _player.is_control_enabled())

	door.locked = false


# --- harness ----------------------------------------------------------------

func _current_room() -> Node:
	return SceneManager.get_current_scene()


## Walks up to the door the way a player would, then uses it.
func _walk_through_door() -> void:
	_place(Vector2(DOOR_X - 30.0, GROUND_Y))
	await _step(6)
	await _send(&"interact", true)
	await _send(&"interact", false)
	await _await(func() -> bool: return SceneManager.is_transitioning(), 20)
	await _await(func() -> bool: return not SceneManager.is_transitioning(), 300)
	await _step(4)


func _place(position: Vector2) -> void:
	Input.action_release(&"move_left")
	Input.action_release(&"move_right")
	_player.global_position = position
	_player.velocity = Vector2.ZERO


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _await(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await get_tree().physics_frame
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
	print("   %s %-42s %s" % ["ok  " if ok else "FAIL", what, detail])

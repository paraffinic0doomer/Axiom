extends Node
## Headless behaviour test for the environment system.
##
##     godot --headless --path . res://tests/environment_test.tscn
##
## Runs as a scene rather than through --script. It used to do neither: nothing
## in it touches an autoload directly. But Crate and ExplosiveCanister now carry
## a Burnable, and that talks to FireSystem — so under --script, where autoloads
## are never registered, the props would load with a broken component and this
## suite would pass while testing something the game never runs.

const LEVEL_PATH := "res://tests/environment_test_level.tscn"

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ENEMIES := 4
const LAYER_INTERACTABLE := 8
const LAYER_PROPS := 16
const LAYER_RULE_FIELD := 32

const GROUND_TOP := 150.0

var _level: Node
var _player: Player
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false

	_level = (load(LEVEL_PATH) as PackedScene).instantiate()
	get_tree().root.add_child(_level)
	_player = _level.get_node("Player") as Player

	await _step(10)

	await _test_collision_convention()
	await _test_tiling()
	await _test_instance_independence()
	await _test_walls_block()
	await _test_standing_on_platforms()
	await _test_crate_falls()
	await _test_crate_pushes()
	await _test_canister_moves()
	await _test_canister_is_inert()
	await _test_rule_hooks()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- tests ------------------------------------------------------------------

func _test_collision_convention() -> void:
	_section("1. collision convention")

	for node_name in ["Ground", "WallLeft", "PlatformLow"]:
		var body := _level.get_node(node_name) as StaticBody2D
		_check("%s on world layer only" % node_name, body.collision_layer == LAYER_WORLD,
			"layer = %d" % body.collision_layer)
		_check("%s masks nothing" % node_name, body.collision_mask == 0,
			"mask = %d" % body.collision_mask)

	# Props also mask rule_field: a Gravity field overrides physics space, and
	# the physics server only applies that to bodies that mask the area's layer.
	var expected_prop_mask := (
		LAYER_WORLD | LAYER_PLAYER | LAYER_ENEMIES | LAYER_PROPS | LAYER_RULE_FIELD)
	for node_name in ["CrateResting", "Canister"]:
		var prop := _level.get_node(node_name) as PhysicsProp
		# Props also sit on the interactable layer now, so the player's reach finds
		# them and the prompt can say what a rule would do to them. They are still
		# props first: the bit is additive, not a replacement.
		_check("%s on props layer" % node_name,
			(prop.collision_layer & LAYER_PROPS) != 0,
			"layer = %d" % prop.collision_layer)
		_check("%s masks world/player/enemies/props/rule_field" % node_name,
			prop.collision_mask == expected_prop_mask,
			"mask = %d (expected %d)" % [prop.collision_mask, expected_prop_mask])

	_check("player on player layer", _player.collision_layer == LAYER_PLAYER,
		"layer = %d" % _player.collision_layer)
	_check("player masks world and props",
		_player.collision_mask == (LAYER_WORLD | LAYER_PROPS),
		"mask = %d (expected %d)" % [_player.collision_mask, LAYER_WORLD | LAYER_PROPS])

	var reach := _player.get_node("InteractionArea") as Area2D
	_check("interaction area is detect-only", reach.collision_layer == 0,
		"layer = %d" % reach.collision_layer)
	_check("interaction area masks interactable", reach.collision_mask == LAYER_INTERACTABLE,
		"mask = %d" % reach.collision_mask)


func _test_tiling() -> void:
	_section("2. tiling matches art and collision")

	for node_name in ["Ground", "WallLeft", "PlatformLow", "PlatformHigh"]:
		var block := _level.get_node(node_name) as StaticBlock
		var expected := Vector2(block.get_tile_size() * block.size_in_tiles)
		var sprite := block.get_node("Sprite") as Sprite2D
		var shape := (block.get_node("CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D

		_check("%s sprite region matches size" % node_name, sprite.region_rect.size == expected,
			"region %s vs %s" % [sprite.region_rect.size, expected])
		_check("%s collision matches sprite" % node_name, shape.size == expected,
			"shape %s vs %s" % [shape.size, expected])

	var platform := _level.get_node("PlatformLow") as StaticBlock
	_check("tile size read from texture", platform.get_tile_size() == Vector2i(32, 16),
		"tile size = %s" % platform.get_tile_size())
	var clamped := _make_block_with_size(Vector2i(0, -3))
	_check("size_in_tiles cannot go below one", clamped.size_in_tiles == Vector2i.ONE,
		"clamped to %s" % clamped.size_in_tiles)
	clamped.free()


func _test_instance_independence() -> void:
	_section("3. instances are independent")
	# The classic failure: a sub-resource shared between every instance of a
	# scene, so resizing one wall silently resizes the whole level.
	var scene: PackedScene = load("res://scenes/environment/Wall.tscn")
	var a := scene.instantiate() as StaticBlock
	var b := scene.instantiate() as StaticBlock
	get_tree().root.add_child(a)
	get_tree().root.add_child(b)

	a.size_in_tiles = Vector2i(5, 1)
	b.size_in_tiles = Vector2i(1, 9)
	await _step(2)

	var shape_a := (a.get_node("CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D
	var shape_b := (b.get_node("CollisionShape2D") as CollisionShape2D).shape as RectangleShape2D

	_check("shapes are separate resources", shape_a != shape_b,
		"a = %s, b = %s" % [shape_a, shape_b])
	_check("sizing one does not resize the other",
		shape_a.size == Vector2(80, 16) and shape_b.size == Vector2(16, 144),
		"a %s, b %s" % [shape_a.size, shape_b.size])

	a.queue_free()
	b.queue_free()
	await _step(2)


func _test_walls_block() -> void:
	_section("4. player collides with walls")
	# WallBlocker occupies x 432..448, ground level.
	await _place(Vector2(400.0, GROUND_TOP))

	Input.action_press(&"move_right")
	await _step(120)
	Input.action_release(&"move_right")

	_check("player stopped at the wall", _player.global_position.x < 430.0,
		"player x = %.1f (wall face at 432)" % _player.global_position.x)
	_check("player did not pass through", _player.global_position.x < 448.0,
		"player x = %.1f" % _player.global_position.x)
	_check("collision reported on the wall", _player.get_slide_collision_count() > 0,
		"%d slide collisions" % _player.get_slide_collision_count())

	# And the left wall of the level.
	await _place(Vector2(60.0, GROUND_TOP))
	Input.action_press(&"move_left")
	await _step(120)
	Input.action_release(&"move_left")
	_check("blocked by the level wall", _player.global_position.x > 16.0,
		"player x = %.1f" % _player.global_position.x)


func _test_standing_on_platforms() -> void:
	_section("5. player stands on platforms")
	# PlatformLow spans x 112..208, top surface at y = 114.
	await _place(Vector2(160.0, 100.0))

	var landed := await _await(func() -> bool: return _player.is_grounded(), 200)
	_check("lands on the platform", landed, "on_floor = %s" % _player.is_grounded())
	_check("rests on the top surface", absf(_player.global_position.y - 114.0) <= 1.0,
		"player y = %.2f (surface 114)" % _player.global_position.y)

	var resting_y := _player.global_position.y
	var drift := 0.0
	for i in 60:
		await get_tree().physics_frame
		drift = maxf(drift, absf(_player.global_position.y - resting_y))
	_check("does not sink or jitter", drift <= 0.01, "max drift %.4f px" % drift)

	# Walk off the end and fall.
	Input.action_press(&"move_right")
	var left := await _await(func() -> bool: return not _player.is_grounded(), 200)
	Input.action_release(&"move_right")
	_check("can walk off the edge", left, "on_floor = %s" % _player.is_grounded())
	await _await(func() -> bool: return _player.is_grounded(), 300)
	_check("lands on the ground below", absf(_player.global_position.y - GROUND_TOP) <= 1.0,
		"player y = %.2f" % _player.global_position.y)


func _test_crate_falls() -> void:
	_section("6. crate falls under gravity")
	var crate := _level.get_node("CrateFalling") as PhysicsProp
	_isolate(crate)
	crate.teleport(Vector2(880.0, 20.0))
	await _step(4)

	var start_y := crate.global_position.y
	await _step(10)
	_check("accelerates downward", crate.global_position.y > start_y,
		"y %.1f -> %.1f" % [start_y, crate.global_position.y])
	_check("has downward velocity", crate.linear_velocity.y > 0.0,
		"velocity.y = %.1f" % crate.linear_velocity.y)

	var settled := await _await(
		func() -> bool: return absf(crate.linear_velocity.y) < 1.0 and crate.global_position.y > 100.0,
		400)
	_check("comes to rest on the ground", settled,
		"y = %.2f, velocity.y = %.2f" % [crate.global_position.y, crate.linear_velocity.y])
	# Crate is 16px tall, origin centred -> resting centre is 8px above the surface.
	_check("rests on the ground surface", absf(crate.global_position.y - (GROUND_TOP - 8.0)) <= 1.0,
		"crate y = %.2f (expected %.1f)" % [crate.global_position.y, GROUND_TOP - 8.0])
	_check("stays upright", is_zero_approx(crate.rotation), "rotation = %.4f" % crate.rotation)


func _test_crate_pushes() -> void:
	_section("7. player pushes the crate")
	var crate := _level.get_node("CrateResting") as PhysicsProp
	_isolate(crate)
	crate.teleport(Vector2(500.0, GROUND_TOP - 8.0))
	await _step(10)

	var crate_start := crate.global_position.x
	await _place(Vector2(460.0, GROUND_TOP))

	Input.action_press(&"move_right")
	await _step(120)
	var pushed := crate.global_position.x - crate_start
	var speed := crate.linear_velocity.x
	Input.action_release(&"move_right")

	_check("crate moved", pushed > 10.0, "moved %.1f px" % pushed)
	_check("crate moved in the push direction", pushed > 0.0, "delta x = %.1f" % pushed)
	_check("crate is slower than the player", speed < _player.movement.max_speed,
		"crate %.1f px/s vs player max %.1f" % [speed, _player.movement.max_speed])
	_check("crate is not trivially light", speed < 90.0, "crate speed %.1f px/s" % speed)
	_check("player stayed behind the crate",
		_player.global_position.x < crate.global_position.x,
		"player %.1f, crate %.1f" % [_player.global_position.x, crate.global_position.x])

	await _step(90)
	_check("crate stops when not pushed", absf(crate.linear_velocity.x) < 2.0,
		"velocity.x = %.2f" % crate.linear_velocity.x)


func _test_canister_moves() -> void:
	_section("8. canister can be moved")
	var canister := _level.get_node("Canister") as ExplosiveCanister
	_isolate(canister)
	canister.teleport(Vector2(700.0, GROUND_TOP - 9.0))
	await _step(10)

	var start_x := canister.global_position.x
	await _place(Vector2(660.0, GROUND_TOP))

	Input.action_press(&"move_right")
	await _step(100)
	Input.action_release(&"move_right")

	_check("canister moved", canister.global_position.x - start_x > 10.0,
		"moved %.1f px" % (canister.global_position.x - start_x))
	_check("canister stays upright", is_zero_approx(canister.rotation),
		"rotation = %.4f" % canister.rotation)
	_check("canister rests on the surface",
		absf(canister.global_position.y - (GROUND_TOP - 9.0)) <= 1.5,
		"y = %.2f (expected %.1f)" % [canister.global_position.y, GROUND_TOP - 9.0])


func _test_canister_is_inert() -> void:
	_section("9. canister is inert")
	var canister := _level.get_node("Canister") as ExplosiveCanister

	_check("starts inert", canister.is_inert(), "state = %s" % ExplosiveCanister.State.keys()[canister.state])
	_check("being shoved does not prime it", not canister.is_primed(),
		"state = %s" % ExplosiveCanister.State.keys()[canister.state])

	var transitions: Array = []
	canister.state_changed.connect(func(_p: int, c: int) -> void: transitions.append(c))

	canister.prime(null)
	_check("prime() arms it", canister.is_primed(), "state = %s" % ExplosiveCanister.State.keys()[canister.state])
	canister.prime(null)
	_check("prime() is idempotent", transitions.size() == 1, "%d transitions" % transitions.size())

	await _step(60)
	_check("primed canister does not explode", is_instance_valid(canister) and canister.is_inside_tree(),
		"still present after 60 frames, state = %s" % ExplosiveCanister.State.keys()[canister.state])

	canister.defuse()
	_check("defuse() returns it to inert", canister.is_inert(),
		"state = %s" % ExplosiveCanister.State.keys()[canister.state])


func _test_rule_hooks() -> void:
	_section("10. rule hooks")
	var crate := _level.get_node("CrateResting") as PhysicsProp

	var applied: Array = []
	var removed: Array = []
	crate.rule_applied.connect(func(r: int, _s: Node) -> void: applied.append(r))
	crate.rule_removed.connect(func(r: int, _s: Node) -> void: removed.append(r))

	_check("starts with no rules", crate.get_active_rules().is_empty(),
		"active = %s" % [crate.get_active_rules()])

	crate.apply_rule(Rule.Type.FIRE, _player)
	_check("records an applied rule", crate.has_rule(Rule.Type.FIRE),
		"active = %s" % [crate.get_active_rules()])
	_check("remembers the source", crate.get_rule_source(Rule.Type.FIRE) == _player,
		"source = %s" % crate.get_rule_source(Rule.Type.FIRE))
	_check("emits rule_applied", applied.size() == 1, "%d emissions" % applied.size())

	crate.apply_rule(Rule.Type.FIRE, _player)
	_check("re-applying does not re-emit", applied.size() == 1, "%d emissions" % applied.size())

	crate.apply_rule(Rule.Type.FREEZE, null)
	_check("rules stack independently", crate.get_active_rules().size() == 2,
		"active = %s" % [crate.get_active_rules()])

	crate.remove_rule(Rule.Type.FIRE)
	_check("removes one rule", not crate.has_rule(Rule.Type.FIRE) and crate.has_rule(Rule.Type.FREEZE),
		"active = %s" % [crate.get_active_rules()])
	_check("emits rule_removed", removed.size() == 1, "%d emissions" % removed.size())

	crate.clear_rules()
	_check("clear_rules empties it", crate.get_active_rules().is_empty(),
		"active = %s" % [crate.get_active_rules()])

	_check("rule names resolve", Rule.name_of(Rule.Type.FREEZE) == "FREEZE",
		"name = %s" % Rule.name_of(Rule.Type.FREEZE))
	_check("no rule behaviour is implemented", crate.linear_velocity.length() < 200.0,
		"applying rules did not move the crate (velocity %.1f)" % crate.linear_velocity.length())


# --- harness ----------------------------------------------------------------

## Parks every prop except the one under test, so a prop test can never be
## contaminated by the player shoving one prop into another.
func _isolate(under_test: Node) -> void:
	for prop in get_tree().get_nodes_in_group("prop"):
		if prop == under_test:
			(prop as RigidBody2D).freeze = false
			continue
		(prop as PhysicsProp).teleport(Vector2(-2000.0, 0.0))
		(prop as RigidBody2D).freeze = true


func _make_block_with_size(size: Vector2i) -> StaticBlock:
	var block := (load("res://scenes/environment/Wall.tscn") as PackedScene).instantiate() as StaticBlock
	block.size_in_tiles = size
	return block


func _place(position: Vector2) -> void:
	Input.action_release(&"move_left")
	Input.action_release(&"move_right")
	_player.global_position = position
	_player.velocity = Vector2.ZERO
	await _step(4)


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _await(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await get_tree().physics_frame
		if predicate.call():
			return true
	return false


func _section(title: String) -> void:
	print("\n== %s" % title)


func _check(what: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("   %s %-40s %s" % ["ok  " if ok else "FAIL", what, detail])

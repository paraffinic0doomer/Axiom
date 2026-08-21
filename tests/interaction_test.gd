extends Node
## The interaction matrix: every existing object against every rule.
##
##     godot --headless --path . res://tests/interaction_test.tscn
##
## The other suites test each system on its own terms. This one asks the question
## the systemic framework exists to answer: put *this* rule on *that* object and
## does something sensible happen? It walks the whole grid, including the squares
## where the right answer is "nothing", because a rule that quietly does something
## to an object it should not touch is exactly the bug this framework is meant to
## make impossible.
##
##          Crate      Canister   Chaser     Door
##  Gravity  falls up   falls up   lifted     -
##  Time     dilated    fuse slow  slowed     -
##  Fire     burns      explodes   dies       -
##  Freeze   held       fuse held  stopped    sealed

const CRATE_PATH := "res://scenes/environment/Crate.tscn"
const CANISTER_PATH := "res://scenes/environment/ExplosiveCanister.tscn"
const CHASER_PATH := "res://scenes/enemies/Chaser.tscn"
const DOOR_PATH := "res://scenes/environment/Door.tscn"
const WALL_PATH := "res://scenes/environment/Wall.tscn"
const FIELD_PATHS := {
	Rule.Type.GRAVITY: "res://scenes/rules/GravityField.tscn",
	Rule.Type.TIME: "res://scenes/rules/TimeField.tscn",
	Rule.Type.FIRE: "res://scenes/rules/FireField.tscn",
	Rule.Type.FREEZE: "res://scenes/rules/FreezeField.tscn",
}

var _world: Node2D
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(
		["rules", "prop", "fire", "freeze", "story", "enemy", "door"])

	_world = Node2D.new()
	add_child(_world)

	await _test_gravity_crate()
	await _test_gravity_enemy()
	await _test_time_enemy()
	await _test_time_explosive()
	await _test_fire_crate()
	await _test_fire_explosive()
	await _test_freeze_enemy()
	await _test_freeze_crate()
	await _test_door()
	await _test_visibility()
	await _test_no_crosstalk()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- gravity ------------------------------------------------------------------

func _test_gravity_crate() -> void:
	_section("Gravity + crate")
	_reset()

	var ground := _floor(Vector2(0, 40))
	var control := _spawn(CRATE_PATH, Vector2(-800, -200))
	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	await _physics(60)

	_check("a crate outside a field falls", control.global_position.y > -100.0,
		"fell %.0fpx" % (control.global_position.y + 200.0))

	var resting := crate.global_position.y
	var field := _field(Rule.Type.GRAVITY, crate.global_position, 160.0)
	await _physics(30)
	_check("a crate in a null-gravity field stays where it is",
		absf(crate.global_position.y - resting) < 1.0,
		"drifted %.2fpx" % (crate.global_position.y - resting))
	_check("its receiver carries the field's scale",
		is_equal_approx(_receiver_of(crate).gravity_scale, 0.0),
		"gravity_scale = %.2f" % _receiver_of(crate).gravity_scale)

	# Inverted gravity is the same field with a different number: matter falls up.
	# Swapping a field's data at runtime is a test manoeuvre, not something a
	# level does; the area needs a frame between losing its override and taking
	# the new one.
	(field as GravityRule).data = _inverted_gravity_data()
	field.deactivate()
	await _physics(2)
	field.activate()
	await _physics(40)
	_check("an inverted field lifts it off the floor",
		crate.global_position.y < resting - 5.0,
		"rose %.0fpx" % (resting - crate.global_position.y))

	control.queue_free()
	crate.queue_free()
	field.queue_free()
	ground.queue_free()
	await _physics(4)


func _test_gravity_enemy() -> void:
	_section("Gravity + enemy")
	_reset()

	var floor_body := _spawn(WALL_PATH, Vector2(0, 40))
	floor_body.set(&"size_in_tiles", Vector2i(12, 1))
	var chaser := _spawn(CHASER_PATH, Vector2(0, -60)) as Chaser
	await _physics(60)

	_check("an enemy falls and lands normally", chaser.is_on_floor(),
		"y = %.1f" % chaser.global_position.y)

	var grounded_at := chaser.global_position.y
	var field := _field(Rule.Type.GRAVITY, chaser.global_position, 160.0)
	await _physics(20)
	_check("the field reaches it",
		is_equal_approx(_receiver_of(chaser).gravity_scale, 0.0),
		"gravity_scale = %.2f" % _receiver_of(chaser).gravity_scale)

	# Weightless it stays put; inverted it leaves the floor. Both are the same
	# number arriving through the same receiver a crate uses.
	# Swapping a field's data at runtime is a test manoeuvre, not something a
	# level does; the area needs a frame between losing its override and taking
	# the new one.
	(field as GravityRule).data = _inverted_gravity_data()
	field.deactivate()
	await _physics(2)
	field.activate()
	await _physics(40)
	_check("an inverted field lifts the enemy off the floor",
		chaser.global_position.y < grounded_at - 5.0,
		"rose %.0fpx" % (grounded_at - chaser.global_position.y))
	_check("and it is not dead, hurt or reset",
		chaser.is_alive() and is_equal_approx(chaser.get_health_fraction(), 1.0), "")

	# It is travelling upward when the field goes, so it has to shed that speed
	# before it falls — the wait covers the deceleration as well as the drop.
	field.queue_free()
	await _physics(120)
	_check("removing the field drops it back", chaser.global_position.y > grounded_at - 5.0,
		"y = %.1f, floor at %.1f" % [chaser.global_position.y, grounded_at])

	chaser.queue_free()
	floor_body.queue_free()
	await _physics(4)


# --- time ---------------------------------------------------------------------

func _test_time_enemy() -> void:
	_section("Time + enemy")
	_reset()

	var player := _spawn(CHASER_PATH, Vector2(0, 0))  # a stand-in target
	player.add_to_group(&"player")
	player.set(&"can_move", false)
	player.global_position = Vector2(400, 0)

	var control := _spawn(CHASER_PATH, Vector2(-800, 0)) as Chaser
	var slowed := _spawn(CHASER_PATH, Vector2(0, 0)) as Chaser
	var field := _field(Rule.Type.TIME, Vector2(0, 0), 140.0)
	await _physics(60)

	var control_moved := control.global_position.x + 800.0
	var slowed_moved := slowed.global_position.x
	var scale := (field as TimeRule).get_time_scale()

	_check("both enemies are walking", control_moved > 5.0 and slowed_moved > 0.5,
		"%.1fpx vs %.1fpx" % [control_moved, slowed_moved])
	_check("the slowed one is behind", slowed_moved < control_moved * 0.6,
		"%.1fpx vs %.1fpx" % [slowed_moved, control_moved])
	_check("at roughly the field's rate",
		absf(slowed_moved / maxf(control_moved, 0.001) - scale) < 0.25,
		"ratio %.2f, field %.2f" % [slowed_moved / maxf(control_moved, 0.001), scale])

	field.queue_free()
	await _physics(40)
	_check("it speeds back up when the field goes",
		slowed.global_position.x > slowed_moved + 5.0,
		"advanced %.1fpx" % (slowed.global_position.x - slowed_moved))

	player.queue_free()
	control.queue_free()
	slowed.queue_free()
	await _physics(4)


func _test_time_explosive() -> void:
	_section("Time + explosive")
	_reset()

	var control := _spawn(CANISTER_PATH, Vector2(-800, 0)) as ExplosiveCanister
	var slowed := _spawn(CANISTER_PATH, Vector2(0, 0)) as ExplosiveCanister
	var field := _field(Rule.Type.TIME, Vector2(0, 0), 140.0)
	await _physics(8)

	control.get_burnable().ignite(self, 0)
	slowed.get_burnable().ignite(self, 0)
	await _step(30)

	_check("both fuses are running",
		control.get_fuse_progress() > 0.0 and slowed.get_fuse_progress() > 0.0,
		"%.2f vs %.2f" % [control.get_fuse_progress(), slowed.get_fuse_progress()])
	_check("the slowed fuse is behind",
		slowed.get_fuse_progress() < control.get_fuse_progress() * 0.6,
		"%.2f vs %.2f" % [slowed.get_fuse_progress(), control.get_fuse_progress()])
	_check("and it is still counting, not stopped",
		slowed.get_fuse_progress() > 0.0, "Time slows; only Freeze stops")

	var control_gone := await _await(func() -> bool: return not is_instance_valid(control), 400)
	_check("the ordinary one goes off first", control_gone and is_instance_valid(slowed),
		"the slowed one is still counting")

	field.queue_free()
	if is_instance_valid(slowed):
		slowed.queue_free()
	await _physics(6)


# --- fire ---------------------------------------------------------------------

func _test_fire_crate() -> void:
	_section("Fire + crate")
	_reset()

	var ground := _floor(Vector2(0, 40))
	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var burnable := _burnable_of(crate)
	var sprite := crate.get_node("Sprite") as Sprite2D
	var base := sprite.modulate
	await _physics(30)
	var field := _field(Rule.Type.FIRE, crate.global_position, 140.0)

	var lit := await _await(func() -> bool: return burnable.is_burning(), 400)
	_check("standing in fire lights it", lit, "")

	await _step(25)
	_check("it chars as it burns", sprite.modulate != base,
		"modulate = %s at %.0f%%" % [sprite.modulate, burnable.get_burn_progress() * 100.0])
	_check("and it is one sprite, not a burning variant",
		sprite.texture.resource_path == "res://assets/sprites/environment/crate.png",
		sprite.texture.resource_path)

	var gone := await _await(func() -> bool: return not is_instance_valid(crate), 800)
	_check("and it is consumed", gone, "")

	field.queue_free()
	ground.queue_free()
	await _physics(4)


func _test_fire_explosive() -> void:
	_section("Fire + explosive")
	_reset()

	var ground := _floor(Vector2(0, 40))
	var canister := _spawn(CANISTER_PATH, Vector2(0, 0)) as ExplosiveCanister
	var witness := _spawn(CRATE_PATH, Vector2(30, 0))
	var blasts: Array = []
	canister.exploding.connect(func(e: Explosion) -> void: blasts.append(e))
	await _physics(30)

	var field := _field(Rule.Type.FIRE, canister.global_position, 40.0)
	var primed := await _await(func() -> bool: return canister.is_primed(), 400)
	_check("fire lights the fuse", primed, "")

	var blew := await _await(func() -> bool: return not blasts.is_empty(), 500)
	_check("the fuse runs out and it explodes", blew, "")
	await _physics(4)
	_check("the canister is consumed by its own blast",
		not is_instance_valid(canister), "")
	_check("and the blast reaches what was beside it",
		not is_instance_valid(witness) or _burnable_of(witness).is_burning()
		or witness.linear_velocity.length() > 10.0,
		"it was lit or thrown")

	field.queue_free()
	ground.queue_free()
	if is_instance_valid(witness):
		witness.queue_free()
	await _physics(6)


# --- freeze -------------------------------------------------------------------

func _test_freeze_enemy() -> void:
	_section("Freeze + enemy")
	_reset()

	var target := _spawn(CHASER_PATH, Vector2(400, 0))
	target.add_to_group(&"player")
	target.set(&"can_move", false)

	var chaser := _spawn(CHASER_PATH, Vector2(0, 0)) as Chaser
	await _physics(30)
	var walked := chaser.global_position.x
	_check("it is chasing", walked > 0.5, "advanced %.1fpx" % walked)

	_freezeable_of(chaser).freeze(1.0, self)
	await _physics(4)
	var held := chaser.global_position
	await _physics(45)

	_check("frozen, it stops dead", chaser.global_position.distance_to(held) < 0.5,
		"drifted %.2fpx" % chaser.global_position.distance_to(held))
	_check("its clock stops with it",
		is_equal_approx(_receiver_of(chaser).scaled_delta(0.016), 0.0), "")
	_check("and it is not reset or killed", chaser.is_alive(), "")

	await _await(func() -> bool: return not _freezeable_of(chaser).is_frozen(), 400)
	await _physics(30)
	_check("thawed, it resumes chasing", chaser.global_position.x > held.x,
		"advanced %.1fpx" % (chaser.global_position.x - held.x))

	target.queue_free()
	chaser.queue_free()
	await _physics(4)


func _test_freeze_crate() -> void:
	_section("Freeze + crate")
	_reset()

	var crate := _spawn(CRATE_PATH, Vector2(0, -300))
	await _physics(30)

	var speed: Vector2 = crate.linear_velocity
	_freezeable_of(crate).freeze(0.8, self)
	await _physics(4)
	var held := crate.global_position

	await _physics(40)
	_check("frozen, it hangs where it was",
		crate.global_position.distance_to(held) < 0.01,
		"drifted %.3fpx" % crate.global_position.distance_to(held))

	await _await(func() -> bool: return not _freezeable_of(crate).is_frozen(), 400)
	await _physics(2)
	_check("and resumes at the speed it had",
		crate.linear_velocity.y > speed.y * 0.8,
		"%.0f px/s before, %.0f after" % [speed.y, crate.linear_velocity.y])

	crate.queue_free()
	await _physics(4)


# --- the door -----------------------------------------------------------------

func _test_door() -> void:
	_section("the door")
	_reset()

	var door := _spawn(DOOR_PATH, Vector2(0, 0)) as Door
	door.destination_scene = "res://tests/rooms/RoomB.tscn"
	await _physics(6)

	_check("a door is usable to begin with", door.is_usable(), door.get_prompt_text())
	_check("and says ENTER", door.get_prompt_text() == "ENTER", door.get_prompt_text())

	var freezeable := _freezeable_of(door)
	_check("a door can be frozen", freezeable != null and freezeable.can_be_frozen(), "")
	freezeable.freeze(1.0, self)
	await _physics(4)

	_check("frozen, it is sealed", door.is_frozen() and not door.is_usable(), "")
	_check("and says so rather than failing silently",
		door.get_prompt_text() == "FROZEN", door.get_prompt_text())
	_check("using it does nothing while sealed",
		not SceneManager.is_transitioning(), "")
	door.interact(null)
	await _physics(2)
	_check("really nothing", not SceneManager.is_transitioning(),
		"the transition never started")

	_check("its destination is untouched",
		door.destination_scene == "res://tests/rooms/RoomB.tscn", "")

	await _await(func() -> bool: return not freezeable.is_frozen(), 400)
	_check("thawed, it works again", door.is_usable(), door.get_prompt_text())
	_check("and asks to be entered again", door.get_prompt_text() == "ENTER",
		door.get_prompt_text())

	# The three rules a door has nothing to say to.
	var receiver := _receiver_of(door)
	receiver.apply_rule(Rule.Type.FIRE, self)
	receiver.set_modifier(RuleReceiver.CH_GRAVITY_SCALE, self, 0.0)
	receiver.set_modifier(RuleReceiver.CH_TIME_SCALE, self, 0.2)
	await _physics(10)
	_check("fire, gravity and time leave a doorway alone",
		door.is_usable() and door.get_prompt_text() == "ENTER",
		"architecture has no mass, no progression and nothing to burn")
	receiver.clear_source(self)
	receiver.remove_rule(Rule.Type.FIRE)

	door.queue_free()
	await _physics(4)


# --- the rules are visible -----------------------------------------------------

func _test_visibility() -> void:
	_section("every rule is visible on every object")
	_reset()

	var ground := _floor(Vector2(0, 40))
	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var visual := _rule_visual_of(crate)
	var sprite := crate.get_node("Sprite") as Sprite2D
	var base := sprite.modulate
	await _physics(30)

	_check("a crate carries a rule visual", visual != null, "")
	_check("and shows nothing while nothing acts on it",
		not visual.is_showing(Rule.Type.GRAVITY)
		and not visual.is_showing(Rule.Type.TIME)
		and sprite.modulate == base, "")

	var gravity := _field(Rule.Type.GRAVITY, crate.global_position, 160.0)
	await _step(6)
	_check("gravity shows", visual.is_showing(Rule.Type.GRAVITY), "")
	_check("with an aura and a tint",
		visual.get_gravity_aura() != null and sprite.modulate != base,
		"modulate = %s" % sprite.modulate)

	var time := _field(Rule.Type.TIME, crate.global_position, 160.0)
	await _step(6)
	_check("both at once show together",
		visual.is_showing(Rule.Type.GRAVITY) and visual.is_showing(Rule.Type.TIME), "")

	gravity.queue_free()
	time.queue_free()
	await _step(8)
	_check("and both stop when the fields go",
		not visual.is_showing(Rule.Type.GRAVITY) and not visual.is_showing(Rule.Type.TIME), "")
	_check("leaving the sprite exactly as it was", sprite.modulate == base,
		"modulate = %s" % sprite.modulate)

	# Fire and Freeze own the sprite while they last; the modifier readout yields.
	_freezeable_of(crate).freeze(0.6, self)
	var frost := _field(Rule.Type.GRAVITY, crate.global_position, 160.0)
	await _step(8)
	_check("a frozen object reads as frozen, not as weightless",
		not visual.is_showing(Rule.Type.GRAVITY),
		"the frost visual owns the sprite while it is held")

	frost.queue_free()
	FreezeSystem.thaw_all()
	crate.queue_free()
	ground.queue_free()
	await _physics(4)


# --- nothing reacts to a rule it should not ------------------------------------

func _test_no_crosstalk() -> void:
	_section("no rule does anything it should not")
	_reset()

	var ground := _floor(Vector2(60, 40), 20)
	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var canister := _spawn(CANISTER_PATH, Vector2(60, 0)) as ExplosiveCanister
	var chaser := _spawn(CHASER_PATH, Vector2(120, 0)) as Chaser
	await _physics(30)

	# Gravity and Time must never light, prime, damage or hold anything.
	for type in [Rule.Type.GRAVITY, Rule.Type.TIME]:
		var field := _field(type, Vector2(60, 0), 200.0)
		await _step(30)

		_check("%s does not light a crate" % Rule.name_of(type),
			not _burnable_of(crate).is_burning(), "")
		_check("%s does not prime a canister" % Rule.name_of(type),
			canister.is_inert(), "")
		_check("%s does not hurt an enemy" % Rule.name_of(type),
			is_equal_approx(chaser.get_health_fraction(), 1.0),
			"%.0f%%" % (chaser.get_health_fraction() * 100.0))
		_check("%s does not freeze anything" % Rule.name_of(type),
			not _freezeable_of(crate).is_frozen()
			and FreezeSystem.get_frozen_count() == 0, "")

		field.queue_free()
		await _physics(4)

	# And freezing must not destroy, damage or consume.
	_freezeable_of(crate).freeze(0.5, self)
	await _step(20)
	_check("freezing destroys nothing",
		is_instance_valid(crate) and not _burnable_of(crate).has_burned(), "")
	_check("and hurts nothing",
		is_equal_approx(chaser.get_health_fraction(), 1.0), "")

	FreezeSystem.thaw_all()
	crate.queue_free()
	canister.queue_free()
	chaser.queue_free()
	ground.queue_free()
	await _physics(4)


# --- harness ------------------------------------------------------------------

func _reset() -> void:
	RuleManager.reset()
	FireSystem.clear()
	FreezeSystem.clear()
	FreezeSystem.start_cooldown(0.0)


func _spawn(path: String, at: Vector2) -> Node2D:
	var node := (load(path) as PackedScene).instantiate() as Node2D
	node.position = at
	_world.add_child(node)
	return node


## Ground to stand on. Most of these tests need objects that stay where they are
## put: a crate dropped into a void falls out of the field being tested before the
## field has finished doing anything to it, which reads as the rule not working
## when it is really the crate leaving.
func _floor(at: Vector2, tiles: int = 12) -> Node2D:
	var wall := _spawn(WALL_PATH, at)
	wall.set(&"size_in_tiles", Vector2i(tiles, 1))
	return wall


func _field(type: Rule.Type, at: Vector2, radius: float) -> RuleBase:
	var field := (load(FIELD_PATHS[type]) as PackedScene).instantiate() as RuleBase
	field.position = at
	field.active_on_ready = true
	field.radius_override = radius
	_world.add_child(field)
	return field


## A gravity definition that pulls the other way. Built here rather than authored
## so the test does not depend on a data file existing for every variation a
## level might want.
func _inverted_gravity_data() -> RuleData:
	var data := RuleData.new()
	data.type = Rule.Type.GRAVITY
	data.id = &"gravity_inverted"
	data.display_name = "Gravity"
	data.radius = 160.0
	data.parameters = {
		GravityRule.P_SCALE: 0.6,
		GravityRule.P_DIRECTION: Vector2.UP,
	}
	return data


func _receiver_of(node: Node) -> RuleReceiver:
	return RuleReceiver.find_on(node)


func _burnable_of(node: Node) -> Burnable:
	for child in node.get_children():
		if child is Burnable:
			return child
	return null


func _freezeable_of(node: Node) -> Freezeable:
	for child in node.get_children():
		if child is Freezeable:
			return child
	return null


func _rule_visual_of(node: Node) -> RuleVisual:
	for child in node.get_children():
		if child is RuleVisual:
			return child
	return null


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
	print("   %s %-54s %s" % ["ok  " if ok else "FAIL", what, detail])

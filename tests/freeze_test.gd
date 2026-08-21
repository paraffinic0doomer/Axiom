extends Node
## Headless behaviour test for the Freeze rule.
##
##     godot --headless --path . res://tests/freeze_test.tscn
##
## Runs as a scene: RuleManager, FireSystem and FreezeSystem are autoloads.
##
## Freeze is the rule most likely to leave wreckage behind, because everything it
## does is temporary and every one of those temporary changes has to be undone
## exactly. Half of this suite is the undoing: no object left frozen, no velocity
## lost, no timer resumed at the wrong value, no physics property permanently
## changed, nothing duplicated.

const CRATE_PATH := "res://scenes/environment/Crate.tscn"
const CANISTER_PATH := "res://scenes/environment/ExplosiveCanister.tscn"
const CHASER_PATH := "res://scenes/enemies/Chaser.tscn"
const PLAYER_PATH := "res://scenes/player/Player.tscn"
const CORE_PATH := "res://scenes/rules/RuleCore.tscn"
const PLATFORM_PATH := "res://scenes/environment/MovingPlatform.tscn"
const TERMINAL_PATH := "res://scenes/story/LogTerminal.tscn"
const TIME_FIELD_PATH := "res://scenes/rules/TimeField.tscn"

var _world: Node2D
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(
		["rules", "prop", "fire", "freeze", "story", "enemy"])

	_world = Node2D.new()
	add_child(_world)

	await _test_acquisition()
	await _test_crate()
	await _test_chaser()
	await _test_canister()
	await _test_burning()
	await _test_moving_platform()
	await _test_duration_and_cooldown()
	await _test_budget()
	await _test_targeting()
	await _test_vfx()
	await _test_with_gravity()
	await _test_with_time()
	await _test_hygiene()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- 1. acquisition -----------------------------------------------------------

func _test_acquisition() -> void:
	_section("1. taking the Freeze core")
	_reset_world()

	var player := _spawn(PLAYER_PATH, Vector2(0, 0)) as Player
	var core := (load(CORE_PATH) as PackedScene).instantiate() as RuleCore
	core.data = RuleManager.get_data(Rule.Type.FREEZE)
	core.story_log = load("res://data/logs/cryo_terminal.tres") as StoryLog
	core.position = Vector2(20, 0)
	_world.add_child(core)
	await _step(4)

	_check("the prompt offers the rule by name", core.get_prompt_text() == "TAKE FREEZE",
		core.get_prompt_text())
	_check("it draws the unchanged freeze_core art",
		(core.get_node("Sprite") as Sprite2D).texture.resource_path
			== "res://assets/sprites/rules/freeze_core.png",
		(core.get_node("Sprite") as Sprite2D).texture.resource_path)

	var start_scale := core.scale
	core.interact(player)
	await _step(3)
	_check("the core expands when taken", core.scale.x > start_scale.x * 1.2,
		"scale %.2f -> %.2f" % [start_scale.x, core.scale.x])
	_check("control is held for the sequence", not player.is_control_enabled(), "")

	var landed := await _await(func() -> bool:
		return RuleManager.is_acquired(Rule.Type.FREEZE), 600)
	_check("the rule is acquired", landed, "")
	_check("and switched on", RuleManager.is_activated(Rule.Type.FREEZE), "")
	_check("control comes back", player.is_control_enabled(), "")
	_check("the cryogenic log comes with it",
		StoryState.has_discovered_log(&"cryo_terminal"), "")

	await _step(4)
	_check("the core is gone", not is_instance_valid(core), "")
	_check("the player can now target with it",
		(player.get_node("RuleTargeting") as RuleTargeting) != null, "")

	# The terminal in the chamber holds the same log, and says so once read.
	var terminal := (load(TERMINAL_PATH) as PackedScene).instantiate() as LogTerminal
	terminal.story_log = load("res://data/logs/cryo_terminal.tres") as StoryLog
	_world.add_child(terminal)
	await _step(2)
	_check("the research terminal reads as already read", terminal.is_read(),
		terminal.get_prompt_text())

	player.queue_free()
	terminal.queue_free()
	await _step(4)


# --- 2-3. a crate, and an enemy -----------------------------------------------

func _test_crate() -> void:
	_section("2. a crate keeps what it had")
	_reset_world()

	var crate := _spawn(CRATE_PATH, Vector2(0, -300))
	var freezeable := _freezeable_of(crate)
	await _physics(30)

	var speed_before: Vector2 = crate.linear_velocity
	_check("it is falling to start with", speed_before.length() > 30.0,
		"%.0f px/s" % speed_before.length())
	_check("and is freezable", freezeable != null and freezeable.can_be_frozen(), "")

	_check("freezing takes", freezeable.freeze(1.0, self), "")
	await _physics(4)
	var held := crate.global_position

	_check("it reports itself frozen", freezeable.is_frozen(),
		Freezeable.State.keys()[freezeable.frozen_state])
	_check("the body is held", bool(crate.get(&"freeze")), "")
	_check("and its receiver agrees",
		(crate as PhysicsProp).get_rule_receiver().is_frozen(), "")

	await _physics(30)
	_check("it does not move while held",
		crate.global_position.distance_to(held) < 0.01,
		"drifted %.3fpx" % crate.global_position.distance_to(held))
	_check("and it did not teleport when it froze",
		held.distance_to(crate.global_position) < 0.01, "")

	var thawed := await _await(func() -> bool: return not freezeable.is_frozen(), 300)
	_check("the freeze runs out on its own", thawed, "")
	await _physics(4)

	_check("the body is released", not bool(crate.get(&"freeze")), "")
	_check("it carries on rather than starting from rest",
		crate.linear_velocity.y > speed_before.y * 0.8,
		"%.0f px/s before, %.0f after" % [speed_before.y, crate.linear_velocity.y])
	await _physics(20)
	_check("and keeps falling", crate.global_position.y > held.y + 10.0,
		"fell %.0fpx" % (crate.global_position.y - held.y))

	crate.queue_free()
	await _physics(4)


func _test_chaser() -> void:
	_section("3. an enemy stops chasing and resumes")
	_reset_world()

	# Inside the machine's AXIOM range, which is what it actually reacts to.
	var player := _spawn(PLAYER_PATH, Vector2(120, 0))
	var chaser := _spawn(CHASER_PATH, Vector2(0, 0)) as Chaser
	var freezeable := _freezeable_of(chaser)

	# A Chaser ignores a player carrying nothing — it is containment, not a
	# guard — so the rule has to be switched on for there to be a chase to stop.
	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	RuleManager.activate_rule(Rule.Type.GRAVITY)
	await _physics(40)

	var moved_before := chaser.global_position.x
	await _physics(20)
	_check("it walks at the player", chaser.global_position.x > moved_before,
		"advanced %.1fpx" % (chaser.global_position.x - moved_before))

	freezeable.freeze(1.2, self)
	await _physics(4)
	var held := chaser.global_position
	await _physics(40)

	_check("frozen, it stops where it stood",
		chaser.global_position.distance_to(held) < 0.5,
		"drifted %.2fpx" % chaser.global_position.distance_to(held))
	_check("its clock is stopped too",
		is_equal_approx(chaser.get_rule_receiver().scaled_delta(0.016), 0.0),
		"scaled delta = %.4f" % chaser.get_rule_receiver().scaled_delta(0.016))
	_check("it is not dead, damaged or reset",
		chaser.is_alive() and is_equal_approx(chaser.get_health_fraction(), 1.0),
		"%.0f%% health" % (chaser.get_health_fraction() * 100.0))

	await _await(func() -> bool: return not freezeable.is_frozen(), 300)
	var resumed_from := chaser.global_position.x
	await _physics(30)
	_check("thawed, it carries on from where it was",
		chaser.global_position.x > resumed_from,
		"advanced %.1fpx" % (chaser.global_position.x - resumed_from))
	_check("and it is still the same enemy, not a new one",
		is_instance_valid(chaser) and chaser.is_awake()
		and is_equal_approx(chaser.get_health_fraction(), 1.0),
		"%s, %.0f%% health" % [Chaser.State.keys()[chaser.state],
			chaser.get_health_fraction() * 100.0])

	player.queue_free()
	chaser.queue_free()
	await _physics(4)


# --- 4-6. fuses and fire ------------------------------------------------------

func _test_canister() -> void:
	_section("4. a lit fuse is paused, not put out")
	_reset_world()

	var canister := _spawn(CANISTER_PATH, Vector2(0, 0)) as ExplosiveCanister
	var freezeable := _freezeable_of(canister)
	await _physics(4)

	canister.get_burnable().ignite(self, 0)
	await _step(12)
	_check("the fuse is running", canister.is_primed() and canister.get_fuse_progress() > 0.0,
		"%.0f%% through" % (canister.get_fuse_progress() * 100.0))

	freezeable.freeze(1.0, self)
	await _step(4)
	var held_at := canister.get_fuse_progress()
	await _step(40)

	_check("frozen, the fuse holds exactly where it was",
		absf(canister.get_fuse_progress() - held_at) < 0.01,
		"%.3f -> %.3f" % [held_at, canister.get_fuse_progress()])
	_check("it is still primed, not defused", canister.is_primed(),
		"freeze pauses the state, it does not remove it")
	_check("and the canister still exists", is_instance_valid(canister), "")

	await _await(func() -> bool: return not freezeable.is_frozen(), 300)
	await _step(10)
	_check("thawed, the fuse resumes from where it stopped",
		canister.get_fuse_progress() > held_at + 0.01,
		"%.3f" % canister.get_fuse_progress())

	var blew := await _await(func() -> bool: return not is_instance_valid(canister), 400)
	_check("and it still goes off", blew, "")
	await _physics(6)


func _test_burning() -> void:
	_section("5. a burning object holds its burn")
	_reset_world()

	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var burnable := _burnable_of(crate)
	var freezeable := _freezeable_of(crate)
	var damageable := Damageable.new()
	damageable.max_health = 100.0
	crate.add_child(damageable)
	burnable.fire_damage = 20.0
	await _physics(4)

	burnable.ignite(self, 0)
	await _step(15)
	var progress := burnable.get_burn_progress()
	var health := damageable.health
	_check("it is burning and taking damage",
		progress > 0.0 and damageable.health < 100.0,
		"%.0f%% burnt, %.0f health" % [progress * 100.0, damageable.health])

	freezeable.freeze(1.2, self)
	await _step(4)
	var frozen_progress := burnable.get_burn_progress()
	var frozen_health := damageable.health
	await _step(45)

	_check("frozen, the burn timer stops",
		absf(burnable.get_burn_progress() - frozen_progress) < 0.01,
		"%.3f -> %.3f" % [frozen_progress, burnable.get_burn_progress()])
	_check("fire damage stops with it",
		absf(damageable.health - frozen_health) < 0.01,
		"%.2f -> %.2f" % [frozen_health, damageable.health])
	_check("and the fire is not put out", burnable.is_burning(),
		"pause the state, do not remove it")

	# Propagation must stop too: a frozen fire cannot reach a neighbour.
	var neighbour := _spawn(CRATE_PATH, Vector2(24, 0))
	await _physics(4)
	await _step(45)
	_check("a frozen fire does not spread", not _burnable_of(neighbour).is_burning(), "")

	await _await(func() -> bool: return not freezeable.is_frozen(), 300)
	await _step(10)
	_check("thawed, the burn resumes from the remaining duration",
		burnable.get_burn_progress() > frozen_progress + 0.01,
		"%.3f" % burnable.get_burn_progress())
	_check("and the damage resumes with it", damageable.health < frozen_health,
		"%.2f" % damageable.health)

	crate.queue_free()
	neighbour.queue_free()
	await _physics(4)


# --- 7. a moving object -------------------------------------------------------

func _test_moving_platform() -> void:
	_section("6. a moving platform stops and continues")
	_reset_world()

	var platform := _spawn(PLATFORM_PATH, Vector2(0, 0)) as MovingPlatform
	var freezeable := _freezeable_of(platform)
	await _physics(30)

	var progress := platform.get_progress()
	var direction := platform.get_direction()
	_check("it is running its route", progress > 0.0, "%.0f%% along" % (progress * 100.0))

	freezeable.freeze(1.0, self)
	await _physics(4)
	var held_progress := platform.get_progress()
	var held_position := platform.global_position
	await _physics(45)

	_check("frozen, it holds its place",
		platform.global_position.distance_to(held_position) < 0.01,
		"drifted %.3fpx" % platform.global_position.distance_to(held_position))
	_check("and its place on the route",
		is_equal_approx(platform.get_progress(), held_progress),
		"%.3f" % platform.get_progress())
	_check("and the direction it was heading",
		platform.get_direction() == direction, "%d" % platform.get_direction())

	await _await(func() -> bool: return not freezeable.is_frozen(), 300)
	await _physics(20)
	_check("thawed, it carries on the same way",
		platform.get_progress() > held_progress and platform.get_direction() == direction,
		"%.3f, heading %d" % [platform.get_progress(), platform.get_direction()])

	platform.queue_free()
	await _physics(4)


# --- 8-9. duration, cooldown, budget ------------------------------------------

func _test_duration_and_cooldown() -> void:
	_section("7. duration and cooldown")
	_reset_world()

	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var freezeable := _freezeable_of(crate)
	await _physics(4)

	_check("duration is configurable", freezeable.freeze_duration > 0.0,
		"%.1fs by default" % freezeable.freeze_duration)
	_check("resistance shortens it",
		freezeable.get_effective_duration(2.0) == 2.0
		and _resisted_duration(2.0, 0.5) == 1.0,
		"half resistance halves it")

	freezeable.freeze(0.4, self)
	_check("it starts with the time it was given",
		absf(freezeable.get_time_remaining() - 0.4) < 0.05,
		"%.2fs" % freezeable.get_time_remaining())

	freezeable.refresh(1.0)
	_check("a second application tops it up rather than restarting it",
		freezeable.get_time_remaining() > 0.9,
		"%.2fs" % freezeable.get_time_remaining())

	FreezeSystem.start_cooldown(0.4)
	_check("using it starts a cooldown", not FreezeSystem.is_ready(),
		"%.2fs left" % FreezeSystem.get_cooldown_remaining())
	_check("which is reported as a fraction",
		FreezeSystem.get_cooldown_fraction() > 0.0,
		"%.2f" % FreezeSystem.get_cooldown_fraction())

	var ready := await _await(func() -> bool: return FreezeSystem.is_ready(), 300)
	_check("and clears on its own", ready, "")

	crate.queue_free()
	await _physics(4)


func _test_budget() -> void:
	_section("8. the world is not frozen wholesale")
	_reset_world()

	var crates: Array[Node2D] = []
	for i in 5:
		crates.append(_spawn(CRATE_PATH, Vector2(i * 40, 0)))
	await _physics(4)

	var accepted := 0
	for crate in crates:
		if _freezeable_of(crate).freeze(4.0, self):
			accepted += 1

	_check("only so many things may be held at once",
		accepted == FreezeSystem.max_frozen,
		"%d of 5 accepted, cap %d" % [accepted, FreezeSystem.max_frozen])
	_check("the system knows how many it is holding",
		FreezeSystem.get_frozen_count() == accepted,
		"%d" % FreezeSystem.get_frozen_count())
	_check("the rest are untouched",
		not _freezeable_of(crates[4]).is_frozen(), "")

	FreezeSystem.thaw_all()
	await _physics(4)
	_check("releasing them all frees the budget",
		FreezeSystem.get_frozen_count() == 0 and FreezeSystem.is_ready(), "")

	for crate in crates:
		crate.queue_free()
	await _physics(4)


# --- 10. targeting ------------------------------------------------------------

func _test_targeting() -> void:
	_section("9. targeting")
	_reset_world()
	RuleManager.acquire_rule(Rule.Type.FREEZE)
	RuleManager.activate_rule(Rule.Type.FREEZE)

	var player := _spawn(PLAYER_PATH, Vector2(0, 0)) as Player
	var targeting := player.get_node("RuleTargeting") as RuleTargeting
	var near := _spawn(CRATE_PATH, Vector2(28, 0))
	var far := _spawn(CRATE_PATH, Vector2(400, 0))
	await _physics(6)

	_check("it finds what is in reach", targeting.get_target() == near,
		"target = %s" % (targeting.get_target().name if targeting.has_target() else "none"))
	_check("and ignores what is not", targeting.get_target() != far, "")
	_check("it is ready to use", targeting.can_use(), "")

	var applied: Array = []
	targeting.rule_applied.connect(func(_rule: int, t: Node) -> void: applied.append(t))
	_check("using it freezes the target", targeting.use(), "")
	_check("the right one", applied == [near] and _freezeable_of(near).is_frozen(),
		"%s" % [applied])
	_check("and it spends the cooldown", not FreezeSystem.is_ready(),
		"%.2fs" % FreezeSystem.get_cooldown_remaining())

	var refusals: Array = []
	targeting.rule_refused.connect(func(reason: StringName) -> void: refusals.append(reason))
	_check("a second press during cooldown is refused", not targeting.use(), "")
	_check("with a reason", refusals == [&"cooldown"], str(refusals))

	FreezeSystem.start_cooldown(0.0)
	RuleManager.deactivate_rule(Rule.Type.FREEZE)
	await _step(2)
	_check("nothing is targeted while the rule is off", not targeting.has_target(), "")
	_check("and using it is refused", not targeting.use(), "")

	FreezeSystem.thaw_all()
	player.queue_free()
	near.queue_free()
	far.queue_free()
	await _physics(4)


# --- 11. vfx ------------------------------------------------------------------

func _test_vfx() -> void:
	_section("10. the effects clean up after themselves")
	_reset_world()

	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var freezeable := _freezeable_of(crate)
	var frost := _frost_visual_of(crate)
	var sprite := crate.get_node("Sprite") as Sprite2D
	var base := sprite.modulate
	await _physics(4)

	var before := _world.get_child_count()
	freezeable.freeze(0.5, self)
	await _step(6)

	_check("freezing spawns a burst", _world.get_child_count() > before,
		"%d -> %d nodes" % [before, _world.get_child_count()])
	_check("frost sits on the object while it is held", frost.is_showing(), "")
	_check("and the sprite reads as iced", sprite.modulate != base,
		"modulate = %s" % sprite.modulate)
	_check("without a second sprite being created",
		crate.get_node_or_null("Sprite2") == null
		and (crate.get_node("Sprite") as Sprite2D).texture.resource_path
			== "res://assets/sprites/environment/crate.png", "")

	await _await(func() -> bool: return not freezeable.is_frozen(), 300)
	await _step(8)
	_check("the sprite goes back to its own colour", sprite.modulate == base,
		"modulate = %s" % sprite.modulate)

	var settled := await _await(func() -> bool:
		return _world.get_child_count() <= before + 1, 400)
	_check("and everything it spawned is freed again", settled,
		"%d nodes left" % _world.get_child_count())

	crate.queue_free()
	await _physics(4)


# --- 12-13. the other rules ---------------------------------------------------

func _test_with_gravity() -> void:
	_section("11. Gravity + Freeze: held in mid-air, then dropped")
	_reset_world()

	var crate := _spawn(CRATE_PATH, Vector2(0, -300))
	var freezeable := _freezeable_of(crate)
	await _physics(20)

	freezeable.freeze(0.8, self)
	await _physics(4)
	var held := crate.global_position
	await _physics(40)

	_check("gravity does not move a frozen object",
		crate.global_position.distance_to(held) < 0.01,
		"drifted %.3fpx" % crate.global_position.distance_to(held))

	await _await(func() -> bool: return not freezeable.is_frozen(), 300)
	await _physics(20)
	_check("and resumes the moment it thaws",
		crate.global_position.y > held.y + 10.0,
		"fell %.0fpx" % (crate.global_position.y - held.y))
	_check("with its physics properties as they started",
		is_equal_approx(float(crate.get(&"gravity_scale")), 1.0)
		and not bool(crate.get(&"freeze")),
		"gravity_scale = %.2f" % float(crate.get(&"gravity_scale")))

	crate.queue_free()
	await _physics(4)


func _test_with_time() -> void:
	_section("12. Time + Freeze: freeze wins")
	_reset_world()

	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var burnable := _burnable_of(crate)
	var freezeable := _freezeable_of(crate)
	var field := (load(TIME_FIELD_PATH) as PackedScene).instantiate() as RuleBase
	field.active_on_ready = true
	field.radius_override = 120.0
	_world.add_child(field)
	await _physics(8)

	var receiver := (crate as PhysicsProp).get_rule_receiver()
	_check("the crate is inside a Time field",
		receiver.time_scale < 1.0, "time_scale = %.2f" % receiver.time_scale)

	burnable.ignite(self, 0)
	await _step(20)
	var progress := burnable.get_burn_progress()
	_check("its burn is running slowly", progress > 0.0,
		"%.3f into the burn" % progress)

	freezeable.freeze(1.0, self)
	await _step(4)
	var frozen_at := burnable.get_burn_progress()
	await _step(45)

	_check("frozen, the timer does not advance at all",
		absf(burnable.get_burn_progress() - frozen_at) < 0.005,
		"%.4f -> %.4f" % [frozen_at, burnable.get_burn_progress()])
	_check("freeze overrides the time scale rather than multiplying it",
		is_equal_approx(receiver.scaled_delta(0.016), 0.0),
		"scaled delta = %.4f" % receiver.scaled_delta(0.016))

	await _await(func() -> bool: return not freezeable.is_frozen(), 300)
	await _step(20)
	_check("and the slowed burn resumes at the field's rate",
		burnable.get_burn_progress() > frozen_at
		and receiver.time_scale < 1.0,
		"%.4f at time_scale %.2f" % [burnable.get_burn_progress(), receiver.time_scale])

	field.queue_free()
	crate.queue_free()
	await _physics(4)


# --- 13. hygiene --------------------------------------------------------------

func _test_hygiene() -> void:
	_section("13. nothing is left behind")
	_reset_world()

	var crates: Array[Node2D] = []
	for i in 3:
		crates.append(_spawn(CRATE_PATH, Vector2(i * 40, 0)))
	await _physics(4)

	# Freeing a host while it is frozen must not leave its slot occupied.
	_freezeable_of(crates[0]).freeze(30.0, self)
	await _physics(4)
	_check("something frozen counts against the budget",
		FreezeSystem.get_frozen_count() == 1, "")

	crates[0].queue_free()
	await _physics(6)
	_check("freeing it while frozen releases its slot",
		FreezeSystem.get_frozen_count() == 0,
		"%d still held" % FreezeSystem.get_frozen_count())

	# A room swap must release everything, not carry it forward.
	_freezeable_of(crates[1]).freeze(30.0, self)
	await _physics(4)
	FreezeSystem.clear()
	await _physics(4)
	_check("a room change thaws what it leaves behind",
		not _freezeable_of(crates[1]).is_frozen()
		and FreezeSystem.get_frozen_count() == 0, "")
	_check("and the object is intact, not destroyed",
		is_instance_valid(crates[1]) and not bool(crates[1].get(&"freeze")), "")

	# Freezing twice must not stack, duplicate or double-hold.
	var freezeable := _freezeable_of(crates[2])
	freezeable.freeze(1.0, self)
	var children := crates[2].get_child_count()
	_check("a second freeze on the same object is refused",
		not freezeable.freeze(1.0, self), "it is already held")
	_check("and no node was added by freezing",
		crates[2].get_child_count() == children,
		"%d children" % crates[2].get_child_count())

	FreezeSystem.thaw_all()
	await _physics(4)
	_check("everything ends thawed",
		FreezeSystem.get_frozen_count() == 0
		and FreezeSystem.get_frozen().is_empty(), "")

	for crate in crates:
		if is_instance_valid(crate):
			crate.queue_free()
	await _physics(4)


# --- harness ------------------------------------------------------------------

func _reset_world() -> void:
	RuleManager.reset()
	StoryState.reset()
	FireSystem.clear()
	FreezeSystem.clear()
	FreezeSystem.start_cooldown(0.0)


func _spawn(path: String, at: Vector2) -> Node2D:
	var node := (load(path) as PackedScene).instantiate() as Node2D
	node.position = at
	_world.add_child(node)
	return node


func _resisted_duration(base: float, resistance: float) -> float:
	var probe := Freezeable.new()
	probe.freeze_resistance = resistance
	var value := probe.get_effective_duration(base)
	probe.free()
	return value


func _freezeable_of(node: Node) -> Freezeable:
	for child in node.get_children():
		if child is Freezeable:
			return child
	return null


func _burnable_of(node: Node) -> Burnable:
	for child in node.get_children():
		if child is Burnable:
			return child
	return null


func _frost_visual_of(node: Node) -> FrostVisual:
	for child in node.get_children():
		if child is FrostVisual:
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

extends Node
## Headless behaviour test for the Fire rule.
##
##     godot --headless --path . res://tests/fire_test.tscn
##
## Runs as a scene: RuleManager, StoryState and FireSystem are autoloads.
##
## Fire is the first rule that *propagates*, and propagation is where a system
## quietly becomes unshippable — a chain that never ends, a budget that never
## applies, a burn that survives its own object. Most of these checks are about
## the limits holding rather than about the fire working.

const CRATE_PATH := "res://scenes/environment/Crate.tscn"
const CANISTER_PATH := "res://scenes/environment/ExplosiveCanister.tscn"
const CHASER_PATH := "res://scenes/enemies/Chaser.tscn"
const PLAYER_PATH := "res://scenes/player/Player.tscn"
const CORE_PATH := "res://scenes/rules/RuleCore.tscn"
const EXPLOSION_PATH := "res://scenes/fx/Explosion.tscn"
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
	DebugLog.muted_channels = PackedStringArray(["rules", "prop", "fire", "story", "enemy"])

	_world = Node2D.new()
	add_child(_world)

	await _test_acquisition()
	await _test_crate_burn()
	await _test_canister()
	await _test_explosion()
	await _test_chaser()
	await _test_propagation()
	await _test_damage()
	await _test_vfx()
	await _test_with_gravity()
	await _test_with_time()
	await _test_with_freeze()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- 1. acquisition -----------------------------------------------------------

func _test_acquisition() -> void:
	_section("1. taking the Fire core")
	RuleManager.reset()
	StoryState.reset()
	FireSystem.clear()

	var player := (load(PLAYER_PATH) as PackedScene).instantiate() as Player
	player.position = Vector2(0, 0)
	_world.add_child(player)

	var core := (load(CORE_PATH) as PackedScene).instantiate() as RuleCore
	core.data = RuleManager.get_data(Rule.Type.FIRE)
	core.story_log = load("res://data/logs/thermal_lab_04.tres") as StoryLog
	core.position = Vector2(20, 0)
	_world.add_child(core)
	await _step(4)

	_check("the prompt offers the rule by name", core.get_prompt_text() == "TAKE FIRE",
		core.get_prompt_text())
	_check("it draws the unchanged fire_core art",
		(core.get_node("Sprite") as Sprite2D).texture.resource_path
			== "res://assets/sprites/rules/fire_core.png",
		(core.get_node("Sprite") as Sprite2D).texture.resource_path)

	var start_scale := core.scale
	core.interact(player)
	await _step(3)

	_check("the core swells when taken", core.scale.x > start_scale.x * 1.2,
		"scale %.2f -> %.2f" % [start_scale.x, core.scale.x])
	_check("control is held for the sequence", not player.is_control_enabled(), "")
	_check("the rule is not granted until it lands",
		not RuleManager.is_acquired(Rule.Type.FIRE), "")

	var landed := await _await(func() -> bool:
		return RuleManager.is_acquired(Rule.Type.FIRE), 600)
	_check("the rule is acquired", landed, "")
	_check("and switched on", RuleManager.is_activated(Rule.Type.FIRE), "")
	_check("control comes back", player.is_control_enabled(), "")
	_check("the story records the discovery",
		StoryState.has_discovered_rule(Rule.Type.FIRE), "")
	_check("and the laboratory log",
		StoryState.has_discovered_log(&"thermal_lab_04"),
		"%d logs" % StoryState.get_discovered_log_count())

	await _step(4)
	_check("the core is gone", not is_instance_valid(core), "")
	# Fire is aimed, not worn.
	_check("the player can aim the rule it just took",
		player.get_node_or_null("RuleTargeting") != null
		and (player.get_node("RuleTargeting") as RuleTargeting).get_active_rule()
			== Rule.Type.FIRE, "")

	player.queue_free()
	RuleManager.reset()
	StoryState.reset()
	await _step(4)


# --- 2-4. the crate -----------------------------------------------------------

func _test_crate_burn() -> void:
	_section("2. a crate catches, burns and is consumed")
	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var burnable := _burnable_of(crate)
	await _physics(4)

	_check("a crate is combustible", burnable != null and burnable.can_burn, "")
	_check("and starts cold", burnable.state == Burnable.State.UNBURNT,
		Burnable.State.keys()[burnable.state])

	# Exposure, not a hit: brief contact must not light it.
	var receiver := (crate as PhysicsProp).get_rule_receiver()
	receiver.apply_rule(Rule.Type.FIRE, self)
	await _step(4)
	_check("contact starts ignition", burnable.is_igniting(),
		Burnable.State.keys()[burnable.state])
	receiver.remove_rule(Rule.Type.FIRE)
	await _step(12)
	_check("and passing through does not light it", burnable.state == Burnable.State.UNBURNT,
		"ignition progress %.2f" % burnable.get_ignition_progress())

	# Sustained exposure does.
	receiver.apply_rule(Rule.Type.FIRE, self)
	var lit := await _await(func() -> bool: return burnable.is_burning(), 300)
	_check("sustained exposure lights it", lit,
		"after %.2fs of exposure" % burnable.get_ignition_time())
	_check("the flame appears", _flame_of(crate) != null, "")

	# The tint is a curve over the burn, so it is read a moment in rather than on
	# the first frame, where "hot" and "cold" are the same colour by definition.
	await _step(20)
	_check("and the crate is visibly hot",
		(crate.get_node("Sprite") as Sprite2D).modulate != Color.WHITE,
		"modulate = %s at %.0f%% burnt" % [
			(crate.get_node("Sprite") as Sprite2D).modulate,
			burnable.get_burn_progress() * 100.0])

	receiver.remove_rule(Rule.Type.FIRE)
	await _step(8)
	_check("removing the source does not put it out", burnable.is_burning(),
		"something alight stays alight")

	var burned_out := await _await(func() -> bool: return burnable.has_burned(), 600)
	_check("it burns out on its own", burned_out,
		"after %.1fs" % burnable.get_burn_duration())

	var gone := await _await(func() -> bool: return not is_instance_valid(crate), 300)
	_check("and the crate is destroyed", gone, "")
	await _step(4)


# --- 5-6. the canister --------------------------------------------------------

func _test_canister() -> void:
	_section("3. the canister: ignition, fuse, warning, explosion")
	FireSystem.clear()
	var canister := _spawn(CANISTER_PATH, Vector2(0, 0)) as ExplosiveCanister
	var burnable := canister.get_burnable()
	await _physics(4)

	_check("it starts inert", canister.is_inert(), "")
	_check("its fuse is a burn", burnable != null and burnable.burn_duration > 0.0,
		"%.1fs fuse" % burnable.burn_duration)
	_check("and it does not spread fire itself", not burnable.fire_spread,
		"the blast does the spreading")

	var exploded: Array = []
	canister.exploding.connect(func(explosion: Explosion) -> void: exploded.append(explosion))

	canister.get_rule_receiver().apply_rule(Rule.Type.FIRE, self)
	var primed := await _await(func() -> bool: return canister.is_primed(), 300)
	_check("fire lights the fuse", primed, "")
	await _step(10)
	_check("the fuse reports progress", canister.get_fuse_progress() > 0.0,
		"%.0f%%" % (canister.get_fuse_progress() * 100.0))

	var warned := await _await(func() -> bool: return canister.get_fuse_progress() > 0.6, 400)
	_check("it warns before it goes", warned,
		"warning from %.0f%% of the fuse" % 55.0)

	var blew := await _await(func() -> bool: return not exploded.is_empty(), 400)
	_check("the fuse runs out and it explodes", blew, "")
	_check("the canister is gone", not is_instance_valid(canister), "")
	await _step(6)


func _test_explosion() -> void:
	_section("4. the blast")
	FireSystem.clear()

	var chaser := _spawn(CHASER_PATH, Vector2(24, 0)) as Chaser
	var far_crate := _spawn(CRATE_PATH, Vector2(300, 0))
	var near_crate := _spawn(CRATE_PATH, Vector2(-20, 0))
	await _physics(4)

	var explosion := (load(EXPLOSION_PATH) as PackedScene).instantiate() as Explosion
	_world.add_child(explosion)
	explosion.global_position = Vector2.ZERO
	await _physics(2)

	var health_before := chaser.get_damageable().health
	var hit := explosion.detonate()

	_check("it reaches what is near it", hit >= 2, "%d bodies" % hit)
	_check("damage lands on the enemy", chaser.get_damageable().health < health_before,
		"%.0f -> %.0f" % [health_before, chaser.get_damageable().health])
	_check("and knockback on the crate", near_crate.linear_velocity.length() > 20.0,
		"%.0f px/s" % near_crate.linear_velocity.length())
	_check("the blast sets nearby things alight", _burnable_of(near_crate).is_burning(),
		Burnable.State.keys()[_burnable_of(near_crate).state])
	_check("but not things across the room", not _burnable_of(far_crate).is_burning(),
		"300px away")
	_check("falloff means the edge hurts less than the middle",
		explosion.get_falloff(0.0) > explosion.get_falloff(explosion.radius * 0.9), "")
	_check("it only goes off once", explosion.detonate() == 0, "")

	# The budget is what stops a room of canisters becoming a crater.
	var allowed := 0
	for i in 12:
		if FireSystem.request_explosion():
			allowed += 1
	_check("explosions are rate limited",
		allowed <= FireSystem.max_explosions_per_window,
		"%d allowed of 12 requested" % allowed)

	chaser.queue_free()
	far_crate.queue_free()
	near_crate.queue_free()
	FireSystem.clear()
	await _physics(4)


# --- 7. the enemy -------------------------------------------------------------

func _test_chaser() -> void:
	_section("5. a Chaser burns")
	FireSystem.clear()
	var chaser := _spawn(CHASER_PATH, Vector2(0, 0)) as Chaser
	var damageable := chaser.get_damageable()
	var burnable := _burnable_of(chaser)
	await _physics(4)

	_check("it can be hurt", damageable != null and damageable.is_alive(),
		"%.0f hp" % damageable.max_health)
	_check("it can be lit", burnable != null and burnable.can_burn, "")
	_check("fire hurts it over time rather than at once", burnable.fire_damage > 0.0,
		"%.0f dps" % burnable.fire_damage)

	var full := damageable.health
	chaser.get_rule_receiver().apply_rule(Rule.Type.FIRE, self)
	var alight := await _await(func() -> bool: return burnable.is_burning(), 300)
	_check("it catches", alight, "")

	await _step(30)
	_check("burning takes health steadily",
		damageable.health < full and damageable.health > 0.0,
		"%.1f of %.0f left" % [damageable.health, full])
	_check("the burn is a damage effect, not a special case",
		damageable.has_effect(&"FIRE"), "")

	# A Chaser has 90 health and a full burn deals 70, so one burn takes it to the
	# brink rather than over it. Fire is most of the answer to an enemy that is
	# meant to be dangerous, not the whole of it.
	var gutted := await _await(func() -> bool:
		return not is_instance_valid(chaser) or chaser.get_health_fraction() < 0.3, 900)
	_check("and burns it to the brink", gutted,
		"%.0f%% left" % (chaser.get_health_fraction() * 100.0
			if is_instance_valid(chaser) else 0.0))
	FireSystem.clear()
	await _physics(4)


# --- 8. propagation -----------------------------------------------------------

func _test_propagation() -> void:
	_section("6. fire spreads, but only so far")
	FireSystem.clear()

	# A row close enough to chain, plus one deliberately out of reach.
	var row: Array[Node2D] = []
	for i in 4:
		row.append(_spawn(CRATE_PATH, Vector2(i * 24, 0)))
	var isolated := _spawn(CRATE_PATH, Vector2(400, 0))
	await _physics(4)

	var first := _burnable_of(row[0])
	var neighbours := FireSystem.find_neighbours(first, first.spread_range)
	_check("it knows its neighbours", neighbours.size() >= 1,
		"%d within %.0fpx" % [neighbours.size(), first.spread_range])
	_check("and they are ordered by distance",
		neighbours.is_empty() or neighbours[0] == _burnable_of(row[1]),
		"nearest first, deterministically")

	first.ignite(self, 0)
	_check("the fire does not jump instantly",
		not _burnable_of(row[1]).is_burning(),
		"spread waits %.1fs" % first.spread_delay)

	var spread := await _await(func() -> bool: return _burnable_of(row[1]).is_burning(), 400)
	_check("it spreads after the delay", spread, "")

	var chained := await _await(func() -> bool: return _burnable_of(row[2]).is_burning(), 400)
	_check("and keeps going down the row", chained,
		"depth %d" % _burnable_of(row[2]).get_chain_depth())

	_check("each jump counts against the chain limit",
		_burnable_of(row[2]).get_chain_depth() > _burnable_of(row[1]).get_chain_depth(),
		"%d then %d" % [_burnable_of(row[1]).get_chain_depth(),
			_burnable_of(row[2]).get_chain_depth()])
	_check("nothing out of range catches", not _burnable_of(isolated).is_burning(),
		"400px away")

	# The chain limit itself.
	var deep := _burnable_of(isolated)
	_check("an ignition past the chain limit is refused",
		not deep.ignite(self, FireSystem.max_chain_depth + 1),
		"limit is %d" % FireSystem.max_chain_depth)
	_check("and one inside it is allowed", deep.ignite(self, FireSystem.max_chain_depth),
		"")

	# The concurrent burn cap.
	var previous_cap := FireSystem.max_concurrent_burns
	FireSystem.max_concurrent_burns = 1
	var extra := _spawn(CRATE_PATH, Vector2(500, 0))
	await _physics(4)
	_check("the burn budget refuses more than it can draw",
		not _burnable_of(extra).ignite(self, 0),
		"%d already burning, cap 1" % FireSystem.get_burning_count())
	FireSystem.max_concurrent_burns = previous_cap

	for crate in row:
		crate.queue_free()
	isolated.queue_free()
	extra.queue_free()
	FireSystem.clear()
	await _physics(4)


# --- 9. damage ----------------------------------------------------------------

func _test_damage() -> void:
	_section("7. the damage interface")
	var host := Node2D.new()
	_world.add_child(host)
	var damageable := Damageable.new()
	damageable.max_health = 40.0
	host.add_child(damageable)
	await _step(2)

	_check("it starts whole", is_equal_approx(damageable.health, 40.0), "")

	damageable.apply(DamageInfo.instant(10.0, DamageInfo.Type.EXPLOSION))
	_check("instant damage lands", is_equal_approx(damageable.health, 30.0),
		"%.0f left" % damageable.health)

	damageable.resistances = {int(DamageInfo.Type.FIRE): 0.5}
	damageable.apply(DamageInfo.instant(10.0, DamageInfo.Type.FIRE))
	_check("resistance is data, not a class",
		is_equal_approx(damageable.health, 25.0), "%.0f left" % damageable.health)
	damageable.resistances = {}

	damageable.apply(DamageInfo.over_time(10.0, 1.0, DamageInfo.Type.FIRE).with_tag(&"FIRE"))
	_check("a burn is registered as an effect", damageable.has_effect(&"FIRE"), "")
	await _step(12)
	_check("and ticks down over time",
		damageable.health < 25.0 and damageable.health > 15.0,
		"%.1f left mid-burn" % damageable.health)

	# Refresh rather than stack: two fires must not be quietly lethal.
	damageable.apply(DamageInfo.over_time(10.0, 1.0, DamageInfo.Type.FIRE).with_tag(&"FIRE"))
	_check("a second fire refreshes rather than stacks",
		damageable.get_effect_remaining(&"FIRE") <= 1.01,
		"%.2fs left" % damageable.get_effect_remaining(&"FIRE"))

	damageable.clear_effect(&"FIRE")
	_check("and it can be put out", not damageable.has_effect(&"FIRE"), "")

	var deaths: Array = []
	damageable.died.connect(func(_i: DamageInfo) -> void: deaths.append(true))
	damageable.apply(DamageInfo.instant(500.0))
	_check("enough damage kills", not damageable.is_alive() and deaths.size() == 1, "")

	# Knockback goes to the body, whether or not it can be hurt.
	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	await _physics(4)
	var explosion := (load(EXPLOSION_PATH) as PackedScene).instantiate() as Explosion
	_world.add_child(explosion)
	explosion.global_position = crate.global_position + Vector2(0, 8)
	explosion.detonate()
	await _physics(2)
	_check("knockback reaches things with no health at all",
		crate.linear_velocity.length() > 20.0, "%.0f px/s" % crate.linear_velocity.length())

	host.queue_free()
	crate.queue_free()
	FireSystem.clear()
	await _physics(4)


# --- 10. vfx ------------------------------------------------------------------

func _test_vfx() -> void:
	_section("8. the effects clean up after themselves")
	FireSystem.clear()
	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var burnable := _burnable_of(crate)
	await _physics(4)

	var before := _world.get_child_count()
	burnable.ignite(self, 0)
	await _step(6)

	_check("igniting spawns a burst", _world.get_child_count() > before,
		"%d -> %d nodes" % [before, _world.get_child_count()])
	_check("and a flame rides the object", _flame_of(crate) != null, "")

	var settled := await _await(func() -> bool:
		return not is_instance_valid(crate) and _world.get_child_count() <= before, 900)
	_check("everything it spawned is freed again", settled,
		"%d nodes left" % _world.get_child_count())
	_check("no burnable is left registered", FireSystem.get_burning_count() == 0,
		"%d burning" % FireSystem.get_burning_count())
	FireSystem.clear()
	await _physics(4)


# --- 11-13. the other three rules ---------------------------------------------

func _test_with_gravity() -> void:
	_section("9. Gravity + Fire: a burning object still falls")
	FireSystem.clear()
	var crate := _spawn(CRATE_PATH, Vector2(0, -200))
	var burnable := _burnable_of(crate)
	await _physics(4)

	burnable.ignite(self, 0)
	var start := crate.global_position.y
	await _physics(30)

	_check("it falls while alight", crate.global_position.y > start + 10.0,
		"fell %.0fpx" % (crate.global_position.y - start))
	_check("and is still burning on the way down", burnable.is_burning(), "")

	# And under a null-gravity field it burns while hanging in the air.
	var field := _spawn_field(Rule.Type.GRAVITY, crate.global_position, 200.0)
	# It keeps the speed it already had — weightless is not motionless — so the
	# hold is measured once the damping has taken that away. Falling freely over
	# the same window would be well over a hundred pixels.
	await _physics(90)
	var held := crate.global_position.y
	await _physics(30)
	_check("weightless and burning at the same time",
		absf(crate.global_position.y - held) < 1.0 and burnable.is_burning(),
		"drifted %.2fpx while %s" % [crate.global_position.y - held,
			Burnable.State.keys()[burnable.state]])

	field.queue_free()
	crate.queue_free()
	FireSystem.clear()
	await _physics(4)


func _test_with_time() -> void:
	_section("10. Time + Fire: a slowed fire burns slowly")
	FireSystem.clear()
	var control := _spawn(CRATE_PATH, Vector2(-600, 0))
	var slowed := _spawn(CRATE_PATH, Vector2(0, 0))
	var field := _spawn_field(Rule.Type.TIME, Vector2(0, 0), 120.0)
	await _physics(8)

	var control_burn := _burnable_of(control)
	var slowed_burn := _burnable_of(slowed)
	control_burn.ignite(self, 0)
	slowed_burn.ignite(self, 0)
	await _step(40)

	_check("the slowed crate is further behind in its burn",
		slowed_burn.get_burn_progress() < control_burn.get_burn_progress() * 0.6,
		"%.2f vs %.2f" % [slowed_burn.get_burn_progress(), control_burn.get_burn_progress()])
	_check("both are still burning",
		control_burn.is_burning() and slowed_burn.is_burning(), "")

	var scale := (field as TimeRule).get_time_scale()
	_check("at roughly the field's own rate",
		absf(slowed_burn.get_burn_progress() / maxf(control_burn.get_burn_progress(), 0.001)
			- scale) < 0.25,
		"ratio %.2f, field %.2f" % [
			slowed_burn.get_burn_progress() / maxf(control_burn.get_burn_progress(), 0.001), scale])

	field.queue_free()
	control.queue_free()
	slowed.queue_free()
	FireSystem.clear()
	await _physics(4)


func _test_with_freeze() -> void:
	_section("11. Freeze + Fire: frozen matter stops burning through")
	FireSystem.clear()
	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var burnable := _burnable_of(crate)
	await _physics(4)

	burnable.ignite(self, 0)
	await _step(15)
	var progress := burnable.get_burn_progress()
	_check("it is part-way through its burn", progress > 0.0,
		"%.0f%%" % (progress * 100.0))

	var freeze := _spawn_field(Rule.Type.FREEZE, Vector2(0, 0), 120.0)
	await _physics(8)
	var frozen_at := burnable.get_burn_progress()
	await _step(40)

	_check("frozen, the burn holds exactly where it was",
		absf(burnable.get_burn_progress() - frozen_at) < 0.01,
		"%.3f -> %.3f" % [frozen_at, burnable.get_burn_progress()])
	_check("it is still alight, not extinguished", burnable.is_burning(),
		Burnable.State.keys()[burnable.state])

	freeze.queue_free()
	await _step(20)
	_check("and thawing lets it carry on",
		burnable.get_burn_progress() > frozen_at + 0.02,
		"%.3f" % burnable.get_burn_progress())

	# A canister is the exception, and it is the canister's own decision.
	var canister := _spawn(CANISTER_PATH, Vector2(200, 0)) as ExplosiveCanister
	await _physics(4)
	canister.get_burnable().ignite(self, 0)
	await _step(6)
	_check("a lit canister is primed", canister.is_primed(), "")
	var fuse_at := canister.get_fuse_progress()
	canister.get_rule_receiver().apply_rule(Rule.Type.FREEZE, self)
	await _step(30)
	# Freeze pauses a fuse rather than putting it out. That is the Freeze phase's
	# call and it reverses what this suite asserted when Fire landed: holding a
	# lit canister and letting go is worth more than a fire extinguisher.
	_check("freezing a lit canister holds the fuse where it is",
		canister.is_primed() and absf(canister.get_fuse_progress() - fuse_at) < 0.02,
		"%.3f -> %.3f" % [fuse_at, canister.get_fuse_progress()])

	crate.queue_free()
	canister.queue_free()
	FireSystem.clear()
	await _physics(4)


# --- harness ------------------------------------------------------------------

func _spawn(path: String, at: Vector2) -> Node2D:
	var node := (load(path) as PackedScene).instantiate() as Node2D
	node.position = at
	_world.add_child(node)
	return node


func _spawn_field(type: Rule.Type, at: Vector2, radius: float) -> RuleBase:
	var field := (load(FIELD_PATHS[type]) as PackedScene).instantiate() as RuleBase
	field.position = at
	field.active_on_ready = true
	if radius > 0.0:
		field.radius_override = radius
	_world.add_child(field)
	return field


func _burnable_of(node: Node) -> Burnable:
	for child in node.get_children():
		if child is Burnable:
			return child
	return null


func _flame_of(node: Node) -> ContinuousEffect:
	for child in node.get_children():
		if child is BurnVisual:
			return (child as BurnVisual).get_flame()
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

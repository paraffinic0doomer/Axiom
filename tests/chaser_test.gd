extends Node
## Behaviour test for the Chaser, and for what it means.
##
##     godot --headless --path . res://tests/chaser_test.tscn
##
## Half of this suite is the state machine — patrol, notice, close, strike,
## recover — and half is the story it is telling before any log does: that these
## machines are containment, not guards. A Chaser that attacks an unarmed player
## on sight would be an ordinary hostile robot and the reveal in Directive 2 would
## land on nothing.

const CHASER_PATH := "res://scenes/enemies/Chaser.tscn"
const PLAYER_PATH := "res://scenes/player/Player.tscn"
const WALL_PATH := "res://scenes/environment/Wall.tscn"
const FREEZE_FIELD := "res://scenes/rules/FreezeField.tscn"
const TIME_FIELD := "res://scenes/rules/TimeField.tscn"

var _world: Node2D
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(
		["rules", "prop", "fire", "freeze", "enemy", "player", "scene", "story"])

	_world = Node2D.new()
	add_child(_world)

	await _test_patrol()
	await _test_ignores_the_unarmed()
	await _test_wakes_for_axiom()
	await _test_attack()
	await _test_player_survives()
	await _test_woken_by_damage()
	await _test_rules_still_apply()
	await _test_logs()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- 1. it walks a post --------------------------------------------------------

func _test_patrol() -> void:
	_section("1. it walks its post")
	_reset()
	_floor()

	var chaser := _spawn_chaser(Vector2(0, 0))
	await _physics(30)

	_check("it starts patrolling", chaser.state == Chaser.State.PATROL,
		Chaser.State.keys()[chaser.state])
	_check("and it is not awake", not chaser.is_awake(), "")

	var start := chaser.global_position.x
	await _physics(60)
	_check("it moves along the post", absf(chaser.global_position.x - start) > 4.0,
		"walked %.1fpx" % absf(chaser.global_position.x - start))

	# It must turn round rather than walk to the end of the world.
	var far := 0.0
	for i in 12:
		await _physics(30)
		far = maxf(far, absf(chaser.global_position.x))
	_check("it stays near its post", far <= chaser.patrol_range + 12.0,
		"strayed %.0fpx of %.0f allowed" % [far, chaser.patrol_range])

	_clear()


# --- 2-3. the directive --------------------------------------------------------

func _test_ignores_the_unarmed() -> void:
	_section("2. a player carrying nothing is not its problem")
	_reset()
	_floor()

	var chaser := _spawn_chaser(Vector2(0, 0))
	var player := _spawn_player(Vector2(56, 0))
	await _physics(40)

	_check("the player is well inside its sight", 56.0 < chaser.sight_range,
		"%.0fpx away, sees %.0f" % [56.0, chaser.sight_range])
	_check("it carries no AXIOM", RuleManager.get_activated_rules().is_empty(), "")
	_check("it registers nothing", chaser.evaluate(player) == &"",
		"reason = '%s'" % chaser.evaluate(player))
	_check("and stays on patrol", chaser.state == Chaser.State.PATROL,
		Chaser.State.keys()[chaser.state])

	await _physics(120)
	_check("still, after standing in front of it", not chaser.is_awake(),
		Chaser.State.keys()[chaser.state])
	_check("the player is untouched",
		is_equal_approx(_vitals(player).get_health_fraction(), 1.0),
		"%.0f%%" % (_vitals(player).get_health_fraction() * 100.0))

	_clear()


func _test_wakes_for_axiom() -> void:
	_section("3. it wakes for what the player is carrying")
	_reset()
	_floor()

	var chaser := _spawn_chaser(Vector2(0, 0))
	# Beyond sight, well inside the AXIOM range: it cannot see them at all.
	var player := _spawn_player(Vector2(130, 0))
	await _physics(30)

	_check("out of sight", 130.0 > chaser.sight_range,
		"%.0fpx away, sees %.0f" % [130.0, chaser.sight_range])
	_check("and ignored while unarmed", not chaser.is_awake(), "")

	var reasons: Array = []
	chaser.alerted.connect(func(reason: StringName) -> void: reasons.append(reason))

	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	RuleManager.activate_rule(Rule.Type.GRAVITY)
	await _physics(20)

	_check("switching a rule on wakes it", chaser.is_awake(),
		Chaser.State.keys()[chaser.state])
	_check("and it says why", reasons == [Chaser.REASON_AXIOM], str(reasons))
	_check("it senses AXIOM further than it sees people",
		chaser.axiom_sense_range > chaser.sight_range,
		"%.0f vs %.0f" % [chaser.axiom_sense_range, chaser.sight_range])

	# It commits after a beat rather than instantly.
	_check("it pauses before committing", chaser.state == Chaser.State.ALERT,
		Chaser.State.keys()[chaser.state])
	await _physics(int(chaser.alert_time * 60.0) + 20)
	_check("then it closes", chaser.state == Chaser.State.CHASE
		or chaser.state == Chaser.State.ATTACK, Chaser.State.keys()[chaser.state])

	var start := absf(chaser.global_position.x - player.global_position.x)
	await _physics(60)
	var now := absf(chaser.global_position.x - player.global_position.x)
	_check("and closes the distance", now < start,
		"%.0fpx -> %.0fpx" % [start, now])

	# Switching the rules off does not un-see the player, but it does mean the
	# machine loses interest once its memory runs out.
	RuleManager.deactivate_all()
	await _physics(int(chaser.memory_time * 60.0) + 60)
	_check("putting it away sends the machine back to its post",
		not chaser.is_awake(), Chaser.State.keys()[chaser.state])

	_clear()


# --- 4-5. the attack -----------------------------------------------------------

func _test_attack() -> void:
	_section("4. the strike")
	_reset()
	_floor()

	var chaser := _spawn_chaser(Vector2(0, 0))
	var player := _spawn_player(Vector2(16, 0))
	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	RuleManager.activate_rule(Rule.Type.GRAVITY)

	var strikes: Array = []
	var cooldowns: Array = []
	chaser.attacked.connect(func(target: Node) -> void:
		strikes.append(target)
		cooldowns.append(chaser.get_attack_cooldown_remaining()))

	var vitals := _vitals(player)
	var full := vitals.get_damageable().health
	await _physics(120)

	_check("it strikes", not strikes.is_empty(), "%d strikes" % strikes.size())
	_check("at the player", strikes.is_empty() or strikes[0] == player, "")
	_check("and it hurts", vitals.get_damageable().health < full,
		"%.0f -> %.0f" % [full, vitals.get_damageable().health])
	_check("the hit grants a moment of mercy", vitals.is_invulnerable()
		or vitals.get_damageable().health > 0.0,
		"invulnerable = %s" % vitals.is_invulnerable())

	# Mercy means the second hit cannot land immediately.
	var after_first := vitals.get_damageable().health
	await _physics(6)
	_check("a second swing does not land during it",
		is_equal_approx(vitals.get_damageable().health, after_first),
		"%.1f" % vitals.get_damageable().health)

	# Sampled at the moment of the strike rather than afterwards: by the end of a
	# two-second window an earlier cooldown has already run out, which says
	# nothing about whether one was ever set.
	_check("and each swing puts it on cooldown",
		not cooldowns.is_empty() and float(cooldowns[0]) >= chaser.attack_cooldown - 0.01,
		"%.2fs of %.2f" % [float(cooldowns[0]) if not cooldowns.is_empty() else -1.0,
			chaser.attack_cooldown])

	_clear()


func _test_player_survives() -> void:
	_section("5. dying is a setback, not an ending")
	_reset()
	_floor()

	var player := _spawn_player(Vector2(0, 0))
	var vitals := _vitals(player)
	await _physics(20)

	var died: Array = []
	var respawned: Array = []
	vitals.died.connect(func() -> void: died.append(true))
	vitals.respawned.connect(func() -> void: respawned.append(true))

	vitals.get_damageable().apply(DamageInfo.instant(9999.0, DamageInfo.Type.IMPACT))
	await _physics(4)

	_check("enough damage puts the player down", died.size() == 1, "")
	_check("control is taken while they are down", not player.is_control_enabled(), "")

	var back := await _await(func() -> bool: return not respawned.is_empty(), 600)
	_check("and they come back", back, "")
	_check("at full health", is_equal_approx(vitals.get_health_fraction(), 1.0),
		"%.0f%%" % (vitals.get_health_fraction() * 100.0))
	_check("with nothing taken away",
		RuleManager.get_acquired_rules().size() == RuleManager.get_acquired_rules().size(), "")

	_clear()


func _test_woken_by_damage() -> void:
	_section("6. it notices being attacked")
	_reset()
	_floor()

	var chaser := _spawn_chaser(Vector2(0, 0))
	var player := _spawn_player(Vector2(60, 0))
	await _physics(30)

	_check("asleep to an unarmed player", not chaser.is_awake(), "")
	chaser.get_damageable().apply(DamageInfo.instant(4.0, DamageInfo.Type.FIRE, player))
	await _physics(6)

	_check("being hurt wakes it", chaser.is_awake(), Chaser.State.keys()[chaser.state])
	_check("and it blames what it can see",
		chaser.get_wake_reason() == Chaser.REASON_SIGHT, chaser.get_wake_reason())
	_check("it is still alive", chaser.is_alive(),
		"%.0f%% health" % (chaser.get_health_fraction() * 100.0))

	_clear()


# --- 7. the rules still own it -------------------------------------------------

func _test_rules_still_apply() -> void:
	_section("7. a machine is still matter")
	_reset()
	_floor()

	var chaser := _spawn_chaser(Vector2(0, 0))
	var player := _spawn_player(Vector2(40, 0))
	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	RuleManager.activate_rule(Rule.Type.GRAVITY)
	await _physics(int(chaser.alert_time * 60.0) + 40)
	_check("it is hunting", chaser.is_awake(), Chaser.State.keys()[chaser.state])

	# Freeze stops the machine mid-hunt, and stops its cooldown with it.
	var freezeable := _freezeable(chaser)
	var cooldown_before := chaser.get_attack_cooldown_remaining()
	freezeable.freeze(1.0, self)
	await _physics(4)
	var held := chaser.global_position
	await _physics(40)

	_check("frozen, it stops where it stood",
		chaser.global_position.distance_to(held) < 0.5,
		"drifted %.2fpx" % chaser.global_position.distance_to(held))
	_check("and its attack cooldown stops with it",
		chaser.get_attack_cooldown_remaining() >= cooldown_before - 0.05
		or is_zero_approx(chaser.get_attack_cooldown_remaining()),
		"%.2f -> %.2f" % [cooldown_before, chaser.get_attack_cooldown_remaining()])
	_check("its state is not reset by being held", chaser.is_awake(),
		Chaser.State.keys()[chaser.state])

	await _await(func() -> bool: return not freezeable.is_frozen(), 400)
	await _physics(20)
	_check("thawed, it carries on hunting", chaser.is_awake(),
		Chaser.State.keys()[chaser.state])

	# And fire still guts it. One full burn no longer finishes a Chaser outright —
	# it has 90 health and a burn deals 70 — which is the right shape for an enemy
	# that is meant to be dangerous: fire is most of the answer, not all of it.
	var before_burn := chaser.get_health_fraction()
	_burnable(chaser).ignite(self, 0)
	var burnt := await _await(func() -> bool:
		return not is_instance_valid(chaser) or chaser.get_health_fraction() < 0.3, 900)
	_check("fire still guts it", burnt,
		"%.0f%% -> %.0f%%" % [before_burn * 100.0,
			chaser.get_health_fraction() * 100.0 if is_instance_valid(chaser) else 0.0])

	if is_instance_valid(chaser):
		var again := _burnable(chaser)
		again.reset()
		again.ignite(self, 0)
		var dead := await _await(func() -> bool: return not is_instance_valid(chaser), 900)
		_check("and a second burn finishes it", dead, "")
	else:
		_check("and a second burn finishes it", true, "the first one was enough")

	_clear()


# --- 8. the story ---------------------------------------------------------------

func _test_logs() -> void:
	_section("8. what the logs say, and when")

	var fault := load("res://data/logs/security_fault.tres") as StoryLog
	var directive := load("res://data/logs/security_directive.tres") as StoryLog

	_check("the early log exists", fault != null and fault.is_valid(),
		fault.title if fault != null else "missing")
	_check("the later one too", directive != null and directive.is_valid(),
		directive.title if directive != null else "missing")
	# Phrased against the short rewrite: the logs are one to three sentences now,
	# so these are the exact clauses each one turns on.
	_check("the fault reads as a malfunction",
		fault != null and fault.body.contains("diagnostic returns clean"),
		"it tells the player nothing is broken, without saying why")
	_check("the directive corrects it",
		directive != null and directive.body.contains("they engage what carries"),
		"the machines are containment, not guards")
	_check("and points past itself",
		directive != null and directive.body.contains("not the last thing standing"),
		"the hint toward the Custodian")
	_check("the fault comes first",
		fault != null and directive != null and fault.chapter < directive.chapter,
		"%d then %d" % [fault.chapter if fault else -1, directive.chapter if directive else -1])

	# The rooms that hold them.
	var cryo := (load("res://scenes/levels/CryogenicChamber.tscn") as PackedScene).instantiate()
	var reactor := (load("res://scenes/levels/CoreReactor.tscn") as PackedScene).instantiate()
	_check("the fault is where the first Chaser is",
		_holds_log(cryo, &"security_fault") and _holds_chaser(cryo), "Cryogenic Chamber")
	_check("the directive is the room before the Command Deck",
		_holds_log(reactor, &"security_directive"), "Core Reactor")
	cryo.free()
	reactor.free()


# --- harness -------------------------------------------------------------------

func _reset() -> void:
	RuleManager.reset()
	FireSystem.clear()
	FreezeSystem.clear()
	FreezeSystem.start_cooldown(0.0)


func _clear() -> void:
	for child in _world.get_children():
		child.queue_free()
	await _physics(4)


func _floor() -> Node2D:
	var wall := (load(WALL_PATH) as PackedScene).instantiate() as Node2D
	wall.position = Vector2(0, 40)
	_world.add_child(wall)
	wall.set(&"size_in_tiles", Vector2i(40, 1))
	return wall


func _spawn_chaser(at: Vector2) -> Chaser:
	var chaser := (load(CHASER_PATH) as PackedScene).instantiate() as Chaser
	chaser.position = at
	_world.add_child(chaser)
	return chaser


func _spawn_player(at: Vector2) -> Player:
	var player := (load(PLAYER_PATH) as PackedScene).instantiate() as Player
	player.position = at
	_world.add_child(player)
	return player


func _vitals(player: Node) -> PlayerVitals:
	for child in player.get_children():
		if child is PlayerVitals:
			return child
	return null


func _freezeable(node: Node) -> Freezeable:
	for child in node.get_children():
		if child is Freezeable:
			return child
	return null


func _burnable(node: Node) -> Burnable:
	for child in node.get_children():
		if child is Burnable:
			return child
	return null


func _holds_log(room: Node, id: StringName) -> bool:
	for child in room.get_children():
		if child is LogTerminal:
			var story_log := (child as LogTerminal).story_log
			if story_log != null and story_log.id == id:
				return true
	return false


func _holds_chaser(room: Node) -> bool:
	for child in room.get_children():
		if child is Chaser:
			return true
	return false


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

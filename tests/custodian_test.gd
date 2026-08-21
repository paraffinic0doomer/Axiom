extends Node
## Behaviour test for the Custodian.
##
##     godot --headless --path . res://tests/custodian_test.tscn
##
## The thing that has to be true of this fight is not that it can be won. It is
## that it **cannot** be won the wrong way: no amount of persistence with the
## wrong rule gets through the shield, and no amount of standing back gets
## through it either. A boss that eventually falls over to whatever the player
## happens to be holding is a health bar with a costume on.
##
## So this suite spends most of its time failing on purpose.

const CUSTODIAN_PATH := "res://scenes/boss/Custodian.tscn"
const PLAYER_PATH := "res://scenes/player/Player.tscn"
const WALL_PATH := "res://scenes/environment/Wall.tscn"
const ARENA_PATH := "res://scenes/levels/CustodianChamber.tscn"

## How much faster than real time the fight is run here.
const TIME_SCALE := 8.0

var _world: Node2D
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(
		["rules", "prop", "fire", "freeze", "enemy", "player", "scene", "story", "boss"])

	# The fight is minutes long by design, and this suite clears every phase twice.
	# Engine.time_scale is the same trick the cinematic suite uses: the boss runs
	# on plain delta, so eight times the clock is eight times the fight and none of
	# the numbers change meaning.
	Engine.time_scale = TIME_SCALE

	_world = Node2D.new()
	add_child(_world)

	await _test_directive()
	await _test_wrong_rule()
	await _test_right_rule()
	await _test_phases()
	await _test_pacing()
	await _test_defeat()
	await _test_arena()

	Engine.time_scale = 1.0
	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- 1. what it is -------------------------------------------------------------

func _test_directive() -> void:
	_section("1. it has one directive")
	_reset()

	var boss := _spawn_boss()
	await _physics(6)

	_check("it starts dormant", boss.phase == Custodian.Phase.DORMANT,
		Custodian.Phase.keys()[boss.phase])
	_check("and does not start the fight itself", not boss.is_fighting(), "")
	_check("it is shielded", boss.shielded, "")
	_check("the HUD states the directive", CustodianHUD.DIRECTIVE.contains("CONTAIN AXIOM"),
		CustodianHUD.DIRECTIVE)

	# Five phases, one per rule, then everything at once.
	_check("five phases", boss.get_phase_count() == 5, "%d" % boss.get_phase_count())
	var rules: Array = []
	for phase in Custodian.PHASE_ORDER:
		if Custodian.PHASE_RULES.has(phase):
			rules.append(Custodian.PHASE_RULES[phase])
	_check("the first four are the four rules",
		rules == [Rule.Type.GRAVITY, Rule.Type.TIME, Rule.Type.FIRE, Rule.Type.FREEZE],
		str(rules))
	_check("and the last is all of them",
		Custodian.PHASE_ORDER[4] == Custodian.Phase.INSTABILITY,
		Custodian.Phase.keys()[Custodian.PHASE_ORDER[4]])

	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	RuleManager.activate_rule(Rule.Type.GRAVITY)
	boss.begin()
	await _physics(4)

	_check("engaging starts phase one", boss.phase == Custodian.Phase.GRAVITY,
		Custodian.Phase.keys()[boss.phase])
	_check("it throttles the player to one rule at a time",
		RuleManager.exclusive_activation, "the containment field")
	_check("and asks for Gravity first",
		boss.get_required_rule() == Rule.Type.GRAVITY,
		Rule.name_of(boss.get_required_rule() as Rule.Type))

	_clear()


# --- 2. the wrong answer --------------------------------------------------------

func _test_wrong_rule() -> void:
	_section("2. the wrong rule gets nowhere, for as long as you like")
	_reset()

	var boss := _spawn_boss()
	_engage(boss)
	await _physics(4)

	var receiver := RuleReceiver.find_on(boss)
	var health := boss.get_phase_fraction()

	# Phase one wants Gravity. Give it everything else, for a long time.
	receiver.apply_rule(Rule.Type.TIME, self)
	receiver.apply_rule(Rule.Type.FIRE, self)
	receiver.apply_rule(Rule.Type.FREEZE, self)
	await _physics(240)

	_check("three wrong rules for four seconds do not break it", boss.shielded, "")
	_check("the shield does not even start to give",
		boss.get_break_progress() < 0.05,
		"%.0f%%" % (boss.get_break_progress() * 100.0))
	_check("and it takes no damage at all",
		is_equal_approx(boss.get_phase_fraction(), health),
		"%.2f" % boss.get_phase_fraction())

	# Damage aimed at it directly is refused too, whatever kind it is.
	var damageable := _damageable_of(boss)
	damageable.apply(DamageInfo.instant(500.0, DamageInfo.Type.EXPLOSION))
	damageable.apply(DamageInfo.instant(500.0, DamageInfo.Type.FIRE))
	await _physics(4)
	_check("a shielded Custodian cannot be damaged by force",
		is_equal_approx(boss.get_phase_fraction(), health),
		"%.2f" % boss.get_phase_fraction())

	receiver.clear_all()
	_clear()


# --- 3. the right answer --------------------------------------------------------

func _test_right_rule() -> void:
	_section("3. the right rule opens it")
	_reset()

	var boss := _spawn_boss()
	_engage(boss)
	await _physics(4)

	var receiver := RuleReceiver.find_on(boss)
	var broken: Array = []
	boss.shield_broken.connect(func(rule: int) -> void: broken.append(rule))

	# Sampled part-way into the break window. The window is two seconds and this
	# suite runs at eight times speed, so "part-way" is a handful of frames.
	var window := int(boss.break_seconds * 60.0 / TIME_SCALE)
	receiver.apply_rule(Rule.Type.GRAVITY, self)
	await _physics(maxi(window / 3, 2))
	_check("holding it starts to tell", boss.get_break_progress() > 0.0,
		"%.0f%%" % (boss.get_break_progress() * 100.0))

	var opened := await _await(func() -> bool: return not boss.shielded, 400)
	_check("and eventually the shield gives", opened, "")
	_check("it says which rule did it", broken == [Rule.Type.GRAVITY], str(broken))
	_check("it takes about the authored time",
		boss.break_seconds >= 1.0 and boss.break_seconds <= 3.0,
		"%.1fs" % boss.break_seconds)

	# Open, and exposure is what hurts it.
	var before := boss.get_phase_fraction()
	await _physics(60)
	_check("exposure burns it while it is open",
		boss.get_phase_fraction() < before,
		"%.2f -> %.2f" % [before, boss.get_phase_fraction()])

	# Letting go closes it again.
	receiver.clear_all()
	receiver.remove_rule(Rule.Type.GRAVITY)
	var closed := await _await(func() -> bool: return boss.shielded, 600)
	_check("the shield comes back", closed, "")

	var after_close := boss.get_phase_fraction()
	await _physics(60)
	_check("and it stops taking damage",
		is_equal_approx(boss.get_phase_fraction(), after_close),
		"%.2f" % boss.get_phase_fraction())

	# Contact lost for a moment must not throw away the whole attempt.
	receiver.apply_rule(Rule.Type.GRAVITY, self)
	await _physics(maxi(window / 2, 2))
	var progress := boss.get_break_progress()
	receiver.remove_rule(Rule.Type.GRAVITY)
	await _physics(2)
	_check("a moment's slip does not reset the attempt",
		boss.get_break_progress() > progress * 0.5,
		"%.2f -> %.2f" % [progress, boss.get_break_progress()])

	_clear()


# --- 4. through the phases -------------------------------------------------------

func _test_phases() -> void:
	_section("4. it changes what it asks for")
	_reset()

	var boss := _spawn_boss()
	_engage(boss)
	await _physics(4)

	var seen: Array = []
	boss.phase_changed.connect(func(_from: int, to: int) -> void: seen.append(to))

	var expected := [Rule.Type.GRAVITY, Rule.Type.TIME, Rule.Type.FIRE, Rule.Type.FREEZE]
	for index in expected.size():
		var rule: int = expected[index]
		_check("phase %d asks for %s" % [index + 1, Rule.name_of(rule as Rule.Type)],
			boss.get_required_rule() == rule,
			Rule.name_of(boss.get_required_rule() as Rule.Type))

		var emptied := await _empty_phase(boss, rule)
		_check("phase %d can be cleared with it" % [index + 1], emptied, "")

		# Between phases it is open, silent and harmless — including after the
		# fourth, which is what lets the unstable phase begin.
		_check("it reconfigures after phase %d" % (index + 1),
			boss.phase == Custodian.Phase.RECONFIGURE,
			Custodian.Phase.keys()[boss.phase])
		await _await(func() -> bool:
			return boss.phase != Custodian.Phase.RECONFIGURE, 600)

	_check("the last phase is the unstable one",
		boss.phase == Custodian.Phase.INSTABILITY,
		Custodian.Phase.keys()[boss.phase])

	# And that one moves the goalposts.
	var first := boss.get_required_rule()
	var changed := await _await(func() -> bool:
		return boss.get_required_rule() != first, 900)
	_check("which changes what it asks for", changed,
		"%s -> %s" % [Rule.name_of(first as Rule.Type),
			Rule.name_of(boss.get_required_rule() as Rule.Type)])

	_clear()


# --- 5. pacing --------------------------------------------------------------------

func _test_pacing() -> void:
	_section("5. it is a fight, not a wall")
	_reset()

	var boss := _spawn_boss()
	await _physics(4)

	# Five phases, each needing a break and then a window of exposure. The
	# arithmetic is the design: a phase is a handful of cycles, not a marathon.
	var per_cycle := boss.break_seconds + boss.vulnerable_seconds
	var damage_per_cycle := boss.exposure_damage * boss.vulnerable_seconds
	var cycles := boss.phase_health / maxf(damage_per_cycle, 0.001)
	var fight := (per_cycle * cycles + boss.reconfigure_seconds) * float(boss.get_phase_count())

	_check("a phase is a handful of cycles, not dozens", cycles <= 6.0,
		"%.1f cycles per phase" % cycles)

	# This is the **floor**: perfect play, no travel, no dodging, no mistakes and
	# never once carrying the wrong rule. Real play adds the approach, the
	# attacks and the reading, which is where the briefed five to eight minutes
	# comes from. What a test can honestly assert is the floor, and that the floor
	# is not made of health.
	# The floor came down deliberately. At two minutes of *flawless* play the
	# real fight ran long enough that losing it meant redoing something close to
	# ten minutes, and a boss you have to re-learn from the top is a boss people
	# quit. Ninety seconds of perfect holding still puts an ordinary attempt in
	# the briefed five-to-eight-minute band once the approach, the dodging and
	# the wrong-rule attempts are added.
	_check("the mechanical floor is minutes, not seconds",
		fight >= 80.0 and fight <= 300.0,
		"%.0fs of pure holding" % fight)
	_check("no phase is a sponge",
		boss.phase_health / maxf(boss.exposure_damage, 0.001) <= 25.0,
		"%.0fs of contact per phase" % (boss.phase_health / boss.exposure_damage))

	# Nothing hits without warning.
	_check("attacks are telegraphed", boss.telegraph_seconds >= 0.4,
		"%.2fs of warning" % boss.telegraph_seconds)
	_check("and they are not constant",
		boss.attack_interval.x >= 2.0, "%.1f-%.1fs apart" % [
			boss.attack_interval.x, boss.attack_interval.y])
	_check("being held still is brief", boss.hold_seconds <= 1.0,
		"%.1fs" % boss.hold_seconds)

	_clear()


# --- 6. the ending -----------------------------------------------------------------

func _test_defeat() -> void:
	_section("6. what happens when it stops")
	_reset()

	var boss := _spawn_boss()
	_engage(boss)
	await _physics(4)

	var was_exclusive := RuleManager.exclusive_activation
	_check("the throttle is on during the fight", was_exclusive, "")

	var defeats: Array = []
	boss.defeated.connect(func() -> void: defeats.append(true))

	# Clear every phase.
	for phase in Custodian.PHASE_ORDER:
		if boss.phase == Custodian.Phase.DEFEATED:
			break
		await _empty_phase(boss, boss.get_required_rule())
		await _await(func() -> bool:
			return boss.phase != Custodian.Phase.RECONFIGURE, 600)

	_check("it can be defeated", defeats.size() == 1, "%d" % defeats.size())
	_check("it stops", boss.phase == Custodian.Phase.DEFEATED,
		Custodian.Phase.keys()[boss.phase])
	_check("and stops attacking", not boss.is_fighting(), "")
	_check("the story records it", StoryState.boss_defeated, "")
	_check("and the throttle lifts", not RuleManager.exclusive_activation,
		"the player carries everything again")

	# The sequence itself: order, silence, and a length that is a beat.
	_check("the defeat sequence is a beat, not a cutscene",
		CustodianDefeat.get_nominal_duration() <= 20.0,
		"%.1fs" % CustodianDefeat.get_nominal_duration())
	_check("it destabilises, then goes quiet, then speaks",
		CustodianDefeat.BEAT_ORDER[0] == &"destabilise"
		and CustodianDefeat.BEAT_ORDER[1] == &"silence"
		and CustodianDefeat.BEAT_ORDER[2] == &"directive",
		str(CustodianDefeat.BEAT_ORDER))
	_check("and ends by opening the way out",
		CustodianDefeat.BEAT_ORDER[CustodianDefeat.BEAT_ORDER.size() - 1] == &"opening", "")

	_clear()


# --- 7. the room -------------------------------------------------------------------

func _test_arena() -> void:
	_section("7. the chamber")
	_reset()

	var room := (load(ARENA_PATH) as PackedScene).instantiate()
	_world.add_child(room)
	await _physics(8)

	var arena := room.get_node_or_null(^"Arena") as CustodianArena
	var boss := room.get_node_or_null(^"Custodian") as Custodian

	_check("the chamber holds a Custodian", boss != null, "")
	_check("and an arena to run it", arena != null, "")
	if arena == null or boss == null:
		room.queue_free()
		return

	_check("the fight does not start on its own", not arena.is_started(),
		"the player is allowed to look at it first")
	_check("the boss is dormant until then", boss.phase == Custodian.Phase.DORMANT,
		Custodian.Phase.keys()[boss.phase])

	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	RuleManager.activate_rule(Rule.Type.GRAVITY)
	_check("crossing the floor starts it", arena.start(), "")
	await _physics(6)

	_check("the boss engages", boss.is_fighting(), Custodian.Phase.keys()[boss.phase])
	_check("and the readout appears",
		arena.get_hud() != null and arena.get_hud().is_showing(), "")
	_check("there is a way out of the chamber",
		_has_doorway(room), "back to the command deck")

	room.queue_free()
	await _physics(4)


# --- harness --------------------------------------------------------------------------

func _reset() -> void:
	RuleManager.reset()
	StoryState.reset()
	FireSystem.clear()
	FreezeSystem.clear()
	RuleManager.exclusive_activation = false


func _clear() -> void:
	for child in _world.get_children():
		child.queue_free()
	RuleManager.exclusive_activation = false
	await _physics(4)


func _spawn_boss() -> Custodian:
	var floor_body := (load(WALL_PATH) as PackedScene).instantiate() as Node2D
	floor_body.position = Vector2(0, 60)
	_world.add_child(floor_body)
	floor_body.set(&"size_in_tiles", Vector2i(40, 1))

	var boss := (load(CUSTODIAN_PATH) as PackedScene).instantiate() as Custodian
	boss.position = Vector2(0, 0)
	_world.add_child(boss)
	return boss


func _engage(boss: Custodian) -> void:
	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	RuleManager.acquire_rule(Rule.Type.TIME)
	RuleManager.acquire_rule(Rule.Type.FIRE)
	RuleManager.acquire_rule(Rule.Type.FREEZE)
	RuleManager.activate_rule(Rule.Type.GRAVITY)
	boss.begin()


## Holds the required rule on the boss until the phase empties. This is the
## player's whole job, done by a machine.
func _empty_phase(boss: Custodian, rule: int) -> bool:
	var receiver := RuleReceiver.find_on(boss)
	if receiver == null or rule < 0:
		return false

	var target_phase := boss.phase
	for frame in 3000:
		# Re-applied every frame because the boss clears membership when the
		# shield closes, exactly as losing contact would.
		if not receiver.has_rule(rule as Rule.Type):
			receiver.apply_rule(rule as Rule.Type, self)
		await get_tree().physics_frame

		if boss.phase != target_phase:
			receiver.remove_rule(rule as Rule.Type)
			return true

		# The unstable phase changes what it wants mid-cycle.
		if boss.get_required_rule() != rule:
			receiver.remove_rule(rule as Rule.Type)
			rule = boss.get_required_rule()

	return false


func _damageable_of(node: Node) -> Damageable:
	for child in node.get_children():
		if child is Damageable:
			return child
	return null


func _has_doorway(room: Node) -> bool:
	for child in room.get_children():
		if child is Doorway:
			return true
	return false


func _physics(frames: int) -> void:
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
	print("   %s %-54s %s" % ["ok  " if ok else "FAIL", what, detail])

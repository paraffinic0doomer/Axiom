class_name Custodian
extends CharacterBody2D
## The last thing between the cargo and the outside.
##
## It is not evil and it is not malfunctioning. Its directive is one line —
## **CONTAIN AXIOM** — and by the time Major X reaches this room he is carrying
## four articles of it toward an exit. To the Custodian that is not a person
## escaping. It is a breach, and it has never had one.
##
## ## How it is fought
##
## The Custodian is armoured against AXIOM, and AXIOM is the only thing that
## hurts it. Both are true, and the fight is the space between them:
##
##     each phase it shields itself with one rule
##     that same rule, and only that one, breaks the shield
##     while the shield is down, being exposed to AXIOM burns it
##
## So every phase is a question — *which rule is it using?* — and the answer is
## the one thing the player must do. There is no damage race: with the wrong rule
## carried, the fight cannot be won at all, no matter how long it lasts. That is
## deliberate. A boss that can be beaten by persistence teaches nothing, and this
## one is the exam for four rooms of teaching.
##
## Its containment field throttles the player to one rule at a time
## ([member RuleManager.exclusive_activation]), which is what turns "carry
## everything" into "choose". The choice is the fight.
##
## ## Phases
##
##     1  GRAVITY       it anchors itself; strip the weight and the anchor fails
##     2  TIME          it runs fast; slow it and the shield falls out of step
##     3  FIRE          it runs hot; set it alight and the shield burns off
##     4  FREEZE        it runs cold; hold it still and the shield cracks
##     5  INSTABILITY   all four, cycling, faster
##
## Five phases of roughly a minute and a quarter: five to eight minutes if the
## player reads it, and unwinnable rather than long if they do not.

signal phase_changed(previous: Phase, current: Phase)
signal shield_broken(rule: Rule.Type)
signal shield_restored(rule: Rule.Type)
signal attack_telegraphed(at: Vector2)
signal attacked(at: Vector2)
signal defeated()
## Emitted every time the boss's total health changes, for the HUD.
signal health_changed(fraction: float, phase_fraction: float)

enum Phase {
	DORMANT,      ## Waiting. It does not start the fight.
	GRAVITY,
	TIME,
	FIRE,
	FREEZE,
	INSTABILITY,
	RECONFIGURE,  ## Between phases: open, silent, and briefly harmless.
	DEFEATED,
}

## Which rule shields it in each phase. INSTABILITY cycles through all four.
const PHASE_RULES := {
	Phase.GRAVITY: Rule.Type.GRAVITY,
	Phase.TIME: Rule.Type.TIME,
	Phase.FIRE: Rule.Type.FIRE,
	Phase.FREEZE: Rule.Type.FREEZE,
}

const PHASE_ORDER: Array[Phase] = [
	Phase.GRAVITY, Phase.TIME, Phase.FIRE, Phase.FREEZE, Phase.INSTABILITY,
]

@export_group("Fight")
## Health per phase. Five phases; the total is never shown as one number because
## the player is not meant to be counting it.
##
## The numbers below are tuned so that a phase is **five** break-and-hold cycles:
## enough that clearing one feels earned, few enough that the fifth is not the
## same as the first. Everything else follows — exposure damage times the open
## window is one cycle's worth, and five of those is a phase.
@export var phase_health: float = 240.0
## Seconds of the right rule held on it before the shield gives.
@export var break_seconds: float = 1.5
## How long the shield stays down once broken.
@export var vulnerable_seconds: float = 5.0
## Damage per second, per rule acting on it, while the shield is down.
@export var exposure_damage: float = 20.0
## The pause between phases: open, harmless, and long enough to read.
@export var reconfigure_seconds: float = 2.5

@export_group("Movement")
## It hovers rather than walks. Nothing about it is a person.
@export var hover_speed: float = 26.0
@export var hover_range: float = 96.0
@export var hover_bob: float = 6.0
@export var hover_bob_hz: float = 0.5

@export_group("Attacks")
@export var attack_interval: Vector2 = Vector2(3.2, 4.6)
## Seconds between the marker appearing and the strike landing.
@export var telegraph_seconds: float = 0.75
@export var attack_radius: float = 34.0
@export var attack_damage: float = 10.0
@export var attack_knockback: float = 180.0
## Seconds the player is held by a Freeze-phase strike. Short: being unable to
## act is the least interesting thing that can happen to a player.
@export var hold_seconds: float = 0.7

@export_group("Scenes")
@export var shockwave_scene: PackedScene
@export var gravity_field_scene: PackedScene
@export var time_field_scene: PackedScene
@export var fire_field_scene: PackedScene
@export var freeze_field_scene: PackedScene
@export var break_effect: PackedScene
@export var hit_effect: PackedScene

var phase: Phase = Phase.DORMANT
var shielded: bool = true

var _receiver: RuleReceiver = null
var _damageable: Damageable = null
var _body: Node2D = null

var _home: Vector2 = Vector2.ZERO
var _time: float = 0.0
var _drift: int = 1

var _phase_index: int = -1
var _phase_left: float = 0.0
var _break_progress: float = 0.0
var _vulnerable_left: float = 0.0
var _reconfigure_left: float = 0.0
var _attack_left: float = 0.0
var _cycle_left: float = 0.0
var _instability_rule: Rule.Type = Rule.Type.GRAVITY
var _exclusive_before: bool = false
var _started: bool = false


func _ready() -> void:
	add_to_group(&"boss")
	_receiver = RuleReceiver.ensure_on(self)
	_damageable = _find_component(&"Damageable") as Damageable
	_body = get_node_or_null(^"Body") as Node2D
	_home = global_position

	if _damageable != null:
		_damageable.max_health = phase_health
		_damageable.health = phase_health
		_damageable.died.connect(_on_phase_emptied)


func _physics_process(delta: float) -> void:
	_time += delta

	if phase == Phase.DORMANT or phase == Phase.DEFEATED:
		_hover(delta, false)
		return

	# Its own clock is not scaled. A containment system the player could simply
	# freeze for the whole fight is not a fight, and the rules are meant to be
	# the key rather than the win condition.
	if phase == Phase.RECONFIGURE:
		_reconfigure_left -= delta
		_hover(delta, false)
		if _reconfigure_left <= 0.0:
			_advance_phase()
		return

	# Held still, it stops moving and stops swinging — but its shield timer keeps
	# running, so freezing it is a breather rather than a way to stall the fight
	# forever. Before this, Freeze was the one rule that visibly did nothing to
	# the thing the whole game had been teaching the player to use rules on.
	if _receiver != null and _receiver.is_frozen():
		velocity = Vector2.ZERO
		_update_shield(delta)
		return

	_hover(delta, true)
	_update_shield(delta)
	_update_attacks(delta)

	if phase == Phase.INSTABILITY:
		_cycle_left -= delta
		if _cycle_left <= 0.0:
			_cycle_instability()


# --- the fight ------------------------------------------------------------------

## Starts it. Called by the arena when the player commits, not on sight — the
## player is allowed to stand in the doorway and look at it first.
func begin() -> bool:
	if _started or phase == Phase.DEFEATED:
		return false

	_started = true
	_exclusive_before = RuleManager.exclusive_activation

	# The containment field. From here the player carries one rule at a time, and
	# choosing which is the fight.
	RuleManager.exclusive_activation = true
	_throttle_to_one_rule()

	_phase_index = -1
	_advance_phase()
	DebugLog.info("boss", "Custodian engaged")
	return true


func is_fighting() -> bool:
	return _started and phase != Phase.DEFEATED and phase != Phase.DORMANT


func is_vulnerable() -> bool:
	return not shielded and phase != Phase.RECONFIGURE and phase != Phase.DEFEATED


## The rule that breaks the shield right now, or -1 when it cannot be broken.
func get_required_rule() -> int:
	if phase == Phase.INSTABILITY:
		return _instability_rule
	return PHASE_RULES.get(phase, -1)


func get_phase_number() -> int:
	return _phase_index + 1


func get_phase_count() -> int:
	return PHASE_ORDER.size()


## 0..1 across the whole fight, counting finished phases and the current one.
func get_health_fraction() -> float:
	if phase == Phase.DEFEATED:
		return 0.0
	var finished := maxi(_phase_index, 0)
	var remaining := float(PHASE_ORDER.size() - finished) - (1.0 - get_phase_fraction())
	return clampf(remaining / float(PHASE_ORDER.size()), 0.0, 1.0)


func get_phase_fraction() -> float:
	if _damageable == null:
		return 1.0
	return _damageable.get_health_fraction()


## 0..1 toward the shield giving way. What the HUD shows filling.
func get_break_progress() -> float:
	return clampf(_break_progress / maxf(break_seconds, 0.001), 0.0, 1.0)


func get_vulnerable_remaining() -> float:
	return maxf(_vulnerable_left, 0.0)


# --- shield ----------------------------------------------------------------------

## The shield gives to one rule and ignores the rest.
##
## Checked through the receiver, so it does not matter how the rule arrives — a
## carried field, a targeted freeze, a canister's fire. What matters is that the
## right law is acting on it.
func _update_shield(delta: float) -> void:
	if not shielded:
		_vulnerable_left -= delta
		_burn_while_exposed(delta)
		if _vulnerable_left <= 0.0:
			_restore_shield()
		return

	var required := get_required_rule()
	if required >= 0 and _receiver.has_rule(required as Rule.Type):
		_break_progress += delta
		if _break_progress >= break_seconds:
			_break_shield()
	else:
		# Bleeds back rather than resetting: a player who loses contact for a
		# moment has not lost the whole attempt.
		_break_progress = maxf(_break_progress - delta * 0.6, 0.0)


func _break_shield() -> void:
	shielded = false
	_break_progress = 0.0
	_vulnerable_left = vulnerable_seconds

	if _damageable != null:
		_damageable.resistances = {}

	_spawn(break_effect, global_position)
	_shake(0.4)
	shield_broken.emit(get_required_rule())
	DebugLog.info("boss", "Shield broken by %s" % Rule.name_of(get_required_rule() as Rule.Type))


func _restore_shield() -> void:
	shielded = true
	_vulnerable_left = 0.0
	_armour()
	shield_restored.emit(get_required_rule())


## While the shield is down, being in contact with AXIOM burns it. Every rule
## acting on it counts, so a player who has broken through with one rule is
## rewarded for staying rather than for switching.
func _burn_while_exposed(delta: float) -> void:
	if _damageable == null:
		return

	var rules := _receiver.get_active_rules().size()
	if rules <= 0:
		return

	_damageable.apply(DamageInfo.instant(
		exposure_damage * float(rules) * delta, DamageInfo.Type.GENERIC, self))
	health_changed.emit(get_health_fraction(), get_phase_fraction())


## Immune to everything while shielded. Data rather than a flag, so anything that
## damages goes through the same door and finds it shut.
func _armour() -> void:
	if _damageable == null:
		return
	_damageable.resistances = {
		int(DamageInfo.Type.GENERIC): 1.0,
		int(DamageInfo.Type.FIRE): 1.0,
		int(DamageInfo.Type.EXPLOSION): 1.0,
		int(DamageInfo.Type.IMPACT): 1.0,
	}


# --- phases ----------------------------------------------------------------------

func _advance_phase() -> void:
	_phase_index += 1

	if _phase_index >= PHASE_ORDER.size():
		_die()
		return

	var previous := phase
	phase = PHASE_ORDER[_phase_index]
	shielded = true
	_break_progress = 0.0
	_vulnerable_left = 0.0
	_attack_left = randf_range(attack_interval.x, attack_interval.y)
	_armour()

	if phase == Phase.INSTABILITY:
		_instability_rule = Rule.Type.GRAVITY
		_cycle_left = 6.0

	if _damageable != null:
		# Revived rather than refilled: the phase that just ended took it to zero,
		# and a boss that is quietly still dead ignores the whole next phase.
		_damageable.revive(phase_health)

	phase_changed.emit(previous, phase)
	health_changed.emit(get_health_fraction(), get_phase_fraction())
	DebugLog.info("boss", "Phase %d: %s" % [get_phase_number(), Phase.keys()[phase]])


## The last phase changes its mind. Nothing else in the fight moves the goalposts,
## so this reads as the thing coming apart rather than as the rules changing.
func _cycle_instability() -> void:
	var rules := Rule.all()
	var next: int = rules[randi() % rules.size()]
	while next == _instability_rule and rules.size() > 1:
		next = rules[randi() % rules.size()]

	_instability_rule = next as Rule.Type
	_cycle_left = 6.0
	_break_progress = 0.0
	shield_restored.emit(_instability_rule)
	DebugLog.debug("boss", "Instability -> %s" % Rule.name_of(_instability_rule))


func _on_phase_emptied(_info: DamageInfo) -> void:
	if phase == Phase.DEFEATED:
		return

	if _phase_index + 1 >= PHASE_ORDER.size():
		_die()
		return

	phase = Phase.RECONFIGURE
	shielded = true
	_reconfigure_left = reconfigure_seconds
	_armour()
	_spawn(break_effect, global_position)
	_shake(0.5)
	phase_changed.emit(PHASE_ORDER[_phase_index], phase)


func _die() -> void:
	phase = Phase.DEFEATED
	shielded = false
	velocity = Vector2.ZERO

	# The throttle lifts with it.
	RuleManager.exclusive_activation = _exclusive_before

	StoryState.set_boss_defeated(true)
	DebugLog.info("boss", "Custodian defeated")
	defeated.emit()


# --- attacks ----------------------------------------------------------------------

func _update_attacks(delta: float) -> void:
	_attack_left -= delta
	if _attack_left > 0.0:
		return

	_attack_left = randf_range(attack_interval.x, attack_interval.y)
	if phase == Phase.INSTABILITY:
		# Faster, because it is losing its grip and not because it is angry.
		_attack_left *= 0.7

	_strike.call_deferred()


## Telegraph, then land. The marker is the fight's promise to the player: nothing
## here hits without warning, so being hit is always a decision they made.
func _strike() -> void:
	var target := _find_player()
	if target == null:
		return

	var at := target.global_position
	attack_telegraphed.emit(at)
	_spawn(hit_effect, at)

	await get_tree().create_timer(telegraph_seconds).timeout
	if phase == Phase.DEFEATED or not is_inside_tree():
		return

	_resolve_strike(at)
	attacked.emit(at)


func _resolve_strike(at: Vector2) -> void:
	var rule := get_required_rule()

	# The blast, which is the damage. Everything else is what the phase means.
	if shockwave_scene != null and get_parent() != null:
		var wave := shockwave_scene.instantiate() as Explosion
		if wave != null:
			wave.radius = attack_radius
			wave.damage = attack_damage
			wave.knockback = attack_knockback
			wave.ignite_radius = 0.0 if rule != Rule.Type.FIRE else attack_radius * 0.6
			wave.shake = 0.25
			get_parent().add_child(wave)
			wave.global_position = at
			wave.detonate()

	# And the phase's own signature, left behind for a couple of seconds.
	var field_scene := _field_for(rule)
	if field_scene != null and get_parent() != null:
		var field := field_scene.instantiate() as RuleBase
		if field != null:
			field.active_on_ready = true
			field.radius_override = attack_radius
			get_parent().add_child(field)
			field.global_position = at
			_free_after(field, 2.0)

	if rule == Rule.Type.FREEZE:
		_hold_player(at)


## The Freeze phase holds the player where they stand. Brief, and only inside the
## strike, so it is a punishment for being caught rather than for being present.
func _hold_player(at: Vector2) -> void:
	var target := _find_player()
	if target == null or target.global_position.distance_to(at) > attack_radius:
		return

	for child in target.get_children():
		if child is Freezeable:
			(child as Freezeable).freeze(hold_seconds, self)
			return


func _field_for(rule: int) -> PackedScene:
	match rule:
		Rule.Type.GRAVITY:
			return gravity_field_scene
		Rule.Type.TIME:
			return time_field_scene
		Rule.Type.FIRE:
			return fire_field_scene
		Rule.Type.FREEZE:
			return freeze_field_scene
		_:
			return null


# --- movement ----------------------------------------------------------------------

## It hovers along its arc and bobs. It does not chase: a boss that walks at the
## player turns a puzzle into a footrace, and the player has to be able to choose
## when to close.
func _hover(delta: float, active: bool) -> void:
	var offset := global_position.x - _home.x
	if absf(offset) >= hover_range:
		_drift = -signi(int(signf(offset)))

	var speed := hover_speed if active else hover_speed * 0.35
	velocity.x = move_toward(velocity.x, float(_drift) * speed, 220.0 * delta)
	velocity.y = 0.0
	move_and_slide()

	if is_on_wall():
		_drift = -_drift

	global_position.y = _home.y + sin(_time * TAU * hover_bob_hz) * hover_bob


# --- helpers ------------------------------------------------------------------------

## Leaves the player with exactly one rule switched on when the throttle closes.
func _throttle_to_one_rule() -> void:
	var active := RuleManager.get_activated_rules()

	# Never empty-handed. A player who walks in with everything switched off would
	# otherwise be throttled from nothing to nothing and have to guess that the
	# number keys exist; leaving one rule on makes the HUD's "CARRYING" line say
	# something they can compare against what the boss is asking for.
	if active.is_empty():
		var owned := RuleManager.get_acquired_rules()
		if not owned.is_empty():
			RuleManager.activate_rule(owned[0])
		return

	for index in range(1, active.size()):
		RuleManager.deactivate_rule(active[index])


func _find_player() -> Node2D:
	for node in get_tree().get_nodes_in_group(&"player"):
		var body := node as Node2D
		if body != null:
			return body
	return null


func _spawn(scene: PackedScene, at: Vector2) -> Node2D:
	if scene == null or get_parent() == null:
		return null
	var effect := scene.instantiate() as Node2D
	get_parent().add_child(effect)
	effect.global_position = at
	return effect


func _free_after(node: Node, seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	if is_instance_valid(node):
		node.queue_free()


func _shake(amount: float) -> void:
	var camera := get_viewport().get_camera_2d()
	if camera != null and camera.has_method(&"shake"):
		camera.shake(amount)


func _find_component(type_name: StringName) -> Node:
	for child in get_children():
		if child.get_script() != null and child.get_script().get_global_name() == type_name:
			return child
	return null

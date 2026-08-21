class_name Chaser
extends CharacterBody2D
## ECLIPSE-09's security, doing its job.
##
## The player will read it as a machine that has gone wrong, and for most of the
## game nothing contradicts that. It is wrong in a more specific way: a Chaser is
## not hunting an intruder. It is **containment**, and what it is trying to keep
## aboard is the thing the player is carrying.
##
## That is stated mechanically long before any log says it, and it is the reason
## this class has a state machine rather than a walk cycle:
##
##     a player carrying nothing        is patrolled past and ignored
##     a player carrying an active rule is sensed from twice as far away
##
## A player crossing the Crew Quarters is furniture. The same player, one room
## later, holding Gravity, is a breach. Nobody has to explain that.
##
## What is *not* in this file remains as it was: health belongs to [Damageable],
## combustion to [Burnable], being held to [Freezeable], and every timer here runs
## on [method RuleReceiver.scaled_delta] — so a frozen Chaser stops mid-swing and
## its attack cooldown stops with it, which is what the Freeze phase promised and
## could not yet demonstrate.

signal state_changed(previous: State, current: State)
signal alerted(reason: StringName)
signal attacked(target: Node)
signal died()

enum State {
	DORMANT,   ## Powered down. Nothing has tripped it.
	PATROL,    ## Walking its post.
	ALERT,     ## Something registered. A beat before committing.
	CHASE,     ## Closing.
	ATTACK,    ## Winding up and striking.
	RECOVER,   ## Open, briefly, after a strike.
	DISABLED,  ## Destroyed.
}

## Why it woke. Carried on [signal alerted] so a HUD, a log or a test can tell
## "it saw you" from "it felt what you are carrying".
const REASON_SIGHT := &"sight"
const REASON_AXIOM := &"axiom"

@export_group("Movement")
@export var patrol_speed: float = 16.0
@export var chase_speed: float = 48.0
@export var acceleration: float = 300.0
@export var gravity: float = 900.0
@export var max_fall_speed: float = 400.0
## How far either side of its post it patrols. Zero stands still.
@export var patrol_range: float = 40.0
@export var patrol_pause: float = 0.8

@export_group("Senses")
## How far it can see a person.
@export var sight_range: float = 88.0
## Vertical tolerance, so it does not react to someone on another deck.
@export var sight_height: float = 40.0
## How far it senses AXIOM. Deliberately much further than it can see: it is
## better at noticing the cargo than at noticing people.
@export var axiom_sense_range: float = 168.0
## Seconds it keeps hunting after losing track.
@export var memory_time: float = 2.5
## The beat between registering something and committing to it.
@export var alert_time: float = 0.45

@export_group("Directive")
## While true it ignores anyone carrying nothing, and wakes for AXIOM.
##
## The story, as a switch. Turning it off produces an ordinary hostile robot that
## attacks whoever it sees — which is exactly what the player is meant to think
## they have been fighting.
@export var wakes_for_axiom: bool = true
## Whether it will strike someone carrying nothing once it is already awake. It
## has no quarrel with people, but it will not be stood in front of.
@export var attacks_unarmed: bool = true

@export_group("Attack")
@export var attack_range: float = 20.0
@export var attack_windup: float = 0.32
@export var attack_recovery: float = 0.45
@export var attack_cooldown: float = 1.1
@export var attack_damage: float = 12.0
@export var attack_knockback: float = 210.0

@export_group("Presentation")
@export var death_effect: PackedScene
@export var attack_effect: PackedScene
@export var rule_hit_damage: float = 8.0

var state: State = State.DORMANT
var facing: int = 1

var _receiver: RuleReceiver = null
var _damageable: Damageable = null
var _sprite: Sprite2D = null

var _home: Vector2 = Vector2.ZERO
var _patrol_direction: int = 1
var _patrol_pause_left: float = 0.0

var _state_time: float = 0.0
var _memory_left: float = 0.0
var _cooldown_left: float = 0.0
var _struck: bool = false
var _target: Node2D = null
var _wake_reason: StringName = REASON_SIGHT


func _ready() -> void:
	add_to_group(&"enemy")
	_receiver = RuleReceiver.ensure_on(self)
	_damageable = _find_component(&"Damageable") as Damageable
	_sprite = get_node_or_null(^"Sprite") as Sprite2D
	_home = global_position

	if _damageable != null:
		_damageable.died.connect(_on_died)
		_damageable.damaged.connect(_on_damaged)

	_set_state(State.PATROL if patrol_range > 0.0 else State.DORMANT)


func _physics_process(delta: float) -> void:
	# One scaled step for everything it decides: a Chaser inside a Time field
	# thinks, walks and recovers slowly, and a frozen one does none of the three.
	var step := _receiver.scaled_delta(delta) if _receiver != null else delta

	if state != State.DISABLED:
		_state_time += step
		_cooldown_left = maxf(_cooldown_left - step, 0.0)
		_memory_left = maxf(_memory_left - step, 0.0)
		_think(step)

	_move(delta, step)


# --- queries ------------------------------------------------------------------

func is_alive() -> bool:
	return state != State.DISABLED and (_damageable == null or _damageable.is_alive())


## Awake means it has registered something. Patrolling is not awake.
func is_awake() -> bool:
	return state == State.ALERT or state == State.CHASE \
		or state == State.ATTACK or state == State.RECOVER


func is_attacking() -> bool:
	return state == State.ATTACK


func get_rule_receiver() -> RuleReceiver:
	return _receiver


func get_damageable() -> Damageable:
	return _damageable


func get_health_fraction() -> float:
	return _damageable.get_health_fraction() if _damageable != null else 1.0


func get_target() -> Node2D:
	return _target if is_instance_valid(_target) else null


## Why it is awake, or the last reason it woke.
func get_wake_reason() -> StringName:
	return _wake_reason


func get_attack_cooldown_remaining() -> float:
	return _cooldown_left


## Called by the player's targeted-rule weapon after the rule takes hold.
## The rule still owns its physical effect; this small impact makes every
## successful hit readable in the Chaser's health bar and hit flash.
func receive_rule_attack(rule: Rule.Type, source: Node = null) -> bool:
	if _damageable == null or not _damageable.is_alive():
		return false
	var damage := rule_hit_damage
	if rule == Rule.Type.FIRE:
		damage *= 0.5
	_damageable.apply(DamageInfo.instant(damage, DamageInfo.Type.GENERIC, source))
	return true


## Nearest member of the player group, noticed or not.
func find_player() -> Node2D:
	var nearest: Node2D = null
	var best := INF
	for node in get_tree().get_nodes_in_group(&"player"):
		var body := node as Node2D
		if body == null:
			continue
		var distance := body.global_position.distance_squared_to(global_position)
		if distance < best:
			best = distance
			nearest = body
	return nearest


## How much AXIOM is present, as a count of rules currently switched on. This is
## what the machine is actually looking for, and it is why it is here.
func measure_axiom(_body: Node2D = null) -> int:
	return RuleManager.get_activated_rules().size()


## Whether it would register [param body] right now, and why. Empty means "not at
## all" — which is the answer for anyone carrying nothing.
func evaluate(body: Node2D) -> StringName:
	if body == null or not is_instance_valid(body) or state == State.DISABLED:
		return &""

	var offset := body.global_position - global_position
	if absf(offset.y) > sight_height:
		return &""

	var distance := absf(offset.x)
	var carrying := measure_axiom(body)

	# AXIOM first, and from further off. A Chaser is a container's alarm before
	# it is a guard.
	if wakes_for_axiom and carrying > 0 and distance <= axiom_sense_range:
		return REASON_AXIOM

	if distance <= sight_range:
		if wakes_for_axiom and carrying == 0:
			# Not what it was left here for. It goes back to its post.
			return &""
		return REASON_SIGHT

	return &""


# --- the machine ---------------------------------------------------------------

func _think(step: float) -> void:
	var player := find_player()
	var reason := evaluate(player)

	if reason != &"":
		_target = player
		_memory_left = memory_time
		if not is_awake():
			_wake_reason = reason
			_set_state(State.ALERT)
			alerted.emit(reason)

	match state:
		State.DORMANT:
			pass

		State.PATROL:
			_patrol(step)

		State.ALERT:
			# A beat on the spot. Without it the machine goes from ignoring the
			# player to sprinting at them inside one frame, which reads as a
			# glitch rather than as being noticed.
			if _state_time >= alert_time:
				_set_state(State.CHASE)

		State.CHASE:
			if _memory_left <= 0.0:
				_target = null
				_set_state(State.PATROL)
			elif _in_attack_range() and _cooldown_left <= 0.0 and _may_attack():
				_struck = false
				_set_state(State.ATTACK)

		State.ATTACK:
			if not _struck and _state_time >= attack_windup:
				_struck = true
				_strike()
			elif _struck and _state_time >= attack_windup + 0.08:
				_set_state(State.RECOVER)

		State.RECOVER:
			if _state_time >= attack_recovery:
				_set_state(State.CHASE if _memory_left > 0.0 else State.PATROL)

		State.DISABLED:
			pass


func _patrol(step: float) -> void:
	if patrol_range <= 0.0:
		return

	if _patrol_pause_left > 0.0:
		_patrol_pause_left = maxf(_patrol_pause_left - step, 0.0)
		return

	var offset := global_position.x - _home.x
	if absf(offset) >= patrol_range:
		_patrol_direction = -signi(int(signf(offset)))
		_patrol_pause_left = patrol_pause


## The strike. Damage goes through the target's [Damageable], so a Chaser has no
## idea what it is hitting and would hit anything else that could be hurt.
func _strike() -> void:
	_cooldown_left = attack_cooldown

	var target := get_target()
	if target == null:
		return

	var direction := signf(target.global_position.x - global_position.x)
	if is_zero_approx(direction):
		direction = float(facing)

	var damageable := _damageable_on(target)
	if damageable != null:
		damageable.apply(DamageInfo
			.instant(attack_damage, DamageInfo.Type.IMPACT, self)
			.with_knockback(Vector2(direction * attack_knockback, -attack_knockback * 0.35)))

	if attack_effect != null and get_parent() != null:
		var effect := attack_effect.instantiate() as Node2D
		get_parent().add_child(effect)
		effect.global_position = global_position + Vector2(direction * 12.0, -14.0)

	DebugLog.debug("enemy", "%s struck %s" % [name, target.name])
	attacked.emit(target)


func _may_attack() -> bool:
	return attacks_unarmed or measure_axiom(get_target()) > 0


func _in_attack_range() -> bool:
	var target := get_target()
	if target == null:
		return false
	var offset := target.global_position - global_position
	return absf(offset.x) <= attack_range and absf(offset.y) <= sight_height


# --- motion --------------------------------------------------------------------

func _move(delta: float, step: float) -> void:
	# Weight is physics rather than intent, so it is applied on the real frame:
	# an enemy held by Freeze should stop walking, not hang in the air.
	var pull := gravity * _gravity_pull()
	velocity.y = clampf(velocity.y + pull * step, -max_fall_speed, max_fall_speed)

	var direction := 0.0
	match state:
		State.PATROL:
			direction = float(_patrol_direction) if _patrol_pause_left <= 0.0 else 0.0
		State.CHASE:
			direction = _direction_to_target()
		_:
			direction = 0.0

	var speed := chase_speed if state == State.CHASE else patrol_speed
	velocity.x = move_toward(velocity.x, direction * speed, acceleration * step)

	# move_and_slide is what keeps the body out of walls, so it always runs; only
	# the *intent* is scaled. Feeding it a scaled velocity for an unscaled frame
	# would let a slowed enemy drift through geometry.
	var real_velocity := velocity
	if step < delta and delta > 0.0:
		velocity *= step / delta
	move_and_slide()
	velocity = real_velocity

	if is_on_floor() and _gravity_pull() >= 0.0:
		velocity.y = 0.0

	# Turned at a wall, so a patrol does not grind into it for the rest of the game.
	if state == State.PATROL and is_on_wall():
		_patrol_direction = -_patrol_direction

	_face(direction)


func _face(direction: float) -> void:
	var look := direction
	if state == State.ALERT or state == State.ATTACK or state == State.RECOVER:
		var target := get_target()
		if target != null:
			look = signf(target.global_position.x - global_position.x)

	if is_zero_approx(look):
		return

	facing = signi(int(look))
	if _sprite != null:
		_sprite.scale.x = float(facing)


func _direction_to_target() -> float:
	var target := get_target()
	if target == null:
		return 0.0
	var offset := target.global_position.x - global_position.x
	# Deadband, so it does not jitter left and right underneath the player.
	return signf(offset) if absf(offset) > 3.0 else 0.0


func _gravity_pull() -> float:
	return _receiver.get_gravity_pull() if _receiver != null else 1.0


# --- damage --------------------------------------------------------------------

## A flash on every hit, whatever the source. Fire gets one per damage tick,
## which is what makes a burning enemy read as burning without a second effect.
##
## Being hit also wakes it. Something that can be set alight from across the room
## while it looks the other way is a target, not a guard.
func _on_damaged(_info: DamageInfo, _taken: float) -> void:
	if state == State.DISABLED:
		return

	if _sprite != null:
		var tween := create_tween()
		tween.tween_property(_sprite, ^"modulate", Color(2.0, 0.9, 0.7, 1.0), 0.04)
		tween.tween_property(_sprite, ^"modulate", Color.WHITE, 0.12)

	if is_awake():
		return

	var player := find_player()
	if player == null:
		return

	_target = player
	_memory_left = memory_time
	_wake_reason = REASON_SIGHT
	_set_state(State.ALERT)
	alerted.emit(REASON_SIGHT)


func _on_died(_info: DamageInfo) -> void:
	if state == State.DISABLED:
		return
	_set_state(State.DISABLED)

	if death_effect != null and get_parent() != null:
		var effect := death_effect.instantiate() as Node2D
		get_parent().add_child(effect)
		effect.global_position = global_position

	died.emit()
	DebugLog.info("enemy", "%s destroyed" % name)
	queue_free()


func _set_state(next: State) -> void:
	if next == state:
		return
	var previous := state
	state = next
	_state_time = 0.0
	state_changed.emit(previous, next)


func _damageable_on(node: Node) -> Damageable:
	for child in node.get_children():
		if child is Damageable:
			return child
	return null


func _find_component(type_name: StringName) -> Node:
	for child in get_children():
		if child.get_script() != null and child.get_script().get_global_name() == type_name:
			return child
	return null

class_name Damageable
extends Node
## The component that lets a thing be hurt.
##
## Same shape as [RuleReceiver] and for the same reason: whatever deals damage
## finds one of these and hands it a [DamageInfo], so no weapon, rule or hazard
## in the game knows what an enemy is. An object becomes damageable by having one
## as a child, and stops being damageable by not.
##
## It owns three things a caller should never have to repeat: health, resistance,
## and continuous effects. Damage over time is ticked here rather than by the
## thing that applied it, which is what makes a burn survive the fire that
## started it and stop when its target dies.
##
## **Rule-aware through the receiver, not through special cases.** Continuous
## damage advances on [method RuleReceiver.scaled_delta], so a burning crate
## inside a Time field burns slower and a frozen one does not burn at all —
## without Fire, Time and Freeze knowing about each other or about this file.

signal damaged(info: DamageInfo, taken: float)
signal health_changed(current: float, maximum: float)
signal died(info: DamageInfo)
## A continuous effect started or ended, by tag. Presentation hangs off these.
signal effect_started(tag: StringName)
signal effect_ended(tag: StringName)

@export var max_health: float = 30.0

## Nothing lands while true. For invulnerability windows and for scripted
## sequences where a death would be inconvenient.
@export var invulnerable: bool = false

## [enum DamageInfo.Type] (as int) -> 0..1 fraction absorbed. 1.0 is immunity.
## Data-driven, so a fireproof object is a value in a scene file rather than a
## class.
@export var resistances: Dictionary = {}

## Knockback is applied to the host when it can move. Off for anything that
## should take damage without being shoved.
@export var accepts_knockback: bool = true

var health: float = 0.0

## tag -> { "info": DamageInfo, "left": float }
var _effects: Dictionary = {}
var _receiver: RuleReceiver = null
var _dead: bool = false


func _ready() -> void:
	health = max_health


func _process(delta: float) -> void:
	if _effects.is_empty() or _dead:
		return

	# One scaled delta for every continuous effect on this object: they are all
	# happening to the same matter, so they all run at the same rate.
	var step := _rule_step(delta)
	if step <= 0.0:
		return

	for tag in _effects.keys():
		var effect: Dictionary = _effects[tag]
		var info: DamageInfo = effect["info"]
		var slice: float = minf(step, effect["left"])
		effect["left"] = float(effect["left"]) - slice

		_take(info, info.amount * slice)
		if float(effect["left"]) <= 0.0 or _dead:
			_effects.erase(tag)
			effect_ended.emit(tag)


## The one entry point. Returns the damage actually taken, which is zero for an
## over-time effect (it has not happened yet).
func apply(info: DamageInfo) -> float:
	if info == null or _dead or invulnerable:
		return 0.0

	if info.knockback != Vector2.ZERO and accepts_knockback:
		_apply_knockback(info.knockback)

	if info.is_over_time():
		_start_effect(info)
		return 0.0

	return _take(info, info.amount)


## Whether a continuous effect with this tag is running.
func has_effect(tag: StringName) -> bool:
	return _effects.has(tag)


func get_effect_remaining(tag: StringName) -> float:
	return float(_effects[tag]["left"]) if _effects.has(tag) else 0.0


## Ends one continuous effect early — what putting a fire out looks like from
## here.
func clear_effect(tag: StringName) -> bool:
	if not _effects.erase(tag):
		return false
	effect_ended.emit(tag)
	return true


func clear_effects() -> void:
	for tag in _effects.keys():
		clear_effect(tag)


func is_alive() -> bool:
	return not _dead


func get_health_fraction() -> float:
	return clampf(health / maxf(max_health, 0.001), 0.0, 1.0)


## Brings it back: alive, whole, and able to be hurt again.
##
## Without this there is no way back from zero. `health` can be written directly
## but the dead flag cannot, so a respawned player and a boss starting its next
## phase would both look healthy and quietly refuse every hit for the rest of the
## session — a bug that shows up as "nothing happens" rather than as an error.
func revive(to_health: float = -1.0) -> void:
	_dead = false
	invulnerable = false
	_effects.clear()
	health = to_health if to_health > 0.0 else max_health
	health_changed.emit(health, max_health)


func heal(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	health = minf(health + amount, max_health)
	health_changed.emit(health, max_health)


func kill(info: DamageInfo = null) -> void:
	if _dead:
		return
	health = 0.0
	_dead = true
	_effects.clear()
	health_changed.emit(health, max_health)
	died.emit(info)


## Fraction of [param type] this object shrugs off.
func get_resistance(type: DamageInfo.Type) -> float:
	return clampf(float(resistances.get(int(type), 0.0)), 0.0, 1.0)


## Resolved on first use rather than at ready: children are readied before their
## parent, so a host that creates its own receiver has not done so yet, and
## caching a null here would leave this object permanently deaf to Time and
## Freeze.
func _rule_step(delta: float) -> float:
	if _receiver == null or not is_instance_valid(_receiver):
		_receiver = RuleReceiver.find_on(get_parent())
	return _receiver.scaled_delta(delta) if _receiver != null else delta


func _take(info: DamageInfo, raw: float) -> float:
	var taken := raw * (1.0 - get_resistance(info.type))
	if taken <= 0.0:
		return 0.0

	health = maxf(health - taken, 0.0)
	damaged.emit(info, taken)
	health_changed.emit(health, max_health)

	if health <= 0.0:
		_dead = true
		_effects.clear()
		died.emit(info)

	return taken


## Refreshing rather than stacking: a target standing in two fires burns once,
## for as long as the longer of them. Stacking would make a second source of the
## same thing quietly lethal.
func _start_effect(info: DamageInfo) -> void:
	var tag := info.get_tag()
	var existed := _effects.has(tag)
	var remaining: float = maxf(get_effect_remaining(tag), info.duration) if existed else info.duration

	_effects[tag] = {"info": info, "left": remaining}
	if not existed:
		effect_started.emit(tag)


## Duck-typed, so this component never learns which body types exist: a rigid
## body takes an impulse, anything that integrates its own motion takes velocity.
func _apply_knockback(impulse: Vector2) -> void:
	var host := get_parent()
	if host == null:
		return

	if host.has_method(&"apply_central_impulse"):
		host.call(&"apply_central_impulse", impulse)
		return

	if host.get(&"velocity") != null:
		host.set(&"velocity", (host.get(&"velocity") as Vector2) + impulse)

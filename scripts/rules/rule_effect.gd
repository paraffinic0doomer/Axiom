class_name RuleEffect
extends Node
## A rule applied to one object, for a few seconds, on purpose.
##
## The player used to carry Gravity, Time and Fire as auras that acted on
## whatever came near. That turned out to be the worst possible arrangement: the
## rules were invisible, nothing the player did caused them, and walking past a
## Chaser set it on fire and killed it without a button ever being pressed.
##
## This is the replacement. It is spawned onto a target when the player aims and
## fires, pushes the rule onto that object's [RuleReceiver], holds it for
## [member seconds], and takes it off again. One press, one object, one visible
## consequence.
##
## Both halves are pushed: the modifier (so the object goes weightless, or slow)
## and the membership (so anything asking "is this thing under Gravity right now"
## gets the right answer — the Custodian's shield, a Burnable's exposure, a HUD).
##
## Freeze and Fire do not come through here: they already own components that
## model duration properly ([Freezeable], [Burnable]), and a second timer on top
## of theirs would be a second source of truth.

signal expired()

## Which rule is being applied.
@export var rule: Rule.Type = Rule.Type.GRAVITY
## How long it holds.
@export var seconds: float = 3.0
## Gravity: what weight becomes. 0 is weightless, negative falls upward.
## Slightly negative rather than zero: an object that merely stops falling looks
## like a physics glitch, while one that drifts upward looks like something was
## done to it.
@export var gravity_scale: float = -0.12
## Time: how fast the object runs.
@export var time_scale: float = 0.25

var _receiver: RuleReceiver = null
var _left: float = 0.0
## Set when this effect is driving a rigid body's weight directly.
var _drove_gravity: bool = false
var _base_gravity_scale: float = 1.0


## Applies [param rule] to [param target] for [param duration]. Replaces any
## effect of the same rule already on it rather than stacking a second one.
static func apply_to(target: Node, rule_type: Rule.Type, duration: float = 3.0) -> RuleEffect:
	if target == null or not is_instance_valid(target):
		return null

	# One effect per rule per object: a second press refreshes rather than piling
	# another timer on the same receiver.
	for child in target.get_children():
		if child is RuleEffect and (child as RuleEffect).rule == rule_type:
			(child as RuleEffect).refresh(duration)
			return child

	var effect := RuleEffect.new()
	effect.name = "RuleEffect_%s" % Rule.name_of(rule_type)
	effect.rule = rule_type
	effect.seconds = duration
	target.add_child(effect)
	return effect


func _ready() -> void:
	_receiver = RuleReceiver.ensure_on(get_parent())
	if _receiver == null:
		queue_free()
		return

	_left = seconds
	_receiver.apply_rule(rule, self)

	match rule:
		Rule.Type.GRAVITY:
			_receiver.set_modifier(RuleReceiver.CH_GRAVITY_SCALE, self, gravity_scale)
			_drive_weight()
		Rule.Type.TIME:
			_receiver.set_modifier(RuleReceiver.CH_TIME_SCALE, self, time_scale)
		_:
			pass

	DebugLog.debug("rules", "%s on %s for %.1fs" % [
		Rule.name_of(rule), get_parent().name, seconds])


func _exit_tree() -> void:
	_withdraw()


## Real seconds, not scaled. The player pressed a button and is owed a
## predictable number of seconds back — a Time field stretching their own Gravity
## effect would be unreadable.
func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		expired.emit()
		queue_free()


func refresh(duration: float = -1.0) -> void:
	_left = maxf(_left, duration if duration > 0.0 else seconds)


func get_time_remaining() -> float:
	return maxf(_left, 0.0)


## A rigid body's weight has to be written to it.
##
## An area field changes gravity by overriding physics space, which the server
## then applies to every body inside it — but a targeted effect has no area, so
## publishing the number on the receiver reaches only hosts that integrate their
## own motion. Without this, aiming Gravity at a crate published a value nobody
## read and the crate sat exactly where it was.
func _drive_weight() -> void:
	var host := get_parent()
	if host == null or host.get(&"gravity_scale") == null:
		return

	_base_gravity_scale = float(host.get(&"gravity_scale"))
	_drove_gravity = true
	host.set(&"gravity_scale", _base_gravity_scale * gravity_scale)

	# Woken, or a body that had settled ignores the change entirely.
	if host.get(&"sleeping") != null:
		host.set(&"sleeping", false)


func _withdraw() -> void:
	if _receiver == null or not is_instance_valid(_receiver):
		return
	_receiver.clear_source(self)
	_receiver.remove_rule(rule)

	var host := get_parent()
	if _drove_gravity and host != null and is_instance_valid(host) 			and host.get(&"gravity_scale") != null:
		host.set(&"gravity_scale", _base_gravity_scale)
		if host.get(&"sleeping") != null:
			host.set(&"sleeping", false)
	_drove_gravity = false

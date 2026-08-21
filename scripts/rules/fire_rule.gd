@tool
class_name FireRule
extends RuleBase
## Sets everything inside the field burning.
##
## Fire is the rule with the least of its own machinery and the most consequence,
## because what burning *does* belongs to the thing that is burning. The field
## marks receivers as [constant RuleReceiver.Thermal.BURNING] and leaves it there:
## a canister primes itself, ice thaws itself, a future enemy takes damage on its
## own terms. Nothing here knows any of those objects exist.
##
## Freeze beats Fire while both fields overlap — see [RuleReceiver] — so a fire
## field over a freeze field leaves matter frozen rather than flickering.
##
## Data parameters:
##
##     ignite_delay   float, default 0.0 — seconds inside the field before it
##                    counts as burning. Zero ignites on contact.

const P_IGNITE_DELAY := &"ignite_delay"

const DEFAULT_IGNITE_DELAY := 0.0

## RuleReceiver -> seconds spent inside while not yet ignited.
var _pending: Dictionary = {}


func _expected_type() -> Rule.Type:
	return Rule.Type.FIRE


func get_ignite_delay() -> float:
	return maxf(float(get_parameter(P_IGNITE_DELAY, DEFAULT_IGNITE_DELAY)), 0.0)


func _binds_immediately() -> bool:
	return get_ignite_delay() <= 0.0


## With a delay authored, entering the field starts a timer instead of igniting;
## [method _rule_process] grants membership when it elapses.
func _on_receiver_bound(receiver: RuleReceiver) -> void:
	if get_ignite_delay() > 0.0:
		_pending[receiver] = 0.0


func _on_receiver_unbound(receiver: RuleReceiver) -> void:
	_pending.erase(receiver)


func _on_deactivated() -> void:
	_pending.clear()


func _rule_process(delta: float) -> void:
	if _pending.is_empty():
		return

	var delay := get_ignite_delay()
	for receiver in _pending.keys():
		if not is_instance_valid(receiver):
			_pending.erase(receiver)
			continue

		_pending[receiver] = float(_pending[receiver]) + delta
		if float(_pending[receiver]) >= delay:
			_pending.erase(receiver)
			receiver.apply_rule(get_type(), self)

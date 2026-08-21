@tool
class_name FreezeRule
extends RuleBase
## Solidifies everything inside the field.
##
## Freeze is expressed as two independent things rather than one, because they
## are useful separately: matter is marked frozen, and time is scaled towards a
## stop. A field authored with `time_scale` at 0.0 halts a body outright; at 0.15
## it makes it crawl through treacle while still reading as frozen. Both go
## through the same [RuleReceiver] channels every other rule uses, so a body in a
## Freeze field and a Time field combines the two by multiplication instead of
## one of them winning.
##
## The frozen flag is what stops a rigid body dead — the receiver drives its
## host's `freeze` property — and it is also what a canister listens for to
## defuse itself. This rule never mentions a canister.
##
## Data parameters:
##
##     time_scale   float, default 0.0 — how fast time runs inside. 0.0 stops it.
##     solidify     bool, default true — mark matter frozen. Off makes the field
##                  a pure slow field with freeze presentation.

const P_TIME_SCALE := &"time_scale"
const P_SOLIDIFY := &"solidify"

const DEFAULT_TIME_SCALE := 0.0
const DEFAULT_SOLIDIFY := true


func _expected_type() -> Rule.Type:
	return Rule.Type.FREEZE


func get_time_scale() -> float:
	return maxf(float(get_parameter(P_TIME_SCALE, DEFAULT_TIME_SCALE)), 0.0)


func solidifies() -> bool:
	return bool(get_parameter(P_SOLIDIFY, DEFAULT_SOLIDIFY))


func _on_receiver_bound(receiver: RuleReceiver) -> void:
	receiver.set_modifier(RuleReceiver.CH_TIME_SCALE, self, get_time_scale())
	if solidifies():
		receiver.set_modifier(RuleReceiver.CH_FROZEN, self, true)

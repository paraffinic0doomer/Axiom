@tool
class_name GravityRule
extends RuleBase
## Re-aims and rescales gravity inside the field.
##
## Two mechanisms, one law, because the engine already solves half of it. Rigid
## bodies are handled by **overriding physics space** on this area — the physics
## server then applies the new gravity vector to everything inside, correctly and
## for free, including direction changes this component could not otherwise
## express. Hosts that integrate their own motion (the player) cannot be reached
## that way, so the same numbers are also published on each [RuleReceiver] for
## them to read.
##
## A rigid body only feels an area override if its collision mask includes the
## area's layer, which is why props mask `rule_field`.
##
## Data parameters:
##
##     scale       float, default 0.35 — multiplier on gravity strength.
##                 Negative inverts it; 0.0 is weightlessness.
##     direction   Vector2, default DOWN — normalised before use.

## Parameter keys read from [member RuleBase.data].
const P_SCALE := &"scale"
const P_DIRECTION := &"direction"

const DEFAULT_SCALE := 0.35
const DEFAULT_DIRECTION := Vector2.DOWN


func _expected_type() -> Rule.Type:
	return Rule.Type.GRAVITY


func get_gravity_multiplier() -> float:
	return float(get_parameter(P_SCALE, DEFAULT_SCALE))


func get_direction() -> Vector2:
	var value: Vector2 = get_parameter(P_DIRECTION, DEFAULT_DIRECTION)
	return value.normalized() if not value.is_zero_approx() else DEFAULT_DIRECTION


func _on_activated() -> void:
	# REPLACE rather than COMBINE: this is a *law*, not an extra push. Two
	# overlapping gravity fields then resolve by area priority, which is a value
	# a level designer can set, instead of silently summing into double gravity.
	gravity_space_override = Area2D.SPACE_OVERRIDE_REPLACE
	gravity_point = false
	gravity_direction = get_direction()
	gravity = _base_gravity() * get_gravity_multiplier()


func _on_deactivated() -> void:
	gravity_space_override = Area2D.SPACE_OVERRIDE_DISABLED


func _on_receiver_bound(receiver: RuleReceiver) -> void:
	receiver.set_modifier(RuleReceiver.CH_GRAVITY_SCALE, self, get_gravity_multiplier())
	receiver.set_modifier(RuleReceiver.CH_GRAVITY_DIRECTION, self, get_direction())


## The project's gravity, so a field is a multiplier on the world rather than an
## absolute number a designer has to keep in sync with project settings.
func _base_gravity() -> float:
	return float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0))

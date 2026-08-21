@tool
class_name TimeRule
extends RuleBase
## Rescales the passage of time inside the field.
##
## Local, never global. `Engine.time_scale` would slow the camera, the fade, the
## cinematic and the input buffer along with the crate, so the rule publishes a
## time scale per receiver instead and each host dilates itself. For a rigid body
## the receiver does it directly, and does it correctly: under constant
## acceleration, velocity scales with s and acceleration with s squared, so a
## body entering a 0.35x field follows the same arc at 0.35x the rate rather than
## dropping into a different trajectory.
##
## Data parameters:
##
##     scale   float, default 0.35 — 1.0 is normal, below 1 slows, above 1 hastens.
##             Clamped to zero and above; 0.0 stops time entirely.

const P_SCALE := &"scale"

const DEFAULT_SCALE := 0.35


func _expected_type() -> Rule.Type:
	return Rule.Type.TIME


func get_time_scale() -> float:
	return maxf(float(get_parameter(P_SCALE, DEFAULT_SCALE)), 0.0)


func _on_receiver_bound(receiver: RuleReceiver) -> void:
	receiver.set_modifier(RuleReceiver.CH_TIME_SCALE, self, get_time_scale())

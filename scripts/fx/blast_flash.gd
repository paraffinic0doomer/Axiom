class_name BlastFlash
extends Node2D
## The white-hot moment of an explosion, drawn rather than authored.
##
## An expanding disc with a brighter rim, faded out over a fifth of a second. It
## is procedural for the same reason the rest of the fire VFX are: a blast
## sprite would be one more piece of art to keep in step with a radius that
## designers are supposed to tune per canister.
##
## Radius is set by whatever spawned it, so the flash is always exactly as big as
## the blast the player is being asked to judge.

## Peak radius in pixels.
@export var radius: float = 48.0
@export var duration: float = 0.22
@export var core_color: Color = Color(1.0, 0.96, 0.78, 1.0)
@export var rim_color: Color = Color(1.0, 0.48, 0.12, 1.0)

var _elapsed: float = 0.0


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= duration:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var t := clampf(_elapsed / maxf(duration, 0.001), 0.0, 1.0)

	# Fast out, slow stop: the blast is at three quarters of its size in the
	# first fifth of its life, which is what makes it read as a detonation
	# rather than as a bubble.
	var eased := 1.0 - pow(1.0 - t, 3.0)
	var current := radius * eased
	var fade := 1.0 - t

	draw_circle(Vector2.ZERO, current, Color(rim_color, fade * 0.55))
	draw_circle(Vector2.ZERO, current * 0.55, Color(core_color, fade * 0.85))

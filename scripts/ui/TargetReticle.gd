class_name TargetReticle
extends Node2D
## Four corner brackets around whatever the active rule would act on.
##
## Drawn rather than authored: it has to fit objects of different sizes and take
## the colour of whichever rule is aiming it, and a sprite would need redrawing
## for both. Four one-pixel corners is also the least the game can put on screen
## and still be unambiguous, which matters at 320x180 where a full box would bury
## the thing it is pointing at.

## Half-width and half-height of the bracket square.
@export var extents: Vector2 = Vector2(11, 11)
## Length of each bracket arm.
@export var arm: float = 4.0
@export var color: Color = Color(0.58, 0.84, 1.0, 1.0)
## Pixels the brackets breathe in and out by.
@export var pulse: float = 1.0
@export var pulse_hz: float = 2.2


func _process(_delta: float) -> void:
	queue_redraw()


## Recoloured by whoever is aiming, so the reticle always matches the rule.
func set_rule_color(value: Color) -> void:
	color = value


func _draw() -> void:
	var breathe := sin(Time.get_ticks_msec() / 1000.0 * TAU * pulse_hz) * pulse
	var half := (extents + Vector2.ONE * breathe).round()

	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := Vector2(half.x * sx, half.y * sy)
			draw_line(corner, corner - Vector2(arm * sx, 0.0), color, 1.0)
			draw_line(corner, corner - Vector2(0.0, arm * sy), color, 1.0)

class_name CustodianBody
extends Node2D
## What the Custodian looks like, drawn rather than authored.
##
## No sprite was made for it and none should be. Every other object aboard
## ECLIPSE-09 is a pixel drawing of a thing a person built; the Custodian is the
## one object in the game that was not built by anyone the player will ever meet,
## and a shape that is plainly *constructed at runtime* — rings, a core, exact
## geometry — reads as different in a way another 32x32 sprite could not.
##
## It also has to say what the fight needs the player to know, every frame:
##
##     the ring's colour   which rule is shielding it
##     the ring's gap      how close that shield is to giving
##     the core's glow     whether it is open right now
##
## All of that is one `_draw`, and it costs a handful of lines per frame.

## Radius of the outer containment ring.
@export var ring_radius: float = 22.0
@export var core_radius: float = 7.0
## Segments the ring is drawn in. Gaps open as the shield gives.
@export var segments: int = 12
@export var spin_speed: float = 0.5

@export_group("Colour")
@export var shell_color: Color = Color(0.62, 0.66, 0.78, 1.0)
@export var core_color: Color = Color(0.86, 0.9, 1.0, 1.0)
@export var open_color: Color = Color(1.0, 0.86, 0.52, 1.0)

## Rule.Type -> the colour its shield is drawn in. Read from the rule data so the
## boss and the cores agree without either of them holding a palette.
var _rule_colors: Dictionary = {}

var _custodian: Custodian = null
var _spin: float = 0.0


func _ready() -> void:
	_custodian = get_parent() as Custodian
	for type in Rule.all():
		var data := RuleManager.get_data(type)
		_rule_colors[type] = data.tint if data != null else shell_color


func _process(delta: float) -> void:
	_spin += delta * spin_speed * TAU
	queue_redraw()


func _draw() -> void:
	var open := _custodian != null and _custodian.is_vulnerable()
	var rule := _custodian.get_required_rule() if _custodian != null else -1
	var tint: Color = _rule_colors.get(rule, shell_color)

	# The ring: the shield. It comes apart as the player breaks it, and the gap is
	# the honest readout of how far in they are.
	var progress := _custodian.get_break_progress() if _custodian != null else 0.0
	var drawn := segments if open else maxi(int(round(segments * (1.0 - progress))), 2)

	for index in drawn:
		var start := _spin + TAU * float(index) / float(segments)
		var end := start + TAU / float(segments) * 0.62
		_draw_arc_segment(ring_radius, start, end, tint if not open else open_color, 2.0)

	# A second, slower ring, so it reads as machinery rather than as a UI element.
	for index in 3:
		var start := -_spin * 0.6 + TAU * float(index) / 3.0
		_draw_arc_segment(ring_radius * 0.66, start, start + 0.5, shell_color, 1.0)

	# The core. Bright and steady while shut, hot and pulsing while open.
	var glow := core_color
	if open:
		var pulse := 0.5 + 0.5 * sin(_spin * 6.0)
		glow = core_color.lerp(open_color, pulse)
	draw_circle(Vector2.ZERO, core_radius, glow)
	draw_circle(Vector2.ZERO, core_radius * 0.45, Color(0.05, 0.06, 0.09, 1.0))


## Godot's `draw_arc` is fine but takes a point count per call; this keeps the
## segment maths in one place and the ring cheap.
func _draw_arc_segment(radius: float, from: float, to: float, colour: Color, width: float) -> void:
	var points := PackedVector2Array()
	var steps := 5
	for step in steps + 1:
		var angle := lerpf(from, to, float(step) / float(steps))
		points.append(Vector2(cos(angle), sin(angle)) * radius)
	draw_polyline(points, colour, width)

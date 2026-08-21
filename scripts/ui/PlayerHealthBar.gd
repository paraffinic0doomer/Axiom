class_name PlayerHealthBar
extends Node2D
## Major X's health, drawn above his head.
##
## There was no way to see it at all: the player could be hit four times and the
## only feedback was a flash and some knockback, with death arriving from
## nowhere. A bar over the character rather than in a corner keeps it where the
## player is already looking, which at 320x180 matters more than it would on a
## big screen.
##
## Drawn rather than authored, like everything else in this project that has to
## change size and colour: eleven pixels of bar, a dark backing, and a paler
## trail that catches up a moment later so a hit reads as a *bite* out of the bar
## rather than as a number changing.
##
## It hides itself at full health once the fight is over, so the ordinary game is
## not played behind a status readout.

## Where the bar sits relative to the player's origin (their feet).
@export var offset: Vector2 = Vector2(0, -56)
@export var width: float = 22.0
@export var height: float = 3.0

@export_group("Colour")
@export var full_color: Color = Color(0.55, 0.86, 0.62, 1.0)
@export var low_color: Color = Color(0.9, 0.36, 0.32, 1.0)
@export var trail_color: Color = Color(1.0, 0.86, 0.52, 0.85)
@export var backing_color: Color = Color(0.05, 0.06, 0.09, 0.85)

@export_group("Behaviour")
## Fraction below which it stays visible even when nothing is happening.
@export_range(0.0, 1.0, 0.05) var always_show_below: float = 0.999
## Seconds it stays up after a hit before fading out again at full health.
@export var linger: float = 2.5
## How fast the trailing bar catches up, in fractions per second.
@export var trail_speed: float = 0.55

var _damageable: Damageable = null
var _fraction: float = 1.0
var _trail: float = 1.0
var _visible_left: float = 0.0


func _ready() -> void:
	# Above the player and unaffected by their facing flip, which mirrors the
	# Visual node and would otherwise mirror the bar with it.
	top_level = true
	_damageable = _find_damageable()
	if _damageable == null:
		DebugLog.warn("player", "%s found no Damageable" % name)
		return

	_damageable.health_changed.connect(_on_health_changed)
	_fraction = _damageable.get_health_fraction()
	_trail = _fraction


func _process(delta: float) -> void:
	var player := get_parent() as Node2D
	if player == null:
		return

	global_position = (player.global_position + offset).round()

	# The trail eases down to the real value; that lag is the whole readability
	# of the thing.
	if _trail > _fraction:
		_trail = maxf(_trail - trail_speed * delta, _fraction)
		queue_redraw()
	elif _trail < _fraction:
		_trail = _fraction
		queue_redraw()

	if _visible_left > 0.0:
		_visible_left = maxf(_visible_left - delta, 0.0)
		if _visible_left <= 0.0:
			queue_redraw()

	visible = _should_show()


func get_fraction() -> float:
	return _fraction


func _should_show() -> bool:
	return _fraction <= always_show_below or _visible_left > 0.0


func _on_health_changed(current: float, maximum: float) -> void:
	_fraction = clampf(current / maxf(maximum, 0.001), 0.0, 1.0)
	_visible_left = linger
	queue_redraw()


func _draw() -> void:
	if not _should_show():
		return

	var half := width * 0.5
	var backing := Rect2(Vector2(-half - 1.0, -1.0), Vector2(width + 2.0, height + 2.0))
	draw_rect(backing, backing_color, true)

	if _trail > _fraction:
		draw_rect(Rect2(Vector2(-half, 0.0), Vector2(width * _trail, height)),
			trail_color, true)

	# Green through to red as it empties: the colour is the warning, not a number.
	var tint := low_color.lerp(full_color, _fraction)
	draw_rect(Rect2(Vector2(-half, 0.0), Vector2(width * _fraction, height)), tint, true)


func _find_damageable() -> Damageable:
	for sibling in get_parent().get_children():
		if sibling is Damageable:
			return sibling
	return null

class_name EnemyHealthBar
extends Node2D
## Compact health readout for a damageable enemy.

@export var offset: Vector2 = Vector2(0, -58)
@export var width: float = 24.0
@export var height: float = 3.0
@export var show_seconds: float = 2.0

var _damageable: Damageable = null
var _fraction: float = 1.0
var _show_left: float = 0.0


func _ready() -> void:
	_damageable = _find_damageable()
	if _damageable == null:
		queue_free()
		return
	_damageable.health_changed.connect(_on_health_changed)
	_fraction = _damageable.get_health_fraction()
	visible = false


func _process(delta: float) -> void:
	var host := get_parent() as Node2D
	if host == null:
		return
	global_position = (host.global_position + offset).round()
	_show_left = maxf(_show_left - delta, 0.0)
	visible = _fraction < 0.999 or _show_left > 0.0
	queue_redraw()


func _on_health_changed(current: float, maximum: float) -> void:
	_fraction = clampf(current / maxf(maximum, 0.001), 0.0, 1.0)
	_show_left = show_seconds
	visible = true
	queue_redraw()


func _draw() -> void:
	if not visible:
		return
	var half := width * 0.5
	draw_rect(Rect2(Vector2(-half - 1.0, -1.0), Vector2(width + 2.0, height + 2.0)),
		Color(0.03, 0.04, 0.06, 0.9), true)
	draw_rect(Rect2(Vector2(-half, 0.0), Vector2(width * _fraction, height)),
		Color(0.9, 0.3, 0.28, 1.0).lerp(Color(0.95, 0.72, 0.28, 1.0), _fraction), true)


func _find_damageable() -> Damageable:
	for child in get_parent().get_children():
		if child is Damageable:
			return child
	return null

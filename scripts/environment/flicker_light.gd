class_name FlickerLight
extends Node
## Drops the light for a fraction of a second, two or three times, then puts it
## back exactly as it was.
##
## Drives one property on one target and nothing else, so it works on a
## `CanvasModulate` (the whole room dips), on a sprite (one fixture stutters), or
## on anything else with a colour. The target is left byte-identical afterwards:
## the base value is captured once at ready and restored at the end of every
## flicker, so an interrupted or overlapping flicker can never leave a room
## permanently dimmer.
##
## Deliberately crude. A flickering light is a *fault*, and a fault is a hard cut
## between two values — not a smooth fade, which would read as an effect.

signal flicker_started()
signal flicker_finished()

## Node whose colour is driven. Empty uses the parent.
@export var target_path: NodePath

## Multiplied into the base colour while dark. Not black: a dead-black room reads
## as a bug, a dim one reads as a failing lamp.
@export var dim: Color = Color(0.42, 0.42, 0.52, 1.0)

## Seconds the light stays out, per blink.
@export var dark_time: Vector2 = Vector2(0.04, 0.11)
## Seconds it stays on between blinks.
@export var gap_time: Vector2 = Vector2(0.05, 0.14)
## How many blinks a flicker runs for.
@export var blinks: Vector2i = Vector2i(2, 4)

var _target: CanvasItem = null
## Whichever property this target expresses colour through.
var _property: StringName = &"modulate"
var _base: Color = Color.WHITE
var _running: bool = false


func _ready() -> void:
	_target = get_node_or_null(target_path) as CanvasItem
	if _target == null:
		_target = get_parent() as CanvasItem

	if _target == null:
		DebugLog.warn("anomaly", "%s has no CanvasItem to flicker" % name)
		return

	# CanvasModulate tints the canvas through `color`; everything else through
	# `modulate`. Asked rather than assumed, so the same component serves both.
	_property = &"color" if _target.get(&"color") != null else &"modulate"
	_base = _target.get(_property)


## The target may outlive this component — a flicker driving a room light from a
## node that is freed mid-blink would leave the room dark for good.
func _exit_tree() -> void:
	restore()


func is_flickering() -> bool:
	return _running


## One burst of blinks. Awaitable; safe to call again once finished.
func flicker() -> void:
	if _running or _target == null:
		return

	_running = true
	flicker_started.emit()

	var count := randi_range(blinks.x, maxi(blinks.y, blinks.x))
	for i in count:
		_target.set(_property, _base * dim)
		await _wait(randf_range(dark_time.x, dark_time.y))
		_target.set(_property, _base)
		if i < count - 1:
			await _wait(randf_range(gap_time.x, gap_time.y))

	restore()
	_running = false
	flicker_finished.emit()


## Puts the light back to exactly what it was at load. The one guarantee this
## component makes.
func restore() -> void:
	if _target != null:
		_target.set(_property, _base)


func get_base_color() -> Color:
	return _base


func _wait(seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		await get_tree().process_frame
		elapsed += get_process_delta_time()

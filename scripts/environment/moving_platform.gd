@tool
class_name MovingPlatform
extends AnimatableBody2D
## A platform that runs a route, and stops dead when the world tells it to.
##
## An `AnimatableBody2D` rather than a kinematic body of its own making, so that
## anything standing on it is carried without this script knowing riders exist.
##
## It exists in this phase because Freeze needs something that is *mid-motion and
## not physics-driven* to hold: a crate stops because its body stops, but a
## platform stops only if the thing moving it agrees to stop. That agreement is
## one line — the route advances on [method RuleReceiver.scaled_delta] — and it
## is the same line every other pausable system in the project uses. Freeze does
## not know platforms exist; platforms do not know Freeze exists.
##
## Frozen mid-route it holds its position and its direction, and on thaw carries
## on toward the same end of the route it was heading for. It never resets, never
## teleports and never rebuilds itself.

signal reached_end(at_start: bool)

## Offset from the starting position to the far end of the route, in pixels.
@export var travel: Vector2 = Vector2(64, 0):
	set(value):
		travel = value
		queue_redraw()

@export var speed: float = 28.0

## Seconds held at each end.
@export var wait_time: float = 0.6

## Size in whole tiles of the platform art.
@export var size_in_tiles: Vector2i = Vector2i(3, 1):
	set(value):
		size_in_tiles = Vector2i(maxi(value.x, 1), maxi(value.y, 1))
		_rebuild()

## Starts running immediately. Off for a platform waiting on a switch.
@export var running: bool = true

@onready var _sprite: Sprite2D = $Sprite
@onready var _collision: CollisionShape2D = $CollisionShape2D

var _origin: Vector2 = Vector2.ZERO
## 0..1 along the route.
var _progress: float = 0.0
## 1 heading away from the origin, -1 heading back.
var _direction: int = 1
var _wait_left: float = 0.0
var _receiver: RuleReceiver = null


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		return

	_origin = global_position
	sync_to_physics = true


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or not running:
		return

	# The whole of Freeze, Time and everything else, in one line.
	var step := _rule_step(delta)
	if step <= 0.0:
		return

	if _wait_left > 0.0:
		_wait_left = maxf(_wait_left - step, 0.0)
		return

	var length := travel.length()
	if length <= 0.0:
		return

	_progress = clampf(_progress + _direction * (speed / length) * step, 0.0, 1.0)
	global_position = _origin + travel * _progress

	if _progress >= 1.0 or _progress <= 0.0:
		_direction = -_direction
		_wait_left = wait_time
		reached_end.emit(_progress <= 0.0)


## 0..1 along the route. Held exactly while frozen.
func get_progress() -> float:
	return _progress


## 1 while heading out, -1 while heading back. Preserved across a freeze, which
## is what stops a thawed platform from turning round for no reason.
func get_direction() -> int:
	return _direction


func is_waiting() -> bool:
	return _wait_left > 0.0


## Puts it back where it started. For level scripting; never called by Freeze.
func reset_route() -> void:
	_progress = 0.0
	_direction = 1
	_wait_left = 0.0
	global_position = _origin


func get_tile_size() -> Vector2i:
	var sprite := get_node_or_null(^"Sprite") as Sprite2D
	if sprite == null or sprite.texture == null:
		return Vector2i.ONE
	return Vector2i(sprite.texture.get_size())


func get_pixel_size() -> Vector2i:
	return get_tile_size() * size_in_tiles


func _rule_step(delta: float) -> float:
	if _receiver == null or not is_instance_valid(_receiver):
		_receiver = RuleReceiver.find_on(self)
	return _receiver.scaled_delta(delta) if _receiver != null else delta


## Tiles the existing platform art and keeps the collision box matching what is
## drawn, exactly as [StaticBlock] does. No new artwork: a moving platform is a
## platform that moves.
func _rebuild() -> void:
	if not is_node_ready():
		return

	var pixels := Vector2(get_pixel_size())
	_sprite.region_enabled = true
	_sprite.region_rect = Rect2(Vector2.ZERO, pixels)

	var shape := _collision.shape as RectangleShape2D
	if shape == null:
		shape = RectangleShape2D.new()
		_collision.shape = shape
	shape.size = pixels

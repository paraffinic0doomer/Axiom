@tool
class_name StaticBlock
extends StaticBody2D
## Tiled static geometry — the implementation behind both Wall and Platform.
##
## One scene per art asset, one script for the behaviour they share: repeat the
## texture over an integer number of tiles and keep the collision box exactly
## matching what is drawn. Sizing by *tiles* rather than pixels is what keeps a
## level on the art's grid; a wall can never end up 23px wide by accident.
##
## Runs as `@tool` so the size is visible while building a level. Without that,
## every wall looks like a single tile in the editor and the system is unusable
## for its actual purpose.
##
## Collision: layer `world`, mask nothing. Static geometry never needs to detect
## anything — things detect it.

## Size in whole tiles. The tile size is taken from the texture, so a 16x16 wall
## and a 32x16 platform both tile correctly without configuration.
@export var size_in_tiles: Vector2i = Vector2i.ONE:
	set(value):
		size_in_tiles = Vector2i(maxi(value.x, 1), maxi(value.y, 1))
		_rebuild()

## Decoration only when false: the block still draws but does not collide.
## Doorway frames are built this way — the jambs and lintel have to read as
## solid architecture while the opening stays walkable.
@export var solid: bool = true:
	set(value):
		solid = value
		_rebuild()

## One-way collision — pass through from below, land on from above. Off by
## default: a Platform is solid unless a level explicitly wants otherwise.
@export var one_way: bool = false:
	set(value):
		one_way = value
		_rebuild()

@onready var _sprite: Sprite2D = $Sprite
@onready var _collision: CollisionShape2D = $CollisionShape2D


func _ready() -> void:
	_rebuild()


## Pixel size of a single tile, read from the texture.
func get_tile_size() -> Vector2i:
	var sprite := get_node_or_null(^"Sprite") as Sprite2D
	if sprite == null or sprite.texture == null:
		return Vector2i.ONE
	return Vector2i(sprite.texture.get_size())


## Total pixel size of the block.
func get_pixel_size() -> Vector2i:
	return get_tile_size() * size_in_tiles


## World-space rectangle the block occupies. Useful for level tooling and for
## deriving camera room bounds from geometry.
func get_world_rect() -> Rect2:
	var half := Vector2(get_pixel_size()) * 0.5
	return Rect2(global_position - half, Vector2(get_pixel_size()))


func _rebuild() -> void:
	# Setters fire during scene load, before children exist.
	if not is_node_ready():
		return

	var pixels := Vector2(get_pixel_size())

	_sprite.region_enabled = true
	_sprite.region_rect = Rect2(Vector2.ZERO, pixels)

	# The shape is marked resource_local_to_scene in the scene files, so each
	# instance owns its own. Sharing it would make every wall in the level
	# resize together — the failure is silent and confusing, so this guards
	# against the shape being replaced by a shared one later.
	var shape := _collision.shape as RectangleShape2D
	if shape == null:
		shape = RectangleShape2D.new()
		_collision.shape = shape
	shape.size = pixels

	_collision.one_way_collision = one_way
	_collision.disabled = not solid

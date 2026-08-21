class_name SpawnPoint
extends Marker2D
## A named arrival position inside a room.
##
## Doors name a spawn by id rather than by position, so moving a spawn is a
## level edit and never a code edit. Ids only need to be unique within their own
## room, so rooms stay independent of each other: RoomB does not care that it is
## RoomA's destination.

## Matched against a Door's `destination_spawn_id`.
@export var spawn_id: StringName = &"default"

## Direction the player faces on arrival, so they enter looking into the room
## rather than back at the door they came through.
@export_enum("Left:-1", "Right:1") var facing: int = 1


func _ready() -> void:
	# Joined here rather than in the scene file so a spawn cannot be added to a
	# room and silently not be found.
	add_to_group(&"spawn_point")

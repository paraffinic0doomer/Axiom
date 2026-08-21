class_name RoomBounds
extends Area2D
## Hands the camera the rectangle it must stay inside while the player is here.
##
## The shipping version of what `tests/test_room.gd` demonstrated. A room owes the
## camera exactly one thing — a world-space rectangle — and this is the node that
## gives it: drop one over the room, size its shape to the room, and the camera
## stops showing the void outside.
##
## Deliberately has no `body_exited` handler. Two rooms whose trigger volumes
## touch fire the exit for the old one *after* the enter for the new one, so
## clearing on exit would wipe the bounds the player just walked into.

## World-space rectangle the camera must stay inside. Must be at least as large
## as the viewport in both axes; a smaller room pins the camera to its centre.
@export var camera_bounds: Rect2 = Rect2()

## Cut instead of glide. For arrivals by teleport rather than on foot; a door
## transition already hides the change behind a fade.
@export var recentre_on_enter: bool = false

## Draws the rectangle in the editor and in debug builds.
@export var debug_draw: bool = false


func _ready() -> void:
	add_to_group(&"room")
	body_entered.connect(_on_body_entered)


## Applies the bounds without waiting for the player to walk in. Used when a room
## is entered by a transition rather than by crossing its edge.
func claim() -> bool:
	var camera := get_viewport().get_camera_2d() as CameraController
	if camera == null:
		return false
	camera.set_room_bounds(camera_bounds, recentre_on_enter)
	return true


func _on_body_entered(_body: Node2D) -> void:
	if claim():
		DebugLog.debug("room", "%s claimed %s" % [name, camera_bounds])


func _draw() -> void:
	if not debug_draw:
		return
	var local := Rect2(camera_bounds.position - global_position, camera_bounds.size)
	draw_rect(local, Color(1.0, 0.35, 0.2, 0.55), false, 1.0)

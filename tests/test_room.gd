extends Area2D
## Scaffolding: hands the camera a clamping rectangle when the player enters.
##
## A real room system will decide much more than this (contents, state, rule
## artifacts). The camera only ever needs the rectangle, so that is all this
## demonstrates. Delete with the rest of tests/.

## World-space rectangle the camera must stay inside while this room is active.
@export var camera_bounds: Rect2 = Rect2()

## Cut instead of glide — for teleports rather than walking through a door.
@export var recentre_on_enter: bool = false

@export var debug_draw: bool = true


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node2D) -> void:
	var camera := get_viewport().get_camera_2d() as CameraController
	if camera == null:
		return
	# Deliberately no body_exited handler. Overlapping triggers fire exit after
	# the neighbour's enter, so clearing on exit would wipe the room the player
	# just walked into.
	camera.set_room_bounds(camera_bounds, recentre_on_enter)
	DebugLog.debug("test", "%s claimed camera bounds %s" % [name, camera_bounds])


func _draw() -> void:
	if not debug_draw:
		return
	var local := Rect2(camera_bounds.position - global_position, camera_bounds.size)
	draw_rect(local, Color(1.0, 0.35, 0.2, 0.55), false, 1.0)

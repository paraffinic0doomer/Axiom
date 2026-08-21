@tool
class_name Doorway
extends Node2D
## A door and the architecture around it, as one thing to place.
##
## The doorway was previously four nodes a level had to position by hand — a
## recess, a lintel, two jambs — plus the [Door] itself, and getting any of them
## wrong produced a door that looked like a hole or a wall the player could walk
## into. Nine rooms with two exits each is eighteen chances to make that mistake,
## so it is one scene with one origin: **drop it on the ground line** and the
## frame builds itself around the opening.
##
## The frame is decoration; the [Door] child is the only part with any behaviour,
## and everything authored here is forwarded to it. That keeps a room file
## readable — a doorway is a position, a destination and a spawn id — and leaves
## the door's own rules (solidity, prompts, freezing) exactly where they were.

## Room to travel to. Forwarded to the [Door].
@export_file("*.tscn") var destination_scene: String = "":
	set(value):
		destination_scene = value
		_apply()

## Which SpawnPoint in that room to arrive at.
@export var destination_spawn_id: StringName = &"default":
	set(value):
		destination_spawn_id = value
		_apply()

## A locked doorway still shows a prompt but refuses to travel. See [RuleLock]
## for the component that opens one when the player has earned it.
@export var locked: bool = false:
	set(value):
		locked = value
		_apply()

@export var prompt_text: String = "ENTER":
	set(value):
		prompt_text = value
		_apply()

@export var locked_prompt_text: String = "LOCKED":
	set(value):
		locked_prompt_text = value
		_apply()


func _ready() -> void:
	_apply()


## The [Door] this doorway is built around. Exposed so a [RuleLock] or a level
## script can reach the door itself without knowing the frame's shape.
func get_door() -> Door:
	return get_node_or_null(^"Door") as Door


func is_usable() -> bool:
	var door := get_door()
	return door != null and door.is_usable()


func _apply() -> void:
	var door := get_door()
	if door == null:
		return
	door.destination_scene = destination_scene
	door.destination_spawn_id = destination_spawn_id
	door.locked = locked
	door.prompt_text = prompt_text
	door.locked_prompt_text = locked_prompt_text

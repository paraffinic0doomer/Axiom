@tool
class_name Door
extends Area2D
## A solid interaction point that moves the player to another room.
##
## Not a physically opening door, and **not a sprite**. The doorway itself is
## built from wall tiles in the room — a recess, a lintel and a jamb — so it is
## architecture rather than a prop stuck to a wall. This node is the invisible
## surface of that doorway, sized to match the opening the level builds around
## it.
##
## It is **solid**: a door is something you stand in front of and use, not a hole
## you walk into. Standing inside the opening reads as being stuck in a void
## rather than as being at a door.
##
## Solidity lives in a `Blocker` child rather than on this node. Every other
## interactable in the game is an Area2D detected through the player's reach, and
## keeping that shape means a door is detected by exactly the same path as a
## crate or a terminal — the barrier is a separate concern bolted underneath.
##
## The destination is a **scene path string**, not an exported PackedScene. That
## is deliberate and load-bearing: a PackedScene export embeds a hard dependency,
## so a cycle of rooms (A -> B -> C -> A) would become a circular resource
## dependency. A path is resolved lazily at transition time, so cycles are data.
##
## No room name appears anywhere in this file. A door knows only two values, both
## authored in the inspector, and hands them to SceneManager.
##
## The node's origin is the **base of the opening**, so a door is placed by
## dropping it on the ground line.
##
## **Rules and a door.** A door is architecture, and most of the four rules have
## nothing to say to it: it has no mass for Gravity to pull, no progression for
## Time to slow, and it is not made of anything Fire is interested in. Freeze is
## the exception, and it is a real one — ice across a doorway seals it. A frozen
## door keeps its destination and its spawn point and simply refuses to be used
## until it thaws, which is the same *pause the state* the rest of the game means
## by Freeze, applied to the one piece of state a door has: whether it works.
##
## The three that do nothing are deliberately absent rather than stubbed. A
## `Burnable` added to this scene would make a specific door a combustible panel
## the moment a level wanted one; nothing here has to change for that.

## Room to travel to, e.g. "res://scenes/levels/Vault.tscn".
@export_file("*.tscn") var destination_scene: String = ""

## Which SpawnPoint in that room to arrive at.
@export var destination_spawn_id: StringName = &"default"

## Shown by the interaction prompt while the player is in range. Empty hides it.
@export var prompt_text: String = "ENTER"

## A locked door still shows its prompt but refuses to travel, so level logic can
## gate progress without removing the door.
@export var locked: bool = false

## Prompt shown instead of [member prompt_text] while locked.
@export var locked_prompt_text: String = "LOCKED"

## Prompt shown while iced over. Distinct from locked on purpose: one is a door
## that needs a key, the other is a door that needs a moment.
@export var frozen_prompt_text: String = "FROZEN"

## Size of the opening, in pixels, measured up from the base. Match this to the
## gap the room's wall tiles leave.
@export var size: Vector2 = Vector2(32, 64):
	set(value):
		size = Vector2(maxf(value.x, 1.0), maxf(value.y, 1.0))
		fit_opening()

## Where the interaction prompt sits, relative to the base. The default clears a
## one-tile lintel above a four-tile opening.
@export var prompt_offset: Vector2 = Vector2(0, -88)

@onready var _collision: CollisionShape2D = $CollisionShape2D
@onready var _blocker: CollisionShape2D = $Blocker/CollisionShape2D


func _ready() -> void:
	fit_opening()


## Part of the interaction contract — the player calls this on interact.
func interact(_interactor: Node = null) -> void:
	if is_frozen():
		DebugLog.info("door", "%s is frozen shut" % name)
		return

	if locked:
		DebugLog.info("door", "%s is locked" % name)
		return

	if destination_scene.is_empty():
		DebugLog.error("door", "%s has no destination_scene" % name)
		return

	SceneManager.transition_to_room(destination_scene, destination_spawn_id)


## Part of the prompt contract — the interaction prompt calls this. A door that
## cannot be used says so rather than failing silently when the player presses.
func get_prompt_text() -> String:
	if is_frozen():
		return frozen_prompt_text
	return locked_prompt_text if locked else prompt_text


## Whether the doorway is currently iced over. Read from the receiver rather than
## from a flag of its own, so a door frozen by a field, by a targeted freeze or by
## a script all answer the same.
func is_frozen() -> bool:
	var receiver := RuleReceiver.find_on(self)
	return receiver != null and receiver.is_frozen()


## Whether the door would travel if used right now.
func is_usable() -> bool:
	return not locked and not is_frozen() and not destination_scene.is_empty()


## Also part of the prompt contract. Anchoring above the frame keeps the label
## off both the lintel and the player's head.
func get_prompt_anchor() -> Vector2:
	return global_position + prompt_offset


## Seats both the interaction volume and the barrier on the base of the opening.
func fit_opening() -> void:
	# Setters fire during scene load, before children exist.
	if not is_node_ready():
		return

	# Shapes are resource_local_to_scene in Door.tscn so each door owns its own;
	# sharing them would make every door in the game resize together.
	_seat(_collision)
	_seat(_blocker)


func _seat(collision: CollisionShape2D) -> void:
	var shape := collision.shape as RectangleShape2D
	if shape == null:
		shape = RectangleShape2D.new()
		collision.shape = shape
	shape.size = size
	collision.position = Vector2(0.0, -size.y * 0.5)

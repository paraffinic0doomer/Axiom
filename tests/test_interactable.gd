extends Area2D
## Scaffolding: the smallest object that satisfies the player's interaction
## contract — be in the "interactable" group, optionally expose interact().
## Delete along with the rest of tests/ once real interactables exist.

signal activated(interactor: Node)

@export var label: String = "Object"

var use_count: int = 0


func interact(interactor: Node) -> void:
	use_count += 1
	DebugLog.info("test", "%s interacted by %s (x%d)" % [label, interactor.name, use_count])
	activated.emit(interactor)

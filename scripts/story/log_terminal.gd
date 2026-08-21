@tool
class_name LogTerminal
extends Area2D
## A console the player can read a log off.
##
## The first way anything in this game says something to the player that is not a
## rule or a door. It holds one [StoryLog] resource, reads its id into
## [StoryState] when used, and announces it — the text is authored content in a
## `.tres`, so writing the ship's history is authoring files, not editing code.
##
## Uses the same interaction contract as a door and a rule core — `interact`,
## `get_prompt_text`, `get_prompt_anchor` — so the player's existing reach and
## the existing prompt handle it with nothing new on either side.
##
## **No terminal artwork exists and none was drawn.** A terminal is a wall tile,
## modulated: dark and dim when it has nothing to say, lit in the rule's colour
## when it does. Whether that stays true is an art decision for later; nothing
## here depends on it.
##
## No log UI exists yet either. Reading one records the discovery and emits the
## resource; the panel that displays it is a later phase, and this node is what
## it will listen to.

## The log was read for the first time.
signal read(story_log: StoryLog)
## It was used again, having already been read.
signal reread(story_log: StoryLog)

@export var story_log: StoryLog:
	set(value):
		story_log = value
		update_configuration_warnings()

## Shown while in range. `%s` is replaced with the log's title.
@export var prompt_format: String = "READ %s"
@export var prompt_offset: Vector2 = Vector2(0, -22)

@export_group("Presentation")
## Tint while it still holds something unread.
@export var unread_color: Color = Color(0.58, 0.84, 1.0, 1.0)
## Tint once it has been read.
@export var read_color: Color = Color(0.42, 0.46, 0.55, 1.0)
## Effect played when it is first read.
@export var read_effect: PackedScene

@onready var _sprite: Sprite2D = $Sprite


func _ready() -> void:
	if Engine.is_editor_hint():
		_refresh()
		return

	add_to_group(&"interactable")
	_refresh()


# --- interaction contract -----------------------------------------------------

func interact(_interactor: Node = null) -> void:
	if story_log == null or not story_log.is_valid():
		DebugLog.error("story", "%s has no usable log" % name)
		return

	if StoryState.discover_log(story_log.id):
		DebugLog.info("story", "Log recovered: %s" % story_log.title)
		_play_read_effect()
		read.emit(story_log)
	else:
		reread.emit(story_log)

	_refresh()


func get_prompt_text() -> String:
	if story_log == null:
		return ""
	var title := story_log.title if not story_log.title.is_empty() else String(story_log.id)
	return prompt_format % title.to_upper()


func get_prompt_anchor() -> Vector2:
	return global_position + prompt_offset


func is_read() -> bool:
	return story_log != null and story_log.is_valid() \
		and StoryState.has_discovered_log(story_log.id)


func _refresh() -> void:
	var sprite := get_node_or_null(^"Sprite") as Sprite2D
	if sprite == null:
		return
	sprite.modulate = read_color if (not Engine.is_editor_hint() and is_read()) else unread_color


func _play_read_effect() -> void:
	if read_effect == null or get_parent() == null:
		return
	var effect := read_effect.instantiate() as Node2D
	get_parent().add_child(effect)
	effect.global_position = global_position


func _get_configuration_warnings() -> PackedStringArray:
	if story_log == null:
		return PackedStringArray(["No StoryLog assigned — this terminal has nothing to read."])
	if not story_log.is_valid():
		return PackedStringArray(["The assigned StoryLog has no id and can never be recorded."])
	return PackedStringArray()

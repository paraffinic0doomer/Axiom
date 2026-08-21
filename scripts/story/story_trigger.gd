class_name StoryTrigger
extends Area2D
## A place in a room that moves the story on when the player reaches it.
##
## The counterpart to [LogTerminal]: that one waits to be read, this one fires on
## arrival. Rooms use it for the beats that are not optional — reaching the
## containment floor, stepping onto the command deck, entering the Custodian's
## chamber — so the sequence advances by walking through it rather than by a
## script somewhere knowing the order of the rooms.
##
## It writes to [StoryState] and nothing else. What a chapter *means* is the
## story's business; what this owns is that arriving here counts.
##
## Fires once. The flag is the story state itself rather than a bool on this
## node, so re-entering a room the player has already been through does not
## replay its beat.

signal triggered()

## Chapter to advance to. Chapters only move forward, so a trigger for a chapter
## already passed is silently ignored.
@export var chapter: Story.Chapter = Story.Chapter.EXPLORATION
@export var advances_chapter: bool = true

## Log recorded on arrival, for beats the player is told rather than reads.
@export var story_log: StoryLog

## Rule marked as discovered on arrival — for seeing one behind glass rather than
## holding it.
@export var discovers_rule: bool = false
@export var rule: Rule.Type = Rule.Type.GRAVITY

## Shake when it fires, for beats that should land physically.
@export var shake: float = 0.0

var _fired: bool = false


func _ready() -> void:
	monitorable = false
	body_entered.connect(_on_body_entered)


func has_fired() -> bool:
	return _fired


## Fires the beat directly. Separated from the body signal so a cutscene or a
## test can drive it without moving a body into the volume.
func fire() -> bool:
	if _fired:
		return false
	_fired = true

	var changed := false

	if advances_chapter:
		changed = StoryState.advance_to_chapter(chapter) or changed

	if story_log != null and story_log.is_valid():
		changed = StoryState.discover_log(story_log.id) or changed

	if discovers_rule:
		changed = RuleManager.discover_rule(rule) or changed
		changed = StoryState.discover_rule(rule) or changed

	if shake > 0.0:
		var camera := get_viewport().get_camera_2d()
		if camera != null and camera.has_method(&"shake"):
			camera.shake(shake)

	DebugLog.info("story", "%s fired (changed = %s)" % [name, changed])
	triggered.emit()
	return true


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		fire()

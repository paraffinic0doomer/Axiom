class_name RuleLock
extends Node
## Keeps a door shut until the player has earned it.
##
## This is the spine of the story sequence. Each discovery room holds one rule
## core and one locked exit, so the room cannot be walked through without the
## thing it exists to teach — and the lock is a component on the door rather than
## a script in the room, so a level author wires progression by dropping a node
## and picking a requirement.
##
## Three kinds of requirement, any combination:
##
##     rule       the player must have acquired it
##     log        the player must have read it
##     chapter    the story must have reached it
##
## It watches the state rather than polling it, so a door left behind in another
## room still opens the moment its requirement is met, and a player returning to
## a room they could not pass finds it already open.
##
## The lock only ever *unlocks*. Nothing in this game takes a rule back, so a
## door that has opened stays open; making it re-lockable would invite a state
## where the player is sealed in a room they have already solved.

signal unlocked()

## Rule that opens it. Leave at the default with [member requires_rule] false for
## a lock that does not care about rules.
@export var rule: Rule.Type = Rule.Type.GRAVITY
@export var requires_rule: bool = true

## Log id that opens it. Empty means no log requirement.
@export var required_log: StringName = &""

## Chapter that opens it. AWAKENING (the first) means no chapter requirement.
@export var required_chapter: Story.Chapter = Story.Chapter.AWAKENING

## Shown while shut. `%s` is replaced with what is missing.
@export var locked_prompt: String = "SEALED"

var _door: Door = null
var _unlocked: bool = false


func _ready() -> void:
	_door = _find_door()
	if _door == null:
		DebugLog.warn("door", "%s has no Door to lock" % name)
		return

	# Deferred, and the ordering matters: children are readied before their parent,
	# so a Doorway readying after this lock would forward its own `locked` export
	# straight over the top and quietly open the door this node exists to shut.
	_apply_initial_state.call_deferred()

	# Every route to satisfying the requirement, watched rather than polled.
	RuleManager.rule_acquired.connect(_on_state_changed.unbind(1))
	StoryState.log_discovered.connect(_on_state_changed.unbind(2))
	StoryState.chapter_changed.connect(_on_state_changed.unbind(2))
	StoryState.state_replaced.connect(_on_state_changed)


## Whether every requirement is currently met.
func is_satisfied() -> bool:
	if requires_rule and not RuleManager.is_acquired(rule):
		return false
	if not required_log.is_empty() and not StoryState.has_discovered_log(required_log):
		return false
	if required_chapter > Story.Chapter.AWAKENING and not StoryState.is_at_least(required_chapter):
		return false
	return true


func is_unlocked() -> bool:
	return _unlocked


## Opens it regardless of the requirement. For scripted moments.
func unlock() -> void:
	if _unlocked or _door == null:
		return
	_unlocked = true
	_door.locked = false
	DebugLog.info("door", "%s unlocked" % _door.name)
	unlocked.emit()


func _apply_initial_state() -> void:
	if _door == null or not is_instance_valid(_door):
		return
	_door.locked = true
	_door.locked_prompt_text = locked_prompt
	_evaluate()


func _on_state_changed() -> void:
	_evaluate()


func _evaluate() -> void:
	if _unlocked or not is_satisfied():
		return
	unlock()


## The door this is attached to: a sibling, a parent, or the parent's child.
## Written to accept all three because a lock is equally sensibly placed on a
## [Doorway] or directly on a [Door].
func _find_door() -> Door:
	var parent := get_parent()
	if parent is Door:
		return parent

	for sibling in parent.get_children():
		if sibling is Door:
			return sibling

	return null

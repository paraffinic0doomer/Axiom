class_name EndingTrigger
extends Area2D
## The launch bay. Walking into it ends the game — but only after the Custodian.
##
## It sits on the Command Deck for the whole run, inert, because the alternative
## is spawning it at the last moment into a room the player is already standing
## in. Arming it on a chapter instead means the ending belongs to the story's
## state rather than to whoever remembered to add a node, and a player who walks
## through this spot in the first ten minutes gets nothing, as they should.
##
## The last walk is deliberate. The Custodian's defeat sequence puts Major X back
## on the deck he came through, and crossing it one more time — quiet now, the
## Chasers stopped — is the beat that makes leaving feel like leaving.

signal ending_started()

## The chapter that arms the bay. REVEAL is set by the Custodian's defeat.
@export var required_chapter: Story.Chapter = Story.Chapter.REVEAL
@export var cutscene_scene: PackedScene

var _fired: bool = false


func _ready() -> void:
	monitorable = false
	body_entered.connect(_on_body_entered)


func has_fired() -> bool:
	return _fired


## Whether walking in here would do anything right now.
func is_armed() -> bool:
	return not _fired and StoryState.is_at_least(required_chapter)


## Starts the ending. Public so the defeat sequence, a test, or a debug key can
## drive it without walking a body into the volume.
func fire() -> bool:
	if not is_armed():
		return false
	_fired = true

	if cutscene_scene == null:
		DebugLog.warn("story", "%s has no cutscene set; the ending cannot play" % name)
		return false

	var cutscene := cutscene_scene.instantiate()
	if not (cutscene is FinalCutscene):
		DebugLog.error("story", "%s: cutscene_scene is not a FinalCutscene" % name)
		cutscene.free()
		return false

	# Parented to the tree root, not to the room: the cutscene outlives every
	# room it might be started from, and its last act is to change scene.
	get_tree().root.add_child(cutscene)
	DebugLog.info("story", "Ending started")
	ending_started.emit()
	(cutscene as FinalCutscene).play()
	return true


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		fire()

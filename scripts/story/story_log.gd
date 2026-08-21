class_name StoryLog
extends Resource
## The shape of one recoverable log aboard ECLIPSE-09.
##
## StoryState tracks logs by id alone, which is all progression needs. This class
## exists so that when logs are authored they have one agreed shape rather than
## three, and so a log is a thing rather than an opaque string.
##
## **No logs are authored yet** — that is narrative content, not foundation.
## Adding one is a .tres in `data/`, with no code change here.

## Matches the id passed to [method StoryState.discover_log].
@export var id: StringName = &""

@export var title: String = ""

## Which crew member recorded it, if any. Left unset for ship-AI or salvage logs.
@export var author: Story.Crew = Story.Crew.KAEL
@export var has_author: bool = true

## The chapter this log is expected to be found in. Ordering aid for authoring;
## nothing enforces it.
@export var chapter: Story.Chapter = Story.Chapter.AWAKENING

@export_multiline var body: String = ""


## A log without an id can never be discovered, so it is worth catching in the
## editor rather than at runtime.
func is_valid() -> bool:
	return not id.is_empty()


func get_author_name() -> String:
	return Story.crew_name(author) if has_author else ""

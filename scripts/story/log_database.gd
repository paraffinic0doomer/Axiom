class_name LogDatabase
extends Resource
## Every log aboard ECLIPSE-09, in one place.
##
## [StoryState] tracks logs by id, which is all progression needs and all it
## should know. This is the other half: the ids turned back into text, ordered,
## counted, and answerable — what does log `mission_order` actually say, how many
## are there, how many has the player found?
##
## Authored as a single `.tres` listing the log resources, so adding a log is
## writing one file and appending it to another. Nothing in code holds a list of
## log names.
##
## It is a [Resource] rather than an autoload because it is *content*: it holds
## no state, changes nothing, and two systems reading it get the same answers. A
## cached default instance is available through [method load_default] so callers
## do not each load their own copy.

const DEFAULT_PATH := "res://data/logs/log_database.tres"

@export var logs: Array[StoryLog] = []

static var _cached: LogDatabase = null


## The project's log database, loaded once and shared.
static func load_default() -> LogDatabase:
	if _cached != null:
		return _cached
	if not ResourceLoader.exists(DEFAULT_PATH):
		DebugLog.error("story", "No log database at %s" % DEFAULT_PATH)
		return null
	_cached = load(DEFAULT_PATH) as LogDatabase
	return _cached


## Drops the cached instance. For tests, and for a future in-editor reload.
static func clear_cache() -> void:
	_cached = null


func get_by_id(id: StringName) -> StoryLog:
	for entry in logs:
		if entry != null and entry.id == id:
			return entry
	return null


func has(id: StringName) -> bool:
	return get_by_id(id) != null


func total() -> int:
	return logs.size()


## Every log, in the order the player is expected to meet them: by chapter, then
## by the order they were authored into the database. Authoring order is
## deliberate rather than alphabetical — the file is the running order.
func in_order() -> Array[StoryLog]:
	var ordered: Array[StoryLog] = []
	for entry in logs:
		if entry != null and entry.is_valid():
			ordered.append(entry)

	ordered.sort_custom(func(a: StoryLog, b: StoryLog) -> bool:
		if a.chapter == b.chapter:
			return logs.find(a) < logs.find(b)
		return a.chapter < b.chapter)

	return ordered


## The ones the player has actually recovered.
func get_discovered() -> Array[StoryLog]:
	return in_order().filter(func(entry: StoryLog) -> bool:
		return StoryState.has_discovered_log(entry.id))


func get_discovered_count() -> int:
	return get_discovered().size()


## 0..1 through the archive. For a completion readout that does not have to
## count anything itself.
func get_completion() -> float:
	if logs.is_empty():
		return 0.0
	return float(get_discovered_count()) / float(total())


## True when every log in the database has been found. Nothing gates on this
## today; it is what an ending, an achievement or a bonus would ask.
func is_complete() -> bool:
	return total() > 0 and get_discovered_count() == total()


## Ids in the database that no longer resolve, and duplicate ids. Both are
## authoring mistakes that cannot throw at runtime and would otherwise show up as
## a log that can never be read.
func find_problems() -> PackedStringArray:
	var problems := PackedStringArray()
	var seen: Array[StringName] = []

	for index in logs.size():
		var entry := logs[index]
		if entry == null:
			problems.append("entry %d is empty" % index)
			continue
		if not entry.is_valid():
			problems.append("entry %d has no id" % index)
			continue
		if entry.id in seen:
			problems.append("duplicate id '%s'" % entry.id)
		seen.append(entry.id)

	return problems

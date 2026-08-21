extends Node
## Autoload: the single authority on how far through ECLIPSE-09 the player is.
##
## Justified as a singleton on the same grounds as GameManager: progression has
## to outlive every room change, and a log found in one room has to still be
## found from any other. It is queried from everywhere and owned by nothing.
##
## Presentation-free by the project's rule — it holds authoritative data and
## emits signals. It never touches a node, a scene or a UI element, so a future
## headless server build can run it, and so the story can be driven from tests.
##
## **Discovery is narrative, not runtime.** [method discover_rule] records that
## the player has *found* a rule core. Which rules are currently acting on the
## world is RuleManager's job, and the two are deliberately unrelated: a rule can
## be discovered but inactive, or active in a scripted sequence before it has
## been discovered.
##
## No cutscenes, no dialogue, no UI. This is the state those things will read.

signal chapter_changed(previous: Story.Chapter, current: Story.Chapter)
signal rule_discovered(rule: Rule.Type, discovered_count: int)
signal log_discovered(log_id: StringName, discovered_count: int)
signal crew_status_changed(member: Story.Crew, previous: Story.CrewStatus, current: Story.CrewStatus)
signal boss_defeated_changed()
signal final_reveal_completed_changed()
## Emitted after [method reset] or [method from_dict] replace the whole state at
## once, so listeners can re-read rather than trying to follow every field.
signal state_replaced()

## Bumped when the serialised shape changes, so a save written by an older build
## can be recognised rather than silently misread.
const SAVE_VERSION := 1

var chapter: Story.Chapter = Story.Chapter.AWAKENING

var boss_defeated: bool = false
var final_reveal_completed: bool = false

## Rule.Type -> true. A set; the value is never read.
var _discovered_rules: Dictionary = {}

## StringName -> true. A set; the value is never read.
var _discovered_logs: Dictionary = {}

## Story.Crew -> Story.CrewStatus.
var _crew_status: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reset()


## Returns the state to the opening of the game: the phenomenon has happened,
## the crew is down, and Major X has just come round.
func reset() -> void:
	chapter = Story.Chapter.AWAKENING
	boss_defeated = false
	final_reveal_completed = false
	_discovered_rules.clear()
	_discovered_logs.clear()

	_crew_status.clear()
	for member in Story.all_crew():
		_crew_status[member] = Story.CrewStatus.UNCONSCIOUS
	_crew_status[Story.player_member()] = Story.CrewStatus.AWAKE

	DebugLog.info("story", "State reset to %s" % Story.chapter_name(chapter))
	state_replaced.emit()


# --- chapters ---------------------------------------------------------------

## Chapters only ever move forward. A backward request is a wiring bug — a
## re-entered trigger or a stale signal — so it is refused and reported rather
## than quietly rewinding the player's progress.
func advance_to_chapter(next: Story.Chapter) -> bool:
	if next == chapter:
		return false

	if next < chapter:
		DebugLog.warn("story", "Refusing to move back from %s to %s" % [
			Story.chapter_name(chapter), Story.chapter_name(next)
		])
		return false

	var previous := chapter
	chapter = next
	DebugLog.info("story", "Chapter %s -> %s" % [
		Story.chapter_name(previous), Story.chapter_name(next)
	])
	chapter_changed.emit(previous, next)
	return true


## Moves to the next chapter in sequence. No-op at the last one.
func advance_chapter() -> bool:
	if chapter >= Story.Chapter.REVEAL:
		return false
	return advance_to_chapter((chapter + 1) as Story.Chapter)


func is_at_least(target: Story.Chapter) -> bool:
	return chapter >= target


# --- rule cores -------------------------------------------------------------

## Records that the player has found a rule core. Idempotent: re-entering the
## room that holds it must not fire the discovery again.
func discover_rule(rule: Rule.Type) -> bool:
	if _discovered_rules.has(rule):
		return false

	_discovered_rules[rule] = true
	DebugLog.info("story", "Rule core discovered: %s (%d/%d)" % [
		Rule.name_of(rule), get_discovered_rule_count(), Rule.Type.size()
	])
	rule_discovered.emit(rule, get_discovered_rule_count())
	return true


func has_discovered_rule(rule: Rule.Type) -> bool:
	return _discovered_rules.has(rule)


func get_discovered_rules() -> Array:
	return _discovered_rules.keys()


func get_discovered_rule_count() -> int:
	return _discovered_rules.size()


func has_all_rules() -> bool:
	return _discovered_rules.size() == Rule.Type.size()


# --- logs -------------------------------------------------------------------

## Records a found log by id. The text itself is authored content and lives
## outside this system; see StoryLog.
func discover_log(log_id: StringName) -> bool:
	if log_id.is_empty():
		DebugLog.warn("story", "discover_log() with an empty id")
		return false

	if _discovered_logs.has(log_id):
		return false

	_discovered_logs[log_id] = true
	DebugLog.info("story", "Log discovered: %s (%d total)" % [log_id, get_discovered_log_count()])
	log_discovered.emit(log_id, get_discovered_log_count())
	return true


func has_discovered_log(log_id: StringName) -> bool:
	return _discovered_logs.has(log_id)


func get_discovered_logs() -> Array:
	return _discovered_logs.keys()


func get_discovered_log_count() -> int:
	return _discovered_logs.size()


# --- crew -------------------------------------------------------------------

func set_crew_status(member: Story.Crew, status: Story.CrewStatus) -> bool:
	var previous: Story.CrewStatus = _crew_status.get(member, Story.CrewStatus.UNCONSCIOUS)
	if previous == status:
		return false

	_crew_status[member] = status
	DebugLog.info("story", "%s: %s -> %s" % [
		Story.crew_name(member),
		Story.CrewStatus.keys()[previous],
		Story.CrewStatus.keys()[status],
	])
	crew_status_changed.emit(member, previous, status)
	return true


func get_crew_status(member: Story.Crew) -> Story.CrewStatus:
	return _crew_status.get(member, Story.CrewStatus.UNCONSCIOUS)


func get_crew_with_status(status: Story.CrewStatus) -> Array:
	var found: Array = []
	for member in Story.all_crew():
		if get_crew_status(member) == status:
			found.append(member)
	return found


# --- endgame ----------------------------------------------------------------

## The Custodian is down. Does not advance the chapter on its own: what a beat
## means for pacing is the sequence's decision, not this system's.
func set_boss_defeated(defeated: bool = true) -> bool:
	if boss_defeated == defeated:
		return false

	if defeated and chapter < Story.Chapter.CUSTODIAN:
		DebugLog.warn("story", "Custodian defeated during %s — expected %s or later" % [
			Story.chapter_name(chapter), Story.chapter_name(Story.Chapter.CUSTODIAN)
		])

	boss_defeated = defeated
	DebugLog.info("story", "Custodian defeated = %s" % defeated)
	boss_defeated_changed.emit()
	return true


## The exit, and the planet. The jam build ends here and deliberately explains
## nothing about what is down there.
func set_final_reveal_completed(completed: bool = true) -> bool:
	if final_reveal_completed == completed:
		return false

	if completed and not boss_defeated:
		DebugLog.warn("story", "Final reveal reached with the Custodian still standing")

	final_reveal_completed = completed
	DebugLog.info("story", "Final reveal completed = %s" % completed)
	final_reveal_completed_changed.emit()
	return true


## True once the jam story has been played to its end.
func is_story_complete() -> bool:
	return boss_defeated and final_reveal_completed and chapter == Story.Chapter.REVEAL


# --- serialisation ----------------------------------------------------------

## Plain-data snapshot. There is no save system yet; this exists so that adding
## one is a file write rather than a redesign, and so the whole state can be
## round-tripped in a test.
func to_dict() -> Dictionary:
	var crew: Dictionary = {}
	for member in _crew_status:
		crew[int(member)] = int(_crew_status[member])

	var rules: Array = []
	for rule in _discovered_rules:
		rules.append(int(rule))

	var logs: Array = []
	for log_id in _discovered_logs:
		logs.append(String(log_id))

	return {
		"version": SAVE_VERSION,
		"chapter": int(chapter),
		"rules": rules,
		"logs": logs,
		"crew": crew,
		"boss_defeated": boss_defeated,
		"final_reveal_completed": final_reveal_completed,
	}


## Restores a snapshot. Defensive on every field: this data will eventually come
## off disk, where it can be truncated, hand-edited or written by an older build.
## Returns false and leaves the state untouched if it is not usable.
func from_dict(data: Dictionary) -> bool:
	if data.is_empty():
		DebugLog.error("story", "from_dict() with no data")
		return false

	var version := int(data.get("version", 0))
	if version != SAVE_VERSION:
		DebugLog.error("story", "Story save version %d, expected %d" % [version, SAVE_VERSION])
		return false

	reset()

	chapter = clampi(
		int(data.get("chapter", Story.Chapter.AWAKENING)),
		Story.Chapter.AWAKENING,
		Story.Chapter.REVEAL
	) as Story.Chapter

	for rule in _as_array(data.get("rules")):
		var value := int(rule)
		if value >= 0 and value < Rule.Type.size():
			_discovered_rules[value] = true

	for log_id in _as_array(data.get("logs")):
		var text := String(log_id)
		if not text.is_empty():
			_discovered_logs[StringName(text)] = true

	var crew: Dictionary = data.get("crew", {}) if data.get("crew") is Dictionary else {}
	for key in crew:
		# JSON turns integer keys into strings, so accept either.
		var member := int(String(key)) if key is String else int(key)
		if member >= 0 and member < Story.Crew.size():
			_crew_status[member] = clampi(
				int(crew[key]), Story.CrewStatus.UNCONSCIOUS, Story.CrewStatus.AWAKE
			)

	boss_defeated = bool(data.get("boss_defeated", false))
	final_reveal_completed = bool(data.get("final_reveal_completed", false))

	DebugLog.info("story", "State restored at %s (%d rules, %d logs)" % [
		Story.chapter_name(chapter), get_discovered_rule_count(), get_discovered_log_count()
	])
	state_replaced.emit()
	return true


func _as_array(value: Variant) -> Array:
	return value if value is Array else []

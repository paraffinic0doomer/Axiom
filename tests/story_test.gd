extends Node
## Headless behaviour test for the story state system.
##
##     godot --headless --path . res://tests/story_test.tscn
##
## Runs as a scene, not via --script: a custom SceneTree main loop skips autoload
## registration, and StoryState is an autoload.

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false

	_test_identities()
	_test_opening_state()
	_test_chapters()
	_test_rule_discovery()
	_test_rules_are_not_runtime_rules()
	_test_logs()
	_test_crew()
	_test_endgame()
	_test_reset()
	_test_serialisation()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- tests ------------------------------------------------------------------

func _test_identities() -> void:
	_section("1. briefed identities")
	_check("title", Story.TITLE == "AXIOM: ECLIPSE-09", Story.TITLE)
	_check("ship", Story.SHIP_NAME == "ECLIPSE-09", Story.SHIP_NAME)
	_check("player is Kael", Story.player_member() == Story.Crew.KAEL,
		Story.crew_name(Story.player_member()))
	_check("Kael's name", Story.crew_name(Story.Crew.KAEL) == "Major Kael Voss",
		Story.crew_name(Story.Crew.KAEL))
	_check("Kael's callsign", Story.crew_callsign(Story.Crew.KAEL) == "Major X",
		Story.crew_callsign(Story.Crew.KAEL))
	_check("Elara's role", Story.crew_role(Story.Crew.ELARA) == "Reality physics specialist",
		Story.crew_role(Story.Crew.ELARA))
	_check("Riven's role", Story.crew_role(Story.Crew.RIVEN) == "Engineer / pilot",
		Story.crew_role(Story.Crew.RIVEN))
	_check("crew of three", Story.all_crew().size() == 3, "%d members" % Story.all_crew().size())
	_check("five chapters", Story.all_chapters().size() == 5,
		"%d chapters" % Story.all_chapters().size())
	_check("chapters run Awakening -> Reveal",
		Story.Chapter.AWAKENING < Story.Chapter.EXPLORATION
		and Story.Chapter.EXPLORATION < Story.Chapter.CONTAINMENT
		and Story.Chapter.CONTAINMENT < Story.Chapter.CUSTODIAN
		and Story.Chapter.CUSTODIAN < Story.Chapter.REVEAL,
		"ordinals are meaningful, so ordering must hold")


func _test_opening_state() -> void:
	_section("2. opening state matches the premise")
	StoryState.reset()

	_check("starts at Awakening", StoryState.chapter == Story.Chapter.AWAKENING,
		Story.chapter_name(StoryState.chapter))
	_check("Major X is awake",
		StoryState.get_crew_status(Story.Crew.KAEL) == Story.CrewStatus.AWAKE,
		"he wakes first")
	_check("Elara still unconscious",
		StoryState.get_crew_status(Story.Crew.ELARA) == Story.CrewStatus.UNCONSCIOUS, "")
	_check("Riven still unconscious",
		StoryState.get_crew_status(Story.Crew.RIVEN) == Story.CrewStatus.UNCONSCIOUS, "")
	_check("no rules found yet", StoryState.get_discovered_rule_count() == 0,
		"%d" % StoryState.get_discovered_rule_count())
	_check("no logs found yet", StoryState.get_discovered_log_count() == 0,
		"%d" % StoryState.get_discovered_log_count())
	_check("Custodian standing", not StoryState.boss_defeated, "")
	_check("no reveal yet", not StoryState.final_reveal_completed, "")
	_check("story incomplete", not StoryState.is_story_complete(), "")


func _test_chapters() -> void:
	_section("3. chapters advance forward only")
	StoryState.reset()

	var seen: Array = []
	var watcher := func(p: int, c: int) -> void: seen.append([p, c])
	StoryState.chapter_changed.connect(watcher)

	_check("advances", StoryState.advance_to_chapter(Story.Chapter.EXPLORATION),
		Story.chapter_name(StoryState.chapter))
	_check("emits once", seen.size() == 1, "%d emissions" % seen.size())
	_check("payload is previous then current",
		seen.size() == 1 and seen[0] == [Story.Chapter.AWAKENING, Story.Chapter.EXPLORATION],
		"%s" % [seen])

	_check("re-advancing to the same chapter is a no-op",
		not StoryState.advance_to_chapter(Story.Chapter.EXPLORATION),
		"%d emissions" % seen.size())

	# A backward request is a wiring bug, not a rewind.
	_check("refuses to move back",
		not StoryState.advance_to_chapter(Story.Chapter.AWAKENING),
		"still at %s" % Story.chapter_name(StoryState.chapter))
	_check("chapter unchanged after refusal", StoryState.chapter == Story.Chapter.EXPLORATION,
		Story.chapter_name(StoryState.chapter))

	_check("advance_chapter steps one", StoryState.advance_chapter()
		and StoryState.chapter == Story.Chapter.CONTAINMENT,
		Story.chapter_name(StoryState.chapter))
	_check("is_at_least looks backwards", StoryState.is_at_least(Story.Chapter.EXPLORATION),
		"at %s" % Story.chapter_name(StoryState.chapter))
	_check("is_at_least looks forwards", not StoryState.is_at_least(Story.Chapter.REVEAL), "")

	StoryState.advance_to_chapter(Story.Chapter.REVEAL)
	_check("stops at the last chapter", not StoryState.advance_chapter(),
		Story.chapter_name(StoryState.chapter))

	StoryState.chapter_changed.disconnect(watcher)


func _test_rule_discovery() -> void:
	_section("4. rule cores")
	StoryState.reset()

	var found: Array = []
	var watcher := func(r: int, n: int) -> void: found.append([r, n])
	StoryState.rule_discovered.connect(watcher)

	_check("discovers a core", StoryState.discover_rule(Rule.Type.GRAVITY),
		"gravity found")
	_check("records it", StoryState.has_discovered_rule(Rule.Type.GRAVITY), "")
	_check("count follows", StoryState.get_discovered_rule_count() == 1,
		"%d" % StoryState.get_discovered_rule_count())
	_check("emits with a running total", found.size() == 1 and found[0][1] == 1, "%s" % [found])

	# Walking back into the room that held it must not re-fire.
	_check("re-discovery is a no-op", not StoryState.discover_rule(Rule.Type.GRAVITY),
		"%d emissions" % found.size())
	_check("no duplicate emission", found.size() == 1, "%d emissions" % found.size())

	_check("others still missing", not StoryState.has_discovered_rule(Rule.Type.FIRE), "")
	_check("not all found yet", not StoryState.has_all_rules(),
		"%d/%d" % [StoryState.get_discovered_rule_count(), Rule.Type.size()])

	for rule in Rule.Type.values():
		StoryState.discover_rule(rule)
	_check("all four found", StoryState.has_all_rules(),
		"%d/%d" % [StoryState.get_discovered_rule_count(), Rule.Type.size()])
	_check("tracks exactly the four rules", StoryState.get_discovered_rule_count() == 4,
		"%s" % [StoryState.get_discovered_rules()])

	StoryState.rule_discovered.disconnect(watcher)


func _test_rules_are_not_runtime_rules() -> void:
	_section("5. discovery is narrative, not runtime")
	StoryState.reset()
	RuleManager.clear()

	StoryState.discover_rule(Rule.Type.FIRE)
	_check("discovering does not arm a rule", not RuleManager.is_active(Rule.Type.FIRE),
		"RuleManager active = %s" % RuleManager.is_active(Rule.Type.FIRE))

	# And the reverse: a scripted sequence can run a rule before it is found.
	var source := Node2D.new()
	source.name = "ScriptedSource"
	add_child(source)
	RuleManager.register_rule(Rule.Type.TIME, source)
	_check("arming a rule does not discover it", not StoryState.has_discovered_rule(Rule.Type.TIME),
		"discovered = %s" % StoryState.has_discovered_rule(Rule.Type.TIME))

	RuleManager.unregister_rule(Rule.Type.TIME, source)
	source.queue_free()


func _test_logs() -> void:
	_section("6. logs")
	StoryState.reset()

	var found: Array = []
	var watcher := func(id: StringName, n: int) -> void: found.append([id, n])
	StoryState.log_discovered.connect(watcher)

	_check("discovers a log", StoryState.discover_log(&"bridge_01"), "")
	_check("records it", StoryState.has_discovered_log(&"bridge_01"), "")
	_check("re-reading is a no-op", not StoryState.discover_log(&"bridge_01"),
		"%d emissions" % found.size())
	_check("rejects an empty id", not StoryState.discover_log(&""), "")

	StoryState.discover_log(&"medbay_02")
	_check("counts distinct logs", StoryState.get_discovered_log_count() == 2,
		"%s" % [StoryState.get_discovered_logs()])
	_check("unknown log is not discovered", not StoryState.has_discovered_log(&"nope"), "")

	# The tracking is by id; text is authored content and lives outside.
	var entry := StoryLog.new()
	_check("a log without an id is invalid", not entry.is_valid(), "id = '%s'" % entry.id)
	entry.id = &"bridge_01"
	entry.title = "Test"
	_check("a log with an id is valid", entry.is_valid(), "id = '%s'" % entry.id)

	StoryState.log_discovered.disconnect(watcher)


func _test_crew() -> void:
	_section("7. crew status")
	StoryState.reset()

	var changes: Array = []
	var watcher := func(m: int, p: int, c: int) -> void: changes.append([m, p, c])
	StoryState.crew_status_changed.connect(watcher)

	_check("two still down",
		StoryState.get_crew_with_status(Story.CrewStatus.UNCONSCIOUS).size() == 2,
		"%s" % [StoryState.get_crew_with_status(Story.CrewStatus.UNCONSCIOUS)])

	_check("wakes Elara",
		StoryState.set_crew_status(Story.Crew.ELARA, Story.CrewStatus.AWAKE), "")
	_check("status follows",
		StoryState.get_crew_status(Story.Crew.ELARA) == Story.CrewStatus.AWAKE, "")
	_check("emits the transition",
		changes.size() == 1
		and changes[0] == [Story.Crew.ELARA, Story.CrewStatus.UNCONSCIOUS, Story.CrewStatus.AWAKE],
		"%s" % [changes])
	_check("setting the same status is a no-op",
		not StoryState.set_crew_status(Story.Crew.ELARA, Story.CrewStatus.AWAKE),
		"%d emissions" % changes.size())
	_check("one still down",
		StoryState.get_crew_with_status(Story.CrewStatus.UNCONSCIOUS) == [Story.Crew.RIVEN],
		"%s" % [StoryState.get_crew_with_status(Story.CrewStatus.UNCONSCIOUS)])

	# Status can move back — the ship is hostile and the arc is not written yet.
	_check("can go back under",
		StoryState.set_crew_status(Story.Crew.ELARA, Story.CrewStatus.UNCONSCIOUS), "")

	StoryState.crew_status_changed.disconnect(watcher)


func _test_endgame() -> void:
	_section("8. endgame flags")
	StoryState.reset()

	# Counters live in arrays: a lambda captures locals by value, so incrementing
	# a captured int never reaches this scope.
	var boss_events: Array = []
	var reveal_events: Array = []
	var b := func() -> void: boss_events.append(true)
	var r := func() -> void: reveal_events.append(true)
	StoryState.boss_defeated_changed.connect(b)
	StoryState.final_reveal_completed_changed.connect(r)

	StoryState.advance_to_chapter(Story.Chapter.CUSTODIAN)
	_check("defeats the Custodian", StoryState.set_boss_defeated(), "")
	_check("flag set", StoryState.boss_defeated, "")
	_check("emits", boss_events.size() == 1, "%d emissions" % boss_events.size())
	_check("repeat is a no-op", not StoryState.set_boss_defeated(),
		"%d emissions" % boss_events.size())

	# The reveal is the last beat, and the jam ends on it unexplained.
	_check("story not complete on the boss alone", not StoryState.is_story_complete(), "")

	StoryState.advance_to_chapter(Story.Chapter.REVEAL)
	_check("completes the reveal", StoryState.set_final_reveal_completed(), "")
	_check("emits", reveal_events.size() == 1, "%d emissions" % reveal_events.size())
	_check("story complete", StoryState.is_story_complete(),
		"chapter %s, boss %s, reveal %s" % [
			Story.chapter_name(StoryState.chapter),
			StoryState.boss_defeated, StoryState.final_reveal_completed])

	StoryState.boss_defeated_changed.disconnect(b)
	StoryState.final_reveal_completed_changed.disconnect(r)


func _test_reset() -> void:
	_section("9. reset")
	StoryState.advance_to_chapter(Story.Chapter.REVEAL)
	StoryState.discover_rule(Rule.Type.FREEZE)
	StoryState.discover_log(&"anything")
	StoryState.set_boss_defeated()
	StoryState.set_final_reveal_completed()

	var replaced: Array = []
	var watcher := func() -> void: replaced.append(true)
	StoryState.state_replaced.connect(watcher)

	StoryState.reset()

	_check("back to Awakening", StoryState.chapter == Story.Chapter.AWAKENING,
		Story.chapter_name(StoryState.chapter))
	_check("rules cleared", StoryState.get_discovered_rule_count() == 0, "")
	_check("logs cleared", StoryState.get_discovered_log_count() == 0, "")
	_check("flags cleared",
		not StoryState.boss_defeated and not StoryState.final_reveal_completed, "")
	_check("crew back to the opening",
		StoryState.get_crew_status(Story.Crew.KAEL) == Story.CrewStatus.AWAKE
		and StoryState.get_crew_status(Story.Crew.RIVEN) == Story.CrewStatus.UNCONSCIOUS, "")
	_check("announces a wholesale replacement", replaced.size() == 1,
		"%d emissions" % replaced.size())

	StoryState.state_replaced.disconnect(watcher)


func _test_serialisation() -> void:
	_section("10. snapshot and restore")
	StoryState.reset()
	StoryState.advance_to_chapter(Story.Chapter.CONTAINMENT)
	StoryState.discover_rule(Rule.Type.GRAVITY)
	StoryState.discover_rule(Rule.Type.FREEZE)
	StoryState.discover_log(&"bridge_01")
	StoryState.set_crew_status(Story.Crew.RIVEN, Story.CrewStatus.AWAKE)

	var snapshot := StoryState.to_dict()
	_check("snapshot is versioned", snapshot.get("version") == StoryState.SAVE_VERSION,
		"version = %s" % snapshot.get("version"))

	StoryState.reset()
	_check("state really was cleared", StoryState.get_discovered_rule_count() == 0, "")

	_check("restores", StoryState.from_dict(snapshot), "")
	_check("chapter restored", StoryState.chapter == Story.Chapter.CONTAINMENT,
		Story.chapter_name(StoryState.chapter))
	_check("rules restored",
		StoryState.has_discovered_rule(Rule.Type.GRAVITY)
		and StoryState.has_discovered_rule(Rule.Type.FREEZE)
		and not StoryState.has_discovered_rule(Rule.Type.FIRE),
		"%s" % [StoryState.get_discovered_rules()])
	_check("logs restored", StoryState.has_discovered_log(&"bridge_01"), "")
	_check("crew restored",
		StoryState.get_crew_status(Story.Crew.RIVEN) == Story.CrewStatus.AWAKE, "")

	# This data will come off disk one day, where it can be truncated or stale.
	_check("rejects empty data", not StoryState.from_dict({}), "")
	_check("rejects a wrong version",
		not StoryState.from_dict({"version": 999, "chapter": 0}), "")

	var junk := snapshot.duplicate(true)
	junk["chapter"] = 99
	junk["rules"] = [0, 77, -3]
	junk["logs"] = ["", "ok_log"]
	_check("survives out-of-range data", StoryState.from_dict(junk), "")
	_check("chapter clamped to a real one", StoryState.chapter == Story.Chapter.REVEAL,
		Story.chapter_name(StoryState.chapter))
	_check("bogus rule ids dropped", StoryState.get_discovered_rule_count() == 1,
		"%s" % [StoryState.get_discovered_rules()])
	_check("empty log ids dropped", StoryState.get_discovered_log_count() == 1,
		"%s" % [StoryState.get_discovered_logs()])

	# JSON turns integer keys into strings; a save read back must still work.
	var as_json: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	_check("survives a JSON round trip", StoryState.from_dict(as_json), "")
	_check("crew survived string keys",
		StoryState.get_crew_status(Story.Crew.RIVEN) == Story.CrewStatus.AWAKE,
		"JSON keys arrive as strings")

	StoryState.reset()


# --- harness ----------------------------------------------------------------

func _section(title: String) -> void:
	print("\n== %s" % title)


func _check(what: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("   %s %-44s %s" % ["ok  " if ok else "FAIL", what, detail])

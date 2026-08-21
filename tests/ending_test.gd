extends Node
## The main menu, the launch bay and the final cutscene.
##
## Run with:
##     godot --headless --path . res://tests/ending_test.tscn
##
## The cutscene is played at a raised time scale rather than waited out — nine
## beats at their scripted length is half a minute of a test suite doing nothing.

const MENU_PATH := "res://scenes/ui/MainMenu.tscn"
const CUTSCENE_PATH := "res://scenes/ui/FinalCutscene.tscn"
const COMMAND_DECK := "res://scenes/levels/CommandDeck.tscn"

var _failures := 0
var _checks := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await _test_menu()
	await _test_launch_bay()
	await _test_cutscene()

	print("ENDING  %s (%d checks, %d failed)" % [
		"PASSED" if _failures == 0 else "FAILED", _checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


# --- the menu ------------------------------------------------------------------

func _test_menu() -> void:
	_section("1. main menu")
	_check("the game boots into the menu",
		ProjectSettings.get_setting("application/run/main_scene") == MENU_PATH,
		str(ProjectSettings.get_setting("application/run/main_scene")))

	var menu := _instance(MENU_PATH) as MainMenu
	_check("the menu scene is a MainMenu", menu != null)
	if menu == null:
		return
	add_child(menu)
	await _step(2)

	_check("it offers a way in, the archive and a way out",
		MainMenu.ITEMS.size() == 4
		and MainMenu.ITEMS[0]["id"] == &"start"
		and MainMenu.ITEMS[1]["id"] == &"archive",
		str(MainMenu.ITEMS))
	_check("every entry is drawn", menu.get_node("Layout/Items").get_child_count() == 4,
		"%d rows" % menu.get_node("Layout/Items").get_child_count())

	# The selection has to be visible without colour: the chevrons are the part
	# that survives a washed-out screen.
	var first := menu.get_node("Layout/Items").get_child(0) as Label
	_check("the selected entry is marked, not just tinted",
		first.text.begins_with(">"), "'%s'" % first.text)

	# Wrapping matters more than it sounds: four items and a held key is how a
	# player discovers the last one.
	menu._select(-1)
	var last := menu.get_node("Layout/Items").get_child(3) as Label
	_check("the selection wraps", last.text.begins_with(">"), "'%s'" % last.text)

	# The key art carries the title and the rule icons, so the menu must not be
	# drawing a second title over the painted one.
	_check("the key art is the backdrop",
		(menu.get_node("Art") as TextureRect).texture != null, "")
	_check("and the menu adds no title of its own",
		menu.get_node_or_null("Layout/Title") == null, "")

	menu.queue_free()
	await _step(2)


# --- the launch bay ------------------------------------------------------------

func _test_launch_bay() -> void:
	_section("2. launch bay")
	var deck := _instance(COMMAND_DECK)
	_check("the command deck loads", deck != null)
	if deck == null:
		return
	add_child(deck)
	await _step(2)

	var bay := deck.get_node_or_null(^"LaunchBay") as EndingTrigger
	_check("the deck has a launch bay", bay != null)
	if bay == null:
		deck.queue_free()
		return

	_check("it carries the cutscene", bay.cutscene_scene != null)

	# The whole point of arming it on a chapter: a player who crosses this spot
	# on their first pass through the deck must not end the game.
	StoryState.reset()
	StoryState.advance_to_chapter(Story.Chapter.EXPLORATION)
	_check("it is inert before the Custodian", not bay.is_armed(),
		"chapter = %d" % StoryState.chapter)
	_check("and firing it early does nothing", not bay.fire(), "")

	StoryState.advance_to_chapter(Story.Chapter.REVEAL)
	_check("the Custodian's defeat arms it", bay.is_armed(),
		"chapter = %d" % StoryState.chapter)

	deck.queue_free()
	await _step(2)


# --- the cutscene --------------------------------------------------------------

func _test_cutscene() -> void:
	_section("3. final cutscene")
	var cutscene := _instance(CUTSCENE_PATH) as FinalCutscene
	_check("the cutscene scene is a FinalCutscene", cutscene != null)
	if cutscene == null:
		return

	# It must not change scene out from under the test.
	cutscene.return_scene = ""
	add_child(cutscene)
	await _step(2)

	_check("it is short enough to sit through",
		FinalCutscene.get_nominal_duration() <= 40.0,
		"%.1fs" % FinalCutscene.get_nominal_duration())
	_check("it ends on the credits",
		FinalCutscene.BEAT_ORDER[FinalCutscene.BEAT_ORDER.size() - 1] == &"credits",
		str(FinalCutscene.BEAT_ORDER))

	Engine.time_scale = 40.0
	cutscene.play()
	var done := await _await(func() -> bool: return not cutscene.is_playing(), 2400)
	Engine.time_scale = 1.0
	_check("it plays to the end", done, "still on %s" % str(cutscene.get_played_beats()))
	_check("every beat ran, in order",
		cutscene.get_played_beats() == FinalCutscene.BEAT_ORDER,
		str(cutscene.get_played_beats()))
	_check("it did not skip itself", not cutscene.was_skipped(), "")

	cutscene.queue_free()
	await _step(2)

	# A skipped ending still has to reach its last frame — the alternative is a
	# player who presses ENTER and is left staring at a half-staged beat.
	var skipped := _instance(CUTSCENE_PATH) as FinalCutscene
	skipped.return_scene = ""
	add_child(skipped)
	await _step(2)
	skipped.play()
	await _step(2)
	skipped._skip_requested = true
	var finished := await _await(func() -> bool: return not skipped.is_playing(), 600)
	_check("a skip still runs every beat",
		finished and skipped.get_played_beats() == FinalCutscene.BEAT_ORDER,
		str(skipped.get_played_beats()))
	skipped.queue_free()


# --- harness -------------------------------------------------------------------

func _instance(path: String) -> Node:
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	return packed.instantiate() if packed != null else null


func _await(predicate: Callable, frames: int) -> bool:
	for _index in frames:
		if predicate.call():
			return true
		await get_tree().process_frame
	return predicate.call()


func _step(frames: int) -> void:
	for _index in frames:
		await get_tree().process_frame


func _section(title: String) -> void:
	print("\n%s" % title)


func _check(label: String, condition: bool, detail: String = "") -> void:
	_checks += 1
	if condition:
		print("   ok   %s" % label)
		return
	_failures += 1
	print("   FAIL %-52s %s" % [label, detail])

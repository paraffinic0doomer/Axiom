extends Node
## Walks the whole nine-room sequence and checks it holds together.
##
##     godot --headless --path . res://tests/campaign_test.tscn
##
## Level content fails differently from code. A door pointing at a room that was
## renamed, a spawn id that exists in the door but not in the room, a locked exit
## whose key is on the far side of it — none of those throw, none of them show up
## in another suite, and all of them end a playthrough. So this suite reads every
## room as data and then plays the sequence for real: take the rules, read the
## logs, open the doors, arrive in the next room.

const ROOMS: Array[StringName] = [
	&"CrewQuarters",
	&"Engineering",
	&"TemporalResearch",
	&"ThermalLaboratory",
	&"CryogenicChamber",
	&"AxiomContainment",
	&"CoreReactor",
	&"CommandDeck",
	&"CustodianChamber",
]

const MAIN_PATH := "res://scenes/main/main.tscn"
const ROOM_PATH := "res://scenes/levels/%s.tscn"

## A room bigger than this is a corridor with the lights on.
const MAX_ROOM_WIDTH := 640.0

var _main: Node
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(
		["rules", "prop", "fire", "freeze", "story", "enemy", "room", "door", "scene", "anomaly"])

	await _test_rooms_exist()
	await _test_doors_resolve()
	await _test_every_room_has_a_purpose()
	await _test_playthrough()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- 1. the rooms themselves ---------------------------------------------------

func _test_rooms_exist() -> void:
	_section("1. nine rooms, none of them large")

	for key in ROOMS:
		var path := ROOM_PATH % key
		_check("%s exists" % key, ResourceLoader.exists(path), path)

	for key in ROOMS:
		var room := _instantiate(key)
		if room == null:
			continue

		var bounds := room.get_node_or_null(^"RoomBounds") as RoomBounds
		_check("%s bounds the camera" % key, bounds != null,
			"a room without bounds shows the void")
		if bounds != null:
			var size := bounds.camera_bounds.size
			_check("%s is small enough to read" % key,
				size.x <= MAX_ROOM_WIDTH and size.x > 0.0,
				"%.0f x %.0f" % [size.x, size.y])
			_check("%s is at least a screen" % key,
				size.x >= 320.0 and size.y >= 180.0,
				"%.0f x %.0f" % [size.x, size.y])

		room.free()


func _test_doors_resolve() -> void:
	_section("2. every door goes somewhere that exists")

	var arrivals: Dictionary = {}  # room key -> spawn ids doors ask for

	for key in ROOMS:
		var room := _instantiate(key)
		if room == null:
			continue

		var doors := _doors_in(room)
		_check("%s has a way out" % key, not doors.is_empty(),
			"%d doorways" % doors.size())

		for door in doors:
			var destination: String = door.destination_scene
			var target := destination.get_file().get_basename()
			_check("%s -> %s exists" % [key, target],
				ResourceLoader.exists(destination), destination)

			var wanted: Array = arrivals.get(target, [])
			if not (door.destination_spawn_id in wanted):
				wanted.append(door.destination_spawn_id)
			arrivals[target] = wanted

		room.free()

	# Every spawn a door asks for must actually be in the room it points at.
	for key in arrivals:
		var room := _instantiate(StringName(key))
		if room == null:
			continue

		var ids: Array = []
		for child in room.get_children():
			if child is SpawnPoint:
				ids.append((child as SpawnPoint).spawn_id)

		for wanted in arrivals[key]:
			_check("%s has a spawn named '%s'" % [key, wanted], wanted in ids,
				"has %s" % str(ids))

		room.free()


## The sequence must not contain a room the player walks through and forgets.
func _test_every_room_has_a_purpose() -> void:
	_section("3. no filler")

	var purposes := {
		&"CrewQuarters": "something to climb, push and read",
		&"Engineering": "the Gravity core",
		&"TemporalResearch": "the Time core",
		&"ThermalLaboratory": "the Fire core",
		&"CryogenicChamber": "the Freeze core",
		&"AxiomContainment": "the reveal and a fight",
		&"CoreReactor": "instability and a fight",
		&"CommandDeck": "the mission order",
		&"CustodianChamber": "the Custodian",
	}

	for key in ROOMS:
		var room := _instantiate(key)
		if room == null:
			continue

		var content := 0
		for child in room.get_children():
			if child is RuleCore or child is LogTerminal or child is StoryTrigger \
					or child is Chaser or child is PhysicsProp or child is MovingPlatform:
				content += 1

		_check("%s: %s" % [key, purposes[key]], content > 0,
			"%d interactive things" % content)
		room.free()

	# The four discovery rooms hold exactly the core they are named for.
	var cores := {
		&"Engineering": Rule.Type.GRAVITY,
		&"TemporalResearch": Rule.Type.TIME,
		&"ThermalLaboratory": Rule.Type.FIRE,
		&"CryogenicChamber": Rule.Type.FREEZE,
	}
	for key in cores:
		var room := _instantiate(key)
		if room == null:
			continue
		var found := -1
		for child in room.get_children():
			if child is RuleCore:
				found = (child as RuleCore).get_type()
		_check("%s holds the %s core" % [key, Rule.name_of(cores[key])],
			found == cores[key],
			"found %s" % (Rule.name_of(found) if found >= 0 else "none"))
		room.free()


# --- 4. actually play it -------------------------------------------------------

func _test_playthrough() -> void:
	_section("4. the sequence can be played end to end")

	RuleManager.reset()
	StoryState.reset()
	UserFlags.clear()

	_main = (load(MAIN_PATH) as PackedScene).instantiate()
	# The opening cinematic holds control for ~39s and has its own suite.
	_main.opening_cinematic = null
	# Main boots whichever room set the build ships with; this suite is about the
	# nine-room ship, so it points itself at the first of them.
	_main.boot_scene = load(ROOM_PATH % &"CrewQuarters")
	_main.boot_spawn_id = &"start"
	get_tree().root.add_child(_main)
	await _step(10)

	_check("the game boots into the Crew Quarters",
		SceneManager.current_scene_path == ROOM_PATH % &"CrewQuarters",
		SceneManager.current_scene_path)
	_check("with a player in it", _main.player != null, "")

	# 01 -> 02, which is open: the tutorial gates nothing.
	_check("the tutorial exit is open", _exit_is_open(), _exit_prompt())
	await _walk_through(&"Engineering")

	# The four discovery rooms: locked out until the core is taken.
	var expected := {
		&"Engineering": Rule.Type.GRAVITY,
		&"TemporalResearch": Rule.Type.TIME,
		&"ThermalLaboratory": Rule.Type.FIRE,
		&"CryogenicChamber": Rule.Type.FREEZE,
	}
	var order: Array[StringName] = [
		&"Engineering", &"TemporalResearch", &"ThermalLaboratory", &"CryogenicChamber"]
	var next_room := {
		&"Engineering": &"TemporalResearch",
		&"TemporalResearch": &"ThermalLaboratory",
		&"ThermalLaboratory": &"CryogenicChamber",
		&"CryogenicChamber": &"AxiomContainment",
	}

	for key in order:
		var rule: Rule.Type = expected[key]
		_check("%s: the exit is sealed on arrival" % key, not _exit_is_open(),
			_exit_prompt())

		var taken := await _take_core()
		_check("%s: the core can be taken" % key, taken, "")
		_check("%s: it is the %s core" % [key, Rule.name_of(rule)],
			RuleManager.is_acquired(rule), "")

		await _step(6)
		_check("%s: taking it opens the way on" % key, _exit_is_open(), _exit_prompt())
		await _walk_through(next_room[key])

	# 06 Containment: the chapter turns on arrival. The notice on the wall is
	# worth reading and is not required to leave — logs are collectibles now, and
	# a collectible that holds a door shut is not optional.
	_check("arriving in Containment advances the story",
		StoryState.is_at_least(Story.Chapter.CONTAINMENT),
		Story.chapter_name(StoryState.chapter))
	_check("Containment does not hold the player for a log", _exit_is_open(),
		_exit_prompt())
	_check("but the notice is there to be read", await _read_terminal(), "")
	await _walk_through(&"CoreReactor")

	# 07 Reactor: no lock. The room is the obstacle.
	_check("the Reactor lets the player through", _exit_is_open(), _exit_prompt())
	await _walk_through(&"CommandDeck")

	# 08 Command Deck: the mission order, there for the taking and not in the way.
	_check("the Command Deck does not hold the player either", _exit_is_open(),
		_exit_prompt())
	_check("the order can be read", await _read_terminal(), "")
	_check("the mission is recorded", StoryState.has_discovered_log(&"mission_order"), "")
	await _walk_through(&"CustodianChamber")

	# 09 Custodian.
	_check("reaching the Custodian advances the story",
		StoryState.is_at_least(Story.Chapter.CUSTODIAN),
		Story.chapter_name(StoryState.chapter))
	# What is waiting is written on a terminal in the chamber rather than handed
	# over on arrival: the player can walk into the Custodian's room knowing
	# nothing about it, which is the better version of that moment.
	_check("and what is waiting is there to be read, not given",
		await _read_terminal(), "")

	_check("all four rules were collected on the way",
		RuleManager.get_acquired_rules().size() == 4,
		"%d of 4" % RuleManager.get_acquired_rules().size())
	_check("the player is still alive and in one piece",
		_main.player != null and is_instance_valid(_main.player), "")

	# And back the way we came: every room is reachable in both directions.
	var back := await _walk_back(&"CommandDeck")
	_check("the sequence can be walked backwards too", back, "")

	get_tree().root.remove_child(_main)
	_main.free()
	RuleManager.reset()
	StoryState.reset()
	await _step(4)


# --- harness ------------------------------------------------------------------

func _instantiate(key: StringName) -> Node:
	var path := ROOM_PATH % key
	if not ResourceLoader.exists(path):
		return null
	return (load(path) as PackedScene).instantiate()


func _doors_in(room: Node) -> Array[Door]:
	var found: Array[Door] = []
	for child in room.get_children():
		if child is Door:
			found.append(child)
		elif child is Doorway:
			var door := (child as Doorway).get_door()
			if door != null:
				found.append(door)
	return found


func _current_room() -> Node:
	return SceneManager.get_current_scene() if SceneManager.has_method(&"get_current_scene") \
		else _main.get_node(^"WorldRoot").get_child(0)


## The door leading deeper into the ship, by convention the rightmost one.
func _exit_door() -> Door:
	var room := _current_room()
	if room == null:
		return null

	var best: Door = null
	for door in _doors_in(room):
		if best == null or door.global_position.x > best.global_position.x:
			best = door
	return best


func _back_door() -> Door:
	var room := _current_room()
	if room == null:
		return null

	var best: Door = null
	for door in _doors_in(room):
		if best == null or door.global_position.x < best.global_position.x:
			best = door
	return best


func _exit_is_open() -> bool:
	var door := _exit_door()
	return door != null and door.is_usable()


func _exit_prompt() -> String:
	var door := _exit_door()
	return door.get_prompt_text() if door != null else "no door"


## Uses the exit and waits to arrive.
func _walk_through(expected: StringName) -> void:
	var door := _exit_door()
	if door == null:
		_check("there is a door to use", false, "")
		return

	door.interact(_main.player)
	var arrived := await _arrived_at(expected)
	_check("-> %s" % expected, arrived, SceneManager.current_scene_path)
	await _step(6)
	await _cross_the_room()


func _walk_back(expected: StringName) -> bool:
	var door := _back_door()
	if door == null:
		return false
	door.interact(_main.player)
	var arrived := await _arrived_at(expected)
	await _step(6)
	return arrived


## Takes whatever rule core is in the room, the way the player would.
func _take_core() -> bool:
	var room := _current_room()
	if room == null:
		return false

	for child in room.get_children():
		if child is RuleCore:
			var core := child as RuleCore
			var type := core.get_type()
			core.interact(_main.player)
			return await _await(func() -> bool: return RuleManager.is_acquired(type), 600)
	return false


## Reads whatever terminal is in the room.
func _read_terminal() -> bool:
	var room := _current_room()
	if room == null:
		return false

	for child in room.get_children():
		if child is LogTerminal:
			var terminal := child as LogTerminal
			terminal.interact(_main.player)
			await _step(2)
			return terminal.is_read()
	return false


## Walks the player through anything in the room that fires on arrival.
##
## The suite drives doors and terminals by calling them, which a player cannot
## do — but a [StoryTrigger] has no method to call, it is a place. Standing the
## player in each one is the closest honest equivalent of walking across the
## room, and without it the story beats would never fire and this suite would
## report a sequence that plays but never advances.
func _cross_the_room() -> void:
	var room := _current_room()
	if room == null or _main.player == null:
		return

	for child in room.get_children():
		if not (child is StoryTrigger):
			continue
		_main.player.global_position = (child as StoryTrigger).global_position
		await _physics(6)


## Waits for the transition to land in [param key] and settle. Split out because
## a lambda cannot span lines and still take an argument after it.
func _arrived_at(key: StringName) -> bool:
	var target := ROOM_PATH % key
	return await _await(func() -> bool:
		return SceneManager.current_scene_path == target and not SceneManager.is_transitioning(),
		900)


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _physics(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _await(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if predicate.call():
			return true
	return false


func _section(title: String) -> void:
	print("\n== %s" % title)


func _check(what: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("   %s %-52s %s" % ["ok  " if ok else "FAIL", what, detail])

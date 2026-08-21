extends Node
## Static content and route checks for the four-room playable vertical slice.
##
## Run with:
##     godot --headless --path . res://tests/vertical_slice_test.tscn

## The four rooms that make the playable slice: the tutorial, the first rule, the
## room that combines them, and the fight.
const ROOM_PATHS := [
	"res://scenes/levels/Slice01_Discovery.tscn",
	"res://scenes/levels/Slice02_RuleLaboratory.tscn",
	"res://scenes/levels/Slice03_ExperimentArena.tscn",
	"res://scenes/levels/Slice04_RuleKeeper.tscn",
]

var _failures := 0
var _checks := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for path in ROOM_PATHS:
		_check("room exists: %s" % path.get_file(), ResourceLoader.exists(path))
		var room := (load(path) as PackedScene).instantiate()
		_check("room instantiates: %s" % path.get_file(), room != null)
		if room == null:
			continue
		_check("room has camera bounds", room.get_node_or_null(^"RoomBounds") != null)
		_check("room has a spawn",
			not room.find_children("Spawn_*", "Marker2D", true, false).is_empty())
		_check("room has a door", not room.find_children("Doorway*", "Doorway", true, false).is_empty())
		room.free()

	_check("Room 01 teaches Gravity and has something to read",
		_has_node(ROOM_PATHS[0], "GravityCore") and _has_node(ROOM_PATHS[0], "CrewLog"))
	_check("Room 02 is the laboratory", _has_node(ROOM_PATHS[1], "ResearchLog"))
	_check("Room 03 is the arena", _has_node(ROOM_PATHS[2], "ArenaLog"))
	_check("Room 04 is the keeper's room", _has_node(ROOM_PATHS[3], "KeeperLog"))

	print("VERTICAL_SLICE  %s (%d checks)" % ["PASSED" if _failures == 0 else "FAILED", _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _has_node(path: String, node_name: String) -> bool:
	var room := (load(path) as PackedScene).instantiate()
	if room == null:
		return false
	# NodePath, not StringName: get_node_or_null only accepts the former, and the
	# difference is a parse error rather than a runtime one.
	var found := room.get_node_or_null(NodePath(node_name)) != null
	room.free()
	return found


func _check(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(label)

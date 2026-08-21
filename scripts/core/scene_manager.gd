extends Node
## Autoload: owns room loading and the transition between rooms.
##
## Rooms are **not** loaded with [method SceneTree.change_scene_to_file]. They
## are instanced as children of Main's WorldRoot, so the autoloads, the UI layer,
## the fade overlay, the persistent player and (later) the network peer all
## survive a room change. That is the structure a networked session needs, so it
## is adopted from day one.
##
## The transition sequence lives here rather than in Door because every room
## change wants it, whatever triggered it — a door, a death, a scripted cut.
## Doors supply two pieces of data and nothing else.

signal scene_change_started(scene_path: String)
signal scene_changed(scene_path: String)

signal transition_started(scene_path: String, spawn_id: StringName)
signal transition_finished(scene_path: String, spawn_id: StringName)

## Sound played at the start of a transition. Left unassigned — see
## [method set_transition_sound]. Assigning a stream is the only step needed to
## make transitions audible.
var transition_sound: AudioStream = null

var current_scene_path: String = ""

var _world_root: Node = null
var _ui_root: Control = null
var _current_scene: Node = null

## Spawn the player arrived at in the current room. Empty when the room was
## entered without one.
var current_spawn_id: StringName = &""
var _fade: FadeTransition = null
var _player: Node = null
var _transitioning: bool = false


## Called once by Main. Everything else is a no-op until this happens.
func register_roots(world_root: Node, ui_root: Control) -> void:
	_world_root = world_root
	_ui_root = ui_root
	DebugLog.info("scene", "Roots registered (world=%s ui=%s)" % [world_root.name, ui_root.name])


## Optional. Without a fade registered, transitions still work — they just cut.
func register_fade(fade: FadeTransition) -> void:
	_fade = fade


## The actor moved to a spawn point on arrival, and whose control is suspended
## for the duration of a transition.
func register_player(player: Node) -> void:
	_player = player


func get_world_root() -> Node:
	return _world_root


func get_ui_root() -> Control:
	return _ui_root


func get_current_scene() -> Node:
	return _current_scene


func get_player() -> Node:
	if _player != null and is_instance_valid(_player):
		return _player
	# Fall back to the group so rooms that embed their own player still work.
	return get_tree().get_first_node_in_group(&"player")


func is_transitioning() -> bool:
	return _transitioning


## Swaps rooms with no fade and no control lock. Deferred, so it is safe to call
## from a signal emitted by the room being replaced.
func change_scene(scene: Variant, spawn_id: StringName = &"") -> void:
	var packed := _resolve(scene)
	if packed == null:
		return

	scene_change_started.emit(packed.resource_path)
	_swap.call_deferred(packed, packed.resource_path, spawn_id)


## The full room transition, in the order the player perceives it: control off,
## sound, fade to black, swap, place the player, fade back, control on.
##
## Re-entrant calls are dropped rather than queued — a second door press during
## a transition should do nothing, not schedule another trip.
func transition_to_room(scene: Variant, spawn_id: StringName = &"") -> void:
	if _transitioning:
		DebugLog.warn("scene", "Transition already running; ignoring request")
		return

	var packed := _resolve(scene)
	if packed == null:
		return

	var path := packed.resource_path
	_transitioning = true
	transition_started.emit(path, spawn_id)

	var player := get_player()
	_set_player_control(player, false)

	_play_transition_sound()

	if _fade != null:
		await _fade.fade_out()

	# Step off the input/physics callback that triggered this before freeing the
	# room the caller lives in.
	await get_tree().process_frame

	_swap(packed, path, spawn_id)

	# Let the new room's _ready run so its spawn points exist.
	await get_tree().process_frame

	if _fade != null:
		await _fade.fade_in()

	_set_player_control(player, true)
	_transitioning = false
	transition_finished.emit(path, spawn_id)


func reload_current_scene() -> void:
	if current_scene_path.is_empty():
		DebugLog.warn("scene", "reload_current_scene() with no scene loaded")
		return
	change_scene(current_scene_path)


func unload_current_scene() -> void:
	_clear.call_deferred()


## Moves [param player] to the SpawnPoint with [param spawn_id] in the current
## room. Falls back to the first spawn point if the id is missing, so a mistyped
## door lands the player somewhere sane instead of at the world origin.
func move_player_to_spawn(player: Node, spawn_id: StringName) -> bool:
	if player == null or not is_instance_valid(player):
		return false

	var spawn := find_spawn_point(spawn_id)
	if spawn == null:
		DebugLog.warn("scene", "No spawn point '%s' in %s" % [spawn_id, current_scene_path])
		return false

	player.global_position = spawn.global_position
	if player is CharacterBody2D:
		(player as CharacterBody2D).velocity = Vector2.ZERO
	if "facing" in player:
		player.facing = spawn.facing

	DebugLog.debug("scene", "Player spawned at '%s' %s" % [spawn.spawn_id, spawn.global_position])
	return true


func find_spawn_point(spawn_id: StringName) -> SpawnPoint:
	var candidates := get_tree().get_nodes_in_group(&"spawn_point")
	var first: SpawnPoint = null

	for node in candidates:
		var spawn := node as SpawnPoint
		if spawn == null:
			continue
		if first == null:
			first = spawn
		if spawn.spawn_id == spawn_id:
			return spawn

	if first != null and not spawn_id.is_empty():
		DebugLog.warn("scene", "Spawn '%s' not found; using '%s'" % [spawn_id, first.spawn_id])
	return first


func _resolve(scene: Variant) -> PackedScene:
	if not DebugLog.expect(_world_root != null, "scene", "Room change before register_roots()"):
		return null

	if scene is PackedScene:
		return scene

	if scene is String:
		var path: String = scene
		if not ResourceLoader.exists(path):
			DebugLog.error("scene", "No scene at %s" % path)
			return null
		var packed := load(path) as PackedScene
		if packed == null:
			DebugLog.error("scene", "Failed to load scene %s" % path)
		return packed

	DebugLog.error("scene", "Expected PackedScene or String, got %s" % type_string(typeof(scene)))
	return null


func _swap(packed: PackedScene, path: String, spawn_id: StringName = &"") -> void:
	_clear()
	_current_scene = packed.instantiate()
	_world_root.add_child(_current_scene)
	current_scene_path = path
	# Remembered so the room can be re-entered at the same door — which is what a
	# respawn is: the player arriving in this room again, the way they arrived the
	# first time.
	current_spawn_id = spawn_id

	if not spawn_id.is_empty():
		move_player_to_spawn(get_player(), spawn_id)

	DebugLog.info("scene", "Loaded %s" % path)
	scene_changed.emit(path)


func _clear() -> void:
	if _current_scene != null and is_instance_valid(_current_scene):
		# Detach before freeing so the replacement can reuse the same node name
		# within this frame.
		if _current_scene.get_parent() != null:
			_current_scene.get_parent().remove_child(_current_scene)
		_current_scene.queue_free()
	_current_scene = null
	current_scene_path = ""
	RuleManager.clear()
	# Same reason: a fire in the room the player just left is not this room's
	# problem, and its registrations would otherwise count against the budget.
	FireSystem.clear()
	FreezeSystem.clear()


## Duck-typed so SceneManager does not depend on the Player class; anything that
## can be driven and can be suspended works here.
func _set_player_control(player: Node, enabled: bool) -> void:
	if player == null or not is_instance_valid(player):
		return
	if player.has_method(&"set_control_enabled"):
		player.set_control_enabled(enabled)


func _play_transition_sound() -> void:
	if transition_sound != null:
		AudioManager.play_sfx(transition_sound)
		return
	# Placeholder: the step is wired and ordered, it just has nothing to play
	# yet. Assign SceneManager.transition_sound (or drop a stream into
	# audio/sfx/ and set it from Main) to make it audible.
	DebugLog.info("scene", "Transition sfx placeholder (no stream assigned)")

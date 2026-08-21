extends Node
## Root of the running game. Persists for the whole session.
##
## Main owns the containers and the things that must outlive a room:
##   WorldRoot        - rooms are instanced here by SceneManager.
##   ActorRoot        - the persistent player and the interaction prompt.
##   UILayer          - HUD/menus, unaffected by the game camera.
##   FadeTransition   - its own top CanvasLayer, covers everything.
##
## The player lives in ActorRoot rather than inside each room, because rules are
## carried: walking into the next room with a Gravity core has to keep the same
## player, not spawn a fresh one. Rooms therefore contain geometry and spawn
## points, never a player.
##
## [member player_scene] is optional. Left null, Main behaves as before and a
## room may embed its own player — which is what the older test levels do.

## Room handed to SceneManager once Main is ready.
@export var boot_scene: PackedScene

## SpawnPoint to start at inside that room.
@export var boot_spawn_id: StringName = &""

## Spawned once into ActorRoot and kept for the whole session. Optional.
@export var player_scene: PackedScene

## Played over the first room on a fresh run. Optional — left null, the game
## starts straight into the room.
@export var opening_cinematic: PackedScene

## Shown when a rule whose data carries a discovery headline is acquired.
## Optional — left null, rules are picked up silently.
@export var discovery_banner: PackedScene

## Shows a card when a log is recovered, and the archive on demand. Optional —
## left null, logs are still recorded and simply never shown.
@export var log_viewer: PackedScene

## The four rule slots along the bottom of the screen. Optional, but without it
## the player cannot see which rule they are carrying.
@export var rule_hud: PackedScene

## Persistent loadout, selection and targeting readout for the player.
@export var rule_loadout_hud: PackedScene

@onready var _world_root: Node2D = $WorldRoot
@onready var _actor_root: Node2D = $ActorRoot
@onready var _ui_root: Control = $UILayer/UIRoot
@onready var _fade: FadeTransition = $FadeTransition
@onready var _prompt: InteractionPrompt = $ActorRoot/InteractionPrompt

var player: Node = null
var cinematic: OpeningCinematic = null
var discovery: DiscoveryBanner = null
var logs: LogViewer = null
var rules_hud: RuleHUD = null
var loadout: RuleLoadoutHUD = null


func _ready() -> void:
	DebugLog.info("boot", "AXIOM %s | Godot %s | %s" % [
		ProjectSettings.get_setting("application/config/version", "?"),
		Engine.get_version_info().string,
		OS.get_name(),
	])

	SceneManager.register_roots(_world_root, _ui_root)
	SceneManager.register_fade(_fade)

	if player_scene != null:
		player = player_scene.instantiate()
		_actor_root.add_child(player)
		SceneManager.register_player(player)
		_prompt.bind_player(player)
	_prepare_loadout()

	if boot_scene != null:
		SceneManager.change_scene(boot_scene, boot_spawn_id)
	else:
		DebugLog.warn("boot", "No boot_scene assigned on Main")

	GameManager.state = GameManager.State.PLAYING

	_prepare_discoveries()
	_prepare_logs()
	_prepare_rule_hud()
	_start_opening()


## The opening plays *over* the already-loaded first room, so it never touches
## SceneManager and cannot interfere with room transitions. Control is suspended
## here rather than inside the cinematic: what the player may do is game state,
## and the cinematic is presentation.
func _start_opening() -> void:
	if opening_cinematic == null:
		return
	if StoryState.chapter != Story.Chapter.AWAKENING:
		return

	cinematic = opening_cinematic.instantiate() as OpeningCinematic
	if cinematic == null:
		DebugLog.error("boot", "opening_cinematic is not an OpeningCinematic scene")
		return

	add_child(cinematic)
	cinematic.finished.connect(_on_opening_finished)
	_set_player_control(false)
	cinematic.play()


func _on_opening_finished(skipped: bool) -> void:
	_set_player_control(true)

	# Advancing the chapter is the game's call, not the cinematic's — the
	# cinematic reports that it ended and stays ignorant of what that means.
	StoryState.advance_to_chapter(Story.Chapter.EXPLORATION)

	if cinematic != null:
		cinematic.queue_free()
		cinematic = null

	DebugLog.info("boot", "Opening complete (skipped = %s); control released" % skipped)


## Discoveries are Main's business for the same reason the opening is: they
## suspend the player and they run over whatever room is loaded. RuleCore stays a
## pickup, RuleManager stays a registry, and neither learns what a moment looks
## like.
##
## Driven by acquisition rather than by the core, so a rule granted any other way
## — a script, a cutscene, a future save-and-continue — gets the same beat.
## RuleManager only announces an acquisition once, which is what keeps this from
## firing twice for one rule.
func _prepare_discoveries() -> void:
	if discovery_banner == null:
		return

	discovery = discovery_banner.instantiate() as DiscoveryBanner
	if discovery == null:
		DebugLog.error("boot", "discovery_banner is not a DiscoveryBanner scene")
		return

	add_child(discovery)
	RuleManager.rule_acquired.connect(_on_rule_acquired)


## The log viewer listens to StoryState itself, so Main's only job is to exist
## and hold it. Nothing that finds a log has to know it is here.
func _prepare_logs() -> void:
	if log_viewer == null:
		return

	logs = log_viewer.instantiate() as LogViewer
	if logs == null:
		DebugLog.error("boot", "log_viewer is not a LogViewer scene")
		return

	add_child(logs)


func _prepare_loadout() -> void:
	if rule_loadout_hud == null or player == null:
		return

	loadout = rule_loadout_hud.instantiate() as RuleLoadoutHUD
	if loadout == null:
		DebugLog.error("boot", "rule_loadout_hud is not a RuleLoadoutHUD scene")
		return

	add_child(loadout)
	loadout.bind_player(player)


## The rule slots. Bound to the player's aiming component so the cooldown drains
## on the slot the player is actually using.
func _prepare_rule_hud() -> void:
	if rule_hud == null:
		return

	rules_hud = rule_hud.instantiate() as RuleHUD
	if rules_hud == null:
		DebugLog.error("boot", "rule_hud is not a RuleHUD scene")
		return

	add_child(rules_hud)

	if player != null:
		var targeting := player.get_node_or_null(^"RuleTargeting") as RuleTargeting
		if targeting != null:
			rules_hud.bind(targeting)

	# The HUD draws the interaction prompt as the fifth slot on its row, so the
	# four rules and the thing in reach line up as one strip of interface.
	if _prompt != null:
		rules_hud.bind_prompt(_prompt)


func _on_rule_acquired(type: Rule.Type) -> void:
	var data := RuleManager.get_data(type)
	if data == null or data.discovery_headline.is_empty():
		return
	_play_discovery(data)


## Suspends control for the length of the beat and restores whatever it was
## before — not an unconditional "on", because a rule granted during a
## transition or a cutscene must not hand control back early.
func _play_discovery(data: RuleData) -> void:
	if discovery == null or discovery.is_playing():
		return

	var had_control := _player_has_control()
	_set_player_control(false)
	discovery.finished.connect(_on_discovery_finished.bind(had_control), CONNECT_ONE_SHOT)
	_shake_camera(0.3)
	discovery.play(data.discovery_kicker, data.discovery_headline, data.display_name)


func _on_discovery_finished(restore_control: bool) -> void:
	_set_player_control(restore_control)
	DebugLog.info("boot", "Discovery complete; control %s" % (
		"restored" if restore_control else "left suspended"))


func _player_has_control() -> bool:
	if player == null or not player.has_method(&"is_control_enabled"):
		return true
	return bool(player.is_control_enabled())


func _set_player_control(enabled: bool) -> void:
	if player != null and player.has_method(&"set_control_enabled"):
		player.set_control_enabled(enabled)


func _shake_camera(amount: float) -> void:
	var camera := get_viewport().get_camera_2d()
	if camera != null and camera.has_method(&"shake"):
		camera.shake(amount)


## Fullscreen is handled here rather than in a manager because it is a window
## concern, not game state. Browsers only grant fullscreen from inside a user
## gesture, so it must stay bound to an input action — never called on a timer,
## on _ready(), or from any other non-input code path.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_fullscreen"):
		toggle_fullscreen()
		get_viewport().set_input_as_handled()


func toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	var going_fullscreen := (
		mode != DisplayServer.WINDOW_MODE_FULLSCREEN
		and mode != DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	)
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if going_fullscreen
		else DisplayServer.WINDOW_MODE_WINDOWED
	)
	DebugLog.info("window", "Fullscreen %s" % ("on" if going_fullscreen else "off"))

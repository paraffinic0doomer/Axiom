class_name CustodianArena
extends Node
## Runs the last room: starts the fight, shows the readout, plays the ending.
##
## The Custodian does not begin on sight. The player is allowed to walk in, look
## at it, read the terminals and leave again if they want to — the fight starts
## when they cross the floor toward it, which is a decision rather than an
## ambush.
##
## Everything boss-specific that is not the boss lives here: the one HUD in the
## game, and the sequence that plays when it stops. Both are instanced into the
## room rather than owned by Main, because both exist for exactly one room and
## should disappear with it.

signal fight_started()
signal fight_finished()

## The volume that commits the player. Empty starts the fight on room load.
@export var trigger_path: NodePath
@export var custodian_path: NodePath

@export_group("Scenes")
@export var hud_scene: PackedScene
@export var defeat_scene: PackedScene

var _custodian: Custodian = null
var _hud: CustodianHUD = null
var _defeat: CustodianDefeat = null
var _started: bool = false


func _ready() -> void:
	_custodian = get_node_or_null(custodian_path) as Custodian
	if _custodian == null:
		DebugLog.error("boss", "%s has no Custodian" % name)
		return

	_custodian.defeated.connect(_on_defeated)

	var trigger := get_node_or_null(trigger_path) as Area2D
	if trigger != null:
		trigger.body_entered.connect(_on_body_entered)
	else:
		# No trigger authored: the fight is the room.
		start.call_deferred()


func is_started() -> bool:
	return _started


func get_custodian() -> Custodian:
	return _custodian


func get_hud() -> CustodianHUD:
	return _hud


## Begins the fight. Separated from the trigger so a test, or a future "skip to
## the boss" debug path, can start it without moving a body.
func start() -> bool:
	if _started or _custodian == null:
		return false
	if not _custodian.begin():
		return false

	_started = true
	_show_hud()
	fight_started.emit()
	return true


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group(&"player"):
		start()


func _show_hud() -> void:
	if hud_scene == null or _hud != null:
		return
	_hud = hud_scene.instantiate() as CustodianHUD
	if _hud == null:
		return
	add_child(_hud)
	_hud.bind(_custodian)


## The Custodian has stopped. It is left in the room rather than freed: a boss
## that vanishes on the last hit takes the moment with it, and the defeat
## sequence needs something to be quiet next to.
func _on_defeated() -> void:
	if _defeat != null:
		return

	if defeat_scene == null:
		DebugLog.warn("boss", "No defeat sequence assigned; the fight simply ends")
		fight_finished.emit()
		return

	_defeat = defeat_scene.instantiate() as CustodianDefeat
	if _defeat == null:
		return

	add_child(_defeat)
	_defeat.finished.connect(_on_defeat_finished)
	_defeat.play()


func _on_defeat_finished() -> void:
	fight_finished.emit()
	DebugLog.info("boss", "The chamber is quiet")

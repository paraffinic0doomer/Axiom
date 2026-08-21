class_name PlayerVitals
extends Node
## What being hit does to Major X.
##
## The Chaser has an attack now, so something has to be on the other end of it.
## This is that, and it is deliberately the smallest thing that makes damage mean
## something: a flash, a moment of invulnerability, and — if the last of the
## health goes — waking up at the door he came in through.
##
## **There is no game over.** Dying puts the player back at the room's arrival
## spawn with full health, and the room reloads around them; nothing is lost but
## position. A jam has no room for a fail screen, and a ship that keeps killing
## you back to a menu is a ship nobody finishes.
##
## Kept out of `player.gd` for the usual reason: that file owns movement and
## input, this owns consequences. The player becomes damageable by having a
## [Damageable] sibling and this listening to it — exactly the arrangement the
## Chaser and the crates use.

signal hurt(taken: float, remaining: float)
signal died()
signal respawned()

## Seconds of invulnerability after a hit. Long enough to walk out of a machine
## that would otherwise land its next swing before the player can react.
@export var invulnerable_time: float = 0.9

## Seconds between the last of the health going and waking up again.
@export var respawn_delay: float = 0.9

## Whether control is taken away while dying. It is: a player still walking
## during their own death reads as the hit not having registered.
@export var suspend_control_on_death: bool = true

@export_group("Presentation")
@export var hurt_flash: Color = Color(2.2, 0.7, 0.7, 1.0)
@export var shake_on_hit: float = 0.35
@export var shake_on_death: float = 0.6
@export var sfx_hurt: AudioStream
@export var sfx_death: AudioStream

var _damageable: Damageable = null
var _player: Node = null
var _sprite: CanvasItem = null
var _invulnerable_left: float = 0.0
var _dying: bool = false


func _ready() -> void:
	_player = get_parent()
	_sprite = _find_sprite()
	_damageable = _find_damageable()

	if _damageable == null:
		DebugLog.warn("player", "%s has no Damageable sibling" % name)
		return

	_damageable.damaged.connect(_on_damaged)
	_damageable.died.connect(_on_died)


func _process(delta: float) -> void:
	if _invulnerable_left <= 0.0:
		return

	# Real time, not scaled. Invulnerability is a fairness window measured in the
	# player's seconds; a Time field that stretched it would let them stand in a
	# machine indefinitely.
	_invulnerable_left = maxf(_invulnerable_left - delta, 0.0)
	if _invulnerable_left <= 0.0 and _damageable != null and not _dying:
		_damageable.invulnerable = false
		_set_tint(Color.WHITE)


func is_invulnerable() -> bool:
	return _invulnerable_left > 0.0


func is_dying() -> bool:
	return _dying


func get_health_fraction() -> float:
	return _damageable.get_health_fraction() if _damageable != null else 1.0


func get_damageable() -> Damageable:
	return _damageable


## Full health, no invulnerability, alive. Used on respawn and by tests.
func restore() -> void:
	if _damageable == null:
		return
	# revive() rather than writing health: the dead flag is not a public field,
	# and a player put back on their feet who cannot be hurt again is worse than
	# one who stays down.
	_damageable.revive()
	_invulnerable_left = 0.0
	_dying = false
	_set_tint(Color.WHITE)


# --- reactions -----------------------------------------------------------------

func _on_damaged(_info: DamageInfo, taken: float) -> void:
	if _dying:
		return

	_invulnerable_left = invulnerable_time
	if _damageable != null:
		_damageable.invulnerable = true

	_flash()
	_shake(shake_on_hit)
	_play(sfx_hurt, "hurt")

	hurt.emit(taken, _damageable.health if _damageable != null else 0.0)
	DebugLog.info("player", "Hit for %.0f (%.0f left)" % [
		taken, _damageable.health if _damageable != null else 0.0])


func _on_died(_info: DamageInfo) -> void:
	if _dying:
		return
	_dying = true

	_shake(shake_on_death)
	_play(sfx_death, "death")
	_set_tint(Color(1.6, 0.5, 0.5, 1.0))

	if suspend_control_on_death and _player != null and _player.has_method(&"set_control_enabled"):
		_player.set_control_enabled(false)

	died.emit()
	DebugLog.info("player", "Down; reviving at the last spawn")
	_revive.call_deferred()


## Puts the player back where they came into the room. The room is reloaded
## rather than merely repositioned, because a room the player died in is usually
## a room that is now on fire.
func _revive() -> void:
	await get_tree().create_timer(respawn_delay).timeout

	restore()

	var path := SceneManager.current_scene_path
	if not path.is_empty():
		await SceneManager.transition_to_room(path, SceneManager.current_spawn_id)
	elif _player != null and _player.has_method(&"set_control_enabled"):
		# Nothing to reload — a test harness, or a room entered without a spawn.
		_player.set_control_enabled(true)

	respawned.emit()


# --- presentation --------------------------------------------------------------

func _flash() -> void:
	if _sprite == null:
		return
	var tween := create_tween()
	tween.tween_property(_sprite, ^"modulate", hurt_flash, 0.05)
	tween.tween_property(_sprite, ^"modulate", Color.WHITE, 0.2)


func _set_tint(colour: Color) -> void:
	if _sprite != null:
		_sprite.modulate = colour


func _shake(amount: float) -> void:
	if amount <= 0.0:
		return
	var camera := get_viewport().get_camera_2d()
	if camera != null and camera.has_method(&"shake"):
		camera.shake(amount)


func _play(stream: AudioStream, label: String) -> void:
	if stream == null:
		DebugLog.debug("player", "(no %s sound assigned)" % label)
		return
	AudioManager.play_sfx(stream)


func _find_damageable() -> Damageable:
	for sibling in get_parent().get_children():
		if sibling is Damageable:
			return sibling
	return null


func _find_sprite() -> CanvasItem:
	var visual := get_parent().get_node_or_null(^"Visual/Sprite") as CanvasItem
	if visual != null:
		return visual
	for sibling in get_parent().get_children():
		if sibling is Sprite2D or sibling is AnimatedSprite2D:
			return sibling
	return null

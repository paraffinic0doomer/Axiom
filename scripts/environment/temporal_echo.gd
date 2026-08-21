class_name TemporalEcho
extends Node
## Makes its host repeat the last half-second of its own movement.
##
## The object is not duplicated and no ghost is drawn: the *thing itself* jumps
## back along the path it just took and travels it again. That is the whole
## point of the effect — a ghost reads as a special effect, a crate that slides
## the same six pixels twice reads as something wrong with the world.
##
## It is safe because the replayed path is one the host has already occupied.
## Every sample is a position it was legally in a moment ago, so nothing can be
## pushed through a wall. The body is frozen for the replay, put back exactly
## where it was found, and handed its original velocity on the way out — an echo
## costs the simulation nothing and changes no outcome.
##
## Only worth doing to something that actually moved: a crate repeating perfect
## stillness is invisible. See [method can_replay].

signal echo_started()
signal echo_finished()

## How much movement to keep. Only the last [member replay_seconds] is ever
## used; the rest is headroom for a longer echo later.
@export var history_seconds: float = 1.5

## How much of it to repeat.
@export var replay_seconds: float = 0.45

## Minimum pixels travelled across that window for an echo to be worth playing.
@export var movement_threshold: float = 5.0

var _positions: Array[Vector2] = []
var _rotations: Array[float] = []
var _running: bool = false
var _host: Node2D = null

## What the host was doing when the replay began. Held as state, not as locals,
## so that an echo interrupted by the room unloading can still hand the body back
## — see [method _exit_tree].
var _resume_position: Vector2 = Vector2.ZERO
var _resume_rotation: float = 0.0
var _resume_velocity: Vector2 = Vector2.ZERO
var _resume_frozen: bool = false


func _ready() -> void:
	_host = get_parent() as Node2D
	if _host == null:
		DebugLog.warn("anomaly", "%s has no Node2D host" % name)
		set_physics_process(false)


## An echo abandoned halfway leaves its host frozen and standing in the past.
## Finishing here costs nothing and makes that impossible.
func _exit_tree() -> void:
	if _running:
		_finish()


func _physics_process(_delta: float) -> void:
	# Not while replaying: recording the echo would make the next one an echo of
	# an echo, and the history would drift away from real movement.
	if _running or _host == null:
		return

	_positions.append(_host.global_position)
	_rotations.append(_host.rotation)

	var limit := _frames_for(history_seconds)
	while _positions.size() > limit:
		_positions.remove_at(0)
		_rotations.remove_at(0)


func is_replaying() -> bool:
	return _running


## Whether an echo would be visible and safe right now: enough history, enough
## movement in it, and a host that is not already held still by something else.
## A body frozen by a Freeze field must not be dragged around by an anomaly.
func can_replay() -> bool:
	if _running or _host == null:
		return false
	if bool(_host.get(&"freeze")):
		return false

	var window := _frames_for(replay_seconds)
	if _positions.size() < window or window < 2:
		return false

	var travelled := _positions[_positions.size() - 1].distance_to(_positions[_positions.size() - window])
	return travelled >= movement_threshold


## Rewinds the host and lets it travel the same path again, one recorded sample
## per physics frame, so the repeat runs at exactly the speed the original did.
func replay() -> void:
	if not can_replay():
		return

	_running = true
	echo_started.emit()

	var window := mini(_frames_for(replay_seconds), _positions.size())
	var first := _positions.size() - window

	_resume_position = _host.global_position
	_resume_rotation = _host.rotation
	_resume_velocity = _host.get(&"linear_velocity") if _host.get(&"linear_velocity") != null else Vector2.ZERO
	_resume_frozen = bool(_host.get(&"freeze"))

	_hold(true)

	for i in range(first, _positions.size()):
		if not _running:
			return
		_place(_positions[i], _rotations[i])
		await get_tree().physics_frame

	_finish()


## Hands the body back exactly as it was found. Released first, then placed:
## while held the node leads and the server follows, and once released it is the
## other way round. Putting it back in that order means both agree on where the
## object ended up.
func _finish() -> void:
	if not _running:
		return
	_running = false

	if _host == null or not is_instance_valid(_host):
		return

	_hold(_resume_frozen)
	_place(_resume_position, _resume_rotation)

	if _host.get(&"linear_velocity") != null:
		_host.set(&"linear_velocity", _resume_velocity)

	echo_finished.emit()


func clear_history() -> void:
	_positions.clear()
	_rotations.clear()


## Moves the host for one frame of the replay.
##
## A frozen kinematic body is driven *by its node*: the physics server follows
## the transform rather than owning it, and a `body_set_state` write would move
## the body without moving what is drawn. So the node is always written directly,
## and the server is only told separately once the body is live again — where the
## reverse is true and a plain assignment would be reverted on the next step.
func _place(at: Vector2, rotation_value: float) -> void:
	_host.rotation = rotation_value
	_host.global_position = at

	if not bool(_host.get(&"freeze")) and _host.has_method(&"teleport"):
		_host.call(&"teleport", at, false)


## Kinematic rather than static, for the same reason the rule receiver freezes
## that way: a static body mode change is reported as the body leaving whatever
## area it stands in.
func _hold(held: bool) -> void:
	if _host.get(&"freeze") == null:
		return
	if _host.get(&"freeze_mode") != null:
		_host.set(&"freeze_mode", RigidBody2D.FREEZE_MODE_KINEMATIC)
	_host.set(&"freeze", held)


func _frames_for(seconds: float) -> int:
	return maxi(int(round(seconds * Engine.physics_ticks_per_second)), 2)

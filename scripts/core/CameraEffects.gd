class_name CameraEffects
extends Node
## Reusable camera effect component.
##
## Produces a per-frame [member offset] rather than moving a camera itself, so
## it composes with any follow logic, can be driven by more than one source at
## once, and is testable without a camera in the tree. Attach it as a child of a
## camera; CameraController picks up the first one it finds and adds the offset
## to its framing.
##
## Screen shake is the only effect implemented, and nothing in gameplay triggers
## it yet — it exists so that the camera *supports* shake when combat and the
## rule artifacts need it.
##
## Shake is trauma-based rather than a plain timer: callers add trauma, trauma
## decays continuously, and the offset is proportional to trauma squared. That
## makes overlapping sources accumulate naturally and gives a fast, non-linear
## fade-out instead of shake that stops dead.

signal shake_started()
signal shake_finished()

## Peak displacement in pixels, reached at full trauma.
@export var max_offset: Vector2 = Vector2(6.0, 4.0)

## Trauma lost per second. Higher is a shorter shake.
@export var decay: float = 1.8

## How fast the noise is traversed. Higher is a buzzier, more frantic shake.
@export var frequency: float = 34.0

## Current displacement, read by the camera. Never write this from outside.
var offset: Vector2 = Vector2.ZERO

var _trauma: float = 0.0
var _elapsed: float = 0.0
var _noise := FastNoiseLite.new()


func _ready() -> void:
	# Continues while the tree is paused so a hit landing on the last frame
	# before a pause menu still reads.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = 1.0
	_noise.seed = 0


func _physics_process(delta: float) -> void:
	if _trauma <= 0.0:
		return

	var was_shaking := _trauma > 0.0
	_elapsed += delta
	_trauma = maxf(_trauma - decay * delta, 0.0)

	if _trauma <= 0.0:
		offset = Vector2.ZERO
		if was_shaking:
			shake_finished.emit()
		return

	# Squared falloff: the tail of a shake drops away quickly, which reads as an
	# impact rather than as the camera slowly calming down.
	var amount := _trauma * _trauma
	var t := _elapsed * frequency

	# Two well-separated noise rows so the axes are uncorrelated; sampling the
	# same row twice would produce a diagonal shake.
	offset = Vector2(
		_noise.get_noise_2d(t, 0.0) * max_offset.x,
		_noise.get_noise_2d(t, 512.0) * max_offset.y
	) * amount


## Adds trauma. Accumulates and saturates at 1.0, so many small hits build up
## without a single large one being able to overshoot.
func shake(amount: float) -> void:
	if amount <= 0.0:
		return
	var was_idle := _trauma <= 0.0
	_trauma = clampf(_trauma + amount, 0.0, 1.0)
	if was_idle:
		_elapsed = 0.0
		shake_started.emit()


## Cancels immediately, without a fade.
func stop() -> void:
	var was_shaking := _trauma > 0.0
	_trauma = 0.0
	offset = Vector2.ZERO
	if was_shaking:
		shake_finished.emit()


func is_shaking() -> bool:
	return _trauma > 0.0


func get_trauma() -> float:
	return _trauma

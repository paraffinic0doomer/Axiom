class_name ContinuousEffect
extends Node2D
## Particles that run for as long as something is true, then stop gracefully.
##
## The continuous counterpart to [OneShotEffect]: started, adjusted while it
## runs, and then stopped — at which point it keeps its last particles alive
## until they die naturally and frees itself. Cutting emission dead would make
## every effect in the game end with a pop.
##
## It carries no opinion about what it is showing. A burning crate uses one for
## its flame and a frozen one for its frost, and the only difference is the
## emitters in the scene.
##
## [method set_intensity] is what gives an effect a shape over time: a fire
## catches small, roars in the middle and gutters out. The same handle lets a
## Time field visibly calm it without this file knowing Time exists — whoever
## owns the state passes its own scaled progress in.

## Particle counts at full intensity, captured from the scene at load.
var _base_amounts: Array[int] = []
var _intensity: float = 1.0
var _stopping: bool = false


func _ready() -> void:
	for particles in _emitters():
		_base_amounts.append(particles.amount)
		particles.emitting = true


## 0..1. Below about a tenth the emitters stop entirely, because one particle
## every half second reads as a glitch rather than as a small fire.
func set_intensity(value: float) -> void:
	_intensity = clampf(value, 0.0, 1.0)
	if _stopping:
		return

	var index := 0
	for particles in _emitters():
		var amount := int(round(_base_amounts[index] * _intensity))
		particles.amount = maxi(amount, 1)
		particles.emitting = _intensity > 0.1
		index += 1


func get_intensity() -> float:
	return _intensity


func is_stopping() -> bool:
	return _stopping


## Stops emitting and frees once the last particle has died.
func stop() -> void:
	if _stopping:
		return
	_stopping = true

	var longest := 0.0
	for particles in _emitters():
		particles.emitting = false
		longest = maxf(longest, particles.lifetime)

	await get_tree().create_timer(longest).timeout
	queue_free()


func _emitters() -> Array[CPUParticles2D]:
	var found: Array[CPUParticles2D] = []
	for child in get_children():
		if child is CPUParticles2D:
			found.append(child)
	return found

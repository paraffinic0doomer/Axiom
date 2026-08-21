class_name OneShotEffect
extends Node2D
## A burst of particles that cleans itself up.
##
## Every fire effect that happens *once* — ignition, a jump from one object to
## the next, ash, a blast — is this script plus a differently configured
## [CPUParticles2D]. The behaviour is identical in each case: emit, wait out the
## longest particle, disappear. Making that a component means an effect can be
## fired and forgotten from anywhere, and nothing in gameplay code has to
## remember to free a node.
##
## CPU particles rather than GPU: the game ships to browsers over the
## Compatibility renderer, where CPU particles behave identically everywhere and
## cost nothing at these counts.

## Extra seconds to wait after the last particle is emitted, before freeing.
@export var linger: float = 0.15

## Multiplies every emitter's particle count. A cheap global dial for turning the
## whole game's fire down on a weak machine.
@export var density: float = 1.0


func _ready() -> void:
	var longest := 0.0
	for particles in _emitters():
		particles.amount = maxi(int(round(particles.amount * density)), 1)
		particles.emitting = true
		longest = maxf(longest, particles.lifetime)

	# Timers are real-time on purpose. An effect caught inside a Time field
	# should still tidy itself up at the usual rate — a slowed *fire* is the
	# point, a slowed cleanup is a leak.
	await get_tree().create_timer(longest + linger).timeout
	queue_free()


## Tints every emitter. Used to give one effect scene four rule colours without
## four copies of it.
func set_tint(color: Color) -> void:
	for particles in _emitters():
		particles.modulate = color


## Scales the whole effect, for a bigger or smaller version of the same event.
func set_effect_scale(factor: float) -> void:
	scale = Vector2.ONE * maxf(factor, 0.01)


func _emitters() -> Array[CPUParticles2D]:
	var found: Array[CPUParticles2D] = []
	for child in get_children():
		if child is CPUParticles2D:
			found.append(child)
	return found

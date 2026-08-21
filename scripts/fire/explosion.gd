class_name Explosion
extends Node2D
## One blast: damage, knockback and ignition inside a radius, once.
##
## Spawned into the room by whatever detonates, never parented to it — the thing
## that explodes is usually being freed at that moment, and a blast that vanishes
## with its source is not a blast.
##
## **Deterministic.** It resolves in a single call: one shape query, results
## ordered by distance and then by name, damage and impulse from a distance
## falloff, and then it is finished. Nothing accumulates over frames, nothing is
## random, and the same arrangement of objects gives the same outcome every run —
## which is what makes an explosion something a player can plan around instead of
## gamble on.
##
## Chain reactions are bounded by [FireSystem]: the blast asks permission before
## going off, and the ignitions it starts carry a chain depth that the fire system
## will refuse past its limit. A room full of canisters makes a chain, not a
## crater.

signal detonated(targets: int)
## Refused by the budget. The blast is dropped, not queued.
signal fizzled()

@export var radius: float = 48.0
## Damage at the centre. Scaled down to zero at the edge when [member falloff].
@export var damage: float = 34.0
@export var knockback: float = 260.0
## Upward bias, so a blast lifts what it throws instead of grinding it along the
## floor.
@export var knockback_lift: float = 0.35
@export var falloff: bool = true

@export_group("Fire")
## Things inside this radius are set alight. Smaller than the blast: the edge of
## an explosion shoves, the middle of it ignites.
@export var ignite_radius: float = 30.0
## Chain depth this blast's ignitions start at. Set by whatever detonated, so a
## canister lit by a chained fire cannot restart the count.
@export var chain_depth: int = 1

@export_group("Presentation")
@export var blast_effect: PackedScene
@export var shake: float = 0.45
@export var sfx_explode: AudioStream

## Layers the blast reaches: player, enemies, props.
@export_flags_2d_physics var affect_layers: int = 2 | 4 | 16

var _spent: bool = false


## Goes off. Safe to call once; later calls do nothing.
func detonate() -> int:
	if _spent:
		return 0
	_spent = true

	if not FireSystem.request_explosion():
		fizzled.emit()
		queue_free()
		return 0

	_present()

	var hit := 0
	for body in _find_bodies():
		if _resolve(body):
			hit += 1

	# Ignition goes through the fire system exactly like any other ignition, so
	# a blast cannot light more of the room than a fire is allowed to.
	for burnable in FireSystem.find_near(global_position, ignite_radius):
		burnable.ignite(self, chain_depth)

	FireSystem.report_explosion(global_position, radius)
	DebugLog.info("fire", "Explosion at %s hit %d" % [global_position.round(), hit])
	detonated.emit(hit)

	# Freed on the next frame so listeners can read this node during the signal.
	queue_free.call_deferred()
	return hit


func is_spent() -> bool:
	return _spent


## Fraction of full strength at [param distance]. Linear, because a player
## judging "am I far enough away" needs the answer to be legible, not physical.
func get_falloff(distance: float) -> float:
	if not falloff:
		return 1.0
	return clampf(1.0 - distance / maxf(radius, 0.001), 0.0, 1.0)


## Bodies in range, nearest first, ties broken by name.
func _find_bodies() -> Array[Node2D]:
	var space := get_world_2d().direct_space_state
	var shape := CircleShape2D.new()
	shape.radius = radius

	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, global_position)
	query.collision_mask = affect_layers
	query.collide_with_bodies = true
	query.collide_with_areas = false

	var found: Array[Node2D] = []
	for hit in space.intersect_shape(query, 32):
		var body := hit.get("collider") as Node2D
		if body != null and not (body in found):
			found.append(body)

	found.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		var da := a.global_position.distance_squared_to(global_position)
		var db := b.global_position.distance_squared_to(global_position)
		if is_equal_approx(da, db):
			return String(a.name) < String(b.name)
		return da < db)

	return found


## Applies the blast to one body. Damage goes through its [Damageable] if it has
## one; knockback goes to the body either way, because being blown across a room
## should not require being able to be hurt.
func _resolve(body: Node2D) -> bool:
	var offset := body.global_position - global_position
	var strength := get_falloff(offset.length())
	if strength <= 0.0:
		return false

	var direction := offset.normalized() if not offset.is_zero_approx() else Vector2.UP
	direction = (direction + Vector2.UP * knockback_lift).normalized()
	var impulse := direction * knockback * strength

	var damageable := _find_damageable(body)
	if damageable != null:
		damageable.apply(DamageInfo
			.instant(damage * strength, DamageInfo.Type.EXPLOSION, self)
			.with_knockback(impulse))
		return true

	# No damageable: still shoved. Duck-typed for the same reason as everywhere
	# else — this file must not learn what a crate is.
	if body.has_method(&"apply_central_impulse"):
		body.call(&"apply_central_impulse", impulse)
		return true
	if body.get(&"velocity") != null:
		body.set(&"velocity", (body.get(&"velocity") as Vector2) + impulse)
		return true

	return false


func _find_damageable(body: Node) -> Damageable:
	for child in body.get_children():
		if child is Damageable:
			return child
	return null


func _present() -> void:
	if blast_effect != null:
		var effect := blast_effect.instantiate() as Node2D
		get_parent().add_child(effect)
		effect.global_position = global_position

	var camera := get_viewport().get_camera_2d()
	if shake > 0.0 and camera != null and camera.has_method(&"shake"):
		camera.shake(shake)

	if sfx_explode != null:
		AudioManager.play_sfx(sfx_explode)
	else:
		DebugLog.debug("fire", "(no explosion sound assigned)")

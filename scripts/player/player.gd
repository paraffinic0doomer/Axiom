class_name Player
extends CharacterBody2D
## Player controller. Simulation only — it owns velocity, state and detection,
## and never reaches into presentation beyond telling the Visual node which
## animation and facing to show.

## Emitted after a successful interact press. Listeners (HUD, quest logic) hook
## here rather than polling the player.
signal interacted(target: Node)
## Emitted when the nearest interactable changes, including to null. The
## interaction prompt listens here rather than polling, keeping presentation on
## the subscribing side of the line.
signal interaction_target_changed(target: Node)
signal landed(fall_speed: float)
signal jumped()

## How far ahead to look for a pushable prop. Slightly more than the physics
## safe margin, so contact is detected before the player is hard against it.
const PUSH_PROBE_DISTANCE := 2.0

const ANIM_IDLE := &"idle"
const ANIM_WALK := &"walk"
const ANIM_JUMP := &"jump"

## Ordered preference per logical animation. If a sheet is missing the requested
## clip, the next best available one is used instead of erroring, so the player
## stays playable while art is still being produced.
const ANIM_FALLBACKS := {
	ANIM_JUMP: [ANIM_JUMP, ANIM_WALK, ANIM_IDLE],
	ANIM_WALK: [ANIM_WALK, ANIM_IDLE, ANIM_JUMP],
	ANIM_IDLE: [ANIM_IDLE, ANIM_WALK, ANIM_JUMP],
}

## All tuning lives here. See PlayerMovement.
@export var movement: PlayerMovement

## Force applied to RigidBody2D props the player walks into. Zero disables
## pushing entirely.
@export var push_force: float = 800.0

## Nodes must be in this group to be interactable. Checked on the overlapping
## node and its ancestors, so a collider child can stand in for its owner.
@export var interaction_group: StringName = &"interactable"

@onready var _visual: Node2D = $Visual
@onready var _sprite: AnimatedSprite2D = $Visual/Sprite
@onready var _interaction_area: Area2D = $InteractionArea
@onready var _rule_receiver: RuleReceiver = $RuleReceiver

## When false the player ignores input entirely but keeps simulating, so it
## still falls and settles. Used to suspend control during a room transition.
var control_enabled: bool = true

var facing: int = 1
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _was_on_floor: bool = false
var _fall_speed: float = 0.0
var _interaction_target: Node = null
var _missing_anims: Dictionary = {}


func _ready() -> void:
	if movement == null:
		movement = PlayerMovement.new()
		DebugLog.warn("player", "No PlayerMovement assigned; using defaults")
	_was_on_floor = is_on_floor()
	_apply_animation(ANIM_IDLE)


func _physics_process(delta: float) -> void:
	# The player integrates its own motion, so a Time field cannot reach it
	# through the physics server the way it reaches a crate. Dilating delta is
	# the equivalent and it is exact: velocity then changes at s times the rate
	# and displacement at s squared, which is what time running slower means.
	# Everything downstream — coyote time, jump buffering, acceleration — is
	# dilated with it, for free, because they all read this delta.
	delta *= _rule_receiver.time_scale

	var input_direction := Input.get_axis(&"move_left", &"move_right") if control_enabled else 0.0

	_update_timers(delta)
	_apply_horizontal(input_direction, delta)
	_apply_gravity(delta)
	_try_consume_jump()

	# move_and_slide() zeroes velocity.y against the floor, so the impact speed
	# has to be sampled before the move for the landed signal to mean anything.
	_fall_speed = velocity.y
	move_and_slide()

	_push_props(input_direction)
	_detect_landing()
	_update_interaction_target()
	_update_visual(input_direction)


func _unhandled_input(event: InputEvent) -> void:
	if not control_enabled:
		return

	if event.is_action_pressed(&"jump"):
		_jump_buffer_timer = movement.jump_buffer_time
	elif event.is_action_released(&"jump") and velocity.y < 0.0:
		# Variable jump height: cutting the rise on release lets the player
		# choose between a hop and a full jump with one button.
		velocity.y *= movement.jump_release_damping
	elif event.is_action_pressed(&"interact"):
		try_interact()


## Suspends or restores input handling. Buffered input is cleared on suspend so
## a jump pressed before a cutscene does not fire when control returns.
func set_control_enabled(enabled: bool) -> void:
	if control_enabled == enabled:
		return
	control_enabled = enabled
	if not enabled:
		_jump_buffer_timer = 0.0
		velocity.x = 0.0


func is_control_enabled() -> bool:
	return control_enabled


## The interactable currently closest to the player, or null. Public so UI can
## show a prompt without duplicating the search.
func get_interaction_target() -> Node:
	var best: Node = null
	var best_distance := INF

	var candidates: Array[Node2D] = []
	candidates.assign(_interaction_area.get_overlapping_bodies())
	candidates.append_array(_interaction_area.get_overlapping_areas())

	for candidate in candidates:
		var target := _resolve_interactable(candidate)
		if target == null:
			continue
		var distance := global_position.distance_squared_to(candidate.global_position)
		if distance < best_distance:
			best_distance = distance
			best = target

	return best


## Returns true if something was actually interacted with.
func try_interact() -> bool:
	var target := get_interaction_target()
	if target == null:
		return false

	# Duck-typed contract: an interactable may implement interact(interactor).
	# Not requiring it keeps purely-signal-driven objects valid too.
	if target.has_method(&"interact"):
		target.interact(self)

	DebugLog.debug("player", "Interacted with %s" % target.name)
	interacted.emit(target)
	return true


func is_grounded() -> bool:
	return is_on_floor()


## True during the coyote-time grace window as well as when actually grounded.
func can_jump() -> bool:
	return _coyote_timer > 0.0


func _update_timers(delta: float) -> void:
	# Refreshed from last frame's move_and_slide result, which is the state the
	# player actually saw on screen.
	if is_on_floor():
		_coyote_timer = movement.coyote_time
	else:
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)

	_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)


func _apply_horizontal(input_direction: float, delta: float) -> void:
	var grounded := is_on_floor()
	var target_speed := input_direction * movement.max_speed
	var rate: float

	if is_zero_approx(input_direction):
		rate = movement.ground_deceleration if grounded else movement.air_deceleration
	else:
		rate = movement.ground_acceleration if grounded else movement.air_acceleration
		var reversing := not is_zero_approx(velocity.x) and signf(input_direction) != signf(velocity.x)
		if reversing:
			rate *= movement.turn_multiplier

	velocity.x = move_toward(velocity.x, target_speed, rate * delta)


func _apply_gravity(delta: float) -> void:
	# Grounded means gravity is already resolved — unless it is pulling the
	# other way, in which case the floor is a ceiling and the player leaves it.
	if is_on_floor() and _rule_receiver.get_gravity_pull() >= 0.0:
		return

	# Scaled by whatever Gravity fields the player is standing in. A rigid body
	# gets this from the field's physics-space override; a CharacterBody2D is
	# invisible to that, so it reads the same field off its receiver — signed, so
	# an inverted field lifts rather than pressing down harder.
	var gravity := movement.get_rise_gravity() if velocity.y < 0.0 else movement.get_fall_gravity()
	gravity *= _rule_receiver.get_gravity_pull()
	# Clamped both ways rather than capped downwards: an inverted field (a
	# negative scale) sends the player up, and terminal velocity applies there
	# just as it does falling.
	velocity.y = clampf(velocity.y + gravity * delta, -movement.max_fall_speed, movement.max_fall_speed)


func _try_consume_jump() -> void:
	if _jump_buffer_timer <= 0.0 or not can_jump():
		return

	velocity.y = movement.get_jump_velocity()
	_jump_buffer_timer = 0.0
	_coyote_timer = 0.0
	jumped.emit()


## CharacterBody2D transfers no force to a RigidBody2D on its own — the prop
## simply blocks it. Walking into a crate has to be turned into an actual force
## explicitly, or every physics prop is immovable scenery.
##
## The push is driven by a forward probe rather than by move_and_slide's own
## contacts. Reacting to slide collisions looks correct but judders badly: the
## collision zeroes velocity.x, so the next frame the player re-accelerates from
## rest and advances less than the prop moves away, breaking contact every other
## frame. The force then lands on roughly two thirds of frames and the prop
## crawls. Probing by intent applies it continuously.
func _push_props(input_direction: float) -> void:
	if is_zero_approx(push_force) or is_zero_approx(input_direction):
		return

	# Horizontal only. Pushing along the raw contact normal would also drive
	# props into the floor while standing on them, which reads as crushing.
	var probe := Vector2(signf(input_direction) * PUSH_PROBE_DISTANCE, 0.0)
	var hit := KinematicCollision2D.new()
	if not test_move(global_transform, probe, hit):
		return

	var body := hit.get_collider() as RigidBody2D
	if body == null:
		return

	# Woken first. A rigid body that has come to rest falls asleep, and a sleeping
	# body ignores applied force entirely — so a crate the player has stopped
	# pushing becomes permanently immovable, and the player stands against it
	# walking on the spot. Contact alone does not wake it, because the player is a
	# character body and transfers no impulse of its own.
	if body.sleeping:
		body.sleeping = false

	# Force rather than impulse — applied for a single physics step, so the
	# result does not scale with tick rate the way a per-frame impulse does.
	body.apply_central_force(probe.normalized() * push_force)


func _update_interaction_target() -> void:
	var target := get_interaction_target()
	if target == _interaction_target:
		return
	_interaction_target = target
	interaction_target_changed.emit(target)


func _detect_landing() -> void:
	var grounded := is_on_floor()
	if grounded and not _was_on_floor:
		landed.emit(maxf(_fall_speed, 0.0))
	_was_on_floor = grounded


func _update_visual(input_direction: float) -> void:
	if not is_zero_approx(input_direction):
		facing = signi(int(signf(input_direction)))

	# Mirrored on the Visual container rather than via flip_h: the sprite's body
	# sits off-centre in its 64px frame (it carries something on one side), so
	# flipping the texture in place would shift the body sideways. Scaling the
	# container pivots about the body centre instead.
	_visual.scale.x = float(facing)

	if not is_on_floor():
		_apply_animation(ANIM_JUMP)
	elif absf(velocity.x) > movement.walk_animation_threshold:
		_apply_animation(ANIM_WALK)
	else:
		_apply_animation(ANIM_IDLE)


func _apply_animation(requested: StringName) -> void:
	var resolved := _resolve_animation(requested)
	if resolved == &"":
		return
	if _sprite.animation != resolved or not _sprite.is_playing():
		_sprite.play(resolved)


func _resolve_animation(requested: StringName) -> StringName:
	var frames := _sprite.sprite_frames
	if frames == null:
		return &""

	for candidate in ANIM_FALLBACKS.get(requested, [requested]) as Array:
		if frames.has_animation(candidate):
			if candidate != requested:
				_warn_missing_once(requested, candidate)
			return candidate

	# Nothing in the preferred chain exists — take whatever the sheet does have.
	var available := frames.get_animation_names()
	if available.is_empty():
		_warn_missing_once(requested, &"")
		return &""

	var fallback := StringName(available[0])
	_warn_missing_once(requested, fallback)
	return fallback


func _warn_missing_once(requested: StringName, substitute: StringName) -> void:
	if _missing_anims.has(requested):
		return
	_missing_anims[requested] = true
	if substitute == &"":
		DebugLog.error("player", "No animations available; '%s' cannot play" % requested)
	else:
		DebugLog.warn("player", "Animation '%s' missing, falling back to '%s'" % [requested, substitute])


func _resolve_interactable(node: Node) -> Node:
	var current := node
	while current != null:
		if current == self:
			return null
		if current.is_in_group(interaction_group):
			return current
		current = current.get_parent()
	return null

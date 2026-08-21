class_name CameraController
extends Camera2D
## Side-view follow camera for AXIOM.
##
## Runs as `top_level`, so it stays a child of whatever it follows (keeping the
## Player scene self-contained) while owning its own world transform. Rigid
## parenting would make a dead zone impossible — the camera would be pinned to
## the target by definition.
##
## The follow is two-stage:
##   1. A rigid "window" (_focus) that only moves when the target pushes its
##      edge. This is what stops the camera chasing every small movement.
##   2. An exponentially smoothed position that chases the window, with a
##      separate vertical rate so up/down motion stays calmer than left/right.
##
## Vertical readability comes from anchoring to the last grounded height rather
## than the target's live Y, so an ordinary jump does not move the camera at all.
##
## Room limits are supplied from outside via [method set_room_bounds]; the camera
## has no opinion about what a room is, only about the rectangle it must stay in.

## Emitted when the clamping rectangle changes, so UI or debug overlays can react.
signal room_bounds_changed(bounds: Rect2, has_bounds: bool)

## Node to follow. Defaults to the parent, which is the common case.
@export var target_path: NodePath

## Applied to the target's position to get the point the camera centres on.
## The default lifts the framing off the player's feet to their torso.
@export var follow_offset: Vector2 = Vector2(0, -24)

@export_group("Dead zone")

## Half-extents of the window the target moves inside without moving the camera.
@export var dead_zone: Vector2 = Vector2(22.0, 14.0)

@export_group("Smoothing")

## Higher is snappier. Vertical is deliberately slower — fast vertical motion is
## what makes a side-view camera hard to read.
@export var horizontal_speed: float = 7.0
@export var vertical_speed: float = 4.0

@export_group("Vertical readability")

## While airborne, the camera anchors to the height the target last stood at.
@export var hold_ground_line: bool = true

## How far the target may leave that anchor before the camera starts following
## again. Set above the player's jump height so a normal jump never pans the
## camera, but a genuine fall does.
@export var vertical_release: float = 56.0

@export_group("Pixel")

## Whole-pixel camera positions. Without this, a sub-pixel camera combined with
## the project's 2D transform snapping makes sprites shimmer against each other.
@export var snap_to_pixel: bool = true

## Populated from the first CameraEffects child, if there is one.
var effects: CameraEffects

var _target: Node2D
var _focus: Vector2
var _smoothed: Vector2
var _ground_y: float = 0.0
var _was_grounded: bool = true
var _bounds: Rect2 = Rect2()
var _has_bounds: bool = false


func _ready() -> void:
	top_level = true
	# We do our own smoothing; the built-in one would fight it.
	position_smoothing_enabled = false

	_target = get_node_or_null(target_path) as Node2D
	if _target == null:
		_target = get_parent() as Node2D
	if _target == null:
		DebugLog.error("camera", "No target; camera will not follow")
		return

	for child in get_children():
		if child is CameraEffects:
			effects = child
			break

	snap_to_target()


func _physics_process(delta: float) -> void:
	if _target == null:
		return

	_update_focus()

	# Frame-rate independent exponential smoothing: the fraction of the
	# remaining distance covered per second is constant regardless of delta.
	_smoothed.x = lerpf(_smoothed.x, _focus.x, 1.0 - exp(-horizontal_speed * delta))
	_smoothed.y = lerpf(_smoothed.y, _focus.y, 1.0 - exp(-vertical_speed * delta))

	_apply()


## Places the camera exactly where it should be for the target's current
## position, skipping all smoothing. Used on spawn and after teleports so the
## camera never pans in from wherever it happened to be.
func snap_to_target() -> void:
	if _target == null:
		return
	_ground_y = (_target.global_position + follow_offset).y
	_was_grounded = _target_is_grounded()
	_focus = _resolve_focus_point(_was_grounded)
	_smoothed = _focus
	_apply()


## Restricts the camera so its visible rectangle stays inside [param bounds].
## Pass an empty-sized Rect2 to clear.
##
## The clamp is applied to the smoothed position immediately rather than on the
## next frame, so a room change can never leave a frame rendered outside the new
## room. For adjacent rooms that reads as a nudge; for a distant room it reads as
## a cut, which is what a room change should look like.
func set_room_bounds(bounds: Rect2, recentre: bool = false) -> void:
	_bounds = bounds
	_has_bounds = bounds.size.x > 0.0 and bounds.size.y > 0.0

	if recentre:
		snap_to_target()
	else:
		_focus = _clamp_to_bounds(_focus)
		_smoothed = _clamp_to_bounds(_smoothed)
		_apply()

	room_bounds_changed.emit(_bounds, _has_bounds)
	DebugLog.debug("camera", "Room bounds %s" % ("cleared" if not _has_bounds else str(_bounds)))


func clear_room_bounds() -> void:
	set_room_bounds(Rect2())


func has_room_bounds() -> bool:
	return _has_bounds


func get_room_bounds() -> Rect2:
	return _bounds


## World-space rectangle currently visible. Excludes any effect offset, since
## that is a transient wobble rather than the camera's framing.
func get_view_rect() -> Rect2:
	var half := get_half_view()
	return Rect2(global_position - half, half * 2.0)


func get_half_view() -> Vector2:
	return (get_viewport_rect().size / zoom) * 0.5


## Convenience passthrough so callers do not need to know how effects are wired.
func shake(amount: float) -> void:
	if effects == null:
		DebugLog.warn("camera", "shake() with no CameraEffects child")
		return
	effects.shake(amount)


func _update_focus() -> void:
	var grounded := _target_is_grounded()
	var desired := _resolve_focus_point(grounded)

	# Recentre vertically on landing. Without this the dead zone parks the
	# camera wherever the last excursion left it — up to dead_zone.y off the
	# canonical framing, permanently — so identical situations get framed
	# differently depending on how the player arrived. Only _focus jumps here;
	# the smoothing still eases the visible move.
	if grounded and not _was_grounded:
		_focus.y = _ground_y
	_was_grounded = grounded

	# Rigid window: the focus only moves once the target reaches an edge, so
	# small movements inside the box leave the camera completely still.
	var delta := desired - _focus
	if delta.x > dead_zone.x:
		_focus.x = desired.x - dead_zone.x
	elif delta.x < -dead_zone.x:
		_focus.x = desired.x + dead_zone.x
	if delta.y > dead_zone.y:
		_focus.y = desired.y - dead_zone.y
	elif delta.y < -dead_zone.y:
		_focus.y = desired.y + dead_zone.y


## The point the camera wants centred, after vertical anchoring.
func _resolve_focus_point(grounded: bool) -> Vector2:
	var point := _target.global_position + follow_offset

	if not hold_ground_line:
		return point

	if grounded:
		_ground_y = point.y
		return point

	# Deadband, not a clamp: inside the release distance the focus sits exactly
	# on the anchor, and beyond it only the *excess* is followed. Subtracting the
	# band keeps this continuous — there is no frame where the focus jumps.
	# A clamp would do the opposite of what is wanted here, leaving the focus
	# tracking the target's live Y for the whole of a normal jump.
	var excursion := point.y - _ground_y
	if absf(excursion) <= vertical_release:
		point.y = _ground_y
	else:
		point.y = _ground_y + signf(excursion) * (absf(excursion) - vertical_release)

	return point


func _target_is_grounded() -> bool:
	if _target.has_method(&"is_grounded"):
		return _target.is_grounded()
	if _target is CharacterBody2D:
		return (_target as CharacterBody2D).is_on_floor()
	return true


func _apply() -> void:
	var pos := _smoothed
	if effects != null:
		pos += effects.offset

	if snap_to_pixel:
		pos = pos.round()

	# Clamped last so the effect offset can never push the view outside the
	# room. At a room edge that makes shake one-sided, which is the right
	# trade: the boundary is a hard guarantee, the wobble is decoration.
	global_position = _clamp_to_bounds(pos)


func _clamp_to_bounds(pos: Vector2) -> Vector2:
	if not _has_bounds:
		return pos

	var half := get_half_view()
	pos.x = _clamp_axis(pos.x, _bounds.position.x + half.x, _bounds.end.x - half.x)
	pos.y = _clamp_axis(pos.y, _bounds.position.y + half.y, _bounds.end.y - half.y)
	return pos


func _clamp_axis(value: float, low: float, high: float) -> float:
	if snap_to_pixel:
		low = ceilf(low)
		high = floorf(high)

	# Room smaller than the view on this axis: centre it rather than clamping to
	# an inverted range, so a small room sits in frame instead of jittering
	# between two impossible limits.
	if low > high:
		var centre := (low + high) * 0.5
		return roundf(centre) if snap_to_pixel else centre

	return clampf(value, low, high)

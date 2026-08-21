class_name BurnVisual
extends Node2D
## What burning looks like, for anything that burns.
##
## Reads a sibling [Burnable] and does three things with it: sits a flame on the
## object, drives the host sprite from its own colour through hot orange to
## charcoal, and leaves ash behind. That is the crate's four states —
##
##     cold  ->  catching  ->  well alight  ->  ash
##
## — expressed as a tint and a particle count rather than as four sprites. No
## burning artwork exists in this project and none is needed; the existing crate
## sprite carries all four readings on its own.
##
## Separate from [Burnable] on the project's usual line: the burnable owns *what
## is true*, this owns *what is shown*. Deleting this node leaves a crate that
## still burns, still spreads and still turns to ash, invisibly — which is what a
## headless server build wants.

## Sprite tinted through the burn. Empty finds the first Sprite2D on the host.
@export var sprite_path: NodePath

@export_group("Effects")
@export var ignition_effect: PackedScene
@export var flame_effect: PackedScene
@export var ash_effect: PackedScene

@export_group("Tint")
## Colour at the height of the burn.
@export var hot_color: Color = Color(1.35, 0.72, 0.42, 1.0)
## Colour by the time it has finished.
@export var char_color: Color = Color(0.32, 0.28, 0.30, 1.0)
## Where in the burn the tint peaks. Before this it heats, after it chars.
@export_range(0.0, 1.0, 0.05) var hot_peak: float = 0.35

@export_group("Warning")
## Fraction of the burn after which the object flashes. 1.0 never flashes, which
## is right for a crate: only something about to go off owes the player a
## warning. A canister sets this to the last third of its fuse.
@export_range(0.0, 1.0, 0.05) var warn_from: float = 1.0
@export var warn_color: Color = Color(1.8, 0.55, 0.35, 1.0)
## Flashes per second at [member warn_from], rising to double that by the end.
@export var warn_hz: float = 4.0

@export_group("Placement")
## Where the flame sits relative to this node.
@export var flame_offset: Vector2 = Vector2(0, -2)

var _burnable: Burnable = null
var _sprite: CanvasItem = null
var _base_modulate: Color = Color.WHITE
var _flame: ContinuousEffect = null


func _ready() -> void:
	_burnable = _find_burnable()
	_sprite = _resolve_sprite()
	if _sprite != null:
		_base_modulate = _sprite.modulate

	if _burnable == null:
		DebugLog.warn("fire", "%s has no Burnable sibling" % name)
		return

	_burnable.ignition_started.connect(_on_ignition_started)
	_burnable.burning_started.connect(_on_burning_started)
	_burnable.burned_out.connect(_on_burned_out)
	_burnable.extinguished.connect(_on_extinguished)
	_burnable.destroyed.connect(_on_destroyed)


func _process(_delta: float) -> void:
	if _burnable == null:
		return

	# A frozen object looks frozen. The burn is still there underneath and its
	# progress is held exactly where it was; repainting the sprite orange every
	# frame would just fight the frost for the same modulate.
	if _is_frozen():
		# The flame is banked rather than cut, because the fire has not gone out —
		# it is being held, and it will come back up the moment the ice does.
		if _flame != null and is_instance_valid(_flame):
			_flame.set_intensity(0.12)
		return

	if _burnable.is_igniting():
		# Heat before flame: the object glows for the fraction of a second it
		# takes to catch, which is the only warning a player gets that a fire is
		# about to become their problem.
		_tint(_burnable.get_ignition_progress() * 0.35)
		return

	if not _burnable.is_burning():
		return

	var progress := _burnable.get_burn_progress()
	_tint(1.0)
	_warn(progress)

	if _flame != null and is_instance_valid(_flame):
		# Small when it catches, full through the middle, guttering at the end.
		_flame.set_intensity(_intensity_curve(progress))


func get_flame() -> ContinuousEffect:
	return _flame if is_instance_valid(_flame) else null


# --- reactions ----------------------------------------------------------------

## Only the pre-glow; the burst belongs to the moment it actually catches, which
## is not the same moment — and for a fire that spreads or is set by a blast,
## never happens at all.
func _on_ignition_started(_source: Node) -> void:
	pass


func _on_burning_started() -> void:
	_spawn_one_shot(ignition_effect, global_position)
	if flame_effect == null or _flame != null:
		return
	_flame = flame_effect.instantiate() as ContinuousEffect
	if _flame == null:
		return
	add_child(_flame)
	_flame.position = flame_offset
	_flame.set_intensity(0.35)


func _on_extinguished() -> void:
	_stop_flame()
	if _sprite != null:
		_sprite.modulate = _base_modulate


func _on_burned_out() -> void:
	_stop_flame()


## The host is about to be freed, so the ash is parented to the room instead —
## a child of a dying node dies with it.
func _on_destroyed() -> void:
	_stop_flame()
	_spawn_one_shot(ash_effect, global_position)


# --- internals ----------------------------------------------------------------

## Ramps up to [member hot_color] then down to [member char_color], so a crate
## reads as heating, alight, and finally charred without a single new pixel.
func _tint(strength: float) -> void:
	if _sprite == null or _burnable == null:
		return

	var progress := _burnable.get_burn_progress() if _burnable.is_burning() else 0.0
	var target := _base_modulate

	if progress <= hot_peak:
		target = _base_modulate.lerp(hot_color, progress / maxf(hot_peak, 0.001))
	else:
		var charring := (progress - hot_peak) / maxf(1.0 - hot_peak, 0.001)
		target = hot_color.lerp(char_color, charring)

	_sprite.modulate = _base_modulate.lerp(target, clampf(strength, 0.0, 1.0))


## The last stretch of a fuse, flashing faster as it runs out. Applied on top of
## the burn tint rather than instead of it, so the two components never fight
## over the sprite's modulate.
func _warn(progress: float) -> void:
	if _sprite == null or warn_from >= 1.0 or progress < warn_from:
		return

	var urgency := (progress - warn_from) / maxf(1.0 - warn_from, 0.001)
	var hz := warn_hz * (1.0 + urgency)
	# Square, not sine: a warning light is on or off.
	var on := fmod(Time.get_ticks_msec() / 1000.0 * hz, 1.0) < 0.5
	if on:
		_sprite.modulate = warn_color


## Fast in, long plateau, quick fall.
func _intensity_curve(progress: float) -> float:
	if progress < 0.15:
		return lerpf(0.35, 1.0, progress / 0.15)
	if progress > 0.8:
		return lerpf(1.0, 0.15, (progress - 0.8) / 0.2)
	return 1.0


func _stop_flame() -> void:
	if _flame != null and is_instance_valid(_flame):
		_flame.stop()
	_flame = null


## Effects are parented to the room rather than to this node so they outlive the
## object that caused them.
func _spawn_one_shot(scene: PackedScene, at: Vector2) -> Node2D:
	if scene == null:
		return null

	var parent := get_parent().get_parent() if get_parent() != null else null
	if parent == null or not is_instance_valid(parent):
		return null

	var effect := scene.instantiate() as Node2D
	parent.add_child(effect)
	effect.global_position = at
	return effect


func _is_frozen() -> bool:
	var receiver := RuleReceiver.find_on(get_parent())
	return receiver != null and receiver.is_frozen()


func _find_burnable() -> Burnable:
	for sibling in get_parent().get_children():
		if sibling is Burnable:
			return sibling
	return null


func _resolve_sprite() -> CanvasItem:
	var explicit := get_node_or_null(sprite_path) as CanvasItem
	if explicit != null:
		return explicit
	for sibling in get_parent().get_children():
		if sibling is Sprite2D or sibling is AnimatedSprite2D:
			return sibling
	return null

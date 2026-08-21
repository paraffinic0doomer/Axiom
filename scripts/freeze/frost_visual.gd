class_name FrostVisual
extends Node2D
## What being frozen looks like, for anything that can be.
##
## Reads a sibling [Freezeable] and answers it with a crystalline flash, a rime
## of ice particles that hangs on the object for as long as it is held, an icy
## tint over its own colours, and a small shatter when it lets go.
##
## **No frozen artwork exists and none is needed.** A frozen crate is the crate
## sprite tinted toward ice blue with white in the highlights; a frozen enemy is
## the same. Every object in the game becomes freezable-looking for the cost of
## one node, and no sprite is drawn twice.
##
## Same split as [BurnVisual]: the [Freezeable] owns what is true, this owns what
## is shown, and deleting it leaves an object that still freezes correctly and
## invisibly.

## Sprite tinted while frozen. Empty finds the first Sprite2D on the host.
@export var sprite_path: NodePath

@export_group("Effects")
## The moment it takes hold.
@export var freeze_effect: PackedScene
## Runs for as long as it is held.
@export var frost_effect: PackedScene
## The moment it lets go.
@export var thaw_effect: PackedScene

@export_group("Tint")
@export var frost_color: Color = Color(0.58, 0.84, 1.0, 1.0)
## How far toward [member frost_color] a frozen object goes. Not all the way:
## the object still has to read as itself under the ice.
@export_range(0.0, 1.0, 0.05) var frost_strength: float = 0.72
## A slow shimmer across the tint, so ice does not look like a flat filter.
@export var shimmer: float = 0.08
@export var shimmer_hz: float = 1.6

@export_group("Placement")
@export var frost_offset: Vector2 = Vector2.ZERO

var _freezeable: Freezeable = null
var _sprite: CanvasItem = null
var _base_modulate: Color = Color.WHITE
var _frost: ContinuousEffect = null


func _ready() -> void:
	_freezeable = _find_freezeable()
	_sprite = _resolve_sprite()
	if _sprite != null:
		_base_modulate = _sprite.modulate

	if _freezeable == null:
		DebugLog.warn("freeze", "%s has no Freezeable sibling" % name)
		return

	_freezeable.frozen.connect(_on_frozen)
	_freezeable.thawed.connect(_on_thawed)


## Re-applied every frame rather than set once, because anything else driving the
## host's colour — a burn tint, a damage flash — would otherwise paint over the
## ice on the next frame it ran.
func _process(_delta: float) -> void:
	if _freezeable == null or not _freezeable.is_frozen() or _sprite == null:
		return

	var pulse := sin(Time.get_ticks_msec() / 1000.0 * TAU * shimmer_hz) * shimmer
	_sprite.modulate = _base_modulate.lerp(
		frost_color, clampf(frost_strength + pulse, 0.0, 1.0))


func is_showing() -> bool:
	return _frost != null and is_instance_valid(_frost)


func get_frost() -> ContinuousEffect:
	return _frost if is_instance_valid(_frost) else null


# --- reactions ----------------------------------------------------------------

func _on_frozen(_duration: float, _source: Node) -> void:
	_spawn_one_shot(freeze_effect)

	if frost_effect == null or _frost != null:
		return
	_frost = frost_effect.instantiate() as ContinuousEffect
	if _frost == null:
		return
	add_child(_frost)
	_frost.position = frost_offset


func _on_thawed() -> void:
	_spawn_one_shot(thaw_effect)

	if _frost != null and is_instance_valid(_frost):
		_frost.stop()
	_frost = null

	# Handed back to whatever else owns this sprite's colour. If the object is
	# mid-burn, its burn visual repaints it on the next frame; if not, this is
	# the colour it started life with.
	if _sprite != null:
		_sprite.modulate = _base_modulate


# --- internals ----------------------------------------------------------------

## Parented to the room rather than to the object, so an effect outlives a host
## that is freed while it plays.
func _spawn_one_shot(scene: PackedScene) -> Node2D:
	if scene == null:
		return null

	var parent := get_parent().get_parent() if get_parent() != null else null
	if parent == null or not is_instance_valid(parent):
		return null

	var effect := scene.instantiate() as Node2D
	parent.add_child(effect)
	effect.global_position = global_position
	return effect


func _find_freezeable() -> Freezeable:
	for sibling in get_parent().get_children():
		if sibling is Freezeable:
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

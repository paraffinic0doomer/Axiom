class_name RuleVisual
extends Node2D
## Shows which rules are currently acting on the object it is attached to.
##
## Fire and Freeze already look like something: an object that is burning has a
## flame on it and an object that is held has frost. Gravity and Time did not — a
## crate hanging weightless in a null-gravity field was pixel-identical to one
## resting on the floor, and a crate crawling through a Time field looked like a
## crate with a slow physics bug. A rule the player cannot see is a rule they
## cannot plan around.
##
## This is the component that fixes that, for every object at once. It reads the
## host's [RuleReceiver] — the same published state everything else reads — and
## draws what it finds. It knows nothing about crates, enemies or canisters, and
## nothing about how a rule is delivered; a field, a carried core and a scripted
## application all look the same from here, because they all end up as the same
## numbers on the same receiver.
##
## **It deliberately covers only Gravity and Time.** Fire and Freeze have visuals
## of their own ([BurnVisual], [FrostVisual]) because they are *state machines* —
## a burn has a progress and an aftermath, a freeze has a duration — while these
## two are pure modifiers that are simply on or off. Rather than fight those two
## for the same sprite, this yields to them: while an object is burning or frozen,
## that reading wins and this component leaves it alone.

signal rule_shown(rule: Rule.Type)
signal rule_hidden(rule: Rule.Type)

## Sprite tinted while a modifier is acting. Empty finds the first Sprite2D on
## the host.
@export var sprite_path: NodePath

@export_group("Effects")
## Runs while gravity is anything other than normal.
@export var gravity_effect: PackedScene
## Runs while time is running at anything other than its usual rate.
@export var time_effect: PackedScene

@export_group("Tint")
@export var gravity_tint: Color = Color(0.56, 0.72, 1.0, 1.0)
@export var time_tint: Color = Color(0.72, 0.58, 1.0, 1.0)
## How far toward the tint an affected object goes. Light on purpose: this is a
## readout, not a costume.
@export_range(0.0, 1.0, 0.05) var tint_strength: float = 0.3
## Breathing on the tint, so an affected object reads as *being acted on* rather
## than as having been recoloured.
@export var pulse: float = 0.07
@export var pulse_hz: float = 1.1

@export_group("Placement")
@export var effect_offset: Vector2 = Vector2.ZERO

var _sprite: CanvasItem = null
var _base_modulate: Color = Color.WHITE
var _receiver: RuleReceiver = null
var _gravity_aura: ContinuousEffect = null
var _time_aura: ContinuousEffect = null
var _showing: Dictionary = {}


func _ready() -> void:
	_sprite = _resolve_sprite()
	if _sprite != null:
		_base_modulate = _sprite.modulate


func _process(_delta: float) -> void:
	var receiver := _get_receiver()
	if receiver == null:
		return

	# Burning and frozen own the sprite while they last. Their components are
	# saying something more specific than this one can, and two components
	# writing the same modulate on the same frame is a flicker.
	if receiver.is_burning() or receiver.is_frozen():
		_set_aura(&"gravity", false)
		_set_aura(&"time", false)
		return

	var gravity_acting := not is_equal_approx(receiver.gravity_scale, 1.0)
	var time_acting := not is_equal_approx(receiver.time_scale, 1.0)

	_set_aura(&"gravity", gravity_acting)
	_set_aura(&"time", time_acting)
	_apply_tint(gravity_acting, time_acting)


## Whether this component is currently showing [param rule]. Only Gravity and
## Time ever answer true; see the class docs.
func is_showing(rule: Rule.Type) -> bool:
	match rule:
		Rule.Type.GRAVITY:
			return bool(_showing.get(&"gravity", false))
		Rule.Type.TIME:
			return bool(_showing.get(&"time", false))
		_:
			return false


func get_gravity_aura() -> ContinuousEffect:
	return _gravity_aura if is_instance_valid(_gravity_aura) else null


func get_time_aura() -> ContinuousEffect:
	return _time_aura if is_instance_valid(_time_aura) else null


# --- internals ----------------------------------------------------------------

## Blends whichever modifiers are acting. Both at once averages the two colours
## rather than picking a winner, because both are genuinely true.
func _apply_tint(gravity_acting: bool, time_acting: bool) -> void:
	if _sprite == null:
		return

	if not gravity_acting and not time_acting:
		_sprite.modulate = _base_modulate
		return

	var target := gravity_tint
	if gravity_acting and time_acting:
		target = gravity_tint.lerp(time_tint, 0.5)
	elif time_acting:
		target = time_tint

	var breathe := sin(Time.get_ticks_msec() / 1000.0 * TAU * pulse_hz) * pulse
	_sprite.modulate = _base_modulate.lerp(
		target, clampf(tint_strength + breathe, 0.0, 1.0))


func _set_aura(key: StringName, wanted: bool) -> void:
	var showing := bool(_showing.get(key, false))
	if showing == wanted:
		return

	_showing[key] = wanted
	var rule := Rule.Type.GRAVITY if key == &"gravity" else Rule.Type.TIME

	if wanted:
		var scene := gravity_effect if key == &"gravity" else time_effect
		var aura := _spawn_aura(scene)
		if key == &"gravity":
			_gravity_aura = aura
		else:
			_time_aura = aura
		rule_shown.emit(rule)
		return

	var running := _gravity_aura if key == &"gravity" else _time_aura
	if running != null and is_instance_valid(running):
		running.stop()
	if key == &"gravity":
		_gravity_aura = null
	else:
		_time_aura = null
	rule_hidden.emit(rule)


func _spawn_aura(scene: PackedScene) -> ContinuousEffect:
	if scene == null:
		return null
	var aura := scene.instantiate() as ContinuousEffect
	if aura == null:
		return null
	add_child(aura)
	aura.position = effect_offset
	return aura


## Resolved on first use, never in `_ready`: a node is closed to `add_child`
## while it is setting its children up, so asking the host for its receiver too
## early either fails or races the host's own call.
func _get_receiver() -> RuleReceiver:
	if _receiver == null or not is_instance_valid(_receiver):
		_receiver = RuleReceiver.find_on(get_parent())
	return _receiver


func _resolve_sprite() -> CanvasItem:
	var explicit := get_node_or_null(sprite_path) as CanvasItem
	if explicit != null:
		return explicit
	for sibling in get_parent().get_children():
		if sibling is Sprite2D or sibling is AnimatedSprite2D:
			return sibling
	return null

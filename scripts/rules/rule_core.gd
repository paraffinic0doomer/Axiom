@tool
class_name RuleCore
extends Area2D
## A rule core sitting in the world, waiting to be taken.
##
## One scene for all four. Which rule a core *is* comes from its [RuleData], and
## so does everything the player sees — the sprite, its frame count, the name in
## the prompt. Placing the Freeze core is dropping this scene in a room and picking the
## freeze `.tres`; there is no per-rule pickup script and no per-rule scene.
##
## It uses the same interaction contract as a door — `interact`,
## `get_prompt_text`, `get_prompt_anchor` — so the player's existing reach and
## the existing prompt handle it with no new code on either side.
##
## Taking a core writes to two systems on purpose. [RuleManager] gets the
## mechanical fact (the rule is now held and usable); [StoryState] gets the
## narrative one (the player has *found* a rule core). Those stay separate
## because they answer different questions and are consumed by different things,
## and this node is the seam where a single player action means both.
##
## The sprite is drawn exactly as authored — the data's tint is for prompts and
## HUD, never applied to the art. Modulating a core would be editing the art at
## runtime, and the four sprites already carry their own colour.
##
## Taking one is a *moment*, not a pickup: the core swells, pulses, flies to the
## AXIOM core on Major X's back and breaks over him. That whole sequence is a
## Tween over scale, rotation and opacity plus one particle burst — no animation
## was drawn for it and the four core sprites are untouched. See
## [method play_acquisition].
##
## A collected core stays collected. On entering a room the core asks RuleManager
## whether its rule is already held and removes itself if so, which is what makes
## re-entering the room behave correctly without any per-room bookkeeping.

## The rule was taken. Presentation (flash, sound, HUD unlock) listens here.
signal acquired(type: Rule.Type)
## Emitted instead when a sealed core is examined: the rule becomes known but is
## not taken.
signal examined(type: Rule.Type)

@export var data: RuleData:
	set(value):
		data = value
		_refresh()

## Switch the rule on the moment it is taken. The first core the player finds
## should just work; a loadout screen would turn this off.
@export var auto_activate: bool = true

## A sealed core can be examined but not taken — behind glass, still powered
## down, held by the Custodian. Examining discovers the rule without acquiring
## it, so the HUD can show a known-but-missing slot.
@export var sealed: bool = false

@export_group("Prompt")
## `%s` is replaced with the rule's display name.
@export var prompt_format: String = "TAKE %s"
@export var sealed_prompt_format: String = "%s — SEALED"
@export var prompt_offset: Vector2 = Vector2(0, -28)

@export_group("Acquisition")
## Effect burst when the core breaks over the player. Tinted with the rule's
## colour, so one scene serves all four.
@export var absorb_effect: PackedScene
## How much the core swells before it goes.
@export var grow_scale: float = 1.7
@export var grow_seconds: float = 0.28
## Two quick beats before it moves — the core noticing it has been claimed.
@export var pulse_seconds: float = 0.14
@export var travel_seconds: float = 0.34
@export var shake: float = 0.35
@export var sfx_acquire: AudioStream

@export_group("Story")
## Log recovered along with the core, if any. Discovery is by id through
## StoryState; the resource is here so a level can carry its own text.
@export var story_log: StoryLog

@export_group("Presentation")
## Seconds per frame of the idle animation. Zero uses the data's value.
@export var frame_time_override: float = 0.0
## Bob height in pixels. Zero holds it still.
@export var float_amplitude: float = 2.0
@export var float_period: float = 2.2

@onready var _sprite: Sprite2D = $Sprite

var _collected: bool = false
var _claimed: bool = false
var _time: float = 0.0
var _sprite_rest_y: float = 0.0


func _ready() -> void:
	_refresh()
	if Engine.is_editor_hint():
		return

	if _sprite != null:
		_sprite_rest_y = _sprite.position.y

	add_to_group(&"interactable")

	if data == null:
		DebugLog.error("rules", "%s has no RuleData" % name)
		return

	# Already held: this room has been visited before. Leave silently — a core
	# that reappears reads as a bug even when picking it up again does nothing.
	if RuleManager.is_acquired(data.type) and not sealed:
		_remove()


func _process(delta: float) -> void:
	if _collected or _sprite == null:
		return

	_time += delta
	_advance_animation()

	if float_amplitude > 0.0 and float_period > 0.0:
		var phase := TAU * _time / float_period
		# Rounded: at 320x180 an unrounded bob shears the sprite across the
		# pixel grid and reads as a wobble rather than a float.
		_sprite.position.y = _sprite_rest_y + roundf(sin(phase) * float_amplitude)


# --- interaction contract -----------------------------------------------------

func interact(interactor: Node = null) -> void:
	if _collected or _claimed or data == null:
		return

	if sealed:
		# Sealed cores stay put and can be examined again; a rule already known
		# simply reports nothing new.
		if RuleManager.discover_rule(data.type):
			StoryState.discover_rule(data.type)
			DebugLog.info("rules", "%s core examined" % data.display_name)
		examined.emit(data.type)
		return

	# Claimed the instant it is reached, so a second press during the sequence
	# cannot take the same core twice.
	_claimed = true
	await play_acquisition(interactor)

	RuleManager.acquire_rule(data.type)
	StoryState.discover_rule(data.type)
	if story_log != null and story_log.is_valid():
		StoryState.discover_log(story_log.id)

	if auto_activate:
		RuleManager.activate_rule(data.type)

	DebugLog.info("rules", "%s core acquired" % data.display_name)
	acquired.emit(data.type)
	_remove()


## The core swelling, pulsing, crossing to the player and breaking over him.
##
## Built from a Tween rather than an animation because every value it touches is
## a transform or a colour, and because the destination is the player's position
## at the moment of the take — which no authored animation can know. The rule's
## own tint colours the burst, so Fire arrives orange and Freeze blue from the
## same scene.
##
## Control is suspended here rather than by Main: the interactor is the player,
## it is standing in front of this core because it reached for it, and the hold
## lasts less than a second. Whatever control state it had is restored, so a core
## taken during a scripted sequence does not hand control back early.
func play_acquisition(interactor: Node = null) -> void:
	var had_control := true
	if interactor != null and interactor.has_method(&"is_control_enabled"):
		had_control = bool(interactor.is_control_enabled())
	if interactor != null and interactor.has_method(&"set_control_enabled"):
		interactor.set_control_enabled(false)

	_play_acquire_sound()
	set_process(false)  # stop the idle bob fighting the tween
	monitorable = false

	var target := _absorb_point(interactor)
	var tween := create_tween()
	tween.set_parallel(false)

	# 4. grow
	tween.tween_property(self, ^"scale", Vector2.ONE * grow_scale, grow_seconds) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# 5. pulse — two beats, tightening
	tween.tween_property(self, ^"scale", Vector2.ONE * (grow_scale * 0.82), pulse_seconds) \
		.set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, ^"scale", Vector2.ONE * (grow_scale * 1.05), pulse_seconds) \
		.set_trans(Tween.TRANS_SINE)

	# 6. cross to the AXIOM core, spinning down to nothing as it goes
	tween.set_parallel(true)
	tween.tween_property(self, ^"global_position", target, travel_seconds) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(self, ^"scale", Vector2.ONE * 0.25, travel_seconds) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(self, ^"rotation", rotation + TAU, travel_seconds)
	# 7. and out
	tween.tween_property(self, ^"modulate:a", 0.0, travel_seconds * 0.8) \
		.set_delay(travel_seconds * 0.2)

	await tween.finished

	# 8. the rule breaks over the player
	_absorb_burst(target)
	_shake_camera()

	if interactor != null and interactor.has_method(&"set_control_enabled"):
		interactor.set_control_enabled(had_control)


func get_prompt_text() -> String:
	if data == null:
		return ""
	var display := data.display_name if not data.display_name.is_empty() else Rule.name_of(data.type)
	return (sealed_prompt_format if sealed else prompt_format) % display.to_upper()


func get_prompt_anchor() -> Vector2:
	return global_position + prompt_offset


func is_collected() -> bool:
	return _collected


func get_type() -> Rule.Type:
	return data.type if data != null else Rule.Type.GRAVITY


# --- internals ----------------------------------------------------------------

## Pulls the core out of play. Freed rather than hidden: a hidden core is still
## an interaction target the player can bump into, and nothing needs it back.
func _remove() -> void:
	_collected = true
	monitorable = false
	remove_from_group(&"interactable")
	queue_free()


## The player's AXIOM core mount if it has one, the interactor's own position
## otherwise, and this core's own position if it was taken by nobody — a script,
## or a test.
func _absorb_point(interactor: Node) -> Vector2:
	var body := interactor as Node2D
	if body == null:
		return global_position

	var mount := body.get_node_or_null(^"AxiomCore") as Node2D
	return mount.global_position if mount != null else body.global_position


func _absorb_burst(at: Vector2) -> void:
	if absorb_effect == null or get_parent() == null:
		return

	var effect := absorb_effect.instantiate() as Node2D
	get_parent().add_child(effect)
	effect.global_position = at
	if effect.has_method(&"set_tint") and data != null:
		effect.call(&"set_tint", data.tint)
	if effect.has_method(&"set_effect_scale"):
		effect.call(&"set_effect_scale", 1.6)


func _shake_camera() -> void:
	var camera := get_viewport().get_camera_2d()
	if shake > 0.0 and camera != null and camera.has_method(&"shake"):
		camera.shake(shake)


func _play_acquire_sound() -> void:
	if sfx_acquire != null:
		AudioManager.play_sfx(sfx_acquire)
		return
	DebugLog.debug("rules", "(no acquisition sound assigned)")


func _refresh() -> void:
	var sprite := get_node_or_null(^"Sprite") as Sprite2D
	if sprite == null or data == null:
		return

	sprite.texture = data.core_texture
	sprite.hframes = maxi(data.core_frames, 1)
	sprite.frame = 0


func _advance_animation() -> void:
	if data == null or _sprite.texture == null:
		return

	var frame_time := frame_time_override if frame_time_override > 0.0 else data.core_frame_time
	if frame_time <= 0.0 or _sprite.hframes <= 1:
		return

	_sprite.frame = int(_time / frame_time) % _sprite.hframes


func _get_configuration_warnings() -> PackedStringArray:
	if data == null:
		return PackedStringArray(["No RuleData assigned — this core cannot be taken."])
	if data.core_texture == null:
		return PackedStringArray(["%s has no core_texture." % data.display_name])
	return PackedStringArray()

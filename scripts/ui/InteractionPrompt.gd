class_name InteractionPrompt
extends Node2D
## Reusable "press this" label that floats above whatever the player can
## currently interact with.
##
## It knows nothing about doors, or about any specific interactable. It watches
## one signal on the player and asks the target what it wants to say:
##
##     target.get_prompt_text() -> String
##     target.get_prompt_anchor() -> Vector2   (optional, global position)
##
## Anything without that method gets [member default_text]. That duck-typed
## contract is the same shape as the interaction contract itself, so adding a
## new interactable never means touching this file.

## Fallback offset from the target's origin, used when the target does not
## supply its own anchor. Props are centred on their origin, so this sits the
## label just above them.
@export var offset: Vector2 = Vector2(0, -26)

## Used when a target is interactable but offers no text of its own.
@export var default_text: String = "INTERACT"

## Gap kept between the label and the edge of the screen when clamping.
@export var screen_margin: float = 4.0

@onready var _label: Label = $Label

var _target: Node2D
var _player: Node


func _ready() -> void:
	visible = false


func _process(_delta: float) -> void:
	# Follow every frame rather than only on change: props are pushable, so a
	# target can move while the prompt is up.
	if _target != null and is_instance_valid(_target):
		global_position = _resolve_anchor()


## Wires the prompt to a player. Called by Main; safe to call again to rebind.
func bind_player(player: Node) -> void:
	if _player == player:
		return

	if _player != null and is_instance_valid(_player) \
			and _player.interaction_target_changed.is_connected(_on_target_changed):
		_player.interaction_target_changed.disconnect(_on_target_changed)

	_player = player
	if _player == null:
		_on_target_changed(null)
		return

	_player.interaction_target_changed.connect(_on_target_changed)
	# Adopt whatever is already in range, rather than waiting for a change.
	if _player.has_method(&"get_interaction_target"):
		_on_target_changed(_player.get_interaction_target())


func get_text() -> String:
	return _label.text


func is_showing() -> bool:
	return _showing


## Whether the prompt has something to say right now, regardless of who draws it.
##
## Split from [member visible] because the rule HUD renders the prompt as the
## fifth slot in its row: once it does, this node stops drawing anything and
## [member visible] would report "no prompt" while a prompt is plainly on screen.
var _showing: bool = false


## Hands the drawing over to the rule HUD, so the prompt lines up with the four
## rule slots instead of floating in its own box above them. The HUD calls this;
## nothing else should.
func set_drawn_by_hud(drawn: bool) -> void:
	_drawn_by_hud = drawn
	visible = _showing and not _drawn_by_hud


var _drawn_by_hud: bool = false


## A target that knows its own silhouette can place the prompt better than a
## fixed offset can — a tall door pushes the label above itself rather than
## having it drawn across the middle.
## Whether the prompt sits at a fixed place on screen instead of over the object.
##
## It used to hang above whatever was in reach, which meant it drifted around the
## screen, sat at a different height for every object, and had to be clamped back
## into view whenever the target was near an edge. Now the reticle says *which*
## thing is targeted and the prompt says *what pressing the key does*, in the same
## place every time — just above the rule slots, reading as one band of interface
## along the bottom of the screen.
@export var screen_anchored: bool = true
## Height above the bottom of the view, in game pixels. Clears the rule slots.
@export var screen_margin_bottom: float = 44.0


func _resolve_anchor() -> Vector2:
	if screen_anchored:
		return _screen_anchor()

	var anchor := _target.global_position + offset
	if _target.has_method(&"get_prompt_anchor"):
		anchor = _target.get_prompt_anchor()
	return _clamp_to_view(anchor)


## Keeps the label fully on screen. Interactables sit at the ends of rooms by
## nature, and the camera stops at the room edge, so an unclamped label attached
## to one runs off the side of the screen.
## Centred horizontally in the view, a fixed distance up from its bottom edge.
func _screen_anchor() -> Vector2:
	var camera := get_viewport().get_camera_2d()
	var view := get_viewport_rect().size
	var centre := camera.get_screen_center_position() if camera != null else view * 0.5
	return (centre + Vector2(0.0, view.y * 0.5 - screen_margin_bottom)).round()


func _clamp_to_view(anchor: Vector2) -> Vector2:
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return anchor

	var half_view := (get_viewport_rect().size / camera.zoom) * 0.5
	var centre := camera.get_screen_center_position()
	var half_label := _label.size * 0.5 + Vector2(screen_margin, screen_margin)

	# A label wider than the screen cannot be satisfied; leave it centred.
	var limit := half_view - half_label
	if limit.x < 0.0 or limit.y < 0.0:
		return anchor

	return Vector2(
		clampf(anchor.x, centre.x - limit.x, centre.x + limit.x),
		clampf(anchor.y, centre.y - limit.y, centre.y + limit.y)
	)


## Shrinks the label to its text so the clamp above uses the real width rather
## than the full width of the box the text is centred in.
func _fit_label() -> void:
	_label.size = _label.get_combined_minimum_size()
	_label.position = -_label.size * 0.5


func _on_target_changed(target: Node) -> void:
	_target = target as Node2D

	if _target == null:
		_showing = false
		visible = false
		return

	var text := default_text
	if _target.has_method(&"get_prompt_text"):
		text = str(_target.get_prompt_text())

	# An interactable can suppress the prompt by returning an empty string —
	# useful for something that is interactable but not yet available.
	if text.is_empty():
		_showing = false
		visible = false
		return

	_label.text = text
	_fit_label()
	global_position = _resolve_anchor()
	_showing = true
	visible = not _drawn_by_hud

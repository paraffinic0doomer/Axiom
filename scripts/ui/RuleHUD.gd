class_name RuleHUD
extends CanvasLayer
## The four rules, along the bottom of the screen, at all times.
##
## The player's whole verb is "carry a rule, aim it, press Q", and until this
## existed none of that was visible: there was no way to tell which rule was in
## hand, whether a key press had registered, or that the other three keys did
## anything at all. A control scheme the player cannot see is a control scheme
## they do not have.
##
## Four slots, drawn rather than authored so they can be recoloured from the rule
## data and lit without a sprite each:
##
##     found and carried    bright, in the rule's colour, with its key
##     found, not carried   dim
##     not found yet        an empty outline
##
## The carried slot also carries the cooldown, draining left to right, so the
## gap between presses is something the player watches rather than guesses at.

## Three-letter labels, because Fire and Freeze share a first letter.
const SHORT_NAMES := {
	Rule.Type.GRAVITY: "GRV",
	Rule.Type.TIME: "TIM",
	Rule.Type.FIRE: "FIR",
	Rule.Type.FREEZE: "FRZ",
}

## Slot size and spacing, in game pixels.
@export var slot_size: Vector2 = Vector2(34, 14)
@export var slot_gap: float = 4.0
## Distance from the bottom of the screen.
@export var margin_bottom: float = 6.0

@export_group("Colour")
@export var empty_color: Color = Color(0.18, 0.20, 0.26, 1.0)
@export var locked_color: Color = Color(0.11, 0.12, 0.16, 1.0)
@export var backing_color: Color = Color(0.04, 0.05, 0.08, 0.85)

## Colour of the interaction slot, which is not a rule and should not borrow a
## rule's tint.
@export var info_color: Color = Color(0.42, 0.82, 1.0)
## The interaction slot is wider than a rule slot: a rule label is always three
## letters, and a prompt is a whole word.
@export var info_width: float = 52.0

var _targeting: RuleTargeting = null
var _prompt: InteractionPrompt = null
var _panel: Control = null


func _ready() -> void:
	layer = 78
	_panel = Control.new()
	_panel.name = "Slots"
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_panel.draw.connect(_draw_slots)

	# Redrawn every frame: the cooldown is continuous and the carried rule can
	# change on any key press.
	set_process(true)


func _process(_delta: float) -> void:
	if _panel != null:
		_panel.queue_redraw()


## Points the HUD at the player's targeting component, for the cooldown readout.
## Optional — without it the slots still show what is carried.
func bind(targeting: RuleTargeting) -> void:
	_targeting = targeting


## Takes over drawing the interaction prompt, as a fifth slot on the same line.
##
## It used to be its own floating box sitting above the row, which read as a
## separate piece of interface and moved whenever the thing in reach moved. The
## four rules and "the thing you can touch right now" are one set of choices and
## belong on one line, so the HUD draws all five and the row stays centred
## whether the fifth is there or not.
func bind_prompt(prompt: InteractionPrompt) -> void:
	_prompt = prompt
	if _prompt != null:
		_prompt.set_drawn_by_hud(true)


## Whether the interaction slot is on the row this frame.
func has_info_slot() -> bool:
	return _prompt != null and is_instance_valid(_prompt) and _prompt.is_showing()


## Whether the player has anything worth showing yet. The HUD stays out of the
## way entirely until the first core is picked up.
func has_anything() -> bool:
	return not RuleManager.get_acquired_rules().is_empty()


func _draw_slots() -> void:
	if not has_anything():
		return

	var rules := Rule.all()
	# The interaction slot is counted into the width so the four rule slots stay
	# put when it appears — a row that shuffles sideways every time the player
	# walks past a crate is worse than a row with a gap in it.
	var columns := rules.size() + (1 if has_info_slot() else 0)
	var total := float(rules.size()) * slot_size.x + float(columns - 1) * slot_gap
	if has_info_slot():
		total += info_width
	var viewport := _panel.size
	var origin := Vector2((viewport.x - total) * 0.5, viewport.y - slot_size.y - margin_bottom)
	origin = origin.round()

	var carried := RuleManager.get_activated_rules()

	for index in rules.size():
		var rule: Rule.Type = rules[index]
		var at := origin + Vector2(float(index) * (slot_size.x + slot_gap), 0.0)
		_draw_slot(rule, index, at, carried.has(rule))

	if has_info_slot():
		_draw_info(origin + Vector2(float(rules.size()) * (slot_size.x + slot_gap), 0.0))


func _draw_slot(rule: Rule.Type, index: int, at: Vector2, is_carried: bool) -> void:
	var rect := Rect2(at, slot_size)
	var found := RuleManager.is_acquired(rule)
	var data := RuleManager.get_data(rule)
	var tint: Color = data.tint if data != null else Color.WHITE

	_panel.draw_rect(rect, backing_color, true)

	# The body of the slot: lit when carried, dim when merely owned, dark when
	# the player has not found it yet.
	var body := locked_color
	if is_carried:
		body = tint
	elif found:
		body = tint.darkened(0.68)
	_panel.draw_rect(Rect2(at + Vector2.ONE, slot_size - Vector2(2, 2)), body, true)

	# The border is what makes the carried one obviously selected.
	var border := tint if is_carried else empty_color
	_panel.draw_rect(rect, border, false, 1.0)

	# The cooldown drains across the carried slot.
	if is_carried and _targeting != null and is_instance_valid(_targeting):
		var cooldown := _targeting.get_cooldown_remaining()
		if cooldown > 0.0 and _targeting.use_cooldown > 0.0:
			var fraction := clampf(cooldown / _targeting.use_cooldown, 0.0, 1.0)
			var drain := Rect2(at + Vector2.ONE,
				Vector2((slot_size.x - 2.0) * fraction, slot_size.y - 2.0))
			_panel.draw_rect(drain, Color(0.04, 0.05, 0.08, 0.55), true)

	# The key that selects it, bottom-left, and the rule's initial, so the slot
	# reads without colour alone carrying the meaning.
	var font := _panel.get_theme_default_font()
	if font == null:
		return

	# Three letters, not one: Fire and Freeze share an initial, and a slot the
	# player has to decode is worse than no slot.
	var label: String = SHORT_NAMES.get(rule, Rule.name_of(rule).substr(0, 3))
	var text_tint := Color(0.04, 0.05, 0.08) if is_carried else (
		tint.darkened(0.2) if found else empty_color)
	_panel.draw_string(font, at + Vector2(5.0, slot_size.y - 4.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 8, text_tint)
	_panel.draw_string(font, at + Vector2(slot_size.x - 7.0, slot_size.y - 4.0),
		str(index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 8, text_tint)


## The fifth slot: what pressing E would do. Drawn in the same box as the rules
## so the whole row reads as one control scheme, and always lit, because it only
## exists at all when there is something to interact with.
func _draw_info(at: Vector2) -> void:
	var box := Vector2(info_width, slot_size.y)
	var rect := Rect2(at, box)
	_panel.draw_rect(rect, backing_color, true)
	_panel.draw_rect(Rect2(at + Vector2.ONE, box - Vector2(2, 2)), info_color, true)
	_panel.draw_rect(rect, info_color, false, 1.0)

	var font := _panel.get_theme_default_font()
	if font == null:
		return

	# The target's own word — "INFO", "OPEN", "TAKE" — with the key that does it,
	# laid out exactly like a rule slot's name and number.
	var text := _prompt.get_text()
	var dark := Color(0.04, 0.05, 0.08)
	_panel.draw_string(font, at + Vector2(4.0, box.y - 4.0), text,
		HORIZONTAL_ALIGNMENT_LEFT, box.x - 12.0, 8, dark)
	_panel.draw_string(font, at + Vector2(box.x - 7.0, box.y - 4.0),
		"E", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, dark)

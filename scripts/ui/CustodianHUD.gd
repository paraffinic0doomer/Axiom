class_name CustodianHUD
extends CanvasLayer
## The only HUD in the game, and it exists for one fight.
##
## The Custodian is a puzzle, and a puzzle the player cannot read is a wall. Four
## things have to be legible at a glance or the fight is unfair:
##
##     its directive        so they know what they are talking to
##     the rule shielding it     so they know which one to carry
##     how close the shield is to giving   so holding on feels like progress
##     which rule they are carrying        so a wrong answer is visibly wrong
##
## It appears when the fight starts and goes when it ends. Nothing else in the
## game draws a bar, and nothing else should: this is the one moment the player
## is being examined rather than explored.

const DIRECTIVE := "DIRECTIVE: CONTAIN AXIOM"

@onready var _root: Control = $Root
@onready var _directive: Label = $Root/Directive
@onready var _phase: Label = $Root/Phase
@onready var _requires: Label = $Root/Requires
@onready var _carrying: Label = $Root/Carrying
@onready var _bar: ColorRect = $Root/Bar
@onready var _bar_fill: ColorRect = $Root/Bar/Fill
@onready var _break_fill: ColorRect = $Root/Bar/Break

var _custodian: Custodian = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.visible = false


func _process(_delta: float) -> void:
	if _custodian == null or not is_instance_valid(_custodian):
		_root.visible = false
		return

	var fighting := _custodian.is_fighting()
	_root.visible = fighting
	if not fighting:
		return

	_refresh()


## Points the HUD at a boss. Called by the arena rather than found by searching,
## so a room with no Custodian in it never has to think about this.
func bind(custodian: Custodian) -> void:
	_custodian = custodian
	if custodian == null:
		return

	_directive.text = DIRECTIVE
	custodian.defeated.connect(_on_defeated)
	_refresh()


func is_showing() -> bool:
	return _root.visible


func _refresh() -> void:
	var required := _custodian.get_required_rule()
	var required_name := Rule.name_of(required as Rule.Type) if required >= 0 else "-"
	var tint := _colour_of(required)

	_phase.text = "PHASE %d / %d" % [
		_custodian.get_phase_number(), _custodian.get_phase_count()]

	if _custodian.is_vulnerable():
		_requires.text = "CONTAINMENT OPEN  %.0f" % _custodian.get_vulnerable_remaining()
		_requires.modulate = Color(1.0, 0.86, 0.52)
	else:
		_requires.text = "SHIELDED: %s" % required_name
		_requires.modulate = tint

	# What the player is carrying, and whether it is the answer.
	var carried := RuleManager.get_activated_rules()
	if carried.is_empty():
		_carrying.text = "CARRYING: NOTHING"
		_carrying.modulate = Color(0.6, 0.35, 0.35)
	else:
		var name_of := Rule.name_of(carried[0] as Rule.Type)
		var right := carried.has(required)
		_carrying.text = "CARRYING: %s" % name_of
		_carrying.modulate = Color(0.55, 0.9, 0.6) if right else Color(0.62, 0.62, 0.7)

	# The bar is the phase, and the lighter overlay is the shield giving way.
	var width := _bar.size.x
	_bar_fill.size.x = width * _custodian.get_phase_fraction()
	_bar_fill.color = tint
	_break_fill.size.x = width * _custodian.get_break_progress()
	_break_fill.visible = not _custodian.is_vulnerable()


func _colour_of(rule: int) -> Color:
	var data := RuleManager.get_data(rule as Rule.Type) if rule >= 0 else null
	return data.tint if data != null else Color(0.62, 0.66, 0.78)


func _on_defeated() -> void:
	_root.visible = false

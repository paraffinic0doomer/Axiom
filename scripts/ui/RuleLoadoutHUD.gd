class_name RuleLoadoutHUD
extends CanvasLayer
## Persistent carried-rule loadout and combat readout.
##
## The HUD is presentation only. RuleManager owns progression; RuleSelector owns
## selection; RuleTargeting owns the attack. This node makes that contract legible
## without creating a second version of any gameplay state.

const RULES: Array[Rule.Type] = [
	Rule.Type.GRAVITY,
	Rule.Type.TIME,
	Rule.Type.FIRE,
	Rule.Type.FREEZE,
]
const SHORT_NAMES := ["GRAV", "TIME", "FIRE", "FREEZ"]

## The ship, deck by deck, and which logs were found on each.
##
## The archive used to print every recovered log end to end in one label, which
## meant that by the middle of the game it was a wall of text taller than the
## window with no way to scroll it. Rooms are the index the player already has —
## they remember *where* they read something long before they remember what it
## was called — so the panel opens on nine numbered decks and shows one deck at
## a time.
const ROOMS: Array[Dictionary] = [
	{"name": "CREW QUARTERS", "logs": [&"crew_quarters"]},
	{"name": "ENGINEERING", "logs": [&"engineering_gravity"]},
	{"name": "TEMPORAL RESEARCH", "logs": [&"temporal_research"]},
	{"name": "THERMAL LABORATORY", "logs": [&"thermal_lab_04"]},
	{"name": "CRYOGENIC CHAMBER", "logs": [&"cryo_terminal", &"security_fault"]},
	{"name": "AXIOM CONTAINMENT", "logs": [&"containment_notice"]},
	{"name": "CORE REACTOR", "logs": [&"reactor_status", &"security_directive"]},
	{"name": "COMMAND DECK", "logs": [&"mission_order"]},
	{"name": "CUSTODIAN CHAMBER", "logs": [&"custodian_notice", &"final_warning"]},
]

@onready var _root: Control = $Root
@onready var _slots: Array[Panel] = [$Root/Sidebar/Loadout/Gravity,
	$Root/Sidebar/Loadout/Time, $Root/Sidebar/Loadout/Fire, $Root/Sidebar/Loadout/Freeze]
@onready var _names: Array[Label] = [$Root/Sidebar/Loadout/Gravity/Name,
	$Root/Sidebar/Loadout/Time/Name, $Root/Sidebar/Loadout/Fire/Name,
	$Root/Sidebar/Loadout/Freeze/Name]
@onready var _keys: Array[Label] = [$Root/Sidebar/Loadout/Gravity/Key,
	$Root/Sidebar/Loadout/Time/Key, $Root/Sidebar/Loadout/Fire/Key,
	$Root/Sidebar/Loadout/Freeze/Key]
@onready var _status: Label = $Root/Sidebar/Status
@onready var _target: Label = $Root/Sidebar/Target
@onready var _info_button: Button = $Root/Sidebar/Info
@onready var _info_panel: Control = $Root/InfoPanel
@onready var _story: Label = $Root/InfoPanel/Window/Story
@onready var _decks: HBoxContainer = $Root/InfoPanel/Window/Decks
@onready var _deck_name: Label = $Root/InfoPanel/Window/DeckName
@onready var _close_button: Button = $Root/InfoPanel/Window/Close

var _player: Node = null
var _selector: RuleSelector = null
var _targeting: RuleTargeting = null
var _database: LogDatabase = null
var _deck: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_info_button.pressed.connect(toggle_info)
	_close_button.pressed.connect(toggle_info)
	_info_panel.visible = false
	$Root/Sidebar/Loadout.visible = false
	$Root/Sidebar/Edge.visible = false
	_status.visible = false
	_target.visible = false
	$Root/Sidebar.color = Color(0.0, 0.0, 0.0, 0.0)
	for index in _slots.size():
		_slots[index].mouse_filter = Control.MOUSE_FILTER_IGNORE
	_database = LogDatabase.load_default()
	_build_decks()
	_refresh()


func bind_player(player: Node) -> void:
	_player = player
	_selector = player.get_node_or_null(^"RuleSelector") as RuleSelector
	_targeting = player.get_node_or_null(^"RuleTargeting") as RuleTargeting
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not _info_panel.visible:
		return
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"open_logs"):
		toggle_info()
		get_viewport().set_input_as_handled()


func toggle_info() -> void:
	if _info_panel.visible:
		_info_panel.visible = false
		get_tree().paused = false
		return

	_show_deck(_deck)
	_info_panel.visible = true
	get_tree().paused = true


## One button per deck, built once. They are buttons rather than a keyboard list
## because the player reaches this panel with the mouse, from a button.
func _build_decks() -> void:
	for child in _decks.get_children():
		child.queue_free()

	for index in ROOMS.size():
		var button := Button.new()
		button.text = "%02d" % (index + 1)
		button.custom_minimum_size = Vector2(20, 13)
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.add_theme_font_size_override("font_size", 8)
		button.pressed.connect(_show_deck.bind(index))
		_decks.add_child(button)


## Shows one deck: its name, and whatever was recovered there.
func _show_deck(index: int) -> void:
	_deck = clampi(index, 0, ROOMS.size() - 1)
	var room: Dictionary = ROOMS[_deck]

	for child_index in _decks.get_child_count():
		var button := _decks.get_child(child_index) as Button
		if button != null:
			button.modulate = Color(0.42, 0.82, 1.0) if child_index == _deck 				else Color(0.55, 0.58, 0.66)

	_deck_name.text = "%02d  %s" % [_deck + 1, room["name"]]
	_story.text = _deck_text(room)


## What the player found on a deck, or an honest blank. Never a wall of text:
## no deck holds more than two logs, and each log is at most three sentences.
func _deck_text(room: Dictionary) -> String:
	if _database == null:
		return "NO ARCHIVE DATA"

	var found: Array[String] = []
	for id in room["logs"]:
		if not StoryState.has_discovered_log(id):
			continue
		var entry := _database.get_by_id(id)
		if entry != null and entry.is_valid():
			found.append("%s
%s" % [entry.title.to_upper(), entry.body])

	return "

".join(found) if not found.is_empty() else "NOTHING RECOVERED HERE"


func _refresh() -> void:
	var active := RuleManager.get_activated_rules()
	var selected := int(active[0]) if not active.is_empty() else -1

	for index in RULES.size():
		var rule := RULES[index]
		var acquired := RuleManager.is_acquired(rule)
		var tint := _colour_of(rule)
		_names[index].text = SHORT_NAMES[index]
		_keys[index].text = str(index + 1)
		_slots[index].modulate = Color.WHITE
		_slots[index].self_modulate = Color(1.0, 1.0, 1.0) if acquired else Color(0.34, 0.36, 0.43)
		_names[index].modulate = tint if acquired else Color(0.34, 0.36, 0.43)
		_keys[index].modulate = Color(0.75, 0.78, 0.86) if acquired else Color(0.28, 0.3, 0.36)
		_names[index].text = (">" if rule == selected else " ") + SHORT_NAMES[index]
		_keys[index].text = str(index + 1) if acquired else "-"

	if selected < 0:
		_status.text = "OFFLINE"
		_status.modulate = Color(0.82, 0.45, 0.45)
	else:
		var selected_type := selected as Rule.Type
		var verb := _targeting.describe() if _targeting != null else ""
		var cooldown := _targeting.get_cooldown_remaining() if _targeting != null else 0.0
		_status.text = "%s  /  %s%s" % [SHORT_NAMES[selected],
			verb if not verb.is_empty() else "READY", "  %.1fs" % cooldown if cooldown > 0.0 else ""]
		_status.modulate = _colour_of(selected_type)

	if _targeting == null or not _targeting.has_target():
		_target.text = "NONE"
		_target.modulate = Color(0.55, 0.58, 0.66)
	else:
		var target_node := _targeting.get_target()
		_target.text = target_node.name.to_upper()
		_target.modulate = Color(0.58, 0.84, 1.0) if _targeting.can_use() else Color(0.72, 0.65, 0.45)


func _colour_of(rule: Rule.Type) -> Color:
	var data := RuleManager.get_data(rule)
	return data.tint if data != null else Color(0.72, 0.76, 0.86)

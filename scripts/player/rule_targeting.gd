class_name RuleTargeting
extends Node2D
## Aims the rule Major X is carrying, and fires it.
##
## This is how the player *does* anything. Before it, the four rules were worn as
## invisible auras that acted on whatever wandered close, which meant the player
## had no attack they could see, no way to use Gravity, Time or Fire at all, and
## Chasers that caught fire and died without a button ever being pressed. The
## rules were happening *to* the game rather than being used by anyone.
##
##     1 2 3 4   choose the rule
##     Q         use it on what is highlighted
##
## One press, one target, one visible consequence:
##
##     GRAVITY   the object goes weightless and lifts — then push it anywhere
##     TIME      the object slows to a crawl
##     FIRE      the object catches light
##     FREEZE    the object is held where it is
##
## Everything it touches goes through components those objects already have, so
## this file still knows nothing about crates or enemies: it finds a
## [RuleReceiver], a [Burnable] or a [Freezeable] and talks to that.

signal target_changed(target: Node)
signal rule_applied(rule: Rule.Type, target: Node)
## The press did nothing, and why.
signal rule_refused(reason: StringName)

## Groups searched for something to aim at. Anything else is scenery.
@export var target_groups: Array[StringName] = [&"prop", &"enemy", &"boss"]

## How far Major X can reach, in pixels.
@export var reach: float = 88.0
## Vertical half-height of the reachable band, so something on another deck is
## not stolen by being closer as the crow flies.
@export var reach_height: float = 60.0
## Where the reach is measured from, relative to the player's origin. Their
## origin is at their feet, and a band centred there cannot see an object they
## have just lifted with Gravity — which made the rule feel broken the moment it
## worked.
@export var reach_origin: Vector2 = Vector2(0, -22)
## Targets behind him cost this much extra distance, so facing breaks a tie
## without making turning round fatal.
@export var behind_penalty: float = 28.0

@export_group("Effect")
## How long an aimed Gravity or Time effect holds.
@export var effect_seconds: float = 3.5
## Seconds between uses. Short: this is the player's verb, not an ultimate.
@export var use_cooldown: float = 0.3

@export_group("Presentation")
@export var reticle_scene: PackedScene
@export var use_effect: PackedScene
@export var shake_on_use: float = 0.18

var _target: Node = null
var _reticle: Node2D = null
var _player: Node2D = null
var _cooldown_left: float = 0.0


func _ready() -> void:
	_player = get_parent() as Node2D
	if reticle_scene != null:
		_reticle = reticle_scene.instantiate() as Node2D
		add_child(_reticle)
		_reticle.top_level = true
		_reticle.visible = false


func _process(delta: float) -> void:
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)

	var found := _find_target()
	if found != _target:
		_target = found
		target_changed.emit(_target)

	_update_reticle()


func _unhandled_input(event: InputEvent) -> void:
	if not (event.is_action_pressed(&"use_rule") or event.is_action_pressed(&"attack")):
		return
	if _player != null and _player.has_method(&"is_control_enabled") \
			and not _player.is_control_enabled():
		return

	use()
	get_viewport().set_input_as_handled()


# --- queries --------------------------------------------------------------------

func get_target() -> Node:
	return _target if is_instance_valid(_target) else null


func has_target() -> bool:
	return _target != null and is_instance_valid(_target)


## The rule that would be used: whichever one is switched on.
func get_active_rule() -> int:
	var active := RuleManager.get_activated_rules()
	return active[0] if not active.is_empty() else -1


func get_cooldown_remaining() -> float:
	return _cooldown_left


func can_use() -> bool:
	return get_active_rule() >= 0 and has_target() and _cooldown_left <= 0.0


## What the current rule would do to the current target, in a word.
func describe() -> String:
	match get_active_rule():
		Rule.Type.GRAVITY:
			return "LIFT"
		Rule.Type.TIME:
			return "SLOW"
		Rule.Type.FIRE:
			return "BURN"
		Rule.Type.FREEZE:
			return "HOLD"
		_:
			return ""


# --- the verb ---------------------------------------------------------------------

## Applies the carried rule to the highlighted target. Separated from the input
## handler so a script or a test can drive it without faking a key press.
func use() -> bool:
	var rule := get_active_rule()
	if rule < 0:
		rule_refused.emit(&"no_rule")
		return false

	if not has_target():
		rule_refused.emit(&"no_target")
		return false

	if _cooldown_left > 0.0:
		rule_refused.emit(&"cooldown")
		return false

	if not _apply(rule as Rule.Type, _target):
		rule_refused.emit(&"refused")
		return false
	if _target.has_method(&"receive_rule_attack"):
		_target.call(&"receive_rule_attack", rule as Rule.Type, _player)

	_cooldown_left = use_cooldown
	_present(rule as Rule.Type, _target)
	rule_applied.emit(rule, _target)
	DebugLog.info("rules", "%s -> %s" % [Rule.name_of(rule as Rule.Type), _target.name])
	return true


## One rule, one object. Each goes through the component that already models it,
## so nothing here duplicates a duration or a state machine.
func _apply(rule: Rule.Type, target: Node) -> bool:
	match rule:
		Rule.Type.FIRE:
			var burnable := _component(target, &"Burnable") as Burnable
			if burnable == null:
				return false
			if not burnable.ignite(_player, 0):
				return false
			# Fire is also a rule-membership attack. The Custodian uses that
			# membership to recognise that its shield has been challenged.
			return RuleEffect.apply_to(target, Rule.Type.FIRE, effect_seconds) != null

		Rule.Type.FREEZE:
			var freezeable := _component(target, &"Freezeable") as Freezeable
			if freezeable == null:
				return false
			if not freezeable.freeze(-1.0, _player):
				return false
			FreezeSystem.start_cooldown()
			return true

		Rule.Type.GRAVITY:
			if RuleEffect.apply_to(target, Rule.Type.GRAVITY, effect_seconds) == null:
				return false
			# A visible shove upward, so "weightless" reads as something that
			# happened rather than as something that stopped happening.
			_nudge(target, Vector2(0.0, -170.0))
			return true

		Rule.Type.TIME:
			return RuleEffect.apply_to(target, Rule.Type.TIME, effect_seconds) != null

		_:
			return false


func _nudge(target: Node, impulse: Vector2) -> void:
	if target.has_method(&"apply_central_impulse"):
		if target.get(&"sleeping") != null:
			target.set(&"sleeping", false)
		target.call(&"apply_central_impulse", impulse)
	elif target.get(&"velocity") != null:
		target.set(&"velocity", (target.get(&"velocity") as Vector2) + impulse)


func _present(rule: Rule.Type, target: Node) -> void:
	var body := target as Node2D
	var room := get_parent().get_parent() if get_parent() != null else null

	if use_effect != null and body != null and room != null:
		var effect := use_effect.instantiate() as Node2D
		room.add_child(effect)
		effect.global_position = body.global_position
		if effect.has_method(&"set_tint"):
			var data := RuleManager.get_data(rule)
			effect.call(&"set_tint", data.tint if data != null else Color.WHITE)

	if shake_on_use > 0.0:
		var camera := get_viewport().get_camera_2d()
		if camera != null and camera.has_method(&"shake"):
			camera.shake(shake_on_use)


# --- targeting ----------------------------------------------------------------------

## Nearest thing in reach the carried rule could act on, facing-biased.
##
## Filtered by what the rule can actually do, so aiming Fire at something that
## cannot burn does not steal the highlight from the crate behind it.
func _find_target() -> Node:
	if _player == null:
		return null

	var rule := get_active_rule()
	if rule < 0:
		return null

	var origin := _player.global_position + reach_origin
	var facing := 1
	if _player.get(&"facing") != null:
		facing = int(_player.get(&"facing"))

	var best: Node = null
	var best_score := INF

	for group in target_groups:
		for node in get_tree().get_nodes_in_group(group):
			var body := node as Node2D
			if body == null or body == _player or not is_instance_valid(body):
				continue
			if not _can_affect(rule as Rule.Type, body):
				continue

			var offset := body.global_position - origin
			if absf(offset.y) > reach_height or absf(offset.x) > reach:
				continue

			var score := offset.length()
			if score > reach:
				continue
			if not is_zero_approx(signf(offset.x)) and signf(offset.x) != float(facing):
				score += behind_penalty

			if score < best_score:
				best_score = score
				best = body

	return best


func _can_affect(rule: Rule.Type, target: Node) -> bool:
	match rule:
		Rule.Type.FIRE:
			var burnable := _component(target, &"Burnable") as Burnable
			return burnable != null and burnable.can_ignite()
		Rule.Type.FREEZE:
			var freezeable := _component(target, &"Freezeable") as Freezeable
			return freezeable != null and freezeable.can_be_frozen()
		_:
			# Gravity and Time act on anything that can hear a rule at all.
			return RuleReceiver.find_on(target) != null \
				or target.get(&"velocity") != null \
				or target.get(&"linear_velocity") != null


func _update_reticle() -> void:
	if _reticle == null:
		return

	var showing := has_target() and get_active_rule() >= 0
	_reticle.visible = showing
	if not showing:
		return

	# Coloured by the rule, so the player can see what pressing Q will do without
	# reading anything. Dimmed while it is still cooling down.
	if _reticle.has_method(&"set_rule_color"):
		var data := RuleManager.get_data(get_active_rule() as Rule.Type)
		var tint: Color = data.tint if data != null else Color.WHITE
		if _cooldown_left > 0.0:
			tint = tint.darkened(0.55)
		_reticle.call(&"set_rule_color", tint)

	# Snapped: at 320x180 a reticle on a fractional pixel shimmers against the
	# sprite it is framing.
	_reticle.global_position = (_target as Node2D).global_position.round()


func _component(target: Node, type_name: StringName) -> Node:
	for child in target.get_children():
		if child.get_script() != null and child.get_script().get_global_name() == type_name:
			return child
	return null

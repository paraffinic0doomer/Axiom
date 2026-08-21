class_name RuleReceiver
extends Node
## The component through which anything reacts to a rule.
##
## This is the whole reason no rule contains `if body is Crate`. A rule finds a
## receiver on whatever entered its field, pushes values into it and forgets what
## it was talking to. The object on the other side decides what those values
## mean — a crate by letting the physics happen to it, a canister by priming, a
## future enemy by dying. Add one as a child and the object is rule-aware:
##
##     var receiver := RuleReceiver.ensure_on(some_body)
##
## Two layers, deliberately separate:
##
## **Membership** — [method apply_rule] records that a rule is acting, fires
## [signal rule_applied] and is idempotent. This is what game objects listen to.
##
## **Modifiers** — [method set_modifier] is a per-source channel. Overlapping
## fields of the same type each push their own value and the receiver combines
## them, so two Time cores do not fight over one variable and neither one
## clobbers the other's value on the way out. Removing a source removes exactly
## its contribution.
##
## Modifiers are *published state*, not commands. The receiver applies what it
## can generically to a physics host (time dilation, freezing) and leaves the
## rest to be read: gravity is applied by the field's own physics-space override
## for rigid bodies, and read from here by hosts that integrate their own motion.

signal rule_applied(rule: Rule.Type, source: Node)
signal rule_removed(rule: Rule.Type, source: Node)
## Emitted after any modifier channel is recomputed. Presentation (frost, heat
## haze, distortion) hangs off this rather than polling.
signal modifiers_changed()
signal thermal_changed(previous: Thermal, current: Thermal)

## Combination channels. Floats multiply, bools OR, everything else is last-wins.
const CH_GRAVITY_SCALE := &"gravity_scale"
const CH_GRAVITY_DIRECTION := &"gravity_direction"
const CH_TIME_SCALE := &"time_scale"
const CH_FROZEN := &"frozen"

enum Thermal {
	NORMAL,
	BURNING,  ## Inside a Fire field.
	FROZEN,   ## Inside a Freeze field. Wins over BURNING while both apply.
}

## Rules listed here pass straight through this object. Data-driven immunity —
## the rule never learns it was ignored, which is what lets a fireproof crate
## exist without a fireproof-crate class.
@export var immune_to: Array[Rule.Type] = []

## When false the receiver still records rules and publishes modifiers but never
## writes to its host. Set it on anything that wants to interpret rules entirely
## on its own.
@export var drive_host_physics: bool = true

## Combined values, recomputed whenever a source is added or removed. Read these;
## do not assign them.
var gravity_scale: float = 1.0
var gravity_direction: Vector2 = Vector2.DOWN
var time_scale: float = 1.0
var thermal: Thermal = Thermal.NORMAL

## Rule.Type -> source Node (may be null).
var _active_rules: Dictionary = {}
## channel -> { source_or_null: value }
var _modifiers: Dictionary = {}

var _host: Node = null
var _host_base_gravity_scale: float = 1.0
var _host_base_freeze: bool = false
var _host_physics_captured: bool = false


func _ready() -> void:
	_host = get_parent()
	_capture_host_baseline()


## The receiver on [param node], or null. Rules use this: no receiver means the
## object is not rule-aware, which is a valid answer and not an error.
static func find_on(node: Node) -> RuleReceiver:
	if node == null:
		return null
	for child in node.get_children():
		if child is RuleReceiver:
			return child
	return null


## The receiver on [param node], created if it does not have one. For objects
## that are rule-aware by definition and should not depend on every scene file
## remembering to add the child.
##
## **Call this from the host itself, or from a child's `_process` — never from a
## child's `_ready`.** A node is closed to `add_child` while its children are
## being readied, so a sibling that asks this early gets an orphan that then
## silently disagrees with the real receiver the host makes a moment later. A host
## adding to itself in its own `_ready` is fine, and is how every prop and enemy
## in the game gets one; components resolve theirs lazily on first use instead.
static func ensure_on(node: Node) -> RuleReceiver:
	var existing := find_on(node)
	if existing != null:
		return existing

	var receiver := RuleReceiver.new()
	receiver.name = "RuleReceiver"
	node.add_child(receiver)
	return receiver


func get_host() -> Node:
	return _host if _host != null else get_parent()


# --- membership --------------------------------------------------------------

func is_immune(rule: Rule.Type) -> bool:
	return rule in immune_to


## Records [param rule] as acting on this object. Re-applying refreshes the
## source rather than stacking, so a field re-entered is idempotent. Returns
## false when the rule was already active or is not accepted.
func apply_rule(rule: Rule.Type, source: Node = null) -> bool:
	if is_immune(rule):
		return false

	var already_active := _active_rules.has(rule)
	_active_rules[rule] = source
	if already_active:
		return false

	# Membership feeds the thermal state, so a recompute has to follow it just as
	# it follows a modifier change.
	_recompute()
	rule_applied.emit(rule, source)
	DebugLog.debug("rules", "%s +%s" % [_host_name(), Rule.name_of(rule)])
	return true


func remove_rule(rule: Rule.Type) -> bool:
	if not _active_rules.has(rule):
		return false

	var source: Node = _active_rules[rule]
	_active_rules.erase(rule)
	_recompute()
	rule_removed.emit(rule, source)
	DebugLog.debug("rules", "%s -%s" % [_host_name(), Rule.name_of(rule)])
	return true


func clear_rules() -> void:
	for rule in _active_rules.keys():
		remove_rule(rule)


func has_rule(rule: Rule.Type) -> bool:
	return _active_rules.has(rule)


func get_rule_source(rule: Rule.Type) -> Node:
	return _active_rules.get(rule)


func get_active_rules() -> Array:
	return _active_rules.keys()


# --- modifiers ---------------------------------------------------------------

## Pushes [param source]'s contribution to [param channel]. One entry per source
## per channel; pushing again replaces that source's value only.
func set_modifier(channel: StringName, source: Node, value: Variant) -> void:
	var by_source: Dictionary = _modifiers.get(channel, {})
	by_source[source] = value
	_modifiers[channel] = by_source
	_recompute()


func clear_modifier(channel: StringName, source: Node) -> void:
	if not _modifiers.has(channel):
		return
	var by_source: Dictionary = _modifiers[channel]
	if not by_source.erase(source):
		return
	if by_source.is_empty():
		_modifiers.erase(channel)
	_recompute()


## Drops every contribution from [param source] across all channels. What a rule
## calls when it stops acting, so it never has to remember which channels it
## touched.
func clear_source(source: Node) -> void:
	var touched := false
	for channel in _modifiers.keys():
		var by_source: Dictionary = _modifiers[channel]
		if by_source.erase(source):
			touched = true
			if by_source.is_empty():
				_modifiers.erase(channel)
	if touched:
		_recompute()


func clear_all() -> void:
	clear_rules()
	if _modifiers.is_empty():
		return
	_modifiers.clear()
	_recompute()


func get_modifier_sources(channel: StringName) -> Array:
	return (_modifiers.get(channel, {}) as Dictionary).keys()


## Signed vertical gravity, for hosts that integrate their own motion.
##
## [member gravity_scale] is a magnitude and [member gravity_direction] is where
## it points, which is the right shape for the physics server — but a
## `CharacterBody2D` in a side-view game adds a single number to `velocity.y`, and
## reading only the magnitude means an inverted field makes the player and the
## enemies fall *harder* instead of rising. Combining them here rather than at
## each call site means there is one answer and every body agrees with it.
##
## Positive pulls down, negative pulls up, zero is weightless.
func get_gravity_pull() -> float:
	return gravity_scale * gravity_direction.y


## The seam every rule-aware process runs on.
##
## A burn, a fuse, a cooldown or a damage-over-time effect calls this instead of
## using `delta` directly, and gets all three rule interactions for free: slowed
## inside a Time field, stopped inside a Freeze field, and untouched otherwise.
## That is why none of Fire, Time or Freeze contains a line about the others.
func scaled_delta(delta: float) -> float:
	if thermal == Thermal.FROZEN:
		return 0.0
	return delta * time_scale


func is_frozen() -> bool:
	return thermal == Thermal.FROZEN


func is_burning() -> bool:
	return thermal == Thermal.BURNING


func _recompute() -> void:
	var previous_thermal := thermal
	var previous_time := time_scale

	gravity_scale = _product(CH_GRAVITY_SCALE)
	gravity_direction = _last(CH_GRAVITY_DIRECTION, Vector2.DOWN)
	time_scale = maxf(_product(CH_TIME_SCALE), 0.0)

	# Freeze wins over fire: something encased in ice is not also on fire, and
	# the tie has to break the same way every time or a prop sitting in both
	# fields flickers with source order.
	#
	# Either route counts. A field publishes the frozen channel and a Freezeable
	# publishes both that and the rule itself, so anything holding this object
	# still — a rule area, a targeted freeze, a script applying the rule by hand —
	# produces exactly one meaning of "frozen" for everything downstream.
	if _any(CH_FROZEN) or has_rule(Rule.Type.FREEZE):
		thermal = Thermal.FROZEN
	elif has_rule(Rule.Type.FIRE):
		thermal = Thermal.BURNING
	else:
		thermal = Thermal.NORMAL

	if drive_host_physics:
		_drive_host(previous_time)

	if thermal != previous_thermal:
		thermal_changed.emit(previous_thermal, thermal)
	modifiers_changed.emit()


## Applies what can be applied generically. Duck-typed on properties rather than
## on class: a host either has `gravity_scale` or it does not, and this component
## must never learn the name of a game object.
##
## Gravity is deliberately *not* applied here. A gravity field overrides physics
## space directly, which the physics server already applies to every rigid body
## inside it; multiplying `gravity_scale` as well would double the effect. Hosts
## that integrate their own motion read [member gravity_scale] instead.
func _drive_host(previous_time_scale: float) -> void:
	var host := get_host()
	if host == null or not _host_physics_captured:
		return

	# Woken first, and this is not a nicety.
	#
	# A rigid body at rest falls asleep, and a sleeping body does not notice that
	# the gravity in the area around it has changed. Without this, a gravity field
	# switching on over crates resting on the floor does nothing at all, and —
	# worse — a crate held weightless goes to sleep in mid-air and stays there
	# after the field is gone. Any rule that reaches this object may have changed
	# how it should be moving, so it is woken to find out.
	if host.get(&"sleeping") != null:
		host.set(&"sleeping", false)

	# Time dilation, done properly for a body under constant acceleration:
	# velocity scales with s, acceleration with s squared.
	if host.get(&"gravity_scale") != null:
		host.set(&"gravity_scale", _host_base_gravity_scale * time_scale * time_scale)

	if not is_equal_approx(time_scale, previous_time_scale) and previous_time_scale > 0.0:
		var ratio := time_scale / previous_time_scale
		if host.get(&"linear_velocity") != null:
			host.set(&"linear_velocity", (host.get(&"linear_velocity") as Vector2) * ratio)
		if host.get(&"angular_velocity") != null:
			host.set(&"angular_velocity", float(host.get(&"angular_velocity")) * ratio)

	# Deferred, not direct: a body entering a field is detected during the
	# physics query flush, and the physics server refuses a body-mode change
	# there. Every other property here is safe to write immediately.
	#
	# Kinematic rather than the default static freeze mode: freezing a body to
	# static changes its body mode, and the area it is standing in reports that
	# as the body leaving — which would unbind the very rule that froze it.
	if host.get(&"freeze") != null:
		if host.get(&"freeze_mode") != null:
			host.set_deferred(&"freeze_mode", RigidBody2D.FREEZE_MODE_KINEMATIC)
		host.set_deferred(&"freeze", _host_base_freeze or thermal == Thermal.FROZEN)


func _capture_host_baseline() -> void:
	var host := get_host()
	if host == null:
		return
	if host.get(&"gravity_scale") != null:
		_host_base_gravity_scale = float(host.get(&"gravity_scale"))
	if host.get(&"freeze") != null:
		_host_base_freeze = bool(host.get(&"freeze"))
	_host_physics_captured = true


func _product(channel: StringName) -> float:
	var total := 1.0
	for value in (_modifiers.get(channel, {}) as Dictionary).values():
		total *= float(value)
	return total


func _any(channel: StringName) -> bool:
	for value in (_modifiers.get(channel, {}) as Dictionary).values():
		if bool(value):
			return true
	return false


func _last(channel: StringName, default_value: Variant) -> Variant:
	var values: Array = (_modifiers.get(channel, {}) as Dictionary).values()
	return values.back() if not values.is_empty() else default_value


func _host_name() -> String:
	var host := get_host()
	return host.name if host != null else "<orphan>"

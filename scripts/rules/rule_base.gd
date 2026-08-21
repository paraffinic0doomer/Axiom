@tool
class_name RuleBase
extends Area2D
## Common behaviour for every AXIOM rule. One law, projected over a region.
##
## A rule is an **area of changed physics**, not a status effect on a list of
## targets. That framing is what makes the four rules one system: Gravity re-aims
## it, Time rescales it, Fire and Freeze change what matter does inside it. The
## shared machinery — activation, registration, finding receivers, duration and
## cooldown — lives here; a subclass supplies only what its law *means*:
##
##     _on_receiver_bound(receiver)     what happens to something entering
##     _on_receiver_unbound(receiver)   how to leave it exactly as it was
##     _rule_process(delta)             continuous effects, if any
##     _on_activated / _on_deactivated  field-wide setup and teardown
##
## A subclass never sees the object it is acting on — only its [RuleReceiver].
## No rule anywhere in this codebase names a game object type.
##
## The same node serves both carriers of a rule. A core sitting in a room is a
## field that is simply on; the player's AXIOM core is a field with
## [member require_acquired] set, so it exists from the start and only projects
## once the rule has been acquired and switched on in [RuleManager].
##
## Registration is with RuleManager's *influence* layer: while active, this node
## is a live source of its type. That is the layer a future authoritative server
## reads to answer "what laws are in force here" without walking the scene.

## Seconds between sweeps for bodies inside the field that are not bound yet.
## See [method _physics_process].
const SWEEP_INTERVAL := 0.25

signal activated()
signal deactivated()
signal receiver_bound(receiver: RuleReceiver)
signal receiver_unbound(receiver: RuleReceiver)

## Everything authored about this rule. Required — a rule with no data has no
## identity, and guessing one would hide the misconfiguration.
@export var data: RuleData:
	set(value):
		data = value
		_apply_radius()
		update_configuration_warnings()

## Switch on as soon as the node is ready. Off for the player's mounted fields,
## which wait for RuleManager; on for artifacts that are simply always running.
@export var active_on_ready: bool = false

## Gate activation on the player having acquired *and* activated this rule.
## While set, the field follows RuleManager and ignores direct calls that the
## availability state does not permit.
@export var require_acquired: bool = false

## Overrides [member RuleData.radius] for this instance. Zero uses the data.
@export var radius_override: float = 0.0:
	set(value):
		radius_override = maxf(value, 0.0)
		_apply_radius()

## Bodies whose receiver should be skipped — by default the body this field is
## mounted on, so the player's own Time core does not slow the player.
@export var affect_owner: bool = false

@onready var _collision: CollisionShape2D = $CollisionShape2D

var _active: bool = false
## Seconds since the last sweep for bodies that are inside but not yet bound.
var _sweep_timer: float = 0.0
var _elapsed: float = 0.0
var _cooldown_left: float = 0.0
## RuleReceiver -> true, for the receivers currently inside and bound.
var _receivers: Dictionary = {}


func _ready() -> void:
	_apply_radius()
	if Engine.is_editor_hint():
		return

	# A field detects; it is never itself collidable. Layers are set in code
	# rather than per-scene so every rule in the game is guaranteed on-convention.
	collision_layer = 32  # rule_field
	collision_mask = 2 | 4 | 16  # player | enemies | props
	monitorable = false
	monitoring = false

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	if data == null:
		DebugLog.error("rules", "%s has no RuleData" % name)
		return

	if data.type != _expected_type():
		DebugLog.warn("rules", "%s is %s data on a %s node" % [
			name, Rule.name_of(data.type), Rule.name_of(_expected_type())
		])

	if require_acquired:
		RuleManager.rule_activated.connect(_on_manager_activation_changed.bind(true))
		RuleManager.rule_deactivated.connect(_on_manager_activation_changed.bind(false))
		if RuleManager.is_activated(get_type()):
			activate()
	elif active_on_ready:
		activate()


func _exit_tree() -> void:
	if _active:
		deactivate()


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	if _cooldown_left > 0.0:
		_cooldown_left = maxf(_cooldown_left - delta, 0.0)

	if not _active:
		return

	# The field keeps looking, rather than trusting the crossing it was told about.
	#
	# `body_entered` fires once, and if the body was not ready to be bound at that
	# instant it is never offered again: a room arrives in a single frame, and a
	# prop's rule receiver is created during that frame, so a field placed in the
	# level can be handed a body a moment before the body can answer for itself.
	# One missed event would leave a level-placed field affecting nothing at all,
	# for the whole scene, with no error anywhere. Sweeping is cheap — a handful of
	# overlapping bodies, four times a second — and it makes the binding
	# self-correcting instead of dependent on frame order.
	_sweep_timer -= delta
	if _sweep_timer <= 0.0:
		_sweep_timer = SWEEP_INTERVAL
		_bind_overlapping()

	_elapsed += delta
	_rule_process(delta)

	var duration := data.duration if data != null else 0.0
	if duration > 0.0 and _elapsed >= duration:
		deactivate()


# --- public API --------------------------------------------------------------

func get_type() -> Rule.Type:
	return data.type if data != null else _expected_type()


func is_active() -> bool:
	return _active


func is_on_cooldown() -> bool:
	return _cooldown_left > 0.0


## Starts projecting. Returns false when the field is not permitted to run —
## no data, still cooling down, or the rule is not activated in RuleManager while
## [member require_acquired] is set.
func activate() -> bool:
	if _active:
		return false
	if data == null:
		DebugLog.error("rules", "%s cannot activate without RuleData" % name)
		return false
	if _cooldown_left > 0.0:
		return false
	if require_acquired and not RuleManager.is_activated(get_type()):
		return false

	_active = true
	_elapsed = 0.0
	_sweep_timer = 0.0
	monitoring = true
	RuleManager.register_rule(get_type(), self)
	_on_activated()

	# Anything already standing in the field when it switches on must be caught;
	# body_entered only fires on the crossing.
	_bind_overlapping.call_deferred()

	DebugLog.debug("rules", "%s field on" % Rule.name_of(get_type()))
	activated.emit()
	return true


func deactivate() -> bool:
	if not _active:
		return false

	_active = false
	monitoring = false

	for receiver in _receivers.keys():
		_unbind(receiver)
	_receivers.clear()

	_on_deactivated()
	RuleManager.unregister_rule(get_type(), self)

	if data != null and data.cooldown > 0.0:
		_cooldown_left = data.cooldown

	DebugLog.debug("rules", "%s field off" % Rule.name_of(get_type()))
	deactivated.emit()
	return true


func set_active(active: bool) -> bool:
	return activate() if active else deactivate()


func toggle() -> bool:
	return set_active(not _active)


func get_radius() -> float:
	if radius_override > 0.0:
		return radius_override
	return data.radius if data != null else 48.0


## Receivers currently inside the field.
func get_receivers() -> Array:
	return _receivers.keys()


## Reads a tuning value from the data, falling back to the rule's default.
func get_parameter(key: StringName, default_value: Variant) -> Variant:
	if data == null:
		return default_value
	return data.get_parameter(key, default_value)


# --- subclass hooks ----------------------------------------------------------

## The type this subclass implements. Used to validate the data assigned to it.
func _expected_type() -> Rule.Type:
	return Rule.Type.GRAVITY


## Whether entering the field counts as being under the rule straight away.
## Override to false for a rule that ramps up; it then applies the rule itself
## from [method _rule_process] when its own condition is met.
func _binds_immediately() -> bool:
	return true


## Something rule-aware entered the field. Push modifiers here.
func _on_receiver_bound(_receiver: RuleReceiver) -> void:
	pass


## It left, or the field switched off. Undo exactly what was pushed —
## [method RuleReceiver.clear_source] has already removed this field's modifier
## contributions, so this hook is only for anything beyond them.
func _on_receiver_unbound(_receiver: RuleReceiver) -> void:
	pass


func _on_activated() -> void:
	pass


func _on_deactivated() -> void:
	pass


## Continuous effect, only called while active.
func _rule_process(_delta: float) -> void:
	pass


# --- internals ---------------------------------------------------------------

func _on_body_entered(body: Node2D) -> void:
	if not _active:
		return
	if not affect_owner and _is_owner_body(body):
		return

	var receiver := RuleReceiver.find_on(body)
	if receiver == null or receiver.is_immune(get_type()):
		return
	if _receivers.has(receiver):
		return

	_receivers[receiver] = true
	_on_receiver_bound(receiver)
	# Membership is what game objects react to, so it must not be granted and
	# then withdrawn: a canister that primes on contact cannot be un-primed by
	# a rule that only meant to start a timer.
	if _binds_immediately():
		receiver.apply_rule(get_type(), self)
	receiver_bound.emit(receiver)


func _on_body_exited(body: Node2D) -> void:
	var receiver := RuleReceiver.find_on(body)
	if receiver == null or not _receivers.has(receiver):
		return

	_receivers.erase(receiver)
	_unbind(receiver)


func _unbind(receiver: RuleReceiver) -> void:
	if not is_instance_valid(receiver):
		return
	# Modifiers come off first: the object should already be back to normal by
	# the time anything reacts to losing the rule.
	receiver.clear_source(self)
	receiver.remove_rule(get_type())
	_on_receiver_unbound(receiver)
	receiver_unbound.emit(receiver)


func _bind_overlapping() -> void:
	if not _active:
		return
	for body in get_overlapping_bodies():
		_on_body_entered(body)


## True for the body this field is mounted under, found by walking up the tree.
## The field is a child of the carrier, so this is a parentage question, not a
## type question.
func _is_owner_body(body: Node2D) -> bool:
	var node: Node = get_parent()
	while node != null:
		if node == body:
			return true
		node = node.get_parent()
	return false


func _on_manager_activation_changed(type: Rule.Type, activating: bool) -> void:
	if type != get_type():
		return
	set_active(activating)


func _apply_radius() -> void:
	var collision := get_node_or_null(^"CollisionShape2D") as CollisionShape2D
	if collision == null:
		return
	# Marked resource_local_to_scene in the scene file; created here when a rule
	# node is added by hand so every instance still owns its own shape.
	var shape := collision.shape as CircleShape2D
	if shape == null:
		shape = CircleShape2D.new()
		collision.shape = shape
	shape.radius = get_radius()


func _get_configuration_warnings() -> PackedStringArray:
	if data == null:
		return PackedStringArray(["No RuleData assigned — this field cannot activate."])
	if data.type != _expected_type():
		return PackedStringArray(["Data is %s but this node implements %s." % [
			Rule.name_of(data.type), Rule.name_of(_expected_type())
		]])
	return PackedStringArray()

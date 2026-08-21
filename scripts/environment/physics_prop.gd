class_name PhysicsProp
extends RigidBody2D
## Base for dynamic environment props — anything with mass that the world can
## shove around. Crate uses it directly; ExplosiveCanister extends it.
##
## Two jobs, both about being a good citizen of the collision convention and of
## the rules system:
##
## 1. It sits on the `props` layer and collides with `world`, `player`,
##    `enemies` and other `props`, and masks `rule_field` so a gravity field can
##    reach it. Set in the scene files, asserted by the tests.
## 2. It is a **rule receiver**. Rules act on the player, enemies and the
##    environment alike, so props need one uniform surface for a rule to act
##    through — otherwise every rule would need to know about every prop type.
##
## That surface is a [RuleReceiver], created here rather than required in each
## prop scene: a prop is rule-aware by definition and a scene file that forgot
## the child would fail silently and confusingly. The methods below forward to
## it, so `prop.apply_rule(...)` and `receiver.apply_rule(...)` are the same
## call and there is one implementation behind both.

## Emitted when a rule starts or stops acting on this prop. Presentation
## (scorch marks, frost, distortion) listens here rather than being driven from
## inside the prop.
signal rule_applied(rule: Rule.Type, source: Node)
signal rule_removed(rule: Rule.Type, source: Node)

var _receiver: RuleReceiver


func _ready() -> void:
	add_to_group(&"interactable")
	_receiver = RuleReceiver.ensure_on(self)
	_receiver.rule_applied.connect(_forward_applied)
	_receiver.rule_removed.connect(_forward_removed)


## The component rules act through. Exposed so a subclass can listen for the
## modifier channels — thermal state, time scale — that the forwarded signals
## do not carry.
func get_rule_receiver() -> RuleReceiver:
	return _receiver


## Records [param rule] as acting on this prop. Re-applying an already-active
## rule refreshes its source rather than stacking, so a field re-entering range
## is idempotent.
func apply_rule(rule: Rule.Type, source: Node = null) -> void:
	_receiver.apply_rule(rule, source)


func remove_rule(rule: Rule.Type) -> void:
	_receiver.remove_rule(rule)


func clear_rules() -> void:
	_receiver.clear_all()


func has_rule(rule: Rule.Type) -> bool:
	return _receiver.has_rule(rule)


func get_rule_source(rule: Rule.Type) -> Node:
	return _receiver.get_rule_source(rule)


func interact(interactor: Node = null) -> void:
	if interactor == null or not interactor is Node2D:
		return
	var direction := signf(global_position.x - (interactor as Node2D).global_position.x)
	if is_zero_approx(direction):
		direction = 1.0
	wake_up()
	apply_central_impulse(Vector2(direction * 180.0, -55.0))
	DebugLog.debug("prop", "%s pushed by %s" % [name, interactor.name])


func get_prompt_text() -> String:
	return "PUSH / USE RULE"


func wake_up() -> void:
	if sleeping:
		sleeping = false


func get_active_rules() -> Array:
	return _receiver.get_active_rules()


func _forward_applied(rule: Rule.Type, source: Node) -> void:
	_on_rule_applied(rule, source)
	rule_applied.emit(rule, source)


func _forward_removed(rule: Rule.Type, source: Node) -> void:
	_on_rule_removed(rule, source)
	rule_removed.emit(rule, source)


## Moves the prop, cancelling its motion by default.
##
## Assigning [member Node2D.global_position] on a RigidBody2D does not reliably
## move it — the physics server owns the transform and overwrites the write on
## the next step. Level scripting, respawns and room transitions all need a
## teleport that actually lands, so it goes through the server directly.
func teleport(to: Vector2, reset_velocity: bool = true) -> void:
	PhysicsServer2D.body_set_state(
		get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(rotation, to))
	if reset_velocity:
		PhysicsServer2D.body_set_state(
			get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)
		PhysicsServer2D.body_set_state(
			get_rid(), PhysicsServer2D.BODY_STATE_ANGULAR_VELOCITY, 0.0)


## Override points for subclasses. Deliberately empty — the base prop has no
## opinion about what any rule means.
func _on_rule_applied(_rule: Rule.Type, _source: Node) -> void:
	pass


func _on_rule_removed(_rule: Rule.Type, _source: Node) -> void:
	pass

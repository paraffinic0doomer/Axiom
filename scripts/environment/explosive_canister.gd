class_name ExplosiveCanister
extends PhysicsProp
## A canister that explodes when it burns.
##
## It owns no fire logic of its own. The fuse *is* the burn: a [Burnable] child
## handles catching light and counting down, and this script listens to it —
##
##     fire contact -> ignition -> fuse (burning) -> warning -> explosion
##
## — which means the canister inherits everything the fire system already knows.
## A Time field slows the fuse. A Freeze holds it exactly where it is and lets it
## resume on thaw — light it, hold it, walk away, let go. Gravity lets a lit
## canister be dropped somewhere useful. None of those three rules appears in
## this file.
##
## The blast itself is an [Explosion] spawned into the room rather than a child
## of this node: the canister is being freed at that moment, and a blast that
## vanishes with its source is not a blast.
##
## Presentation (fuse spark, warning flash) subscribes to [signal state_changed]
## and to the Burnable's progress; the canister never touches its own sprite.

signal state_changed(previous: State, current: State)
signal primed(source: Node)
signal defused()
## The blast has been spawned and is about to resolve. Carries the node so a
## level script can retune a specific explosion at the last moment.
signal exploding(explosion: Explosion)

enum State {
	INERT,   ## Ordinary physics prop. The starting state.
	PRIMED,  ## Fuse lit and counting down.
}

## Spawned when the fuse runs out. Left null for a canister that should burn away
## without going off — a dud is a legitimate level element.
@export var explosion_scene: PackedScene

## Chain depth handed to the blast, so canisters lighting canisters run into the
## fire system's chain limit instead of clearing the room.
@export var explosion_chain_depth: int = 1

var state: State = State.INERT

var _burnable: Burnable = null
var _exploded: bool = false


func _ready() -> void:
	super._ready()

	_burnable = _find_burnable()
	if _burnable == null:
		DebugLog.warn("fire", "%s has no Burnable; it can never be lit" % name)
		return

	_burnable.burning_started.connect(_on_fuse_lit)
	_burnable.extinguished.connect(_on_fuse_out)
	_burnable.destroyed.connect(_on_fuse_spent)


func is_inert() -> bool:
	return state == State.INERT


func is_primed() -> bool:
	return state == State.PRIMED


## 0..1 through the fuse. 0 while inert.
func get_fuse_progress() -> float:
	if _burnable == null or not _burnable.is_burning():
		return 0.0
	return _burnable.get_burn_progress()


func get_burnable() -> Burnable:
	return _burnable


## Lights the fuse directly, without fire. For scripted sequences and for damage
## types that should set a canister off on contact.
func prime(source: Node = null) -> void:
	if state == State.PRIMED:
		return

	# Routed through the burnable rather than setting a flag, so a canister
	# primed by a script counts against the same fire budget, warns for the same
	# length of time and can be put out the same way as one lit by a flame.
	if _burnable != null and not _burnable.is_burning():
		_burnable.ignite(source, explosion_chain_depth)
		return

	_set_state(State.PRIMED)
	primed.emit(source)


## Puts the fuse out. The canister stays in the world, inert and reusable.
func defuse() -> void:
	if state == State.INERT:
		return
	if _burnable != null:
		_burnable.extinguish()
	_set_state(State.INERT)
	defused.emit()


## Goes off now, fuse or no fuse. Returns the number of things the blast reached,
## or -1 when there is nothing to detonate.
func detonate() -> int:
	if _exploded or explosion_scene == null:
		return -1
	_exploded = true

	var room := get_parent()
	if room == null or not is_instance_valid(room):
		return -1

	var explosion := explosion_scene.instantiate() as Explosion
	if explosion == null:
		DebugLog.error("fire", "%s explosion_scene is not an Explosion" % name)
		return -1

	explosion.chain_depth = explosion_chain_depth
	room.add_child(explosion)
	explosion.global_position = global_position
	exploding.emit(explosion)

	return explosion.detonate()


## Deliberately empty, and that emptiness is the whole canister/Freeze
## interaction.
##
## Freeze **pauses** a lit fuse rather than putting it out: the burn advances on
## the receiver's scaled delta, a freeze drives that to zero, and the countdown
## and its warning flash hold exactly where they were until the ice comes off. An
## earlier draft defused here, which made Freeze a fire extinguisher and threw
## away the best thing these two rules can do together — light a canister, hold
## it, walk away, and let go.
##
## Fire is equally silent: the Burnable is watching the same rule and owns the
## ignition. Both are listed so the omissions read as deliberate rather than
## forgotten.
func _on_rule_applied(rule: Rule.Type, _source: Node) -> void:
	match rule:
		Rule.Type.FIRE:
			pass
		Rule.Type.FREEZE:
			pass
		_:
			pass


func _on_fuse_lit() -> void:
	_set_state(State.PRIMED)
	primed.emit(_burnable.get_host())


func _on_fuse_out() -> void:
	if state == State.PRIMED:
		_set_state(State.INERT)
		defused.emit()


## The fuse has burnt through and the canister is being freed. This is the last
## moment it exists, which is exactly when the blast belongs.
func _on_fuse_spent() -> void:
	detonate()


func _set_state(next: State) -> void:
	var previous := state
	if previous == next:
		return
	state = next
	DebugLog.debug("prop", "%s %s -> %s" % [name, State.keys()[previous], State.keys()[next]])
	state_changed.emit(previous, next)


func _find_burnable() -> Burnable:
	for child in get_children():
		if child is Burnable:
			return child
	return null

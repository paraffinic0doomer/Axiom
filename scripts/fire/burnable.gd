class_name Burnable
extends Node
## The component that lets a thing catch fire.
##
## Combustion as a *property of matter*, not as an attack: this holds how easily
## its host ignites, how long it burns, what that costs, whether the fire can
## jump from it, and what is left afterwards. Fire the rule does not know that
## crates exist; a crate knows that it burns. Marking a future object combustible
## is adding one of these in a scene file — no code, no subclass, no list to join.
##
## The state machine is the whole system:
##
##     UNBURNT -> IGNITING -> BURNING -> SPENT
##                              |          |
##                              |          +-> DESTROYED (if destroy_after_burning)
##                              +-> extinguish() back to UNBURNT or SPENT
##
## Ignition is *exposure*, not a hit. Standing in fire for [member ignition_time]
## catches; passing through it does not. That is what makes fire something the
## player arranges rather than something they aim.
##
## **The three rule interactions are one line.** Everything advances on
## [method RuleReceiver.scaled_delta]: a burning crate in a Time field burns
## slowly, a frozen one holds its progress exactly where it was, and a falling
## one keeps burning because gravity has nothing to say about combustion. No
## special cases anywhere.

signal ignition_started(source: Node)
signal burning_started()
signal burned_out()
signal extinguished()
## Emitted just before the host is freed, so listeners can spawn what is left of
## it somewhere that is not about to disappear.
signal destroyed()
signal state_changed(previous: State, current: State)

enum State {
	UNBURNT,    ## Cold. May have burnt out already if it cannot burn twice.
	IGNITING,   ## Exposed to fire, not yet alight.
	BURNING,    ## Alight, taking damage, able to spread.
	SPENT,      ## Burnt out and not destroyed.
	DESTROYED,  ## Consumed. The host is being freed.
}

## Set false for anything that should be visibly fireproof — the rule still
## reaches it and nothing happens.
@export var can_burn: bool = true

## Seconds of continuous exposure before it catches.
@export var ignition_time: float = 0.6

## Seconds it stays alight once it does.
@export var burn_duration: float = 3.5

## Damage per second while burning, dealt through the host's [Damageable]. Zero
## for objects that burn without being hurt by it — a crate is consumed by
## [member destroy_after_burning], not by damage.
@export var fire_damage: float = 0.0

@export_group("Spread")
## Whether this object can set light to its neighbours.
@export var fire_spread: bool = true
## How far the fire can reach, in pixels.
@export var spread_range: float = 40.0
## Seconds of burning before it can pass the fire on. The delay is what makes a
## chain readable instead of instantaneous.
@export var spread_delay: float = 0.9

@export_group("Aftermath")
## Whether the host is freed once it has finished burning.
@export var destroy_after_burning: bool = true
## Seconds between burning out and being freed, for the ash to be spawned in.
@export var destroy_delay: float = 0.25
## Whether it can catch again after burning out. False by default: something that
## can burn forever makes fire free.
@export var can_reburn: bool = false

@export_group("Resistance")
## 0..1. Scales ignition time up and burn duration down; 1.0 cannot be lit at all.
@export_range(0.0, 1.0, 0.01) var fire_resistance: float = 0.0

var state: State = State.UNBURNT

var _exposure: float = 0.0
var _burned: float = 0.0
var _spread_timer: float = 0.0
var _has_spread: bool = false
var _ignition_source: Node = null
var _chain_depth: int = 0
var _receiver: RuleReceiver = null
var _damageable: Damageable = null
var _host: Node = null


func _ready() -> void:
	_host = get_parent()
	_damageable = _find_damageable()
	FireSystem.register(self)


func _exit_tree() -> void:
	FireSystem.unregister(self)


func _process(delta: float) -> void:
	if state == State.SPENT or state == State.DESTROYED or not can_burn:
		return

	var receiver := _get_receiver()
	var step := receiver.scaled_delta(delta) if receiver != null else delta
	if step <= 0.0:
		return

	match state:
		State.UNBURNT, State.IGNITING:
			_advance_ignition(step)
		State.BURNING:
			_advance_burn(step)


# --- queries ------------------------------------------------------------------

func get_host() -> Node:
	return _host if _host != null else get_parent()


func is_burning() -> bool:
	return state == State.BURNING


func is_igniting() -> bool:
	return state == State.IGNITING


func has_burned() -> bool:
	return state == State.SPENT or state == State.DESTROYED


## Whether fire could take hold right now. Resistance of 1.0, a spent object that
## cannot reburn, and anything already alight all answer no.
func can_ignite() -> bool:
	if not can_burn or fire_resistance >= 1.0:
		return false
	if state == State.BURNING or state == State.DESTROYED:
		return false
	if state == State.SPENT and not can_reburn:
		return false
	return true


## Effective seconds of exposure needed, after resistance.
func get_ignition_time() -> float:
	return ignition_time * (1.0 + fire_resistance * 3.0)


## Effective seconds it will burn for, after resistance.
func get_burn_duration() -> float:
	return burn_duration * (1.0 - fire_resistance)


## 0..1 through the burn. Useful for a fuse, a warning flash, or a char tint.
func get_burn_progress() -> float:
	if state != State.BURNING:
		return 1.0 if has_burned() else 0.0
	return clampf(_burned / maxf(get_burn_duration(), 0.001), 0.0, 1.0)


func get_ignition_progress() -> float:
	return clampf(_exposure / maxf(get_ignition_time(), 0.001), 0.0, 1.0)


func get_chain_depth() -> int:
	return _chain_depth


# --- commands -----------------------------------------------------------------

## Lights it immediately, skipping exposure. What a spreading fire, an explosion
## or a scripted event calls. Returns false if it could not take.
func ignite(source: Node = null, chain_depth: int = 0) -> bool:
	if not can_ignite():
		return false
	if not FireSystem.request_ignition(self, chain_depth):
		return false

	_ignition_source = source
	_chain_depth = chain_depth
	_exposure = get_ignition_time()
	_start_burning()
	return true


## Puts it out where it stands. [param spend] decides whether it counts as having
## burnt — Freeze *pauses* a burn by holding the clock, so it never calls this;
## something that genuinely douses the fire does.
func extinguish(spend: bool = false) -> void:
	if state != State.BURNING and state != State.IGNITING:
		return

	_exposure = 0.0
	var damageable := _get_damageable()
	if damageable != null:
		damageable.clear_effect(&"FIRE")

	_set_state(State.SPENT if spend else State.UNBURNT)
	extinguished.emit()


## Back to cold and unburnt, history and all. For respawns and tests.
func reset() -> void:
	_exposure = 0.0
	_burned = 0.0
	_spread_timer = 0.0
	_has_spread = false
	_chain_depth = 0
	_ignition_source = null
	if _damageable != null:
		_damageable.clear_effect(&"FIRE")
	_set_state(State.UNBURNT)


# --- internals ----------------------------------------------------------------

## Exposure builds while the object is inside fire and drains when it is not, so
## walking a crate through a flame and out again leaves it warm, not alight.
func _advance_ignition(step: float) -> void:
	var receiver := _get_receiver()
	var exposed := receiver != null and receiver.has_rule(Rule.Type.FIRE)

	if not exposed:
		if _exposure > 0.0:
			_exposure = maxf(_exposure - step, 0.0)
			if _exposure <= 0.0 and state == State.IGNITING:
				_set_state(State.UNBURNT)
		return

	if not can_ignite():
		return

	if state == State.UNBURNT:
		_ignition_source = receiver.get_rule_source(Rule.Type.FIRE)
		_set_state(State.IGNITING)
		ignition_started.emit(_ignition_source)

	_exposure += step
	if _exposure >= get_ignition_time():
		if FireSystem.request_ignition(self, 0):
			_start_burning()
		else:
			# Refused by the budget: hold at the threshold and try again next
			# frame rather than losing the exposure the player paid for.
			_exposure = get_ignition_time()


func _advance_burn(step: float) -> void:
	_burned += step

	if fire_spread and not _has_spread:
		_spread_timer += step
		if _spread_timer >= spread_delay:
			_has_spread = true
			FireSystem.spread_from(self)

	if _burned >= get_burn_duration():
		_burn_out()


func _start_burning() -> void:
	_burned = 0.0
	_spread_timer = 0.0
	_has_spread = false
	_set_state(State.BURNING)
	burning_started.emit()

	# Fire hurts through the damage system, not through a special case: the
	# burn is an ordinary damage-over-time effect that anything could apply.
	#
	# Looked up now rather than trusted from ready: an object can be given the
	# ability to be hurt after it is built — by a script, by a level, by a test —
	# and a burn that silently deals nothing because of when a node was added is
	# the kind of bug nobody finds.
	var damageable := _get_damageable()
	if damageable != null and fire_damage > 0.0:
		damageable.apply(DamageInfo.over_time(
			fire_damage, get_burn_duration(), DamageInfo.Type.FIRE, _ignition_source
		).with_tag(&"FIRE"))


func _burn_out() -> void:
	_set_state(State.SPENT)
	burned_out.emit()

	if destroy_after_burning:
		_destroy.call_deferred()


func _destroy() -> void:
	if destroy_delay > 0.0:
		await get_tree().create_timer(destroy_delay).timeout

	var host := get_host()
	if host == null or not is_instance_valid(host):
		return

	_set_state(State.DESTROYED)
	# Announced before the host goes, so ash and smoke can be parented somewhere
	# that will still exist a frame from now.
	destroyed.emit()
	FireSystem.unregister(self)
	host.queue_free()


## Resolved on first use, not at ready.
##
## A node is closed to `add_child` while it is setting its children up, so asking
## for the host's receiver from this component's `_ready` either fails or races
## the host's own call. By `_process` the tree has settled and the answer is
## stable — and if the host never makes one, this does, because something that
## can burn has to be able to hear the Fire rule.
func _get_receiver() -> RuleReceiver:
	if _receiver == null or not is_instance_valid(_receiver):
		_receiver = RuleReceiver.ensure_on(get_host())
	return _receiver


func _set_state(next: State) -> void:
	if next == state:
		return
	var previous := state
	state = next
	DebugLog.debug("fire", "%s %s -> %s" % [
		get_host().name if get_host() != null else "?",
		State.keys()[previous], State.keys()[next]
	])
	state_changed.emit(previous, next)


func _get_damageable() -> Damageable:
	if _damageable == null or not is_instance_valid(_damageable):
		_damageable = _find_damageable()
	return _damageable


func _find_damageable() -> Damageable:
	for child in get_parent().get_children():
		if child is Damageable:
			return child
	return null

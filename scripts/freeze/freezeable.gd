class_name Freezeable
extends Node
## The component that lets a thing be held still.
##
## Freeze is not "stop moving" and it is emphatically not damage: it is **pause
## the state**, not remove it. Whatever this object was doing, it goes on doing
## the instant it thaws — the crate keeps the speed it had, the fuse keeps the
## seconds it had left, the fire keeps burning through what it had not burnt yet.
## Nothing is reset, nothing is destroyed, and nothing new is created.
##
## Almost none of that is implemented here, and that is the point. Everything in
## this project that changes over time already advances on
## [method RuleReceiver.scaled_delta]; this component pushes one modifier onto the
## host's receiver and every one of those clocks stops at once — the burn, the
## damage over time, the fuse, the enemy's walk, the platform's route. Adding a
## future system that Freeze correctly pauses means writing that system against
## `scaled_delta`, not editing this file.
##
## What this *does* own is the part the receiver cannot: the object's motion.
## A physics body is put into kinematic freeze by the receiver, which loses its
## velocity, so the velocity is taken down before and handed back after. That is
## the whole difference between a frozen crate that carries on when it thaws and
## one that drops out of the air like it was never moving.
##
## The freeze timer itself deliberately runs on **real time**. A frozen object's
## own thaw clock is the one thing its freeze must not pause, and a Time field
## must not extend it either — a player who freezes something needs to know how
## long it will be held, in seconds, without doing arithmetic.

signal frozen(duration: float, source: Node)
signal thawed()
signal state_changed(previous: State, current: State)

enum State {
	THAWED,  ## Running normally.
	FROZEN,  ## Held. Everything on scaled_delta is stopped.
}

## Set false for anything Freeze should visibly refuse — a boss, a scripted
## hazard, the room itself.
@export var can_freeze: bool = true

## Seconds a freeze lasts when the caller does not name a duration.
@export var freeze_duration: float = 3.0

## 0..1. Scales the duration down; 1.0 cannot be frozen at all. Data, not a
## class, so a heat-shielded enemy is a value in a scene file.
@export_range(0.0, 1.0, 0.01) var freeze_resistance: float = 0.0

## Whether the host's motion is taken down and handed back. Off for anything
## whose velocity is meaningless — a static mechanism, a timer-only object.
@export var preserve_velocity: bool = true

## Current state. Read it; call [method freeze] and [method thaw] to change it.
var frozen_state: State = State.THAWED

var _remaining: float = 0.0
var _source: Node = null

## Motion held for the object while it cannot move.
var _kept_linear: Vector2 = Vector2.ZERO
var _kept_angular: float = 0.0
var _kept_velocity: Vector2 = Vector2.ZERO

var _receiver: RuleReceiver = null
var _host: Node = null


func _ready() -> void:
	_host = get_parent()
	FreezeSystem.register(self)


func _exit_tree() -> void:
	# Thawing on the way out is not politeness, it is correctness: a host freed
	# while frozen would otherwise leave its slot occupied in the freeze budget
	# for the rest of the session.
	if frozen_state == State.FROZEN:
		_release()
	FreezeSystem.unregister(self)


func _process(delta: float) -> void:
	if frozen_state != State.FROZEN:
		return

	# Real delta on purpose. See the class docs: the thaw clock is the one timer
	# a freeze may not stop, and a Time field may not stretch.
	_remaining -= delta
	if _remaining <= 0.0:
		thaw()


# --- queries ------------------------------------------------------------------

func get_host() -> Node:
	return _host if _host != null else get_parent()


func is_frozen() -> bool:
	return frozen_state == State.FROZEN


## Seconds left on the current freeze. Zero when thawed.
func get_time_remaining() -> float:
	return maxf(_remaining, 0.0)


## Whether a freeze would take right now, ignoring the world-level budget that
## [FreezeSystem] applies on top.
func can_be_frozen() -> bool:
	return can_freeze and freeze_resistance < 1.0 and frozen_state == State.THAWED


## Effective seconds a freeze of [param requested] would last here.
func get_effective_duration(requested: float = -1.0) -> float:
	var base := requested if requested >= 0.0 else freeze_duration
	return maxf(base * (1.0 - freeze_resistance), 0.0)


func get_source() -> Node:
	return _source


# --- commands -----------------------------------------------------------------

## Holds the object. [param duration] of -1 uses [member freeze_duration].
##
## Goes through [FreezeSystem] so the room-wide limits apply wherever the call
## came from — the player, a hazard, a script. Returns false when refused.
func freeze(duration: float = -1.0, source: Node = null) -> bool:
	if not can_be_frozen():
		return false

	var seconds := get_effective_duration(duration)
	if seconds <= 0.0:
		return false

	if not FreezeSystem.request_freeze(self):
		return false

	_source = source
	_remaining = seconds
	_hold()
	_set_state(State.FROZEN)
	frozen.emit(seconds, source)
	DebugLog.debug("freeze", "%s held for %.1fs" % [_host_name(), seconds])
	return true


## Extends an existing freeze rather than restarting it, so a second application
## tops the object up instead of resetting what it kept.
func refresh(duration: float = -1.0) -> bool:
	if frozen_state != State.FROZEN:
		return false
	_remaining = maxf(_remaining, get_effective_duration(duration))
	return true


## Releases the object early. The same call the timer makes when it runs out, so
## there is only one way an object ever thaws.
func thaw() -> void:
	if frozen_state != State.FROZEN:
		return

	_release()
	_set_state(State.THAWED)
	thawed.emit()
	DebugLog.debug("freeze", "%s thawed" % _host_name())


# --- internals ----------------------------------------------------------------

## Publishes the freeze onto the receiver and takes the host's motion down.
##
## The modifier is what actually stops everything: the receiver reports
## [constant RuleReceiver.Thermal.FROZEN], `scaled_delta` starts returning zero,
## and every clock in the project that respects it halts on the same frame.
func _hold() -> void:
	var host := get_host()

	# Read *first*. Pushing the modifier drives the receiver's time scale to zero,
	# which zeroes the body's velocity on the same call — reading afterwards
	# preserves nothing and hands back a dead stop on thaw.
	if preserve_velocity and host != null:
		# Duck-typed so this file never learns which body types exist.
		if host.get(&"linear_velocity") != null:
			_kept_linear = host.get(&"linear_velocity")
			_kept_angular = float(host.get(&"angular_velocity"))
		if host.get(&"velocity") != null:
			_kept_velocity = host.get(&"velocity")

	var receiver := _get_receiver()
	if receiver != null:
		# Membership as well as the modifiers: something held by a targeted freeze
		# is under the Freeze rule in exactly the same sense as something standing
		# in a freeze field, and anything asking the receiver which rules are on it
		# should get the same answer either way.
		receiver.apply_rule(Rule.Type.FREEZE, self)
		receiver.set_modifier(RuleReceiver.CH_FROZEN, self, true)
		receiver.set_modifier(RuleReceiver.CH_TIME_SCALE, self, 0.0)


## Withdraws the modifier and hands the motion back.
func _release() -> void:
	var receiver := _get_receiver()
	if receiver != null:
		receiver.clear_source(self)
		# Withdrawn only if nothing else is holding it: a targeted freeze ending
		# inside a freeze field must not thaw what the field is still freezing.
		if receiver.get_modifier_sources(RuleReceiver.CH_FROZEN).is_empty():
			receiver.remove_rule(Rule.Type.FREEZE)

	_remaining = 0.0
	_source = null

	if not preserve_velocity:
		return

	var host := get_host()
	if host == null or not is_instance_valid(host):
		return

	# A body that integrates its own motion can be handed its velocity straight
	# back; it is the same variable it was reading before.
	if host.get(&"velocity") != null:
		host.set(&"velocity", _kept_velocity)

	if host.get(&"linear_velocity") != null:
		_restore_body_motion(host)
	else:
		_forget_motion()


## Rigid bodies get their motion back a frame later, and that frame is not
## optional.
##
## Unfreezing is deferred by the receiver, so for the rest of this frame the body
## is still kinematic and any velocity written to it is thrown away with the
## freeze. Waiting one physics step and writing then is the difference between a
## crate that carries on at the speed it was doing and one that drops out of the
## air from rest — the single most visible way this system can be wrong.
func _restore_body_motion(host: Node) -> void:
	var linear := _kept_linear
	var angular := _kept_angular
	_forget_motion()

	await get_tree().physics_frame
	if host == null or not is_instance_valid(host):
		return
	if bool(host.get(&"freeze")):
		return  # something froze it again in the meantime; leave it held

	host.set(&"linear_velocity", linear)
	host.set(&"angular_velocity", angular)


func _forget_motion() -> void:
	_kept_linear = Vector2.ZERO
	_kept_angular = 0.0
	_kept_velocity = Vector2.ZERO


## Resolved on first use, never in `_ready`: a node is closed to `add_child`
## while it is setting its children up, so asking the host for its receiver too
## early either fails or races the host's own call.
func _get_receiver() -> RuleReceiver:
	if _receiver == null or not is_instance_valid(_receiver):
		_receiver = RuleReceiver.ensure_on(get_host())
	return _receiver


func _set_state(next: State) -> void:
	if next == frozen_state:
		return
	var previous := frozen_state
	frozen_state = next
	state_changed.emit(previous, next)


func _host_name() -> String:
	var host := get_host()
	return host.name if host != null else "<orphan>"

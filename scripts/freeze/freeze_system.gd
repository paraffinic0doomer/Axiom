extends Node
## Autoload: how much of the world may be held still at once.
##
## The same job [FireSystem] does for combustion. A [Freezeable] decides whether
## *it* can be frozen; this decides whether the room can afford another one. Left
## unlimited, Freeze stops being a decision — a player who can hold everything is
## a player with no reason to choose a target, and a room where nothing moves is
## a room with no puzzle in it.
##
## Three limits, all tunable from a level script or a difficulty setting:
## how many things at once, how soon the player may freeze again, and how long a
## freeze lasts when nobody says otherwise.
##
## It is also the registry, which is what makes targeting a distance check over a
## handful of registered objects rather than a physics query per frame.
##
## Same multiplayer shape as the other systems: no input, no scene lookups, every
## mutation a method with a signal, so a server can own the decisions.

signal frozen(freezeable: Freezeable)
signal thawed(freezeable: Freezeable)
## Emitted when a limit turned a freeze down, with the reason. Nothing in the
## game listens; it exists so "why did nothing happen" has an answer.
signal refused(reason: StringName)
signal cooldown_started(seconds: float)

## How many objects may be held at once. Two is a decision; ten is a pause menu.
var max_frozen: int = 2

## Seconds before the player may freeze again. Applies to the *caller*, not to
## the target, so it gates the ability rather than the object.
var cooldown: float = 1.6

## Duration used when a caller does not name one and the target has no opinion.
var default_duration: float = 3.0

## Master switch, for scripted sequences that need the world to stay running.
var enabled: bool = true

var _registered: Array[Freezeable] = []
var _cooldown_left: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if _cooldown_left > 0.0:
		_cooldown_left = maxf(_cooldown_left - delta, 0.0)


# --- registry -----------------------------------------------------------------

func register(freezeable: Freezeable) -> void:
	if freezeable == null or freezeable in _registered:
		return
	_registered.append(freezeable)
	if not freezeable.thawed.is_connected(_on_thawed):
		freezeable.thawed.connect(_on_thawed.bind(freezeable))


func unregister(freezeable: Freezeable) -> void:
	_registered.erase(freezeable)


## Everything freezable currently loaded.
func get_freezeables() -> Array[Freezeable]:
	_prune()
	return _registered.duplicate()


func get_frozen_count() -> int:
	var count := 0
	for freezeable in _registered:
		if is_instance_valid(freezeable) and freezeable.is_frozen():
			count += 1
	return count


## Everything currently held. Useful for a HUD, and for releasing the world at
## the end of a scripted sequence.
func get_frozen() -> Array[Freezeable]:
	_prune()
	return _registered.filter(func(f: Freezeable) -> bool: return f.is_frozen())


# --- the gate -----------------------------------------------------------------

## Asked by [method Freezeable.freeze] before it takes hold. Refusing here rather
## than at the call site means every route into a freeze — the player, a hazard,
## a script — obeys the same limits.
func request_freeze(freezeable: Freezeable) -> bool:
	if not enabled:
		refused.emit(&"disabled")
		return false

	if freezeable == null or not freezeable.can_be_frozen():
		refused.emit(&"target")
		return false

	if get_frozen_count() >= max_frozen:
		refused.emit(&"max_frozen")
		DebugLog.debug("freeze", "Refused: %d already held" % get_frozen_count())
		return false

	frozen.emit(freezeable)
	return true


## Whether the player may freeze something right now. The cooldown is checked
## here and started by [method start_cooldown], so a refused attempt does not
## cost the player their next one.
func is_ready() -> bool:
	return enabled and _cooldown_left <= 0.0 and get_frozen_count() < max_frozen


func get_cooldown_remaining() -> float:
	return _cooldown_left


func get_cooldown_fraction() -> float:
	if cooldown <= 0.0:
		return 0.0
	return clampf(_cooldown_left / cooldown, 0.0, 1.0)


## Starts the cooldown. Called by whatever spent the ability, after a successful
## freeze — never on a refusal.
func start_cooldown(seconds: float = -1.0) -> void:
	_cooldown_left = seconds if seconds >= 0.0 else cooldown
	cooldown_started.emit(_cooldown_left)


## Releases everything. Called by SceneManager on a room swap for the same reason
## it clears rules and fires: an object held in the room the player just left
## must not still count against the budget here.
func clear() -> void:
	for freezeable in get_frozen():
		freezeable.thaw()
	_registered.clear()
	_cooldown_left = 0.0


## Releases everything currently held without clearing the registry. For the end
## of a scripted sequence, and for a test that needs a clean world.
func thaw_all() -> void:
	for freezeable in get_frozen():
		freezeable.thaw()


func _on_thawed(freezeable: Freezeable) -> void:
	thawed.emit(freezeable)


func _prune() -> void:
	var live: Array[Freezeable] = []
	for freezeable in _registered:
		if is_instance_valid(freezeable) and freezeable.get_host() != null:
			live.append(freezeable)
	_registered = live

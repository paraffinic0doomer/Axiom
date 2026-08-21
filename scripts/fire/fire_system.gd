extends Node
## Autoload: the arbiter of combustion aboard ECLIPSE-09.
##
## Fire is the one rule that *propagates*, and propagation is the thing that ends
## up destroying an entire room by accident. Every question with a wrong answer
## that could do that is asked here rather than inside the burning object: how
## many things may be alight at once, how far a fire may jump, how many jumps it
## may make from the original source, and how many explosions may go off in a
## breath. A [Burnable] decides *whether it burns*; this decides *whether the
## world can afford it*.
##
## Every limit is a plain variable, tunable from a level script or a difficulty
## setting, and every refusal is reported rather than silent.
##
## It is also the registry, which is what makes spread a distance check over a
## handful of registered objects instead of a physics query per burning object
## per frame. Objects register when they enter the tree and leave when they go,
## so the registry is always exactly the combustible matter currently loaded.
##
## Same multiplayer shape as RuleManager: no input, no scene lookups, every
## mutation a method with a signal, so a server can own the decisions and clients
## can follow the signals.

signal ignited(burnable: Burnable, chain_depth: int)
signal spread(from_burnable: Burnable, to_burnable: Burnable)
signal exploded(at: Vector2, radius: float)
## Emitted when a limit turned something down. Nothing in the game listens; it
## exists so that "why did the fire stop" has an answer in the log and in a test.
signal refused(what: StringName, reason: StringName)

## How many objects may be alight at once. The cap is a particle budget as much
## as a design one — twelve burning crates is a slideshow on a web build.
var max_concurrent_burns: int = 8

## How many times a fire may jump from the object that was originally lit. Zero
## disables spread entirely; the default stops a chain three rooms short of a
## catastrophe.
var max_chain_depth: int = 3

## How many neighbours one burning object may light.
var max_spread_targets: int = 2

## Master switch for propagation.
var spread_enabled: bool = true

## Explosions allowed inside [member explosion_window]. A canister chain is meant
## to be a chain, not a room clear.
var max_explosions_per_window: int = 4
var explosion_window: float = 2.0

var _burnables: Array[Burnable] = []
var _explosion_times: Array[float] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


# --- registry -----------------------------------------------------------------

func register(burnable: Burnable) -> void:
	if burnable == null or burnable in _burnables:
		return
	_burnables.append(burnable)


func unregister(burnable: Burnable) -> void:
	_burnables.erase(burnable)


## Everything combustible currently loaded.
func get_burnables() -> Array[Burnable]:
	_prune()
	return _burnables.duplicate()


func get_burning_count() -> int:
	var count := 0
	for burnable in _burnables:
		if is_instance_valid(burnable) and burnable.is_burning():
			count += 1
	return count


## Drops every registration and resets the explosion budget. Called by
## SceneManager on a room swap, for the same reason it clears rule sources: a
## fire in the room the player just left is not this room's problem.
func clear() -> void:
	_burnables.clear()
	_explosion_times.clear()


# --- ignition -----------------------------------------------------------------

## The gate every ignition passes through, whether it came from a rule field, a
## spreading fire or an explosion. Returns false when the world is already as far
## on fire as it is allowed to be.
func request_ignition(burnable: Burnable, chain_depth: int) -> bool:
	if burnable == null or not burnable.can_ignite():
		return false

	if chain_depth > max_chain_depth:
		refused.emit(&"ignition", &"chain_depth")
		return false

	if get_burning_count() >= max_concurrent_burns:
		refused.emit(&"ignition", &"concurrent_burns")
		DebugLog.debug("fire", "Ignition refused: %d already burning" % get_burning_count())
		return false

	ignited.emit(burnable, chain_depth)
	return true


## Passes the fire on from [param source] to the nearest eligible neighbours.
##
## Deterministic on purpose: neighbours are taken in order of distance, ties
## broken by node name, so the same arrangement of crates burns the same way
## every run. A random pick would make a fire puzzle unsolvable by reasoning.
func spread_from(source: Burnable) -> int:
	if not spread_enabled or source == null or not is_instance_valid(source):
		return 0
	if not source.fire_spread:
		return 0

	var next_depth := source.get_chain_depth() + 1
	if next_depth > max_chain_depth:
		refused.emit(&"spread", &"chain_depth")
		return 0

	var lit := 0
	for target in find_neighbours(source, source.spread_range):
		if lit >= max_spread_targets:
			break
		if target.ignite(source.get_host(), next_depth):
			spread.emit(source, target)
			DebugLog.debug("fire", "%s -> %s (depth %d)" % [
				source.get_host().name, target.get_host().name, next_depth
			])
			lit += 1

	return lit


## Everything that could catch within [param radius] of [param source], nearest
## first. [param source] itself is never included.
func find_neighbours(source: Burnable, radius: float) -> Array[Burnable]:
	var origin := _position_of(source)
	var found := find_near(origin, radius)
	found.erase(source)
	return found


## Everything that could catch within [param radius] of a point. Used by
## explosions, which have no burnable of their own.
func find_near(origin: Vector2, radius: float) -> Array[Burnable]:
	_prune()

	var found: Array[Burnable] = []
	for burnable in _burnables:
		if not burnable.can_ignite():
			continue
		if _position_of(burnable).distance_to(origin) > radius:
			continue
		found.append(burnable)

	found.sort_custom(func(a: Burnable, b: Burnable) -> bool:
		var da := _position_of(a).distance_squared_to(origin)
		var db := _position_of(b).distance_squared_to(origin)
		if is_equal_approx(da, db):
			return String(a.get_host().name) < String(b.get_host().name)
		return da < db)

	return found


# --- explosions ---------------------------------------------------------------

## Asked by an [Explosion] before it goes off. Refusing an explosion is
## deliberately allowed to *silently drop* it rather than delay it: a blast that
## arrives two seconds late reads as a bug, while one that never happens reads as
## a dud, which is a thing canisters do.
func request_explosion() -> bool:
	var now := _now()
	_explosion_times = _explosion_times.filter(func(t: float) -> bool:
		return now - t < explosion_window)

	if _explosion_times.size() >= max_explosions_per_window:
		refused.emit(&"explosion", &"budget")
		DebugLog.info("fire", "Explosion refused: %d in the last %.1fs" % [
			_explosion_times.size(), explosion_window
		])
		return false

	_explosion_times.append(now)
	return true


## Explosions in the current window. Exposed for tests and for tuning.
func get_recent_explosion_count() -> int:
	var now := _now()
	return _explosion_times.filter(func(t: float) -> bool:
		return now - t < explosion_window).size()


func report_explosion(at: Vector2, radius: float) -> void:
	exploded.emit(at, radius)


func _prune() -> void:
	var live: Array[Burnable] = []
	for burnable in _burnables:
		if is_instance_valid(burnable) and burnable.get_host() != null:
			live.append(burnable)
	_burnables = live


func _position_of(burnable: Burnable) -> Vector2:
	var host := burnable.get_host() as Node2D
	return host.global_position if host != null else Vector2.ZERO


func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0

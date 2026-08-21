class_name TemporalAnomalies
extends Node
## The ship's first symptom: small, occasional, deniable faults.
##
## Drop one into a room and it will, every ten or twenty seconds, do exactly one
## of three things and then stop:
##
##   FLICKER   the lights drop out for a tenth of a second
##   ECHO      something that was moving repeats the last half-second of it
##   STUTTER   time hitches, briefly, everywhere
##
## **The restraint is the design.** One anomaly at a time, never two close
## together, none of them longer than half a second, and not a word of UI about
## any of it. A player who sees a light flicker thinks the wiring is going. A
## player who sees a crate slide the same six pixels twice thinks they imagined
## it. Only after several does the doubt move from the ship to the world, and it
## has to arrive on its own — the moment the game announces the anomaly, it stops
## being one.
##
## Nothing here is armed until the player has met Time. That is deliberate: Time
## is the rule that makes the ship's condition legible, so the anomalies begin
## when it enters the story and the connection is the player's to make.
##
## Anomalies are presentation. None of them changes the outcome of anything: the
## flicker restores its colour exactly, the echo puts its object back where it
## found it with the velocity it had, and the stutter restores the time scale it
## replaced.

signal anomaly_started(kind: Kind)
signal anomaly_finished(kind: Kind)

enum Kind {
	FLICKER,  ## The lights.
	ECHO,     ## A moving object repeats itself.
	STUTTER,  ## Time hitches.
}

## The rule whose discovery arms all this.
@export var rule: Rule.Type = Rule.Type.TIME

## While true, nothing happens until [member rule] has been discovered. Turn it
## off for a room that is meant to be wrong before the player knows why.
@export var require_rule_discovered: bool = true

@export var enabled: bool = true

@export_group("Pacing")
## Seconds between anomalies, drawn uniformly. Long on purpose: a fault that
## happens every three seconds is a light show, not a fault.
@export var interval: Vector2 = Vector2(11.0, 22.0)
## Delay before the first one after the rule is discovered, so it lands just
## after the pickup rather than on top of it.
@export var first_delay: float = 1.4

@export_group("Kinds")
@export var allow_flicker: bool = true
@export var allow_echo: bool = true
@export var allow_stutter: bool = true

@export_group("Flicker")
## The [FlickerLight] to drive. Empty looks for one among this node's children.
@export var flicker_path: NodePath

@export_group("Echo")
## Group whose members get a [TemporalEcho] attached and are eligible to repeat
## themselves. Props, by default.
@export var echo_group: StringName = &"prop"

@export_group("Stutter")
## Time scale during a stutter, and how long it lasts. A tenth of a second at
## one-eighth speed reads as a dropped frame on a tired machine.
@export var stutter_scale: float = 0.12
@export var stutter_seconds: float = 0.09

var _flicker: FlickerLight = null
var _echoes: Array[TemporalEcho] = []
var _timer: float = 0.0
var _running: bool = false
var _armed: bool = false
var _last_kind: int = -1
## Time scale to put back when the current stutter ends. Negative when none is
## running. Held as state rather than as a local so that a room unloaded
## mid-stutter can still restore it — see [method _exit_tree].
var _stutter_restore: float = -1.0


func _ready() -> void:
	_flicker = _resolve_flicker()
	_attach_echoes.call_deferred()

	if not RuleManager.rule_discovered.is_connected(_on_rule_discovered):
		RuleManager.rule_discovered.connect(_on_rule_discovered)

	_armed = not require_rule_discovered or RuleManager.is_discovered(rule)
	_timer = _next_interval() if _armed else 0.0


## A stutter is the one anomaly that reaches outside its own room. If the room is
## unloaded, or the director freed, while time is scaled down, the coroutine that
## would have restored it dies with the node and the whole game stays at
## one-eighth speed — permanently, and with no clue as to why. So the restore is
## also here, where it cannot be skipped.
func _exit_tree() -> void:
	_end_stutter()


func _process(delta: float) -> void:
	if not enabled or not _armed or _running:
		return

	_timer -= delta
	if _timer > 0.0:
		return

	_timer = _next_interval()
	trigger()


## Plays one anomaly now, chosen from those that would currently be visible.
## Exposed so a scripted moment can call for one at a dramatic point rather than
## waiting for the dice.
func trigger(kind: int = -1) -> bool:
	if _running:
		return false

	var chosen := kind if kind >= 0 else _choose()
	if chosen < 0:
		return false

	# A forced kind is a request, not an instruction: asking for an echo in a
	# room where nothing has moved has to be refused rather than played as an
	# anomaly that nobody sees, or worse, crashed on.
	var echo: TemporalEcho = null
	match chosen:
		Kind.FLICKER:
			if _flicker == null or _flicker.is_flickering():
				return false
		Kind.ECHO:
			echo = _pick_echo()
			if echo == null:
				return false

	_running = true
	_last_kind = chosen
	anomaly_started.emit(chosen)
	DebugLog.debug("anomaly", Kind.keys()[chosen])

	match chosen:
		Kind.FLICKER:
			await _flicker.flicker()
		Kind.ECHO:
			await echo.replay()
		Kind.STUTTER:
			await _stutter()

	_running = false
	anomaly_finished.emit(chosen)
	return true


## Whether an anomaly could start right now: armed, enabled, not already
## running, and with at least one kind that would be visible. Separate from
## [method trigger] because that one is a coroutine and its answer arrives only
## after the anomaly has finished playing.
func can_trigger() -> bool:
	return enabled and _armed and not _running and _choose() >= 0


func is_armed() -> bool:
	return _armed


func is_running() -> bool:
	return _running


func get_echo_count() -> int:
	_prune()
	return _echoes.size()


## Time itself hitches. Global rather than per-object, because that is what
## distinguishes this from the Time rule: a Time field slows what is inside it,
## and this drops the whole ship for a tenth of a second.
##
## Restores the scale it replaced rather than assuming 1.0, so a stutter during
## anything else that is scaling time leaves that alone.
func _stutter() -> void:
	_stutter_restore = Engine.time_scale
	Engine.time_scale = maxf(stutter_scale, 0.01)

	# Measured in real seconds — waiting in scaled time while scaling time is a
	# stutter that lasts as long as it feels like.
	var until := Time.get_ticks_msec() + int(stutter_seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame

	_end_stutter()


func _end_stutter() -> void:
	if _stutter_restore < 0.0:
		return
	Engine.time_scale = _stutter_restore
	_stutter_restore = -1.0


func _choose() -> int:
	var pool: Array[int] = []
	if allow_flicker and _flicker != null and not _flicker.is_flickering():
		pool.append(Kind.FLICKER)
	if allow_echo and _pick_echo() != null:
		pool.append(Kind.ECHO)
	if allow_stutter:
		pool.append(Kind.STUTTER)

	if pool.is_empty():
		return -1

	# Avoid repeating the last kind while there is an alternative: three faults
	# in a row from the same cause reads as a mechanic.
	if pool.size() > 1 and _last_kind in pool:
		pool.erase(_last_kind)

	return pool[randi() % pool.size()]


## The first object whose movement is worth repeating, in a shuffled order so it
## is not always the same crate.
func _pick_echo() -> TemporalEcho:
	_prune()
	var shuffled := _echoes.duplicate()
	shuffled.shuffle()
	for echo in shuffled:
		if echo.can_replay():
			return echo
	return null


## Attaches an echo recorder to everything in [member echo_group] within this
## room. Done here rather than in the prop scenes so that a room without an
## anomaly director costs nothing, and a room with one needs no per-prop setup.
func _attach_echoes() -> void:
	_echoes.clear()
	if not allow_echo:
		return

	var room := owner if owner != null else get_parent()
	for node in get_tree().get_nodes_in_group(echo_group):
		if room != null and not (node == room or room.is_ancestor_of(node)):
			continue
		_echoes.append(_ensure_echo(node))


func _ensure_echo(node: Node) -> TemporalEcho:
	for child in node.get_children():
		if child is TemporalEcho:
			return child

	var echo := TemporalEcho.new()
	echo.name = "TemporalEcho"
	node.add_child(echo)
	return echo


func _prune() -> void:
	var live: Array[TemporalEcho] = []
	for echo in _echoes:
		if is_instance_valid(echo):
			live.append(echo)
	_echoes = live


func _resolve_flicker() -> FlickerLight:
	var explicit := get_node_or_null(flicker_path) as FlickerLight
	if explicit != null:
		return explicit
	for child in get_children():
		if child is FlickerLight:
			return child
	return null


func _on_rule_discovered(type: Rule.Type) -> void:
	if _armed or type != rule:
		return
	_armed = true
	_timer = first_delay
	DebugLog.info("anomaly", "Armed by %s" % Rule.name_of(type))


func _next_interval() -> float:
	return randf_range(interval.x, maxf(interval.y, interval.x))

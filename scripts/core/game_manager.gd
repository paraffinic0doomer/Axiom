extends Node
## Autoload: owns global run state and the pause contract.
##
## Deliberately presentation-free — it never touches nodes, scenes or UI. It
## only holds authoritative state and emits signals; presentation layers (HUD,
## pause menu, shaders) subscribe. Keeping it this way is what will let a
## future server build run it headlessly.

signal state_changed(previous: State, current: State)

enum State {
	BOOTING,  ## Before Main has handed control to a playable scene.
	PLAYING,  ## Simulation is running.
	PAUSED,   ## Simulation frozen by the player (menu, focus loss).
}

var state: State = State.BOOTING:
	set = _set_state

## Seconds of wall-clock time spent in PLAYING. Useful for run timers and, later,
## for validating client/server drift.
var play_time: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if state == State.PLAYING:
		play_time += delta


func is_playing() -> bool:
	return state == State.PLAYING


func pause() -> void:
	if state == State.PLAYING:
		state = State.PAUSED


func resume() -> void:
	if state == State.PAUSED:
		state = State.PLAYING


func toggle_pause() -> void:
	if state == State.PAUSED:
		resume()
	elif state == State.PLAYING:
		pause()


func _set_state(next: State) -> void:
	if next == state:
		return
	var previous := state
	state = next
	get_tree().paused = (state == State.PAUSED)
	DebugLog.info("game", "State %s -> %s" % [State.keys()[previous], State.keys()[next]])
	state_changed.emit(previous, next)

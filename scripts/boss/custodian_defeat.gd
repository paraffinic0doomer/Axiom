class_name CustodianDefeat
extends CanvasLayer
## What happens after the Custodian stops.
##
## The brief for this beat is mostly about *restraint*, and the order matters:
##
##     the arena comes apart
##     the Custodian stops attacking
##     silence
##     it says one thing
##     the way out opens
##
## The silence is the part that has to be protected. A boss that dies into an
## immediate wall of text has not been beaten, it has been switched off; three
## seconds of nothing is what makes the room feel emptier than it did a moment
## ago.
##
## What it says is deliberately not an explanation. It has one directive, it has
## failed it, and it does not know what happens next any more than the player
## does. The planet is not mentioned. Nothing about where AXIOM came from is
## answered here or anywhere else in this build.

signal beat_started(beat_id: StringName)
signal finished()

const BEAT_ORDER: Array[StringName] = [
	&"destabilise",  ## The arena comes apart.
	&"silence",      ## Nothing, for three seconds.
	&"directive",    ## CONTAINMENT FAILED.
	&"words",        ## The one thing it says.
	&"opening",      ## The way out.
]

const T_DESTABILISE := 3.2
const T_SILENCE := 3.0
const T_DIRECTIVE := 2.6
const T_WORDS := 4.4
const T_OPENING := 2.8

## Where the player is sent when it is over. The way back to the command deck,
## and out.
@export_file("*.tscn") var exit_scene: String = "res://scenes/levels/CommandDeck.tscn"
@export var exit_spawn_id: StringName = &"from_custodian"

@export_group("Audio placeholders")
@export var sfx_collapse: AudioStream
@export var sfx_voice: AudioStream

@onready var _dim: ColorRect = $Dim
@onready var _flash: ColorRect = $Flash
@onready var _primary: Label = $Text/Primary
@onready var _secondary: Label = $Text/Secondary

var _playing: bool = false
var _played: Array[StringName] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_clear()


## Nominal length, for a test that wants to know this is a beat and not a
## cutscene the player has to sit through twice.
static func get_nominal_duration() -> float:
	return T_DESTABILISE + T_SILENCE + T_DIRECTIVE + T_WORDS + T_OPENING


func is_playing() -> bool:
	return _playing


func get_played_beats() -> Array[StringName]:
	return _played.duplicate()


## Runs the sequence. The caller has already stopped the fight; this owns
## everything after that.
func play() -> void:
	if _playing:
		return

	_playing = true
	_played.clear()
	DebugLog.info("boss", "Custodian defeat sequence")

	await _destabilise()
	await _silence()
	await _directive()
	await _words()
	await _opening()

	_clear()
	_playing = false
	finished.emit()


# --- beats -------------------------------------------------------------------

## The room registering that the thing holding it together has stopped.
func _destabilise() -> void:
	_begin(&"destabilise")
	_play(sfx_collapse, "collapse")

	var elapsed := 0.0
	var next_shake := 0.0
	while elapsed < T_DESTABILISE:
		await get_tree().process_frame
		var delta := get_process_delta_time()
		elapsed += delta
		next_shake -= delta

		# Shakes that get further apart rather than closer: the arena is settling,
		# not building to something.
		if next_shake <= 0.0:
			_shake(lerpf(0.55, 0.12, elapsed / T_DESTABILISE))
			next_shake = lerpf(0.25, 0.8, elapsed / T_DESTABILISE)

		_flash.color = Color(1.0, 0.86, 0.62, maxf(0.28 * (1.0 - elapsed / T_DESTABILISE), 0.0))

	_flash.color = Color(1, 1, 1, 0)


## Three seconds of nothing at all. The most important beat in the sequence.
func _silence() -> void:
	_begin(&"silence")
	_clear_text()
	await _wait(T_SILENCE)


func _directive() -> void:
	_begin(&"directive")
	_primary.text = "CONTAINMENT FAILED"
	_secondary.text = ""
	_play(sfx_voice, "voice")
	await _wait(T_DIRECTIVE)


## What it says. One directive, failed, and no idea what that means — which is
## the same position the player is in.
func _words() -> void:
	_begin(&"words")
	_primary.text = "I WAS NOT BUILT TO ASK WHAT IT IS FOR."
	_secondary.text = "NEITHER WERE YOU."
	await _wait(T_WORDS)


func _opening() -> void:
	_begin(&"opening")
	_primary.text = ""
	_secondary.text = "THE WAY OUT IS OPEN"

	# The story moves on here rather than in the boss: what a defeat *means* is
	# the story's business, and the Custodian only reports that it stopped.
	StoryState.advance_to_chapter(Story.Chapter.REVEAL)

	await _wait(T_OPENING)
	await _leave()


## Back the way they came, which is the only way there is. The planet is not
## reached, not shown and not explained; this build ends at the door.
func _leave() -> void:
	if exit_scene.is_empty() or not ResourceLoader.exists(exit_scene):
		DebugLog.warn("boss", "No exit scene set; staying in the chamber")
		return
	await SceneManager.transition_to_room(exit_scene, exit_spawn_id)


# --- internals ---------------------------------------------------------------

func _begin(id: StringName) -> void:
	_played.append(id)
	beat_started.emit(id)


func _wait(seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		await get_tree().process_frame
		elapsed += get_process_delta_time()


func _clear() -> void:
	_dim.color = Color(0, 0, 0, 0)
	_flash.color = Color(1, 1, 1, 0)
	_clear_text()


func _clear_text() -> void:
	_primary.text = ""
	_secondary.text = ""


func _shake(amount: float) -> void:
	var camera := get_viewport().get_camera_2d()
	if camera != null and camera.has_method(&"shake"):
		camera.shake(amount)


func _play(stream: AudioStream, label: String) -> void:
	if stream == null:
		DebugLog.debug("boss", "(no %s sound assigned)" % label)
		return
	AudioManager.play_sfx(stream)

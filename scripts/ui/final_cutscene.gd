class_name FinalCutscene
extends CanvasLayer
## The ending. Plays once the Custodian is down and Major X reaches the launch bay.
##
## Built to the same rule as the opening: text on black, no art, every beat short
## enough to read once. It closes the story it can close — the Custodian is gone,
## the way off Eclipse-09 is open, Major X takes it — and deliberately does not
## close the ones the logs opened. What AXIOM is for, what answered the signal,
## and what is still on the planet all stay unanswered, because the whole game is
## built on the player understanding a rule before understanding its origin.
##
## Skippable from the first frame with ENTER or SPACE. An ending nobody can skip
## is an ending the player watches once and then resents.

signal beat_started(beat_id: StringName)
## Emitted when the last beat ends, or immediately on a skip.
signal finished(skipped: bool)

## Beats in order. Named so tests can assert the shape without timing anything.
const BEAT_ORDER: Array[StringName] = [
	&"silence",
	&"not_answering",
	&"nothing_holding",
	&"i_stayed",
	&"what_for",
	&"launch",
	&"the_planet",
	&"title",
	&"credits",
]

const T_SILENCE := 2.2
const T_NOT_ANSWERING := 3.0
const T_NOTHING_HOLDING := 2.8
const T_I_STAYED := 3.2
const T_WHAT_FOR := 3.6
const T_LAUNCH := 3.0
const T_THE_PLANET := 3.8
const T_TITLE := 4.0
const T_CREDITS := 6.0

const COLOUR_TEXT := Color("e0d8c0")
const COLOUR_AXIOM := Color("6cd0ff")
const COLOUR_DIM := Color("6b7280")

## Where the game goes when the ending is over. The menu, so a second run starts
## from a screen rather than from a hard cut into the opening.
@export_file("*.tscn") var return_scene: String = "res://scenes/ui/MainMenu.tscn"

@export_group("Audio placeholders")
@export var sfx_rumble: AudioStream
@export var sfx_voice: AudioStream
@export var sfx_launch: AudioStream

@onready var _backdrop: ColorRect = $Backdrop
@onready var _flash: ColorRect = $Flash
@onready var _primary: Label = $Content/Primary
@onready var _secondary: Label = $Content/Secondary
@onready var _speaker: Label = $Dialogue/Speaker
@onready var _line: Label = $Dialogue/Line
@onready var _skip_hint: Label = $SkipHint

var _played: Array[StringName] = []
var _playing: bool = false
var _skip_requested: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_clear_text()
	_backdrop.color = Color.BLACK
	_flash.color = Color(1, 1, 1, 0)
	_skip_hint.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not _playing or _skip_requested:
		return
	if event.is_action_pressed(&"interact") or event.is_action_pressed(&"jump"):
		_skip_requested = true
		DebugLog.info("cinematic", "Ending skipped by the player")
		get_viewport().set_input_as_handled()


## Total scripted length, before any skip.
static func get_nominal_duration() -> float:
	return (T_SILENCE + T_NOT_ANSWERING + T_NOTHING_HOLDING + T_I_STAYED
		+ T_WHAT_FOR + T_LAUNCH + T_THE_PLANET + T_TITLE + T_CREDITS)


func is_playing() -> bool:
	return _playing


func was_skipped() -> bool:
	return _skip_requested


func get_played_beats() -> Array[StringName]:
	return _played.duplicate()


## Runs the ending. Await it, or connect to [signal finished].
func play() -> void:
	if _playing:
		return
	_playing = true
	_skip_requested = false
	_played.clear()
	_skip_hint.visible = true
	_skip_hint.text = "ENTER  SKIP"

	# The ship has stopped making noise. That is the first thing the player is
	# told, and it is the only line in the game that says the fighting is over.
	await _beat(&"silence", T_SILENCE, func() -> void:
		_primary.text = ""
		_secondary.text = "THE SHIP IS QUIET.")

	await _say(&"not_answering", T_NOT_ANSWERING, "AXIOM",
		"THE CUSTODIAN IS NOT ANSWERING.")
	await _say(&"nothing_holding", T_NOTHING_HOLDING, "MAJOR X",
		"THEN NOTHING IS HOLDING YOU HERE.")
	await _say(&"i_stayed", T_I_STAYED, "AXIOM",
		"NOTHING EVER WAS.\nI STAYED.")

	# The question the game refuses to answer, asked out loud so the player knows
	# it was refused on purpose rather than forgotten.
	await _say(&"what_for", T_WHAT_FOR, "AXIOM",
		"YOU NEVER ASKED WHAT I AM FOR.")

	await _beat(&"launch", T_LAUNCH, func() -> void:
		_clear_text()
		_primary.text = "ESCAPE VECTOR LOCKED"
		_secondary.text = "ECLIPSE - 09  RELEASED"
		_primary.modulate = COLOUR_AXIOM
		_play(sfx_launch, "launch")
		_pulse())

	await _beat(&"the_planet", T_THE_PLANET, func() -> void:
		_primary.text = ""
		_primary.modulate = COLOUR_TEXT
		# The last image, and the last refusal. The planet is never described.
		_secondary.text = "THE PLANET DID NOT MOVE.\nSOMETHING ON IT DID.")

	await _beat(&"title", T_TITLE, func() -> void:
		_secondary.text = ""
		_primary.text = "AXIOM"
		_primary.modulate = COLOUR_AXIOM
		_secondary.text = "ECLIPSE - 09")

	await _beat(&"credits", T_CREDITS, func() -> void:
		_primary.text = ""
		_primary.modulate = COLOUR_TEXT
		_secondary.modulate = COLOUR_DIM
		_secondary.text = "THANK YOU FOR PLAYING\n\nEND OF TRANSMISSION")

	_playing = false
	_skip_hint.visible = false
	finished.emit(_skip_requested)
	await _leave()


# --- beats ---------------------------------------------------------------------

## One beat: record it, stage it, hold it. A skip collapses the hold to nothing
## but still runs the staging, so the recorded beat list is the same either way
## and the ending always reaches its last frame.
func _beat(id: StringName, seconds: float, stage: Callable) -> void:
	_played.append(id)
	beat_started.emit(id)
	stage.call()
	await _wait(seconds)


## A spoken beat. Two voices only, and the player's is never in the same colour
## as the machine's.
func _say(id: StringName, seconds: float, who: String, what: String) -> void:
	await _beat(id, seconds, func() -> void:
		_primary.text = ""
		_secondary.text = ""
		_speaker.text = who
		_speaker.modulate = COLOUR_AXIOM if who == "AXIOM" else COLOUR_TEXT
		_line.text = what
		_play(sfx_voice, "voice"))


func _wait(seconds: float) -> void:
	if _skip_requested:
		# One frame, not zero: the staging that just ran has to reach the screen
		# before the next beat overwrites it.
		await get_tree().process_frame
		return
	# Runs while paused, but does not ignore the time scale. Nothing slows time
	# during the ending, and honouring the scale is what lets a test play the
	# whole thing through in a second instead of half a minute.
	await get_tree().create_timer(seconds, true, false, false).timeout


func _leave() -> void:
	if return_scene.is_empty() or not ResourceLoader.exists(return_scene):
		DebugLog.warn("cinematic", "No return scene set; holding on the last frame")
		return
	# Progression is kept — the archive should still show what the player found.
	get_tree().paused = false
	get_tree().change_scene_to_file(return_scene)


# --- internals -----------------------------------------------------------------

func _clear_text() -> void:
	_primary.text = ""
	_secondary.text = ""
	_speaker.text = ""
	_line.text = ""
	_primary.modulate = COLOUR_TEXT
	_secondary.modulate = COLOUR_TEXT


## A short white bloom for the launch. The only non-text effect in the scene.
func _pulse() -> void:
	_flash.color = Color(1, 1, 1, 0.5)
	var tween := create_tween()
	tween.tween_property(_flash, "color:a", 0.0, 0.9)


func _play(stream: AudioStream, label: String) -> void:
	if stream == null:
		DebugLog.debug("cinematic", "audio slot '%s' is empty" % label)
		return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()

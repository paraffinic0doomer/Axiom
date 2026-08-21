class_name OpeningCinematic
extends CanvasLayer
## The opening of AXIOM: ECLIPSE-09 — the phenomenon, the blackout, and Major X
## coming round aboard a dead ship.
##
## Runs as an overlay rather than as a scene of its own, so the first room is
## loaded and waiting underneath the whole time. "Fade into the first room" is
## then just this layer's backdrop going transparent — no scene swap, and the
## room transition system is never involved.
##
## Deliberately below FadeTransition's layer so the two can never fight: this
## owns the cinematic's blackout, FadeTransition owns room changes, and neither
## reaches into the other.
##
## The sequence is a coroutine over named beats rather than one long authored
## animation, because the beats are mostly *text and timing* — a coroutine is
## readable against the script, tunable in one block of constants, skippable at
## any point, and testable. The AnimationPlayer drives the impact, which is the
## one beat that is genuinely an animation (flash plus a discrete shake).

## Emitted as each beat begins. Tests assert the order; audio and future
## subtitles can hang off it without this file knowing about them.
signal beat_started(beat_id: StringName)
signal finished(skipped: bool)

## Canonical order, so a test can assert the sequence matches the script.
const BEAT_ORDER: Array[StringName] = [
	&"black",
	&"title",
	&"status",
	&"radio_navigation",
	&"static_1",
	&"radio_pulling",
	&"static_2",
	&"radio_shutdown",
	&"impact",
	&"shake",
	&"blackout",
	&"heartbeat",
	&"life_support",
	&"crew_status",
	&"fade_in",
	&"wake",
	&"ai_awake",
	&"major_where",
	&"ai_unknown",
	&"objective",
]

## Beat durations in seconds. The whole sequence is the sum of these; the brief
## asks for 30-45s and [method get_nominal_duration] is asserted against that.
const T_BLACK := 1.0
const T_TITLE := 3.5
const T_STATUS := 2.5
const T_RADIO_NAVIGATION := 2.5
const T_STATIC_1 := 0.9
const T_RADIO_PULLING := 2.5
const T_STATIC_2 := 0.9
const T_RADIO_SHUTDOWN := 2.8
const T_IMPACT := 0.15
const T_SHAKE := 0.6
const T_BLACKOUT := 1.6
const T_HEARTBEAT := 2.6
const T_LIFE_SUPPORT := 2.2
const T_CREW_STATUS := 2.4
const T_FADE_IN := 1.6
const T_WAKE := 1.6
const T_AI_AWAKE := 2.6
const T_MAJOR_WHERE := 2.0
const T_AI_UNKNOWN := 2.2
const T_OBJECTIVE := 2.6

const COLOUR_TEXT := Color("e0d8c0")
const COLOUR_CRITICAL := Color("d8503c")
const COLOUR_OBJECTIVE := Color("6cd0ff")

@export_group("Audio placeholders")
## Unassigned by default. The beats are wired and ordered; dropping a stream into
## any of these slots is the only step needed to make them audible.
@export var sfx_radio: AudioStream
@export var sfx_static: AudioStream
@export var sfx_impact: AudioStream
@export var sfx_heartbeat: AudioStream
@export var sfx_display: AudioStream

@onready var _backdrop: ColorRect = $Backdrop
@onready var _pulse: ColorRect = $Pulse
@onready var _content: Control = $Content
@onready var _primary: Label = $Content/Primary
@onready var _secondary: Label = $Content/Secondary
@onready var _static_overlay: ColorRect = $StaticOverlay
@onready var _speaker: Label = $Dialogue/Speaker
@onready var _line: Label = $Dialogue/Line
@onready var _objective: Label = $Objective
@onready var _skip_hint: Label = $SkipHint
@onready var _flash: ColorRect = $Flash
@onready var _animator: AnimationPlayer = $AnimationPlayer

## Every beat that has begun this run, in order. Recorded rather than only
## emitted because play() starts during Main._ready(), so a listener connecting
## afterwards would always miss the opening beats.
var _played_beats: Array[StringName] = []

var _playing: bool = false
var _skip_requested: bool = false
var _skippable: bool = false
var _current_beat: StringName = &""


func _ready() -> void:
	# Keeps running if something pauses the tree underneath.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_clear_text()
	_backdrop.color = Color.BLACK
	_flash.color = Color(1, 1, 1, 0)
	_pulse.color = Color(0.55, 0.08, 0.08, 0)
	_static_overlay.visible = false
	_skip_hint.visible = false
	_objective.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not _playing or not _skippable or _skip_requested:
		return
	if event.is_action_pressed(&"interact") or event.is_action_pressed(&"jump"):
		_skip_requested = true
		DebugLog.info("cinematic", "Skipped by the player")
		get_viewport().set_input_as_handled()


## Total scripted length, before any skip.
static func get_nominal_duration() -> float:
	return (T_BLACK + T_TITLE + T_STATUS + T_RADIO_NAVIGATION + T_STATIC_1
		+ T_RADIO_PULLING + T_STATIC_2 + T_RADIO_SHUTDOWN + T_IMPACT + T_SHAKE
		+ T_BLACKOUT + T_HEARTBEAT + T_LIFE_SUPPORT + T_CREW_STATUS + T_FADE_IN
		+ T_WAKE + T_AI_AWAKE + T_MAJOR_WHERE + T_AI_UNKNOWN + T_OBJECTIVE)


func is_playing() -> bool:
	return _playing


func is_skippable() -> bool:
	return _skippable


## Beats begun this run, in order. Complete only if it was not skipped.
func get_played_beats() -> Array[StringName]:
	return _played_beats.duplicate()


func was_skipped() -> bool:
	return _skip_requested


## Runs the whole opening. Await it, or connect to [signal finished].
func play() -> void:
	if _playing:
		DebugLog.warn("cinematic", "play() while already running")
		return

	_playing = true
	_skip_requested = false
	_played_beats.clear()

	# Always skippable, from the first run. The old rule made a first-time player
	# sit through thirty-nine seconds to earn the right to skip it, which only
	# ever punishes the person who most wants to get to the game.
	_skippable = true
	_skip_hint.visible = _skippable
	DebugLog.info("cinematic", "Opening started (skippable = %s)" % _skippable)

	await _run_sequence()

	# Marked seen even when skipped: they have seen it, that is why they skipped.
	UserFlags.mark_opening_seen()

	_settle()
	_playing = false
	DebugLog.info("cinematic", "Opening finished (skipped = %s)" % _skip_requested)
	finished.emit(_skip_requested)


func _run_sequence() -> void:
	# --- aboard ECLIPSE-09, as it happens -----------------------------------
	if not await _beat(&"black", T_BLACK): return

	_primary.text = "ECLIPSE-09"
	_secondary.text = "DEEP SPACE EXPLORATION VESSEL"
	_sfx(sfx_display, "display")
	if not await _beat(&"title", T_TITLE): return

	_clear_text()
	_primary.add_theme_color_override(&"font_color", COLOUR_CRITICAL)
	_primary.text = "STATUS: CRITICAL"
	_sfx(sfx_display, "display")
	if not await _beat(&"status", T_STATUS): return
	_primary.add_theme_color_override(&"font_color", COLOUR_TEXT)

	if not await _radio(&"radio_navigation", "We're losing navigation...", T_RADIO_NAVIGATION): return
	if not await _static(&"static_1", T_STATIC_1): return
	if not await _radio(&"radio_pulling", "Something is pulling us...", T_RADIO_PULLING): return
	if not await _static(&"static_2", T_STATIC_2): return
	if not await _radio(&"radio_shutdown", "Major, shut the AXIOM chamber down!", T_RADIO_SHUTDOWN): return

	# --- the phenomenon hits ------------------------------------------------
	_clear_text()
	_sfx(sfx_impact, "impact")
	if not await _beat(&"impact", T_IMPACT): return

	_animator.play(&"impact")
	if not await _beat(&"shake", T_SHAKE): return
	_animator.stop()
	_content.position = Vector2.ZERO
	_flash.color = Color(1, 1, 1, 0)

	if not await _beat(&"blackout", T_BLACKOUT): return

	# --- coming round -------------------------------------------------------
	_sfx(sfx_heartbeat, "heartbeat")
	if not await _heartbeat(&"heartbeat", T_HEARTBEAT): return

	_primary.text = "LIFE SUPPORT: 3"
	_sfx(sfx_display, "display")
	if not await _beat(&"life_support", T_LIFE_SUPPORT): return

	_primary.text = "CREW STATUS: UNCONSCIOUS"
	_sfx(sfx_display, "display")
	if not await _beat(&"crew_status", T_CREW_STATUS): return

	# --- the ship itself ----------------------------------------------------
	_clear_text()
	_begin(&"fade_in")
	var fade := create_tween()
	fade.tween_property(_backdrop, "color", Color(0, 0, 0, 0), T_FADE_IN)
	if not await _wait(T_FADE_IN): return

	_shake_camera(0.28)
	if not await _beat(&"wake", T_WAKE): return

	if not await _dialogue(&"ai_awake", "SHIP AI", "Major Voss... you're awake.", T_AI_AWAKE): return
	if not await _dialogue(&"major_where", "MAJOR VOSS", "Where are we?", T_MAJOR_WHERE): return
	if not await _dialogue(&"ai_unknown", "SHIP AI", "I don't know.", T_AI_UNKNOWN): return

	_clear_dialogue()
	_objective.text = "RESTORE SHIP POWER"
	_objective.visible = true
	_sfx(sfx_display, "display")
	if not await _beat(&"objective", T_OBJECTIVE): return


# --- beat helpers -----------------------------------------------------------

## Announces a beat and waits it out. Returns false if the player skipped, so
## every call site is `if not await ...: return` and the sequence unwinds
## immediately rather than running the remaining beats invisibly.
func _beat(id: StringName, seconds: float) -> bool:
	_begin(id)
	return await _wait(seconds)


func _radio(id: StringName, text: String, seconds: float) -> bool:
	_clear_text()
	_secondary.text = "> " + text
	_sfx(sfx_radio, "radio")
	return await _beat(id, seconds)


func _dialogue(id: StringName, speaker: String, text: String, seconds: float) -> bool:
	_speaker.text = speaker
	_line.text = text
	_sfx(sfx_radio, "voice")
	return await _beat(id, seconds)


func _static(id: StringName, seconds: float) -> bool:
	_begin(id)
	_clear_text()
	_sfx(sfx_static, "static")
	_static_overlay.visible = true

	var elapsed := 0.0
	while elapsed < seconds and not _skip_requested:
		# Re-rolled every frame; at 60fps this reads as interference without
		# needing a noise texture.
		_static_overlay.color = Color(0.78, 0.80, 0.86, randf_range(0.04, 0.30))
		await get_tree().process_frame
		elapsed += get_process_delta_time()

	_static_overlay.visible = false
	return not _skip_requested


func _heartbeat(id: StringName, seconds: float) -> bool:
	_begin(id)
	_clear_text()

	var elapsed := 0.0
	while elapsed < seconds and not _skip_requested:
		# Two thumps, then a rest — the shape of a heartbeat rather than a blink.
		for strength in [0.34, 0.22]:
			_pulse.color = Color(0.55, 0.08, 0.08, strength)
			if not await _wait(0.09): return false
			_pulse.color = Color(0.55, 0.08, 0.08, 0.0)
			if not await _wait(0.16): return false
		if not await _wait(0.5): return false
		elapsed += 1.0

	_pulse.color = Color(0.55, 0.08, 0.08, 0.0)
	return not _skip_requested


func _begin(id: StringName) -> void:
	_current_beat = id
	_played_beats.append(id)
	beat_started.emit(id)


## Waits, in scaled time, and bails the moment a skip is requested.
func _wait(seconds: float) -> bool:
	var elapsed := 0.0
	while elapsed < seconds:
		if _skip_requested:
			return false
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	return true


func _clear_text() -> void:
	_primary.text = ""
	_secondary.text = ""


func _clear_dialogue() -> void:
	_speaker.text = ""
	_line.text = ""


## Leaves the screen in the state the game expects to take over from: the room
## visible, nothing of the cinematic left on top. Also the skip landing point.
func _settle() -> void:
	_animator.stop()
	_content.position = Vector2.ZERO
	_backdrop.color = Color(0, 0, 0, 0)
	_flash.color = Color(1, 1, 1, 0)
	_pulse.color = Color(0.55, 0.08, 0.08, 0)
	_static_overlay.visible = false
	_skip_hint.visible = false
	_objective.visible = false
	_clear_text()
	_clear_dialogue()


func _shake_camera(amount: float) -> void:
	var camera := get_viewport().get_camera_2d()
	if camera != null and camera.has_method(&"shake"):
		camera.shake(amount)


## Audio is wired and ordered but silent: no stream is assigned, and no audio
## asset was invented for this. Assign the exports to make a beat audible.
func _sfx(stream: AudioStream, label: String) -> void:
	if stream != null:
		AudioManager.play_sfx(stream)
		return
	DebugLog.debug("cinematic", "sfx placeholder: %s" % label)

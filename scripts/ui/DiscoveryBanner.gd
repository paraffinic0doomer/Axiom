class_name DiscoveryBanner
extends CanvasLayer
## The moment the game stops to tell the player something has changed.
##
## Built for the Gravity core — the first AXIOM contact — and reusable for every
## discovery after it. It is told what to say and knows nothing about rules,
## cores or chapters: [method play] takes three strings and the caller decides
## when a moment deserves one.
##
## Deliberately **thin on words**. The player has just picked up an object that
## makes crates weightless; they should leave this beat knowing the ship has
## noticed and nothing about what AXIOM is. The discovery is the mechanic. The
## origin comes later, and the banner is not where it is explained — which is why
## the text is authored on the rule data rather than written into this file.
##
## Presentation only. It suspends nothing and advances nothing; Main owns both,
## the same way it owns them for the opening cinematic.
##
## Sits below FadeTransition so a room change always covers it, and below the
## cinematic layer because the two must never argue about the screen.

## Emitted as each beat begins, so audio and future subtitles can hang off it.
signal beat_started(beat_id: StringName)
signal finished()

## Canonical order, asserted by the tests.
const BEAT_ORDER: Array[StringName] = [
	&"detect",    ## The flash and the kicker: something registered.
	&"headline",  ## What registered.
	&"subject",   ## Which one.
	&"settle",    ## Out.
]

const T_DETECT := 0.9
const T_HEADLINE := 1.7
const T_SUBJECT := 1.3
const T_SETTLE := 0.5

const DIM_ALPHA := 0.62

@export_group("Audio placeholders")
@export var sfx_detect: AudioStream
@export var sfx_headline: AudioStream

@onready var _dim: ColorRect = $Dim
@onready var _flash: ColorRect = $Flash
@onready var _kicker: Label = $Frame/Kicker
@onready var _rule_line: ColorRect = $Frame/RuleLine
@onready var _headline: Label = $Frame/Headline
@onready var _subject: Label = $Frame/Subject

var _playing: bool = false
var _played_beats: Array[StringName] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_settle()


## How long a banner takes, nominally. Constant, unlike the cinematic, because
## nothing here can be skipped: it is four seconds and it only happens once per
## discovery.
static func get_nominal_duration() -> float:
	return T_DETECT + T_HEADLINE + T_SUBJECT + T_SETTLE


func is_playing() -> bool:
	return _playing


func get_played_beats() -> Array[StringName]:
	return _played_beats.duplicate()


## Runs the beat. [param kicker] is the small label ("DISCOVERY"),
## [param headline] the line that matters, [param subject] the one-word name of
## what was found. An empty subject simply hides that line.
func play(kicker: String, headline: String, subject: String = "") -> void:
	if _playing:
		DebugLog.warn("discovery", "play() while already running")
		return

	_playing = true
	_played_beats.clear()
	DebugLog.info("discovery", "%s: %s" % [kicker, headline])

	_kicker.text = kicker.to_upper()
	_headline.text = headline.to_upper()
	_subject.text = subject.to_upper()
	_subject.visible = not subject.is_empty()

	await _detect()
	await _headline_beat(headline)
	await _subject_beat(subject)
	await _settle_beat()

	_settle()
	_playing = false
	finished.emit()


# --- beats --------------------------------------------------------------------

## A single frame of white, then the dim and the kicker. The flash is what makes
## this read as the ship detecting something rather than as a menu opening.
func _detect() -> void:
	_begin(&"detect")
	_sfx(sfx_detect, "detect")

	_flash.color = Color(1, 1, 1, 0.7)
	_dim.color = Color(0, 0, 0, DIM_ALPHA)
	_kicker.visible = true
	_rule_line.visible = true
	_headline.visible = false
	_subject.visible = false

	await _fade(_flash, 0.7, 0.0, 0.22)
	await _wait(T_DETECT - 0.22)


func _headline_beat(headline: String) -> void:
	_begin(&"headline")
	if headline.is_empty():
		return
	_sfx(sfx_headline, "headline")
	_headline.visible = true
	await _wait(T_HEADLINE)


func _subject_beat(subject: String) -> void:
	_begin(&"subject")
	if subject.is_empty():
		return
	_subject.visible = true
	await _wait(T_SUBJECT)


func _settle_beat() -> void:
	_begin(&"settle")
	await _fade(_dim, DIM_ALPHA, 0.0, T_SETTLE)


# --- internals ----------------------------------------------------------------

func _begin(id: StringName) -> void:
	_played_beats.append(id)
	beat_started.emit(id)


## Waits in scaled time, the same way the opening cinematic does, so a test can
## run the whole beat at forty times speed and still assert against real timings.
func _wait(seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		await get_tree().process_frame
		elapsed += get_process_delta_time()


func _fade(target: ColorRect, from_alpha: float, to_alpha: float, seconds: float) -> void:
	var elapsed := 0.0
	while elapsed < seconds:
		await get_tree().process_frame
		elapsed += get_process_delta_time()
		var t := clampf(elapsed / maxf(seconds, 0.0001), 0.0, 1.0)
		target.color.a = lerpf(from_alpha, to_alpha, t)
	target.color.a = to_alpha


## Leaves the screen exactly as it was found. Also the landing point for a banner
## interrupted by anything else.
func _settle() -> void:
	_dim.color = Color(0, 0, 0, 0)
	_flash.color = Color(1, 1, 1, 0)
	_kicker.visible = false
	_rule_line.visible = false
	_headline.visible = false
	_subject.visible = false


## Placeholder, exactly as the cinematic's: the call site is wired and ordered,
## it just has nothing to play. Assigning a stream is the whole integration.
func _sfx(stream: AudioStream, label: String) -> void:
	if stream == null:
		DebugLog.debug("discovery", "(no %s sound assigned)" % label)
		return
	AudioManager.play_sfx(stream)

extends Node
## Autoload: the one audio owner that outlives scene changes.
##
## Justified as a singleton because music must survive a scene swap and because
## bus volumes are global player settings. It knows nothing about gameplay —
## callers pass streams in.

const MUSIC_BUS := "Music"
const SFX_BUS := "SFX"

## Concurrent one-shot sounds. Beyond this the oldest voice is recycled.
const SFX_VOICES := 12

var _music: AudioStreamPlayer
var _sfx_voices: Array[AudioStreamPlayer] = []
var _next_voice: int = 0


func _ready() -> void:
	# Audio keeps running while the tree is paused so menu clicks stay audible.
	process_mode = Node.PROCESS_MODE_ALWAYS

	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	_music.bus = MUSIC_BUS
	add_child(_music)

	for i in SFX_VOICES:
		var voice := AudioStreamPlayer.new()
		voice.name = "Sfx%02d" % i
		voice.bus = SFX_BUS
		add_child(voice)
		_sfx_voices.append(voice)


## Starts [param stream] on the music bus. Re-calling with the already playing
## stream is a no-op, so scenes can request their track unconditionally.
func play_music(stream: AudioStream, volume_db: float = 0.0) -> void:
	if stream == null:
		DebugLog.warn("audio", "play_music(null)")
		return
	if _music.stream == stream and _music.playing:
		return
	_music.stream = stream
	_music.volume_db = volume_db
	_music.play()


func stop_music() -> void:
	_music.stop()
	_music.stream = null


func is_music_playing() -> bool:
	return _music.playing


func play_sfx(stream: AudioStream, volume_db: float = 0.0, pitch_scale: float = 1.0) -> void:
	if stream == null:
		DebugLog.warn("audio", "play_sfx(null)")
		return

	var voice := _acquire_voice()
	voice.stream = stream
	voice.volume_db = volume_db
	voice.pitch_scale = pitch_scale
	voice.play()


## 0.0 .. 1.0, applied to a named bus. Values are linear; the mixer is in dB.
func set_bus_volume(bus_name: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if not DebugLog.expect(index != -1, "audio", "Unknown bus '%s'" % bus_name):
		return
	AudioServer.set_bus_volume_db(index, linear_to_db(clampf(linear, 0.0, 1.0)))
	AudioServer.set_bus_mute(index, is_zero_approx(linear))


func get_bus_volume(bus_name: String) -> float:
	var index := AudioServer.get_bus_index(bus_name)
	if index == -1:
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(index))


func _acquire_voice() -> AudioStreamPlayer:
	for i in SFX_VOICES:
		var candidate := _sfx_voices[(_next_voice + i) % SFX_VOICES]
		if not candidate.playing:
			_next_voice = (_next_voice + i + 1) % SFX_VOICES
			return candidate

	# All voices busy: steal the round-robin slot.
	var stolen := _sfx_voices[_next_voice]
	_next_voice = (_next_voice + 1) % SFX_VOICES
	return stolen

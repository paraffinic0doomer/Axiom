class_name FadeTransition
extends CanvasLayer
## Full-screen fade, reusable by anything that needs to hide a cut.
##
## Its own CanvasLayer at a high layer index so it covers the HUD as well as the
## world, and PROCESS_MODE_ALWAYS so a transition still completes if the tree is
## paused underneath it.
##
## Knows nothing about scenes or rooms — it darkens a rectangle. SceneManager
## drives it.

signal faded_out()
signal faded_in()

@export var fade_duration: float = 0.25
@export var fade_colour: Color = Color.BLACK

@onready var _overlay: ColorRect = $Overlay

var _tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_overlay.color = Color(fade_colour, 0.0)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Fades to opaque. Await it: `await fade.fade_out()`.
func fade_out(duration: float = -1.0) -> void:
	await _fade_to(1.0, duration)
	faded_out.emit()


## Fades back to clear. Await it: `await fade.fade_in()`.
func fade_in(duration: float = -1.0) -> void:
	await _fade_to(0.0, duration)
	faded_in.emit()


## Jumps straight to covered/clear with no animation.
func set_covered(covered: bool) -> void:
	_kill_tween()
	_overlay.color = Color(fade_colour, 1.0 if covered else 0.0)


func is_covered() -> bool:
	return _overlay.color.a >= 0.999


func is_clear() -> bool:
	return _overlay.color.a <= 0.001


## Current opacity, 0..1. Mostly useful to tests and debug overlays.
func get_opacity() -> float:
	return _overlay.color.a


func _fade_to(target_alpha: float, duration: float) -> void:
	_kill_tween()

	var time := duration if duration >= 0.0 else fade_duration
	if is_equal_approx(_overlay.color.a, target_alpha) or time <= 0.0:
		_overlay.color = Color(fade_colour, target_alpha)
		return

	_tween = create_tween()
	_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_property(_overlay, "color", Color(fade_colour, target_alpha), time)
	await _tween.finished


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null

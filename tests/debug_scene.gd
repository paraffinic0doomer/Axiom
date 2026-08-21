extends Node2D
## TEMPORARY verification scene — delete once real levels exist.
##
## It renders 1px primitives at exact integer coordinates so pixel-perfect
## rendering can be judged by eye: with nearest filtering and integer stretch
## scaling, every line below is exactly the same thickness and every gap is
## exactly even. Any blur, shimmer or uneven thickness means the pixel pipeline
## is misconfigured.
##
## Kept in tests/ (with its script co-located) because it is scaffolding, not
## shipped content.

const LOGICAL_SIZE := Vector2i(320, 180)
const GRID_STEP := 16

const COLOR_BORDER := Color("e0d8c0")
const COLOR_GRID := Color(1.0, 1.0, 1.0, 0.10)
const COLOR_CHECKER := Color("6cd0ff")
const COLOR_DIAGONAL := Color("ff7a4d")

## Animated sheets shown in the scene, as [Sprite2D] -> frames per second.
const CYCLED_SPRITES := {"Player": 6.0, "FireCore": 4.0}

@onready var _readout: Label = $Readout
@onready var _sprites: Node2D = $Sprites

var _refresh: float = 0.0
var _elapsed: float = 0.0


func _ready() -> void:
	_verify_viewport()
	_refresh_readout()


func _process(delta: float) -> void:
	_elapsed += delta
	_cycle_sprite_frames()

	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = 0.25
		_refresh_readout()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_tree().quit()


func _draw() -> void:
	var w := LOGICAL_SIZE.x
	var h := LOGICAL_SIZE.y

	# 16px reference grid.
	for x in range(GRID_STEP, w, GRID_STEP):
		draw_rect(Rect2(x, 0, 1, h), COLOR_GRID)
	for y in range(GRID_STEP, h, GRID_STEP):
		draw_rect(Rect2(0, y, w, 1), COLOR_GRID)

	# 1px border flush against the viewport edges. If any side is clipped or
	# doubled, the viewport is not exactly LOGICAL_SIZE.
	draw_rect(Rect2(0, 0, w, 1), COLOR_BORDER)
	draw_rect(Rect2(0, h - 1, w, 1), COLOR_BORDER)
	draw_rect(Rect2(0, 0, 1, h), COLOR_BORDER)
	draw_rect(Rect2(w - 1, 0, 1, h), COLOR_BORDER)

	# 1px checkerboard: the strictest test. Uneven cells == non-integer scaling.
	var origin := Vector2i(16, 112)
	for y in 32:
		for x in 32:
			if (x + y) % 2 == 0:
				draw_rect(Rect2(origin.x + x, origin.y + y, 1, 1), COLOR_CHECKER)

	# 1px diagonal: a clean staircase means no filtering is being applied.
	for i in 48:
		draw_rect(Rect2(72 + i, 112 + i, 1, 1), COLOR_DIAGONAL)

	# Solid swatches at odd offsets, to catch half-pixel transform snapping.
	for i in 4:
		draw_rect(Rect2(137 + i * 9, 113, 7, 7), COLOR_BORDER)


## Steps the sheet-backed sprites so the frame slicing can be eyeballed.
func _cycle_sprite_frames() -> void:
	for sprite_name in CYCLED_SPRITES:
		var sprite := _sprites.get_node_or_null(NodePath(sprite_name)) as Sprite2D
		if sprite == null:
			continue
		var fps: float = CYCLED_SPRITES[sprite_name]
		sprite.frame = int(_elapsed * fps) % maxi(sprite.hframes, 1)


func _verify_viewport() -> void:
	var actual := Vector2i(get_viewport().get_visible_rect().size)
	if actual == LOGICAL_SIZE:
		DebugLog.info("verify", "Viewport %dx%d OK" % [actual.x, actual.y])
	else:
		DebugLog.error("verify", "Viewport is %dx%d, expected %dx%d" % [
			actual.x, actual.y, LOGICAL_SIZE.x, LOGICAL_SIZE.y
		])

	var filter := int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter", -1))
	if filter == 0:
		DebugLog.info("verify", "Default texture filter is NEAREST OK")
	else:
		DebugLog.error("verify", "Default texture filter is %d, expected 0 (nearest)" % filter)

	DebugLog.info("verify", "Stretch %s / %s / scale %s" % [
		ProjectSettings.get_setting("display/window/stretch/mode", "?"),
		ProjectSettings.get_setting("display/window/stretch/aspect", "?"),
		ProjectSettings.get_setting("display/window/stretch/scale_mode", "?"),
	])
	DebugLog.info("verify", "Renderer %s | window %s" % [
		RenderingServer.get_video_adapter_api_version(),
		DisplayServer.window_get_size(),
	])


func _refresh_readout() -> void:
	var viewport_size := Vector2i(get_viewport().get_visible_rect().size)
	var window_size := DisplayServer.window_get_size()
	var scale := float(window_size.y) / float(maxi(viewport_size.y, 1))

	_readout.text = "\n".join([
		"AXIOM - DEBUG SCENE",
		"viewport  %d x %d" % [viewport_size.x, viewport_size.y],
		"window    %d x %d  (x%.2f)" % [window_size.x, window_size.y, scale],
		"filter    nearest   stretch  canvas_items/keep/integer",
		"fps       %d" % Engine.get_frames_per_second(),
		"f fullscreen   esc quit",
	])

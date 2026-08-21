class_name DebugLog
extends RefCounted
## Static debug logger for AXIOM.
##
## Deliberately not an autoload: every member is static, so it is reachable
## from any script (including tools and static contexts) without occupying a
## singleton slot or a node in the tree.
##
## Usage:
##     DebugLog.info("boot", "Main ready")
##     DebugLog.warn("rules", "No RuleManager entry for %s" % type)
##
## Filtering:
##     DebugLog.min_level = DebugLog.Level.WARN      # raise the threshold
##     DebugLog.muted_channels = ["audio"]           # silence a channel

enum Level { DEBUG, INFO, WARN, ERROR, SILENT }

## Messages below this level are discarded. Release builds default to WARN so
## that shipped web builds keep the browser console readable.
static var min_level: Level = Level.DEBUG

## Channels listed here are dropped regardless of level.
static var muted_channels: PackedStringArray = PackedStringArray()

## When true, WARN/ERROR are also pushed to the Godot debugger so they show up
## in the editor's Errors tab with a stack trace.
static var forward_to_engine: bool = true

const _LEVEL_NAMES := ["DBG", "INF", "WRN", "ERR"]


static func _static_init() -> void:
	if not OS.is_debug_build():
		min_level = Level.WARN


static func debug(channel: String, message: String) -> void:
	_write(Level.DEBUG, channel, message)


static func info(channel: String, message: String) -> void:
	_write(Level.INFO, channel, message)


static func warn(channel: String, message: String) -> void:
	_write(Level.WARN, channel, message)


static func error(channel: String, message: String) -> void:
	_write(Level.ERROR, channel, message)


## Logs only when [param condition] is false. Returns the condition so it can
## be used as a guard: [code]if not DebugLog.expect(node != null, ...): return[/code]
static func expect(condition: bool, channel: String, message: String) -> bool:
	if not condition:
		_write(Level.ERROR, channel, message)
	return condition


static func _write(level: Level, channel: String, message: String) -> void:
	if level < min_level:
		return
	if channel in muted_channels:
		return

	var line := "[%06d][%s][%s] %s" % [
		Engine.get_process_frames(), _LEVEL_NAMES[level], channel, message
	]

	if level == Level.ERROR:
		printerr(line)
		if forward_to_engine:
			push_error(line)
	else:
		print(line)
		if level == Level.WARN and forward_to_engine:
			push_warning(line)

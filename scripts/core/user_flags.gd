class_name UserFlags
extends RefCounted
## Tiny persisted key/value store for things that must survive a relaunch but
## are not story progression — "has the player seen the intro", later "has the
## player been shown the controls".
##
## Static, so it costs no autoload slot, in the same shape as [DebugLog].
##
## This is **not** a save system. StoryState owns progression and knows how to
## snapshot itself; this file exists because "skippable after the first viewing"
## is meaningless if the flag dies with the process.

const PATH := "user://axiom_flags.cfg"
const SECTION := "flags"

const OPENING_SEEN := &"opening_cinematic_seen"


static func get_flag(key: StringName, default_value: Variant = false) -> Variant:
	var config := ConfigFile.new()
	if config.load(PATH) != OK:
		return default_value
	return config.get_value(SECTION, String(key), default_value)


static func set_flag(key: StringName, value: Variant) -> void:
	var config := ConfigFile.new()
	# Load first so one flag never wipes the others.
	config.load(PATH)
	config.set_value(SECTION, String(key), value)

	var error := config.save(PATH)
	if error != OK:
		DebugLog.warn("flags", "Could not write %s (error %d)" % [PATH, error])


static func has_seen_opening() -> bool:
	return bool(get_flag(OPENING_SEEN, false))


static func mark_opening_seen() -> void:
	set_flag(OPENING_SEEN, true)


## Forgets everything. Used by tests, and by a future "reset progress" option.
static func clear() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

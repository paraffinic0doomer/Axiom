extends Node
## Autoload: the authority on which rules the player has, which are switched on,
## and which are currently acting on the world.
##
## Two layers with different lifetimes, deliberately not merged:
##
## **Availability** — has this rule been discovered, acquired, activated? This is
## player progression. It survives room changes and belongs in a save file.
##
## **Influence** — which [RuleBase] fields are projecting right now? This is
## scene state. A room swap drops the fields that left with the room, because one
## left behind must not keep bending physics in the next; fields the player
## carries stay registered because they are still there. See [method clear].
##
## Both are global by nature: the rules are world-level laws, so *something* has
## to arbitrate when two fields of the same type overlap, and *something* has to
## own progression across rooms. In a networked build that something is the
## server, which is the second reason this shape was chosen — see below.
##
## **Multiplayer compatibility.** Nothing here reads input, touches a node it did
## not receive, or resolves anything from the scene tree. Every mutation is a
## method that returns whether it changed anything and emits a signal describing
## the change, so a server can call the method and clients can drive their UI
## from the signal. The whole availability layer round-trips through
## [method to_dict] / [method from_dict] for a late-joining peer. What is *not*
## here is per-peer ownership: there is one availability table because there is
## one local player. Making it per-peer is a key on these dictionaries, not a
## redesign — no other system stores rule ownership, so no other system has to
## change when it happens.

## Availability layer.
signal rule_discovered(type: Rule.Type)
signal rule_acquired(type: Rule.Type)
signal rule_activated(type: Rule.Type)
signal rule_deactivated(type: Rule.Type)
## Any change to a rule's availability or activation, for listeners that just
## want to re-read (HUD, save prompts) rather than follow each transition.
signal rule_state_changed(type: Rule.Type, availability: Availability, active: bool)

## Influence layer.
signal rule_registered(type: Rule.Type, source: Node)
signal rule_unregistered(type: Rule.Type, source: Node)
## Emitted when a type goes from zero sources to some, or back to zero.
signal rule_active_changed(type: Rule.Type, active: bool)

## How far the player has got with a rule. Monotonic — nothing takes a rule back.
enum Availability {
	UNKNOWN,     ## Never seen. The starting state for all four.
	DISCOVERED,  ## Seen or heard of, but not held. Shows in the HUD as a blank.
	ACQUIRED,    ## Held and usable.
}

## Bumped when the serialised shape changes.
const SAVE_VERSION := 1

## The authored definition of each rule. One hardcoded path per rule is the
## whole registry: adding a fifth rule is an enum entry, a `.tres` and a line
## here. Loaded lazily so a headless test that never mentions Fire never pays
## for loading it.
const DATA_PATHS := {
	Rule.Type.GRAVITY: "res://resources/rules/gravity_rule.tres",
	Rule.Type.TIME: "res://resources/rules/time_rule.tres",
	Rule.Type.FIRE: "res://resources/rules/fire_rule.tres",
	Rule.Type.FREEZE: "res://resources/rules/freeze_rule.tres",
}

## When true, activating a rule deactivates the others — a single-slot AXIOM
## core.
##
## **On by default**, and that is a gameplay decision rather than an
## architectural one. With every acquired rule switched on at once there is no
## such thing as "the rule the player is using": the aiming component has to pick
## one, picking one always picks the same one, and pressing Fire quietly applies
## Gravity. Worse, the player has no way to tell what they are holding. One rule
## at a time makes the number keys mean something and makes the reticle honest.
##
## The architecture still allows several; a level or a difficulty mode can flip
## this and everything downstream behaves.
var exclusive_activation: bool = true

## Rule.Type -> Availability.
var _availability: Dictionary = {}
## Rule.Type -> bool.
var _activated: Dictionary = {}
## Rule.Type -> Array[Node], ordered by registration.
var _sources: Dictionary = {}
## Rule.Type -> RuleData, filled on first request.
var _data_cache: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reset()


## Returns everything to the start of a new game: no rule known, none held, none
## running. [method clear] is the per-room version and leaves progression alone.
func reset() -> void:
	clear(true)
	_availability.clear()
	_activated.clear()
	for type in Rule.Type.values():
		_availability[type] = Availability.UNKNOWN
		_activated[type] = false
	DebugLog.info("rules", "Rule state reset")


# --- authored data ------------------------------------------------------------

## The [RuleData] for a type, or null if it has none authored. Anything that
## needs a rule's name, colour or core sprite goes through here rather than
## loading a path, so the four data files have exactly one place that knows where
## they live.
func get_data(type: Rule.Type) -> RuleData:
	if _data_cache.has(type):
		return _data_cache[type]

	var path: String = DATA_PATHS.get(type, "")
	if path.is_empty() or not ResourceLoader.exists(path):
		DebugLog.warn("rules", "No RuleData for %s" % Rule.name_of(type))
		_data_cache[type] = null
		return null

	var data := load(path) as RuleData
	if data == null:
		DebugLog.error("rules", "%s is not a RuleData" % path)
	elif data.type != type:
		DebugLog.warn("rules", "%s declares %s but is registered as %s" % [
			path, Rule.name_of(data.type), Rule.name_of(type)
		])

	_data_cache[type] = data
	return data


## Display name from the data, falling back to the enum so a HUD is never blank
## because a `.tres` is missing.
func get_display_name(type: Rule.Type) -> String:
	var data := get_data(type)
	if data == null or data.display_name.is_empty():
		return Rule.name_of(type).capitalize()
	return data.display_name


# --- availability -------------------------------------------------------------

## Records that the player now knows this rule exists — read in a log, seen
## behind glass, watched being used. Does not make it usable.
func discover_rule(type: Rule.Type) -> bool:
	return _set_availability(type, Availability.DISCOVERED)


## The player now holds this rule. Implies discovery, so a core picked up without
## a prior sighting still passes through the discovered state and anything
## listening for it fires in order.
func acquire_rule(type: Rule.Type) -> bool:
	return _set_availability(type, Availability.ACQUIRED)


## Switches the rule on. Refuses unless it has been acquired — that guard is here
## rather than at the call sites so no future caller can bypass it.
func activate_rule(type: Rule.Type) -> bool:
	if not is_available(type):
		DebugLog.warn("rules", "Cannot activate %s: %s" % [
			Rule.name_of(type), Availability.keys()[get_availability(type)]
		])
		return false

	if _activated.get(type, false):
		return false

	if exclusive_activation:
		for other in get_activated_rules():
			deactivate_rule(other)

	_activated[type] = true
	DebugLog.info("rules", "%s activated" % Rule.name_of(type))
	rule_activated.emit(type)
	_emit_state(type)
	return true


func deactivate_rule(type: Rule.Type) -> bool:
	if not _activated.get(type, false):
		return false

	_activated[type] = false
	DebugLog.info("rules", "%s deactivated" % Rule.name_of(type))
	rule_deactivated.emit(type)
	_emit_state(type)
	return true


func set_rule_activated(type: Rule.Type, active: bool) -> bool:
	return activate_rule(type) if active else deactivate_rule(type)


func toggle_rule(type: Rule.Type) -> bool:
	return set_rule_activated(type, not is_activated(type))


func deactivate_all() -> void:
	for type in get_activated_rules():
		deactivate_rule(type)


func get_availability(type: Rule.Type) -> Availability:
	return _availability.get(type, Availability.UNKNOWN)


func is_discovered(type: Rule.Type) -> bool:
	return get_availability(type) >= Availability.DISCOVERED


func is_acquired(type: Rule.Type) -> bool:
	return get_availability(type) >= Availability.ACQUIRED


## Whether the rule can be switched on right now. Today that is exactly "has been
## acquired"; it is a separate question from [method is_acquired] because a
## charge meter or a suppression field would answer it differently, and callers
## asking the right question will not need changing when one exists.
func is_available(type: Rule.Type) -> bool:
	return is_acquired(type)


func is_activated(type: Rule.Type) -> bool:
	return _activated.get(type, false)


func get_acquired_rules() -> Array:
	return Rule.all().filter(is_acquired)


func get_discovered_rules() -> Array:
	return Rule.all().filter(is_discovered)


func get_activated_rules() -> Array:
	return Rule.all().filter(is_activated)


func _set_availability(type: Rule.Type, target: Availability) -> bool:
	var current := get_availability(type)
	if current >= target:
		return false

	# Step through, so acquiring an undiscovered rule still announces the
	# discovery. A listener that only cares about first sightings must not miss
	# one because the player found the core before hearing about it.
	var changed := false
	var step := current
	while step < target:
		step = (step + 1) as Availability
		_availability[type] = step
		changed = true
		match step:
			Availability.DISCOVERED:
				DebugLog.info("rules", "%s discovered" % Rule.name_of(type))
				rule_discovered.emit(type)
			Availability.ACQUIRED:
				DebugLog.info("rules", "%s acquired" % Rule.name_of(type))
				rule_acquired.emit(type)

	if changed:
		_emit_state(type)
	return changed


func _emit_state(type: Rule.Type) -> void:
	rule_state_changed.emit(type, get_availability(type), is_activated(type))


# --- influence ----------------------------------------------------------------

## Called by a [RuleBase] when it starts projecting.
func register_rule(type: Rule.Type, source: Node) -> void:
	if not DebugLog.expect(source != null, "rules", "register_rule(%s, null)" % Rule.name_of(type)):
		return

	var list: Array = _sources[type]
	if source in list:
		return

	var was_active := not list.is_empty()
	list.append(source)
	DebugLog.debug("rules", "+%s from %s" % [Rule.name_of(type), source.name])
	rule_registered.emit(type, source)
	if not was_active:
		rule_active_changed.emit(type, true)


func unregister_rule(type: Rule.Type, source: Node) -> void:
	var list: Array = _sources[type]
	var index := list.find(source)
	if index == -1:
		return

	list.remove_at(index)
	DebugLog.debug("rules", "-%s from %s" % [Rule.name_of(type), source.name])
	rule_unregistered.emit(type, source)
	if list.is_empty():
		rule_active_changed.emit(type, false)


## Whether any field of this type is currently projecting. Note this is the
## influence layer: a rule can be acquired and activated with nothing in range,
## and a world artifact can make a rule active that the player has never held.
func is_active(type: Rule.Type) -> bool:
	return not (_sources[type] as Array).is_empty()


func get_sources(type: Rule.Type) -> Array:
	return (_sources[type] as Array).duplicate()


## The most recently registered source, i.e. the one that currently wins.
func get_dominant_source(type: Rule.Type) -> Node:
	var list: Array = _sources[type]
	return list.back() if not list.is_empty() else null


## Drops registrations whose source has left the scene tree. Called by
## SceneManager on a room swap, after the old room has been detached, so the
## fields that went with it cannot leak their influence into the new room.
##
## Sources still in the tree are kept, and that is the point: the fields the
## player carries survive a door as surely as the rules they came from do.
## Pass [param all] to wipe the registry outright.
##
## Progression is untouched either way — the player keeps what they picked up.
func clear(all: bool = false) -> void:
	for type in Rule.Type.values():
		var list: Array = _sources.get(type, [])
		var had := not list.is_empty()

		var kept: Array = []
		if not all:
			for source in list:
				if is_instance_valid(source) and (source as Node).is_inside_tree():
					kept.append(source)

		_sources[type] = kept
		if had and kept.is_empty():
			rule_active_changed.emit(type, false)


# --- serialisation ------------------------------------------------------------

## Plain-data snapshot of the availability layer. Influence is scene state and is
## deliberately excluded: it is rebuilt by the rooms themselves.
##
## Keyed by [member RuleData.id] rather than by enum ordinal, so inserting a
## fifth rule into the middle of the enum cannot silently turn a saved Fire into
## a Freeze.
func to_dict() -> Dictionary:
	var rules: Dictionary = {}
	for type in Rule.Type.values():
		rules[String(_id_of(type))] = {
			"availability": int(get_availability(type)),
			"activated": is_activated(type),
		}
	return {
		"version": SAVE_VERSION,
		"rules": rules,
		"exclusive_activation": exclusive_activation,
	}


## Restores a snapshot, defensively — this data will eventually come off disk.
## Returns false and leaves the state untouched if it is not usable.
func from_dict(data: Dictionary) -> bool:
	if data.is_empty():
		DebugLog.error("rules", "from_dict() with no data")
		return false

	var version := int(data.get("version", 0))
	if version != SAVE_VERSION:
		DebugLog.error("rules", "Rule save version %d, expected %d" % [version, SAVE_VERSION])
		return false

	reset()
	exclusive_activation = bool(data.get("exclusive_activation", false))

	var rules: Dictionary = data.get("rules", {}) if data.get("rules") is Dictionary else {}
	for type in Rule.Type.values():
		var entry: Variant = rules.get(String(_id_of(type)))
		if not (entry is Dictionary):
			continue

		var target := clampi(
			int((entry as Dictionary).get("availability", Availability.UNKNOWN)),
			Availability.UNKNOWN,
			Availability.ACQUIRED
		) as Availability
		_set_availability(type, target)

		if bool((entry as Dictionary).get("activated", false)):
			activate_rule(type)

	DebugLog.info("rules", "Rule state restored (%d acquired)" % get_acquired_rules().size())
	return true


## Stable id for a type: the authored one when there is data, the enum name
## otherwise, so a save written before the data files exist still reads back.
func _id_of(type: Rule.Type) -> StringName:
	var data := get_data(type)
	if data != null and not data.id.is_empty():
		return data.id
	return StringName(Rule.name_of(type).to_lower())

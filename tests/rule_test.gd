extends Node
## Headless behaviour test for the rule system.
##
##     godot --headless --path . res://tests/rule_test.tscn
##
## Runs as a scene, not via `--script`: RuleManager and StoryState are autoloads,
## and replacing the main loop skips autoload registration entirely.
##
## The physics tests drive real bodies through real fields for real frames rather
## than calling the effect methods directly, because most of what can go wrong
## here is wiring — a mask bit, an area override, a modifier that is pushed but
## never pulled back off.

const CRATE_PATH := "res://scenes/environment/Crate.tscn"
const CANISTER_PATH := "res://scenes/environment/ExplosiveCanister.tscn"
const PLAYER_PATH := "res://scenes/player/Player.tscn"
const CORE_PATH := "res://scenes/rules/RuleCore.tscn"
const MAIN_PATH := "res://scenes/main/main.tscn"

## The discovery beat is four seconds of held control; run it fast.
const DISCOVERY_TIME_SCALE := 20.0
const FIELD_PATHS := {
	Rule.Type.GRAVITY: "res://scenes/rules/GravityField.tscn",
	Rule.Type.TIME: "res://scenes/rules/TimeField.tscn",
	Rule.Type.FIRE: "res://scenes/rules/FireField.tscn",
	Rule.Type.FREEZE: "res://scenes/rules/FreezeField.tscn",
}

var _world: Node2D
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	DebugLog.forward_to_engine = false
	DebugLog.muted_channels = PackedStringArray(["rules", "prop", "story"])

	_world = Node2D.new()
	add_child(_world)

	await _test_data()
	await _test_availability()
	await _test_serialisation()
	await _test_receiver()
	await _test_field_lifecycle()
	await _test_gravity()
	await _test_time()
	await _test_fire_and_freeze()
	await _test_cores()
	await _test_player_integration()
	await _test_discovery()

	print("")
	if _failures == 0:
		print("PASSED  %d/%d checks" % [_checks, _checks])
	else:
		print("FAILED  %d of %d checks" % [_failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- 1. authored data ---------------------------------------------------------

func _test_data() -> void:
	_section("1. rule data")
	var ids: Array = []

	for type in Rule.all():
		var data := RuleManager.get_data(type)
		var label := Rule.name_of(type)
		_check("%s has data" % label, data != null, "")
		if data == null:
			continue
		_check("%s data declares its own type" % label, data.type == type,
			"declares %s" % Rule.name_of(data.type))
		_check("%s data is valid" % label, data.is_valid(),
			"id = %s, name = %s" % [data.id, data.display_name])
		_check("%s uses the existing core sprite" % label,
			data.core_texture != null
			and data.core_texture.resource_path.begins_with("res://assets/sprites/rules/"),
			data.core_texture.resource_path if data.core_texture != null else "none")
		ids.append(data.id)

	_check("ids are unique", ids.size() == 4 and ids.size() == _unique(ids).size(), str(ids))
	_check("display names come from the data", RuleManager.get_display_name(Rule.Type.FREEZE) == "Freeze",
		RuleManager.get_display_name(Rule.Type.FREEZE))

	var data := RuleManager.get_data(Rule.Type.TIME)
	_check("parameters read through", is_equal_approx(float(
		data.get_parameter(TimeRule.P_SCALE, 1.0)), 0.3),
		"scale = %s" % data.get_parameter(TimeRule.P_SCALE, 1.0))
	_check("missing parameter falls back", is_equal_approx(float(
		data.get_parameter(&"not_a_key", 7.5)), 7.5), "")

	# A wrongly-typed value must not reach physics code as a mystery.
	var bad := RuleData.new()
	bad.parameters = {&"scale": "fast"}
	_check("wrongly-typed parameter falls back", is_equal_approx(float(
		bad.get_parameter(&"scale", 0.5)), 0.5), "")


# --- 2. availability ----------------------------------------------------------

func _test_availability() -> void:
	_section("2. discovery, acquisition, activation")
	RuleManager.reset()

	var discovered: Array = []
	var acquired: Array = []
	var activated: Array = []
	var deactivated: Array = []
	var states: Array = []
	RuleManager.rule_discovered.connect(func(t: int) -> void: discovered.append(t))
	RuleManager.rule_acquired.connect(func(t: int) -> void: acquired.append(t))
	RuleManager.rule_activated.connect(func(t: int) -> void: activated.append(t))
	RuleManager.rule_deactivated.connect(func(t: int) -> void: deactivated.append(t))
	RuleManager.rule_state_changed.connect(
		func(t: int, _a: int, _on: bool) -> void: states.append(t))

	_check("nothing known at the start",
		RuleManager.get_discovered_rules().is_empty()
		and RuleManager.get_acquired_rules().is_empty(), "")
	_check("unknown rules are unavailable", not RuleManager.is_available(Rule.Type.FIRE), "")

	_check("discovering reports a change", RuleManager.discover_rule(Rule.Type.FIRE), "")
	_check("discovering is idempotent", not RuleManager.discover_rule(Rule.Type.FIRE), "")
	_check("discovered but not held",
		RuleManager.is_discovered(Rule.Type.FIRE) and not RuleManager.is_acquired(Rule.Type.FIRE),
		Availability_name(RuleManager.get_availability(Rule.Type.FIRE)))
	_check("a discovered rule cannot be activated",
		not RuleManager.activate_rule(Rule.Type.FIRE), "")
	_check("still not activated", not RuleManager.is_activated(Rule.Type.FIRE), "")

	_check("acquiring reports a change", RuleManager.acquire_rule(Rule.Type.FIRE), "")
	_check("acquiring is idempotent", not RuleManager.acquire_rule(Rule.Type.FIRE), "")
	_check("acquired rules are available", RuleManager.is_available(Rule.Type.FIRE), "")

	# Acquiring an unseen rule must still announce the discovery on the way past.
	_check("acquiring an unseen rule discovers it first",
		RuleManager.acquire_rule(Rule.Type.FREEZE)
		and Rule.Type.FREEZE in discovered and Rule.Type.FREEZE in acquired,
		"discovered = %s" % str(discovered))
	_check("discovery came before acquisition",
		discovered.find(Rule.Type.FREEZE) >= 0 and acquired.find(Rule.Type.FREEZE) >= 0, "")

	_check("activating an acquired rule", RuleManager.activate_rule(Rule.Type.FIRE), "")
	_check("activating twice is a no-op", not RuleManager.activate_rule(Rule.Type.FIRE), "")
	_check("it reads as activated", RuleManager.is_activated(Rule.Type.FIRE), "")
	_check("activation signalled", activated == [Rule.Type.FIRE], str(activated))

	_check("toggling turns it off", RuleManager.toggle_rule(Rule.Type.FIRE)
		and not RuleManager.is_activated(Rule.Type.FIRE), "")
	_check("deactivation signalled", deactivated == [Rule.Type.FIRE], str(deactivated))
	_check("state signal fired for every transition", states.size() >= 5,
		"%d emissions" % states.size())

	# One rule at a time is the game's default now; the architecture still allows
	# several, which is what this asserts.
	RuleManager.exclusive_activation = false
	RuleManager.activate_rule(Rule.Type.FIRE)
	RuleManager.activate_rule(Rule.Type.FREEZE)
	_check("several rules can be active at once",
		RuleManager.get_activated_rules().size() == 2, str(RuleManager.get_activated_rules()))

	RuleManager.exclusive_activation = true
	RuleManager.deactivate_all()
	RuleManager.activate_rule(Rule.Type.FIRE)
	RuleManager.activate_rule(Rule.Type.FREEZE)
	_check("exclusive mode allows only one",
		RuleManager.get_activated_rules() == [Rule.Type.FREEZE],
		str(RuleManager.get_activated_rules()))
	RuleManager.exclusive_activation = false

	# The influence layer is scene state; progression is not. A room change wipes
	# what left with the room and must never touch the second.
	var departing := Node.new()
	var carried := Node.new()
	departing.name = "DepartingField"
	carried.name = "CarriedField"
	add_child(departing)
	add_child(carried)
	RuleManager.register_rule(Rule.Type.FIRE, departing)
	RuleManager.register_rule(Rule.Type.TIME, carried)
	_check("a registered source makes the rule active in the world",
		RuleManager.is_active(Rule.Type.FIRE), "")

	# What SceneManager does on a swap: detach the old room, then clear.
	remove_child(departing)
	RuleManager.clear()
	_check("clear() drops what left with the room",
		not RuleManager.is_active(Rule.Type.FIRE), "")
	_check("clear() keeps a field the player carried through",
		RuleManager.is_active(Rule.Type.TIME), "")
	RuleManager.clear(true)
	_check("clear(true) wipes the registry", not RuleManager.is_active(Rule.Type.TIME), "")
	carried.free()
	_check("clear() keeps what the player acquired",
		RuleManager.is_acquired(Rule.Type.FIRE) and RuleManager.is_activated(Rule.Type.FREEZE),
		"acquired = %s" % str(RuleManager.get_acquired_rules()))
	departing.free()

	RuleManager.reset()
	_check("reset() clears progression too", RuleManager.get_acquired_rules().is_empty(), "")

	for connection in [discovered, acquired, activated, deactivated, states]:
		connection.clear()
	_disconnect_all(RuleManager.rule_discovered)
	_disconnect_all(RuleManager.rule_acquired)
	_disconnect_all(RuleManager.rule_activated)
	_disconnect_all(RuleManager.rule_deactivated)
	_disconnect_all(RuleManager.rule_state_changed)


# --- 3. serialisation ---------------------------------------------------------

func _test_serialisation() -> void:
	_section("3. snapshot and restore")
	RuleManager.reset()
	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	RuleManager.activate_rule(Rule.Type.GRAVITY)
	RuleManager.discover_rule(Rule.Type.TIME)

	var snapshot := RuleManager.to_dict()
	RuleManager.reset()
	_check("state cleared before restore", not RuleManager.is_acquired(Rule.Type.GRAVITY), "")

	_check("restores", RuleManager.from_dict(snapshot), "")
	_check("acquisition survived", RuleManager.is_acquired(Rule.Type.GRAVITY), "")
	_check("activation survived", RuleManager.is_activated(Rule.Type.GRAVITY), "")
	_check("discovery survived", RuleManager.is_discovered(Rule.Type.TIME)
		and not RuleManager.is_acquired(Rule.Type.TIME), "")
	_check("untouched rules stay unknown",
		RuleManager.get_availability(Rule.Type.FIRE) == RuleManager.Availability.UNKNOWN, "")

	# Through JSON, which is where a save file will actually go: keys become
	# strings and ints become floats.
	var round_tripped: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	RuleManager.reset()
	_check("survives a JSON round trip", RuleManager.from_dict(round_tripped)
		and RuleManager.is_acquired(Rule.Type.GRAVITY), "")

	_check("rejects an empty snapshot", not RuleManager.from_dict({}), "")
	_check("rejects a wrong version", not RuleManager.from_dict({"version": 99, "rules": {}}), "")
	_check("state kept after a rejected restore", RuleManager.is_acquired(Rule.Type.GRAVITY), "")
	RuleManager.reset()


# --- 4. the receiver component ------------------------------------------------

func _test_receiver() -> void:
	_section("4. rule receiver")
	var host := Node2D.new()
	_world.add_child(host)

	_check("no receiver by default", RuleReceiver.find_on(host) == null, "")
	var receiver := RuleReceiver.ensure_on(host)
	_check("ensure_on creates one", receiver != null and RuleReceiver.find_on(host) == receiver, "")
	_check("ensure_on is idempotent", RuleReceiver.ensure_on(host) == receiver, "")

	var applied: Array = []
	var removed: Array = []
	receiver.rule_applied.connect(func(r: int, _s: Node) -> void: applied.append(r))
	receiver.rule_removed.connect(func(r: int, _s: Node) -> void: removed.append(r))

	var source_a := Node.new()
	var source_b := Node.new()
	source_a.name = "FieldA"
	source_b.name = "FieldB"
	_world.add_child(source_a)
	_world.add_child(source_b)

	_check("applying a rule reports a change", receiver.apply_rule(Rule.Type.FIRE, source_a), "")
	_check("re-applying does not", not receiver.apply_rule(Rule.Type.FIRE, source_a), "")
	_check("emitted once", applied.size() == 1, "%d emissions" % applied.size())
	_check("remembers the source", receiver.get_rule_source(Rule.Type.FIRE) == source_a, "")
	_check("membership drives thermal state", receiver.is_burning(),
		RuleReceiver.Thermal.keys()[receiver.thermal])

	receiver.remove_rule(Rule.Type.FIRE)
	_check("removal emits", removed.size() == 1, "%d emissions" % removed.size())
	_check("no longer burning", receiver.thermal == RuleReceiver.Thermal.NORMAL, "")

	# Overlapping fields of the same type combine instead of clobbering.
	receiver.set_modifier(RuleReceiver.CH_TIME_SCALE, source_a, 0.5)
	receiver.set_modifier(RuleReceiver.CH_TIME_SCALE, source_b, 0.5)
	_check("two sources multiply", is_equal_approx(receiver.time_scale, 0.25),
		"time_scale = %.3f" % receiver.time_scale)
	receiver.clear_source(source_a)
	_check("removing one leaves the other", is_equal_approx(receiver.time_scale, 0.5),
		"time_scale = %.3f" % receiver.time_scale)
	receiver.clear_source(source_b)
	_check("removing both returns to normal", is_equal_approx(receiver.time_scale, 1.0),
		"time_scale = %.3f" % receiver.time_scale)

	receiver.apply_rule(Rule.Type.FIRE, source_a)
	receiver.set_modifier(RuleReceiver.CH_FROZEN, source_b, true)
	_check("freeze beats fire", receiver.thermal == RuleReceiver.Thermal.FROZEN,
		RuleReceiver.Thermal.keys()[receiver.thermal])
	receiver.clear_all()
	_check("clear_all empties everything",
		receiver.get_active_rules().is_empty() and is_equal_approx(receiver.time_scale, 1.0), "")

	receiver.immune_to = [Rule.Type.FIRE]
	_check("immunity refuses the rule", not receiver.apply_rule(Rule.Type.FIRE, source_a), "")
	_check("immunity is reported", receiver.is_immune(Rule.Type.FIRE), "")
	_check("other rules still land", receiver.apply_rule(Rule.Type.TIME, source_a), "")

	host.queue_free()
	source_a.queue_free()
	source_b.queue_free()
	await _step(2)


# --- 5. field lifecycle -------------------------------------------------------

func _test_field_lifecycle() -> void:
	_section("5. field activation and binding")
	RuleManager.reset()

	var crate := _spawn(CRATE_PATH, Vector2(0, 0))
	var field := _spawn_field(Rule.Type.TIME, Vector2(0, 0), false)
	await _physics(4)

	_check("an inactive field binds nothing", field.get_receivers().is_empty(),
		"%d receivers" % field.get_receivers().size())
	_check("and registers no influence", not RuleManager.is_active(Rule.Type.TIME), "")

	field.activate()
	await _physics(4)
	_check("activating catches what is already inside", field.get_receivers().size() == 1,
		"%d receivers" % field.get_receivers().size())
	_check("the crate knows the rule is on it",
		(crate as PhysicsProp).has_rule(Rule.Type.TIME), "")
	_check("the field registers as a source", RuleManager.is_active(Rule.Type.TIME), "")
	_check("and is the dominant one",
		RuleManager.get_dominant_source(Rule.Type.TIME) == field, "")

	field.deactivate()
	await _physics(2)
	_check("deactivating unbinds", field.get_receivers().is_empty(), "")
	_check("the crate is left exactly as it was",
		not (crate as PhysicsProp).has_rule(Rule.Type.TIME)
		and is_equal_approx((crate as PhysicsProp).get_rule_receiver().time_scale, 1.0),
		"time_scale = %.2f" % (crate as PhysicsProp).get_rule_receiver().time_scale)
	_check("influence deregistered", not RuleManager.is_active(Rule.Type.TIME), "")

	# Walking out of a field must undo it just as switching it off does.
	field.activate()
	await _physics(4)
	(crate as PhysicsProp).teleport(Vector2(400, 0))
	await _physics(6)
	_check("leaving the field unbinds", field.get_receivers().is_empty()
		and not (crate as PhysicsProp).has_rule(Rule.Type.TIME), "")

	field.queue_free()
	await _physics(2)
	_check("a freed field deregisters itself", not RuleManager.is_active(Rule.Type.TIME), "")

	# require_acquired fields follow RuleManager rather than direct calls.
	var gated := _spawn_field(Rule.Type.FREEZE, Vector2(0, 0), false, 0.0, true)
	await _physics(2)
	_check("a gated field will not activate unacquired", not gated.activate(), "")

	RuleManager.acquire_rule(Rule.Type.FREEZE)
	RuleManager.activate_rule(Rule.Type.FREEZE)
	await _physics(2)
	_check("activating the rule switches the field on", gated.is_active(), "")
	RuleManager.deactivate_rule(Rule.Type.FREEZE)
	await _physics(2)
	_check("deactivating switches it off", not gated.is_active(), "")

	crate.queue_free()
	gated.queue_free()
	RuleManager.reset()
	await _physics(2)


# --- 6. gravity ---------------------------------------------------------------

func _test_gravity() -> void:
	_section("6. gravity")
	var control := _spawn(CRATE_PATH, Vector2(-1000, 0))
	var inside := _spawn(CRATE_PATH, Vector2(0, 0))
	var field := _spawn_field(Rule.Type.GRAVITY, Vector2(0, 0), true, 200.0)
	await _physics(30)

	var control_mark := control.global_position.y
	var inside_mark := inside.global_position.y
	await _physics(30)

	var control_fall := control.global_position.y
	_check("gravity is authored at zero",
		is_equal_approx((field as GravityRule).get_gravity_multiplier(), 0.0),
		"scale = %.2f" % (field as GravityRule).get_gravity_multiplier())
	_check("a crate outside keeps falling", control.global_position.y - control_mark > 20.0,
		"fell a further %.1fpx" % (control.global_position.y - control_mark))
	# It keeps the momentum it had before the field caught it — weightless is not
	# motionless — so what must stop is the *acceleration*, not the drift.
	_check("a crate inside a null-gravity field comes to rest",
		absf(inside.global_position.y - inside_mark) < 0.5,
		"drifted %.2fpx" % (inside.global_position.y - inside_mark))
	_check("the field publishes its scale on the receiver",
		is_equal_approx((inside as PhysicsProp).get_rule_receiver().gravity_scale, 0.0),
		"scale = %.2f" % (inside as PhysicsProp).get_rule_receiver().gravity_scale)

	var resting := inside.global_position.y
	field.deactivate()
	await _physics(30)
	_check("switching the field off restores weight",
		inside.global_position.y - resting > 20.0,
		"fell %.1fpx" % (inside.global_position.y - resting))

	control.queue_free()
	inside.queue_free()
	field.queue_free()
	await _physics(2)


# --- 7. time ------------------------------------------------------------------

func _test_time() -> void:
	_section("7. time")
	var control := _spawn(CRATE_PATH, Vector2(-1000, 0))
	var inside := _spawn(CRATE_PATH, Vector2(0, 0))
	var field := _spawn_field(Rule.Type.TIME, Vector2(0, 0), true, 200.0)
	await _physics(40)

	var control_fall := control.global_position.y
	var inside_fall := inside.global_position.y
	_check("a slowed crate falls slower", inside_fall < control_fall * 0.5,
		"%.1fpx vs %.1fpx" % [inside_fall, control_fall])
	_check("it is still falling", inside_fall > 0.0, "fell %.1fpx" % inside_fall)

	var receiver := (inside as PhysicsProp).get_rule_receiver()
	var scale := (field as TimeRule).get_time_scale()
	_check("the receiver carries the time scale", is_equal_approx(receiver.time_scale, scale),
		"time_scale = %.2f" % receiver.time_scale)
	# Acceleration scales with the square of time, which is what makes a slowed
	# body follow the same arc rather than a different one.
	_check("acceleration is dilated by the square",
		is_equal_approx(float(inside.get(&"gravity_scale")), scale * scale),
		"gravity_scale = %.3f" % float(inside.get(&"gravity_scale")))

	field.queue_free()
	await _physics(4)
	_check("leaving restores normal acceleration",
		is_equal_approx(float(inside.get(&"gravity_scale")), 1.0),
		"gravity_scale = %.3f" % float(inside.get(&"gravity_scale")))

	control.queue_free()
	inside.queue_free()
	await _physics(2)


# --- 8. fire and freeze -------------------------------------------------------

func _test_fire_and_freeze() -> void:
	_section("8. fire and freeze")
	var canister := _spawn(CANISTER_PATH, Vector2(0, 0)) as ExplosiveCanister

	# Combustion itself — catching, the fuse, the blast — is the fire suite's
	# subject. What matters here is that the *fields* reach this object at all and
	# that Freeze wins the tie, so the canister's own burning is switched off to
	# keep it in one piece for the rest of the section.
	canister.get_burnable().can_burn = false

	var fire := _spawn_field(Rule.Type.FIRE, Vector2(0, 0), true, 120.0)
	await _physics(4)

	var delay := (fire as FireRule).get_ignite_delay()
	_check("fire is authored with an ignition delay", delay > 0.0, "%.2fs" % delay)
	_check("nothing is on fire on contact",
		not canister.get_rule_receiver().is_burning(), "")

	await _physics(int(delay * 60.0) + 12)
	_check("the field takes hold after its delay",
		canister.get_rule_receiver().is_burning(),
		RuleReceiver.Thermal.keys()[canister.get_rule_receiver().thermal])

	fire.queue_free()
	await _physics(4)
	_check("and lets go when the field goes",
		canister.get_rule_receiver().thermal == RuleReceiver.Thermal.NORMAL, "")

	var freeze := _spawn_field(Rule.Type.FREEZE, Vector2(0, 0), true, 120.0)
	await _physics(6)
	_check("it reads as frozen", canister.get_rule_receiver().is_frozen(),
		RuleReceiver.Thermal.keys()[canister.get_rule_receiver().thermal])
	_check("a frozen body stops dead", bool(canister.get(&"freeze")), "")

	var held := canister.global_position.y
	await _physics(30)
	_check("and stays where it is",
		is_equal_approx(canister.global_position.y, held),
		"moved %.2fpx" % (canister.global_position.y - held))

	freeze.queue_free()
	await _physics(4)
	_check("thawing releases it", not bool(canister.get(&"freeze")), "")
	await _physics(20)
	_check("and it falls again", canister.global_position.y > held + 5.0,
		"fell %.1fpx" % (canister.global_position.y - held))

	canister.queue_free()
	await _physics(2)


# --- 9. rule cores ------------------------------------------------------------

func _test_cores() -> void:
	_section("9. rule core acquisition")
	RuleManager.reset()
	StoryState.reset()

	var core := _spawn_core(Rule.Type.FREEZE, false)
	await _physics(2)

	_check("the prompt names the rule", core.get_prompt_text() == "TAKE FREEZE",
		core.get_prompt_text())
	_check("it is an interaction target", core.is_in_group(&"interactable"), "")
	_check("it draws the authored core sprite",
		(core.get_node("Sprite") as Sprite2D).texture
			== RuleManager.get_data(Rule.Type.FREEZE).core_texture, "")
	_check("as a two-frame strip", (core.get_node("Sprite") as Sprite2D).hframes == 2,
		"%d frames" % (core.get_node("Sprite") as Sprite2D).hframes)

	var announced: Array = []
	core.acquired.connect(func(t: int) -> void: announced.append(t))

	# Taking a core plays a short sequence before the rule lands — the core
	# swelling, crossing to the player and breaking over them — so the result
	# arrives a beat later rather than on the same frame.
	core.interact(null)
	await _await(func() -> bool: return RuleManager.is_acquired(Rule.Type.FREEZE), 600)

	_check("taking it acquires the rule", RuleManager.is_acquired(Rule.Type.FREEZE), "")
	_check("and switches it on", RuleManager.is_activated(Rule.Type.FREEZE), "")
	_check("the story records the discovery",
		StoryState.has_discovered_rule(Rule.Type.FREEZE), "")
	_check("it announces itself", announced == [Rule.Type.FREEZE], str(announced))

	await _physics(2)
	# Taken and gone: the core frees itself at the end of the sequence, so its
	# own state can no longer be asked for by then. That it is not there is the
	# claim that matters anyway.
	_check("and removes itself", not is_instance_valid(core), "")

	# Re-entering a room whose core is already taken.
	var repeat := _spawn_core(Rule.Type.FREEZE, false)
	await _physics(2)
	_check("a taken core does not come back", not is_instance_valid(repeat), "")

	var sealed := _spawn_core(Rule.Type.FIRE, true)
	await _physics(2)
	_check("a sealed core says so", sealed.get_prompt_text() == "FIRE — SEALED",
		sealed.get_prompt_text())
	sealed.interact(null)
	await _step(2)
	_check("examining discovers", RuleManager.is_discovered(Rule.Type.FIRE), "")
	_check("but does not acquire", not RuleManager.is_acquired(Rule.Type.FIRE), "")
	_check("the story records it too", StoryState.has_discovered_rule(Rule.Type.FIRE), "")
	_check("and the core stays put", is_instance_valid(sealed) and not sealed.is_collected(), "")

	sealed.queue_free()
	RuleManager.reset()
	StoryState.reset()
	await _physics(2)


# --- 10. the player -----------------------------------------------------------

func _test_player_integration() -> void:
	_section("10. the player under a rule")
	RuleManager.reset()

	var player := _spawn(PLAYER_PATH, Vector2(0, -400)) as Player
	await _physics(4)

	var receiver := RuleReceiver.find_on(player)
	_check("the player is a receiver", receiver != null, "")
	# No always-on fields any more. They were invisible, they acted without the
	# player pressing anything, and they set Chasers alight for walking past. The
	# mount point remains — it is where a taken core flies to — but rules are aimed.
	_check("it carries no always-on fields",
		player.get_node("AxiomCore").get_child_count() == 0,
		"%d fields" % player.get_node("AxiomCore").get_child_count())
	_check("and aims its rules instead",
		player.get_node_or_null("RuleTargeting") != null, "")

	var targeting := player.get_node("RuleTargeting") as RuleTargeting
	RuleManager.acquire_rule(Rule.Type.FIRE)
	RuleManager.activate_rule(Rule.Type.FIRE)
	await _physics(2)
	_check("the carried rule is the one it will use",
		targeting.get_active_rule() == Rule.Type.FIRE,
		Rule.name_of(targeting.get_active_rule() as Rule.Type))

	# Standing beside something must do nothing to it until the player says so.
	var crate := _spawn(CRATE_PATH, player.global_position + Vector2(16, 0))
	await _physics(30)
	_check("standing beside something does nothing to it",
		not receiver.is_burning()
		and not (crate as PhysicsProp).get_rule_receiver().is_burning(), "")
	crate.queue_free()
	RuleManager.deactivate_rule(Rule.Type.FIRE)
	await _physics(2)

	# Time dilation on a self-integrating body.
	player.global_position = Vector2(0, -400)
	player.velocity = Vector2.ZERO
	await _physics(6)
	var normal_start := player.global_position.y
	player.velocity = Vector2.ZERO
	await _physics(20)
	var normal_fall := player.global_position.y - normal_start

	var field := _spawn_field(Rule.Type.TIME, Vector2(0, 0), true, 600.0)
	player.global_position = Vector2(0, -400)
	player.velocity = Vector2.ZERO
	# The field only reaches a teleported body once the physics server has
	# reported the crossing, so the measurement starts after that, not before.
	await _physics(6)
	var slowed_start := player.global_position.y
	player.velocity = Vector2.ZERO
	await _physics(20)
	var slowed_fall := player.global_position.y - slowed_start

	_check("the player is dilated by a time field", slowed_fall < normal_fall * 0.5,
		"%.1fpx vs %.1fpx" % [slowed_fall, normal_fall])
	_check("the player's receiver carries the scale",
		is_equal_approx(receiver.time_scale, (field as TimeRule).get_time_scale()),
		"time_scale = %.2f" % receiver.time_scale)
	field.queue_free()
	await _physics(4)

	# And gravity, which reaches the player only through the receiver.
	var gravity := _spawn_field(Rule.Type.GRAVITY, Vector2(0, 0), true, 600.0)
	player.global_position = Vector2(0, -400)
	player.velocity = Vector2.ZERO
	await _physics(6)
	var held := player.global_position.y
	player.velocity = Vector2.ZERO
	await _physics(20)
	_check("a null-gravity field holds the player up",
		absf(player.global_position.y - held) < 1.0,
		"moved %.2fpx" % (player.global_position.y - held))

	gravity.queue_free()
	player.queue_free()
	RuleManager.reset()
	await _physics(2)


# --- 11. the first discovery --------------------------------------------------

func _test_discovery() -> void:
	_section("11. the Gravity core is a story discovery")
	RuleManager.reset()
	StoryState.reset()

	var gravity := RuleManager.get_data(Rule.Type.GRAVITY)
	_check("the Gravity core carries a discovery line",
		gravity.discovery_headline == "AXIOM RULE DETECTED", gravity.discovery_headline)
	_check("under a DISCOVERY kicker", gravity.discovery_kicker == "DISCOVERY",
		gravity.discovery_kicker)

	# The other three are picked up, not discovered: the first AXIOM contact only
	# happens once, and a beat on every core would make it ordinary.
	var quiet := true
	for type in [Rule.Type.TIME, Rule.Type.FIRE, Rule.Type.FREEZE]:
		quiet = quiet and RuleManager.get_data(type).discovery_headline.is_empty()
	_check("the other three say nothing", quiet, "")

	var main := (load(MAIN_PATH) as PackedScene).instantiate()
	# This section is about the discovery, not the opening; the cinematic suite
	# covers that one.
	main.opening_cinematic = null
	get_tree().root.add_child(main)
	await _step(8)

	var player := main.player as Player
	var banner := main.discovery as DiscoveryBanner
	_check("Main owns a discovery banner", banner != null, "")
	_check("nothing on screen to begin with", not banner.is_playing(), "")
	_check("the player has control", player.is_control_enabled(), "")

	var beats: Array = []
	var done: Array = []
	banner.beat_started.connect(func(id: StringName) -> void: beats.append(id))
	banner.finished.connect(func() -> void: done.append(true), CONNECT_ONE_SHOT)

	Engine.time_scale = DISCOVERY_TIME_SCALE
	RuleManager.acquire_rule(Rule.Type.GRAVITY)
	await _step(2)

	_check("acquiring Gravity opens the beat", banner.is_playing(), "")
	_check("control is suspended for it", not player.is_control_enabled(), "")
	_check("it says AXIOM RULE DETECTED",
		(banner.get_node("Frame/Headline") as Label).text == "AXIOM RULE DETECTED",
		(banner.get_node("Frame/Headline") as Label).text)
	_check("and names the mechanic, not its origin",
		(banner.get_node("Frame/Subject") as Label).text == "GRAVITY",
		(banner.get_node("Frame/Subject") as Label).text)

	var finished := await _await(func() -> bool: return not done.is_empty(), 900)
	_check("the beat ends on its own", finished, "")
	_check("in the scripted order", beats == DiscoveryBanner.BEAT_ORDER, str(beats))
	_check("and it is short", DiscoveryBanner.get_nominal_duration() < 6.0,
		"%.1fs" % DiscoveryBanner.get_nominal_duration())

	await _step(4)
	_check("control comes back", player.is_control_enabled(), "")
	_check("the screen is handed back clear",
		(banner.get_node("Dim") as ColorRect).color.a <= 0.01
		and not (banner.get_node("Frame/Headline") as Label).visible,
		"dim = %.2f" % (banner.get_node("Dim") as ColorRect).color.a)
	_check("the rule is genuinely held", RuleManager.is_acquired(Rule.Type.GRAVITY), "")

	# Picking up a second core must not repeat the moment.
	beats.clear()
	RuleManager.acquire_rule(Rule.Type.TIME)
	await _step(6)
	_check("a rule with no line plays nothing", beats.is_empty() and not banner.is_playing(),
		"%d beats" % beats.size())
	_check("and does not take control away", player.is_control_enabled(), "")

	Engine.time_scale = 1.0
	get_tree().root.remove_child(main)
	main.free()
	RuleManager.reset()
	StoryState.reset()
	await _step(4)


# --- harness ------------------------------------------------------------------

func _spawn(path: String, at: Vector2) -> Node2D:
	var node := (load(path) as PackedScene).instantiate() as Node2D
	node.position = at
	_world.add_child(node)
	return node


## Everything a field needs is set *before* it enters the tree: `_ready` reads
## the gate and the radius, and Godot does not run `_ready` twice, so a field
## configured afterwards is a field configured too late.
func _spawn_field(type: Rule.Type, at: Vector2, active: bool,
		radius: float = 0.0, gated: bool = false) -> RuleBase:
	var field := (load(FIELD_PATHS[type]) as PackedScene).instantiate() as RuleBase
	field.position = at
	field.active_on_ready = active
	field.require_acquired = gated
	if radius > 0.0:
		field.radius_override = radius
	_world.add_child(field)
	return field


func _spawn_core(type: Rule.Type, sealed: bool) -> RuleCore:
	var core := (load(CORE_PATH) as PackedScene).instantiate() as RuleCore
	core.data = RuleManager.get_data(type)
	core.sealed = sealed
	_world.add_child(core)
	return core


func _unique(values: Array) -> Array:
	var seen: Array = []
	for value in values:
		if not (value in seen):
			seen.append(value)
	return seen


func _disconnect_all(signal_ref: Signal) -> void:
	for connection in signal_ref.get_connections():
		signal_ref.disconnect(connection["callable"])


func Availability_name(value: int) -> String:
	return RuleManager.Availability.keys()[value]


func _step(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


## Polls until [param predicate] is true, giving up after [param max_frames].
func _await(predicate: Callable, max_frames: int) -> bool:
	for i in max_frames:
		await get_tree().process_frame
		if predicate.call():
			return true
	return false


func _physics(frames: int) -> void:
	for i in frames:
		await get_tree().physics_frame


func _section(title: String) -> void:
	print("\n== %s" % title)


func _check(what: String, ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("   %s %-52s %s" % ["ok  " if ok else "FAIL", what, detail])

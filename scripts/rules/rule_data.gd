class_name RuleData
extends Resource
## The authored definition of one AXIOM rule.
##
## Everything about a rule that a designer should be able to change without
## opening a script lives here: what it is called, what its core looks like, how
## far its influence reaches, how strong it is. The [RuleBase] subclasses supply
## *behaviour* and read their numbers from this.
##
## Common fields are typed exports because they are shared by every rule and
## deserve inspector support. Rule-specific tuning lives in [member parameters],
## a bag of named values whose keys each rule declares as constants — that is
## what keeps a fifth rule from needing a fifth set of exports on this class.
##
## One `.tres` per rule in `res://resources/rules/`; [RuleManager] indexes them
## by [member type] so any system can go from a [enum Rule.Type] to its
## presentation without knowing where the file lives.

## Which of the four this defines. Two data files claiming the same type is a
## configuration error; RuleManager reports it rather than silently picking one.
@export var type: Rule.Type = Rule.Type.GRAVITY

## Stable machine id. Used for saves and, later, for network messages — the enum
## ordinal is not safe to serialise across builds where the enum may be extended.
@export var id: StringName = &""

## Shown to the player.
@export var display_name: String = ""

@export_multiline var description: String = ""

@export_group("Presentation")
## The rule core sprite sheet. Horizontal strip; see [member core_frames].
@export var core_texture: Texture2D
## Frames in that strip.
@export var core_frames: int = 2
## Seconds per frame of the core's idle animation.
@export var core_frame_time: float = 0.35
## Colour for HUD text, prompts and effects. Deliberately *not* applied to the
## core sprite — the art already carries its own colour and modulating it would
## be editing the art at runtime. No gameplay code branches on colour.
@export var tint: Color = Color.WHITE

@export_group("Influence")
## Radius of the field a [RuleBase] of this type projects, in pixels.
@export var radius: float = 48.0
## Seconds a field stays active once switched on. Zero means indefinite.
@export var duration: float = 0.0
## Seconds before the same field can be switched on again.
@export var cooldown: float = 0.0

@export_group("Discovery")
## Headline shown the first time this rule is acquired. **Empty means no beat**,
## which is the default: most rules are picked up, not discovered. The Gravity
## core is the first AXIOM contact and is the one that carries a line.
##
## Authored here rather than written into the banner so that what the game says
## about AXIOM stays in one editable place, and so a designer can change it
## without touching presentation code.
@export var discovery_headline: String = ""

## The small label above the headline.
@export var discovery_kicker: String = "DISCOVERY"

@export_group("Parameters")
## Rule-specific tuning. Keys are declared as constants on the rule class that
## reads them, e.g. [constant GravityRule.P_SCALE].
@export var parameters: Dictionary = {}


## Reads a tuning value, falling back to the rule's own default when the data
## file does not override it. Every rule reads its parameters through here, so a
## half-authored `.tres` degrades to sane defaults instead of erroring.
func get_parameter(key: StringName, default_value: Variant) -> Variant:
	if not parameters.has(key):
		return default_value
	var value: Variant = parameters[key]
	# Typed default, untyped dictionary: refuse a value of the wrong type rather
	# than letting it reach physics code as a mystery.
	if typeof(value) != typeof(default_value):
		DebugLog.warn("rules", "%s parameter '%s' is %s, expected %s" % [
			display_name, key, type_string(typeof(value)), type_string(typeof(default_value))
		])
		return default_value
	return value


func has_parameter(key: StringName) -> bool:
	return parameters.has(key)


func is_valid() -> bool:
	return not id.is_empty() and not display_name.is_empty()


func _to_string() -> String:
	return "RuleData(%s)" % (display_name if not display_name.is_empty() else Rule.name_of(type))

class_name DamageInfo
extends RefCounted
## One package of harm, on its way from something to something else.
##
## A value, not a system: it carries what happened and leaves what it *means* to
## the [Damageable] receiving it. That is what keeps fire damage out of the enemy
## script and explosion damage out of the crate — nothing that deals damage knows
## what it is hitting, and nothing that takes damage knows what hit it beyond the
## type on this object.
##
## Three shapes, built through the static constructors so call sites read as
## English:
##
##     DamageInfo.instant(12.0, DamageInfo.Type.EXPLOSION, self)
##     DamageInfo.over_time(6.0, 3.0, DamageInfo.Type.FIRE, self)
##     DamageInfo.instant(...).with_knockback(direction * 240.0)

enum Type {
	GENERIC,    ## Unattributed. The default.
	FIRE,       ## Burning, from the Fire rule or from something already alight.
	EXPLOSION,  ## A blast. Usually carries knockback.
	IMPACT,     ## Physical contact.
}

## Damage per application, or per second while [member duration] runs.
var amount: float = 0.0
var type: Type = Type.GENERIC

## Seconds to spread [member amount] over. Zero means apply it all at once.
var duration: float = 0.0

## Impulse handed to the target if it can move. Zero means none.
var knockback: Vector2 = Vector2.ZERO

## Whatever dealt it. May be null, and may be freed by the time anything reads
## it, so check validity before touching.
var source: Node = null

## Distinguishes one continuous effect from another on the same target, so a
## second fire application refreshes the first instead of stacking two burns.
## Defaults to the type name.
var tag: StringName = &""


static func instant(damage: float, damage_type: Type = Type.GENERIC, from: Node = null) -> DamageInfo:
	var info := DamageInfo.new()
	info.amount = damage
	info.type = damage_type
	info.source = from
	return info


## [param per_second] for [param seconds]. The total is the product; a burn that
## is interrupted has dealt only what it had time to deal.
static func over_time(per_second: float, seconds: float,
		damage_type: Type = Type.GENERIC, from: Node = null) -> DamageInfo:
	var info := DamageInfo.new()
	info.amount = per_second
	info.duration = maxf(seconds, 0.0)
	info.type = damage_type
	info.source = from
	return info


func with_knockback(impulse: Vector2) -> DamageInfo:
	knockback = impulse
	return self


func with_tag(value: StringName) -> DamageInfo:
	tag = value
	return self


func is_over_time() -> bool:
	return duration > 0.0


## The tag this effect is filed under on the target.
func get_tag() -> StringName:
	return tag if not tag.is_empty() else StringName(Type.keys()[type])


## Total damage if it runs to completion.
func get_total() -> float:
	return amount * duration if is_over_time() else amount


func duplicate_info() -> DamageInfo:
	var copy := DamageInfo.new()
	copy.amount = amount
	copy.type = type
	copy.duration = duration
	copy.knockback = knockback
	copy.source = source
	copy.tag = tag
	return copy


func _to_string() -> String:
	if is_over_time():
		return "DamageInfo(%.1f/s for %.1fs, %s)" % [amount, duration, Type.keys()[type]]
	return "DamageInfo(%.1f, %s)" % [amount, Type.keys()[type]]

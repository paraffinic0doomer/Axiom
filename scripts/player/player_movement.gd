class_name PlayerMovement
extends Resource
## Every value that decides how the player feels, in one editable place.
##
## This is a Resource rather than constants in Player.gd for two reasons: it can
## be tuned live in the inspector while the game runs, and a rule artifact will
## eventually need to alter these numbers (a Gravity core re-weighting fall
## speed, a Time core rescaling acceleration) without reaching into the player's
## internals. Swapping or duplicating the resource is the seam for that.
##
## Units are pixels and seconds throughout, at the game's 320x180 logical scale.

@export_group("Horizontal")

## Top running speed. ~2.9s to cross the 320px screen.
@export var max_speed: float = 110.0

## Ground accel is deliberately steep — full speed in ~0.1s. Slow acceleration
## is the single biggest source of "floaty" feel.
@export var ground_acceleration: float = 1100.0
@export var ground_deceleration: float = 1500.0

## Air control is weaker than ground control, but not absent; being unable to
## adjust mid-jump reads as unresponsive rather than as weight.
@export var air_acceleration: float = 800.0
@export var air_deceleration: float = 550.0

## Extra acceleration applied when input opposes current velocity, so reversing
## direction snaps instead of drifting through zero.
@export var turn_multiplier: float = 2.0

@export_group("Jump")

## Peak height of a full-held jump, in pixels. The player is ~49px tall, so this
## clears a little over one body height.
@export var jump_height: float = 52.0

## Asymmetric arc: falling faster than rising is what makes a jump feel snappy
## instead of moon-like. Gravity is derived from these two times, not set
## directly, so the jump keeps its shape when the height is retuned.
@export var jump_rise_time: float = 0.34
@export var jump_fall_time: float = 0.26

## Velocity retained when jump is released early, giving a variable-height jump.
@export_range(0.0, 1.0) var jump_release_damping: float = 0.45

@export var max_fall_speed: float = 400.0

@export_group("Forgiveness")

## Grace period to still jump just after walking off a ledge.
@export var coyote_time: float = 0.10

## Grace period for a jump pressed just before landing.
@export var jump_buffer_time: float = 0.12

@export_group("Animation")

## Horizontal speed above which the walk animation plays.
@export var walk_animation_threshold: float = 5.0


## Negative — screen space has +Y pointing down.
func get_jump_velocity() -> float:
	return -2.0 * jump_height / maxf(jump_rise_time, 0.001)


func get_rise_gravity() -> float:
	return 2.0 * jump_height / pow(maxf(jump_rise_time, 0.001), 2.0)


func get_fall_gravity() -> float:
	return 2.0 * jump_height / pow(maxf(jump_fall_time, 0.001), 2.0)

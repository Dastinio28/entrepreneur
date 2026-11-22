class_name FootstepLogic
extends RefCounted
## Footstep timing locked to the founder's locomotion clips: a step lands twice per animation
## cycle (walk cycle 0.667 s, sprint cycle 0.5 s in the Kenney Mini Characters), so the cadence
## follows the same speed the animation blend uses.

const WALK_CYCLE: float = 2.0 / 3.0
const SPRINT_CYCLE: float = 0.5
const MIN_SPEED: float = 0.6


static func _run_blend(speed: float) -> float:
	return clampf((speed - CharacterRig.WALK_SPEED) / (CharacterRig.RUN_SPEED - CharacterRig.WALK_SPEED), 0.0, 1.0)


## Seconds between two footfalls at a ground speed (m/s); 0 when the founder is not walking.
static func step_interval(speed: float) -> float:
	if speed < MIN_SPEED:
		return 0.0
	return lerpf(WALK_CYCLE, SPRINT_CYCLE, _run_blend(speed)) * 0.5


## Advances the step phase (0..1) by `delta`. Returns [new phase, whether a footfall happened].
static func advance(phase: float, delta: float, speed: float) -> Array:
	var interval: float = step_interval(speed)
	if interval <= 0.0:
		return [0.5, false] # primed so the first step after standing still lands soon
	var next: float = phase + delta / interval
	if next >= 1.0:
		return [fmod(next, 1.0), true]
	return [next, false]


## Loudness (dB) for a footfall: running is louder than walking.
static func step_volume_db(speed: float) -> float:
	return lerpf(-12.0, -6.0, _run_blend(speed))

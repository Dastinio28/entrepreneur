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


## Loudness offset (dB) for a footfall against the normalised files (-24 LUFS): walking sits
## 1.5 dB under them, running 1.5 dB over, so the mix spans about -25.5 to -22.5 LUFS and the
## loudest transient stays under -1 dBTP.
static func step_volume_db(speed: float) -> float:
	return lerpf(-1.5, 1.5, _run_blend(speed))


## In the walk and sprint clips both feet land on the root's lowest point: at phase 0.0 and 0.5
## of the cycle. True when the animation moved across one of those points between two frames.
static func footfall_crossed(previous_phase: float, phase: float) -> bool:
	return int(floorf(previous_phase * 2.0)) != int(floorf(phase * 2.0))

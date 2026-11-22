class_name AudioZones
extends RefCounted
## Where the founder is, in audio terms: inside the office (wood floor, room tone) or out on the
## street (concrete, traffic). Pure functions over a world position, unit tested.

const ROOM_HALF_X: float = 4.0
const ROOM_HALF_Z: float = 3.0
## Metres outside the walls over which the office tone fades out and the street comes up.
const CROSSFADE_DISTANCE: float = 3.0
## How much of the street bed leaks in through the windows while indoors.
const STREET_BLEED: float = 0.3

const WOOD: String = "wood"
const CONCRETE: String = "concrete"


static func is_indoor(pos: Vector3) -> bool:
	return absf(pos.x) < ROOM_HALF_X and absf(pos.z) < ROOM_HALF_Z


## Floor material under a world position: oak boards in the office, concrete outside.
static func surface_at(pos: Vector3) -> String:
	return WOOD if is_indoor(pos) else CONCRETE


## 1.0 deep inside the office, 0.0 well out in the street, smooth in between.
static func indoor_factor(pos: Vector3) -> float:
	var dx: float = maxf(absf(pos.x) - ROOM_HALF_X, 0.0)
	var dz: float = maxf(absf(pos.z) - ROOM_HALF_Z, 0.0)
	var outside: float = sqrt(dx * dx + dz * dz)
	return 1.0 - smoothstep(0.0, CROSSFADE_DISTANCE, outside)


## Linear levels [office tone, street bed] for an indoor factor.
static func ambience_levels(indoor: float) -> Array[float]:
	var f: float = clampf(indoor, 0.0, 1.0)
	return [f, lerpf(1.0, STREET_BLEED, f)]

class_name DayNightCycle
extends Node
## Time of day in the world, driven by the game clock: `set_game_hours(h)` (0-24, fractional) moves
## the sun along its arc (east at 06:00, south at 13:00, west at 20:00), shifts its colour and the
## sky, ambient light and fog from day to night, switches the street lamps and lights the windows.
## Night is 22:00-06:00 (the server's definition); lamps already come on at dusk. A moon (the same
## light, cool and dim, without shadows) keeps the night readable. Pure maths are static and tested.

const NIGHT_START: float = 22.0
const NIGHT_END: float = 6.0
const SUNRISE: float = 6.0
const SUNSET: float = 20.0
const MAX_ELEVATION: float = 62.0
const DAY_SUN_ENERGY: float = 2.2
const MOON_ENERGY: float = 0.22
const MOON_COLOR: Color = Color("#9DB2DE")
const SUN_HIGH: Color = Color("#FFF0D8")
const SUN_LOW: Color = Color("#FF9F5E")
const AMBIENT_DAY: Color = Color("#FFE9D2")
const AMBIENT_NIGHT: Color = Color("#2B3754")
const FOG_DAY: Color = Color("#CFE0EE")
const FOG_NIGHT: Color = Color("#121A28")
## Sky brightness changes are applied in steps so the sky radiance is not rebuilt every frame.
const SKY_STEP: float = 0.02

var sun: DirectionalLight3D
var environment: Environment
var lamps: CityLamps
var hours: float = 10.0
var _sky_energy: float = -1.0
var _shadows_wanted: bool = true


## Hooks the cycle to the scene's sun, environment and lamps (any may be null in tests).
func setup(sun_light: DirectionalLight3D, env: Environment, city_lamps: CityLamps, start_hours: float = 10.0) -> void:
	name = "DayNightCycle"
	sun = sun_light
	environment = env
	lamps = city_lamps
	_shadows_wanted = sun != null and sun.shadow_enabled
	var forced: String = OS.get_environment("ENTREPRENEUR_HOUR") # developer override for screenshots
	hours = float(forced) if forced.is_valid_float() else start_hours


func _ready() -> void:
	set_game_hours(hours)


## Sets the time of day (wraps into 0-24) and updates every light.
func set_game_hours(h: float) -> void:
	hours = fposmod(h, 24.0)
	_apply()


func is_night() -> bool:
	return is_night_hour(hours)


## True between 22:00 and 06:00.
static func is_night_hour(h: float) -> bool:
	var t: float = fposmod(h, 24.0)
	return t >= NIGHT_START or t < NIGHT_END


## Sun height above the horizon in degrees (negative below it).
static func sun_elevation_deg(h: float) -> float:
	var t: float = fposmod(h, 24.0)
	if t >= SUNRISE and t <= SUNSET:
		return sin((t - SUNRISE) / (SUNSET - SUNRISE) * PI) * MAX_ELEVATION
	var night_phase: float = fposmod(t - SUNSET, 24.0) / (24.0 - (SUNSET - SUNRISE))
	return -sin(night_phase * PI) * 40.0


## Compass yaw of the sun's light (degrees): 90 at sunrise (east), 0 at the day's middle (south),
## -90 at sunset (west).
static func sun_yaw_deg(h: float) -> float:
	var phase: float = clampf((fposmod(h, 24.0) - SUNRISE) / (SUNSET - SUNRISE), 0.0, 1.0)
	return lerpf(90.0, -90.0, phase)


## 0 at night, 1 in full daylight; smooth through dawn and dusk.
static func daylight(h: float) -> float:
	return smoothstep(-6.0, 12.0, sun_elevation_deg(h))


static func lamps_on(h: float) -> bool:
	return daylight(h) < 0.4


## How brightly windows glow (0 by day, 1 deep at night).
static func window_glow(h: float) -> float:
	return 1.0 - smoothstep(-4.0, 10.0, sun_elevation_deg(h))


func _apply() -> void:
	var elevation: float = sun_elevation_deg(hours)
	var light: float = daylight(hours)
	var night: float = 1.0 - light
	if sun != null:
		if elevation > -2.0:
			sun.rotation_degrees = Vector3(-maxf(elevation, 4.0), sun_yaw_deg(hours), 0.0)
			var low: float = 1.0 - smoothstep(4.0, 30.0, elevation)
			sun.light_color = SUN_HIGH.lerp(SUN_LOW, low)
			sun.light_energy = maxf(DAY_SUN_ENERGY * smoothstep(-2.0, 14.0, elevation), MOON_ENERGY)
			sun.shadow_enabled = _shadows_wanted
		else:
			sun.rotation_degrees = Vector3(-48.0, 35.0, 0.0)
			sun.light_color = MOON_COLOR
			sun.light_energy = MOON_ENERGY
			sun.shadow_enabled = false
	if environment != null:
		environment.ambient_light_color = AMBIENT_DAY.lerp(AMBIENT_NIGHT, night)
		environment.ambient_light_energy = lerpf(0.8, 0.45, night)
		environment.ambient_light_sky_contribution = lerpf(0.55, 0.15, night)
		environment.fog_light_color = FOG_DAY.lerp(FOG_NIGHT, night)
		var sky_energy: float = snappedf(lerpf(1.0, 0.06, night), SKY_STEP)
		if not is_equal_approx(sky_energy, _sky_energy):
			_sky_energy = sky_energy
			environment.background_energy_multiplier = sky_energy
	if lamps != null:
		lamps.set_lit(lamps_on(hours))
	var glow: float = window_glow(hours)
	WindowGlow.set_energy(glow * 1.8)
	CityMaterials.set_night_glow(glow)

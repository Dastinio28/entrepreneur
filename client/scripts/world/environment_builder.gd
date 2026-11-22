class_name EnvironmentBuilder
extends RefCounted
## Sky, sun, tonemapping and post effects for the world. The sky is a Poly Haven HDRI
## (CC0, 2k) that also lights and reflects on the scene; the sun adds the soft shadows.

const HDRI_PATH: String = "res://assets/hdri/kloofendal_partly_cloudy_2k.hdr"

var sun: DirectionalLight3D
var environment: Environment


## Adds a WorldEnvironment and the sun to `parent`.
func build(parent: Node3D, quality: Dictionary) -> void:
	environment = _make_environment(quality)
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = environment
	parent.add_child(world_env)
	sun = _make_sun(quality)
	parent.add_child(sun)


func _make_environment(quality: Dictionary) -> Environment:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	var hdri: Texture2D = load(HDRI_PATH) as Texture2D
	if hdri != null:
		var panorama: PanoramaSkyMaterial = PanoramaSkyMaterial.new()
		panorama.panorama = hdri
		sky.sky_material = panorama
	else:
		sky.sky_material = _fallback_sky()
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky
	# Half sky, half warm colour: the cool sky alone leaves shaded walls grey-blue.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#FFE9D2")
	env.ambient_light_sky_contribution = 0.55
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Filmic response without the grey wash: AgX keeps the warm oak and the saturated sky.
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 0.92
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.14
	env.adjustment_saturation = 1.2
	env.ssao_enabled = bool(quality["ssao"])
	env.ssao_radius = 0.9
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.4
	env.ssao_light_affect = 0.25
	env.glow_enabled = bool(quality["glow"])
	env.glow_intensity = 0.55
	env.glow_strength = 0.9
	env.glow_bloom = 0.04
	for level: int in range(7):
		env.set_glow_level(level, 1.0 if level == 2 or level == 4 else 0.0)
	env.glow_hdr_threshold = 1.15
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = Color("#CFE0EE")
	env.fog_density = 0.0035
	env.fog_sky_affect = 0.12
	env.fog_aerial_perspective = 0.35
	return env


func _fallback_sky() -> ProceduralSkyMaterial:
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#5C8FD6")
	sky_mat.sky_horizon_color = Color("#CFE0F2")
	sky_mat.ground_horizon_color = Color("#CFE0F2")
	return sky_mat


func _make_sun(quality: Dictionary) -> DirectionalLight3D:
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.name = "Sun"
	# Late-morning sun from the street's left: it slants through the office windows.
	light.rotation_degrees = Vector3(-46.0, -50.0, 0.0)
	light.light_energy = 2.2
	light.light_color = Color("#FFF0D8")
	light.light_angular_distance = 1.2
	light.shadow_enabled = true
	light.shadow_bias = 0.04
	light.shadow_normal_bias = 1.2
	light.shadow_blur = 1.0
	match int(quality["shadow_splits"]):
		1:
			light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		2:
			light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		_:
			light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_max_distance = float(quality["shadow_distance"])
	light.directional_shadow_split_1 = 0.2
	return light

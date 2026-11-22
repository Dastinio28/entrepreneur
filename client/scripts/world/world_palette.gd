class_name WorldPalette
extends RefCounted
## Colour grading of the CC0 furniture kit. The kit ships pastel flat colours; the game wants
## warm light oak, off-white walls and charcoal accents (GDD 4.3). Surfaces are matched by the
## kit's material names; callers can override any name for one placement (for example a sofa
## upholstered in a different colour). The kit's materials themselves are never modified.

const OAK: Color = Color("#D9B98E")
const WALNUT: Color = Color("#8A6240")
const PAINT: Color = Color("#EFE9E0")
const CHARCOAL: Color = Color("#2A2E35")
const SLATE: Color = Color("#4B5565")
const STEEL: Color = Color("#BFC5CC")
const LEAF: Color = Color("#4E9A5B")
const ACCENT: Color = Color("#4C8DFF")
const TERRACOTTA: Color = Color("#C46A49")
const SAND: Color = Color("#D9CDBA")
const WARM_TINT: Color = Color(1.06, 0.99, 0.9)
## Recolour "glass" with this for opaque tinted glass that glows at night (closed homes).
const OPAQUE_GLASS: Color = Color("#2E3B4C")

const DEFAULTS: Dictionary = {
	"wood": OAK,
	"woodDark": WALNUT,
	"_defaultMat": PAINT,
	"carpet": SLATE,
	"carpetBlue": Color("#5E86C9"),
	"carpetDarker": Color("#7B6D63"),
	"carpetWhite": Color("#EDE8E0"),
	"metal": STEEL,
	"metalMedium": Color("#59606B"),
	"metalDark": Color("#363D49"),
	"metalLight": Color("#E4E6E8"),
	"plant": LEAF,
	"fur": SAND,
}

static var _material_cache: Dictionary = {}


## Replaces the surface materials of every mesh below `model` with graded copies.
static func apply(model: Node, overrides: Dictionary = {}) -> void:
	for mi: MeshInstance3D in AssetLibrary.meshes_of(model):
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var source: Material = mi.mesh.surface_get_material(i)
			if not (source is BaseMaterial3D):
				continue
			var key: String = source.resource_name
			var color: Variant = overrides.get(key, DEFAULTS.get(key))
			if color == null and key != "glass" and key != "lamp":
				continue
			mi.set_surface_override_material(i, _graded(source as BaseMaterial3D, key, color))


## Warm tint for the city, nature and car kits (their colour atlases lean cold and grey). Models
## of one kit share one material per atlas (or per flat colour), so merged city cells keep few
## surfaces. `glow_kit` names a building kit whose windows light up at night (WindowGlow).
static func warm(model: Node, glow_kit: String = "") -> void:
	for mi: MeshInstance3D in AssetLibrary.meshes_of(model):
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var source: Material = mi.mesh.surface_get_material(i)
			if not (source is BaseMaterial3D):
				continue
			var cache_key: String = "warm:%s:%s" % [_share_key(source as BaseMaterial3D), glow_kit]
			if not _material_cache.has(cache_key):
				var tinted: StandardMaterial3D = (source as BaseMaterial3D).duplicate() as StandardMaterial3D
				tinted.albedo_color = (source as BaseMaterial3D).albedo_color * WARM_TINT
				tinted.roughness = 0.85
				tinted.metallic_specular = 0.3
				if glow_kit != "":
					WindowGlow.enable(tinted, glow_kit)
				_material_cache[cache_key] = tinted
			mi.set_surface_override_material(i, _material_cache[cache_key])


## Materials that look the same share one key: same name, same atlas, same flat colour.
static func _share_key(source: BaseMaterial3D) -> String:
	var texture: Texture2D = source.albedo_texture
	var texture_key: String = ""
	if texture != null:
		texture_key = texture.resource_path if texture.resource_path != "" else str(texture.get_instance_id())
	return "%s|%s|%s" % [source.resource_name, texture_key, source.albedo_color.to_html()]


static func _graded(source: BaseMaterial3D, key: String, color: Variant) -> StandardMaterial3D:
	var cache_key: String = "%s:%s" % [key, str(color)]
	if _material_cache.has(cache_key):
		return _material_cache[cache_key]
	var m: StandardMaterial3D = source.duplicate() as StandardMaterial3D
	if color is Color:
		m.albedo_color = color
	m.roughness = 0.78
	m.metallic = 0.0
	m.metallic_specular = 0.35
	match key:
		"glass":
			if color is Color:
				# Opaque tinted glass of a closed home: glows warm at night.
				m.roughness = 0.15
				m.metallic_specular = 0.8
				WindowGlow.register(m)
			else:
				m.albedo_color = Color(0.72, 0.86, 0.95, 0.22)
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.roughness = 0.04
				m.metallic_specular = 0.8
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"lamp":
			m.albedo_color = Color("#FFE9C2")
			m.emission_enabled = true
			m.emission = Color("#FFC878")
			m.emission_energy_multiplier = 1.6
		"metal", "metalLight":
			m.roughness = 0.45
			m.metallic = 0.35
		"wood", "woodDark":
			m.roughness = 0.62
		"plant":
			m.roughness = 0.9
	_material_cache[cache_key] = m
	return m

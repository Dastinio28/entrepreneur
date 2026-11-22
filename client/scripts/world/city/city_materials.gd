class_name CityMaterials
extends RefCounted
## Shared materials for the procedural parts of the city (roads, sidewalks, paving, lawns, signs,
## lamp heads). One instance per kind so merged cells keep one surface per kind. Grain textures
## are generated in code (deterministic, no third-party material) and mapped in world space.

const COLORS: Dictionary = {
	"asphalt": Color("#3A3D44"),
	"sidewalk": Color("#B9B4AA"),
	"curb": Color("#8E8A84"),
	"paving": Color("#C9B9A0"),
	"plaza": Color("#D8CBB3"),
	"grass": Color("#7FA36A"),
	"lawn": Color("#8DB874"),
	"path": Color("#CDBB98"),
	"paint": Color("#ECEBE6"),
	"paint_yellow": Color("#E8B23D"),
	"water": Color("#3F7FA6"),
	"court": Color("#C4674E"),
	"court_line": Color("#F2EEE6"),
	"concrete": Color("#A7A9AC"),
	"metal": Color("#4A5160"),
	"wood": Color("#9B6B43"),
	"sign_plate": Color("#1D232C"),
	"roof": Color("#3B414B"),
	"hedge": Color("#4F7F45"),
	"fence": Color("#5C6470"),
	"taxi_yellow": Color("#F2C230"),
	"glass_dark": Color("#2E3B4C"),
}
## Kinds that get a world-space grain texture.
const GRAINED: Array[String] = ["asphalt", "sidewalk", "paving", "plaza", "grass", "lawn", "path", "concrete"]

static var _cache: Dictionary = {}
static var _grain: ImageTexture
## Emissive lamp heads and signs that light up at night (energy driven by DayNightCycle).
static var night_emitters: Array[StandardMaterial3D] = []


static func get_material(kind: String) -> StandardMaterial3D:
	if _cache.has(kind):
		return _cache[kind]
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.resource_name = "city_%s" % kind
	m.albedo_color = COLORS.get(kind, Color.MAGENTA)
	m.roughness = 0.92
	m.metallic_specular = 0.25
	if GRAINED.has(kind):
		m.albedo_texture = grain()
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * (0.18 if kind == "asphalt" else 0.3)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	match kind:
		"water":
			m.roughness = 0.08
			m.metallic_specular = 0.9
		"metal":
			m.roughness = 0.5
			m.metallic = 0.4
		"paint", "paint_yellow", "court_line":
			m.roughness = 0.7
		"glass_dark":
			m.roughness = 0.15
			m.metallic_specular = 0.8
	_cache[kind] = m
	return m


## An unshaded-looking emissive material that glows at night (lamp heads, sign faces).
static func emitter(kind: String, color: Color, day_energy: float = 0.0) -> StandardMaterial3D:
	var key: String = "emit:%s" % kind
	if _cache.has(key):
		return _cache[key]
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.resource_name = "city_emit_%s" % kind
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = day_energy
	m.set_meta("day_energy", day_energy)
	m.roughness = 0.6
	_cache[key] = m
	night_emitters.append(m)
	return m


## A flat colour material (signs, fences, props), cached by colour.
static func flat(color: Color, roughness: float = 0.8) -> StandardMaterial3D:
	var key: String = "flat:%s:%.2f" % [color.to_html(), roughness]
	if _cache.has(key):
		return _cache[key]
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic_specular = 0.3
	_cache[key] = m
	return m


## A soft grey grain (multiplied with the albedo colour): value noise at two scales, tileable.
static func grain() -> ImageTexture:
	if _grain != null:
		return _grain
	var size: int = 128
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242
	var coarse: PackedFloat32Array = PackedFloat32Array()
	coarse.resize(16 * 16)
	for i: int in range(coarse.size()):
		coarse[i] = rng.randf()
	var image: Image = Image.create(size, size, false, Image.FORMAT_L8)
	for y: int in range(size):
		for x: int in range(size):
			var cx: float = float(x) / size * 16.0
			var cy: float = float(y) / size * 16.0
			var x0: int = int(cx) % 16
			var y0: int = int(cy) % 16
			var fx: float = smoothstep(0.0, 1.0, cx - floorf(cx))
			var fy: float = smoothstep(0.0, 1.0, cy - floorf(cy))
			var top: float = lerpf(coarse[y0 * 16 + x0], coarse[y0 * 16 + (x0 + 1) % 16], fx)
			var bottom: float = lerpf(coarse[((y0 + 1) % 16) * 16 + x0], coarse[((y0 + 1) % 16) * 16 + (x0 + 1) % 16], fx)
			var value: float = 0.86 + 0.1 * lerpf(top, bottom, fy) + rng.randf_range(-0.04, 0.04)
			image.set_pixel(x, y, Color(value, value, value))
	image.generate_mipmaps()
	_grain = ImageTexture.create_from_image(image)
	return _grain


## Sets the night glow of every emitter (0 = day look).
static func set_night_glow(amount: float) -> void:
	for m: StandardMaterial3D in night_emitters:
		var day: float = float(m.get_meta("day_energy", 0.0))
		m.emission_energy_multiplier = lerpf(day, 3.2, amount)

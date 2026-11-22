class_name WindowGlow
extends RefCounted
## Lit windows at night. The Kenney city kits paint every building from one 512 px colour atlas;
## the glass swatches sit in known regions of that atlas. An emission mask covering only those
## regions makes the windows glow while walls stay dark. The day/night cycle drives one energy
## value shared by every building material.

const ATLAS_SIZE: int = 512
const MASK_SIZE: int = 128
const WARM_LIGHT: Color = Color(1.0, 0.8, 0.52)
## Glass regions of each kit's atlas, in atlas pixels.
const REGIONS: Dictionary = {
	"commercial": [Rect2i(256, 128, 128, 128)],
	"suburban": [Rect2i(256, 128, 128, 128)],
	"industrial": [Rect2i(0, 0, 128, 128), Rect2i(256, 384, 128, 128)],
}

static var materials: Array[StandardMaterial3D] = []
static var _masks: Dictionary = {}
static var _energy: float = 0.0


## Kit name of a model path ("city/commercial/building-a" -> "commercial"), "" when the kit has no
## windows to light.
static func kit_of(model_path: String) -> String:
	var parts: PackedStringArray = model_path.split("/")
	if parts.size() < 3 or parts[0] != "city" or not parts[2].begins_with("building"):
		return ""
	return parts[1] if REGIONS.has(parts[1]) else ""


## True when an atlas pixel belongs to a glass swatch of `kit`.
static func is_glass(kit: String, pixel: Vector2i) -> bool:
	for region: Rect2i in REGIONS.get(kit, []):
		if region.has_point(pixel):
			return true
	return false


## The emission mask of a kit (white over the glass swatches, black elsewhere). Cached.
static func mask(kit: String) -> ImageTexture:
	if _masks.has(kit):
		return _masks[kit]
	var image: Image = Image.create(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_L8)
	var step: int = ATLAS_SIZE / MASK_SIZE
	for region: Rect2i in REGIONS.get(kit, []):
		image.fill_rect(Rect2i(region.position / step, region.size / step), Color.WHITE)
	var texture: ImageTexture = ImageTexture.create_from_image(image)
	_masks[kit] = texture
	return texture


## Turns on window emission for a building material of `kit` (energy follows the cycle).
static func enable(material: StandardMaterial3D, kit: String) -> void:
	material.emission_enabled = true
	material.emission = WARM_LIGHT
	material.emission_texture = mask(kit)
	material.emission_energy_multiplier = _energy
	if not materials.has(material):
		materials.append(material)


## Registers a material whose whole emission follows the window cycle (opaque home glass).
static func register(material: StandardMaterial3D) -> void:
	material.emission_enabled = true
	material.emission = WARM_LIGHT
	material.emission_energy_multiplier = _energy * 0.6
	if not materials.has(material):
		materials.append(material)


## Window brightness for every registered material (0 by day).
static func set_energy(energy: float) -> void:
	if is_equal_approx(energy, _energy):
		return
	_energy = energy
	for material: StandardMaterial3D in materials:
		material.emission_energy_multiplier = energy


static func energy() -> float:
	return _energy

class_name WorldBuilder
extends RefCounted
## Builds the home office and the street block from simple, clean geometry with a consistent
## palette. Every solid piece gets a collider. Units: metres.

const WALL: Color = Color("#E9E4DC")
const FLOOR: Color = Color("#B98A5E")
const DARK: Color = Color("#22262E")
const ACCENT: Color = Color("#4C8DFF")
const DESK: Color = Color("#D8CBB8")
const PLANT: Color = Color("#3F7D4E")
const ROAD: Color = Color("#3A3D43")
const PAVEMENT: Color = Color("#A7A9AC")

var root: Node3D
var computer_position: Vector3 = Vector3.ZERO
var screen_material: StandardMaterial3D


func _init(parent: Node3D) -> void:
	root = parent


func material(color: Color, roughness: float = 0.8, metallic: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


## Adds a box mesh; `solid` also adds a static collider of the same size.
func box(size: Vector3, pos: Vector3, mat: Material, solid: bool = true) -> MeshInstance3D:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mesh.mesh = bm
	mesh.material_override = mat
	mesh.position = pos
	if solid:
		var body: StaticBody3D = StaticBody3D.new()
		var shape: CollisionShape3D = CollisionShape3D.new()
		var bs: BoxShape3D = BoxShape3D.new()
		bs.size = size
		shape.shape = bs
		body.add_child(shape)
		mesh.add_child(body)
	root.add_child(mesh)
	return mesh


func build() -> void:
	_environment()
	_office()
	_street()


func _environment() -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	var sky_mat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#5C8FD6")
	sky_mat.sky_horizon_color = Color("#CFE0F2")
	sky_mat.ground_horizon_color = Color("#CFE0F2")
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.glow_enabled = true
	env.glow_intensity = 0.4
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	root.add_child(world_env)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.light_energy = 1.3
	sun.light_color = Color("#FFF2DE")
	sun.shadow_enabled = true
	root.add_child(sun)


func _office() -> void:
	var wall: StandardMaterial3D = material(WALL, 0.9)
	# Floor and ceiling (8 m × 6 m, 3 m high), centred on the origin.
	box(Vector3(8.0, 0.2, 6.0), Vector3(0.0, -0.1, 0.0), material(FLOOR, 0.55))
	box(Vector3(8.0, 0.2, 6.0), Vector3(0.0, 3.1, 0.0), wall)
	# Back wall, left and right walls.
	box(Vector3(8.0, 3.0, 0.2), Vector3(0.0, 1.5, -3.1), wall)
	box(Vector3(0.2, 3.0, 6.0), Vector3(-4.1, 1.5, 0.0), wall)
	box(Vector3(0.2, 3.0, 6.0), Vector3(4.1, 1.5, 0.0), wall)
	# Front wall with a door gap (x ∈ [1.2, 2.4]) and a wide window above a low sill.
	box(Vector3(5.2, 0.9, 0.2), Vector3(-1.4, 0.45, 3.1), wall)
	box(Vector3(5.2, 0.5, 0.2), Vector3(-1.4, 2.75, 3.1), wall)
	box(Vector3(1.7, 3.0, 0.2), Vector3(3.25, 1.5, 3.1), wall)
	box(Vector3(1.2, 0.6, 0.2), Vector3(1.8, 2.7, 3.1), wall)
	var glass: StandardMaterial3D = material(Color(0.75, 0.88, 1.0, 0.18), 0.05, 0.2)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	box(Vector3(5.2, 1.6, 0.04), Vector3(-1.4, 1.7, 3.1), glass)
	# Rug, desk, monitor, chair, shelf, plant.
	box(Vector3(3.2, 0.02, 2.2), Vector3(-1.2, 0.01, -0.6), material(Color("#5B6B8C"), 1.0), false)
	var desk_mat: StandardMaterial3D = material(DESK, 0.5)
	box(Vector3(1.8, 0.06, 0.8), Vector3(-1.2, 0.75, -2.4), desk_mat)
	for x: float in [-2.0, -0.4]:
		box(Vector3(0.05, 0.72, 0.7), Vector3(x, 0.36, -2.4), material(DARK, 0.4, 0.6))
	box(Vector3(0.9, 0.52, 0.04), Vector3(-1.2, 1.18, -2.62), material(DARK, 0.3, 0.4), false)
	screen_material = material(Color("#0E1A2B"), 0.2)
	screen_material.emission_enabled = true
	screen_material.emission = ACCENT
	screen_material.emission_energy_multiplier = 0.8
	box(Vector3(0.84, 0.46, 0.01), Vector3(-1.2, 1.18, -2.595), screen_material, false)
	box(Vector3(0.08, 0.3, 0.08), Vector3(-1.2, 0.93, -2.65), material(DARK, 0.3, 0.6), false)
	box(Vector3(0.5, 0.06, 0.5), Vector3(-1.2, 0.48, -1.75), material(DARK, 0.6))
	box(Vector3(0.5, 0.6, 0.06), Vector3(-1.2, 0.82, -1.52), material(DARK, 0.6), false)
	box(Vector3(0.4, 2.2, 1.6), Vector3(3.8, 1.1, -1.6), material(Color("#F4F1EC"), 0.7))
	for i: int in range(4):
		box(Vector3(0.3, 0.25, 0.18), Vector3(3.62, 0.5 + i * 0.5, -2.0 + (i % 2) * 0.6), material([ACCENT, Color("#E8A33D"), Color("#C2545B"), PLANT][i], 0.6), false)
	box(Vector3(0.4, 0.4, 0.4), Vector3(-3.5, 0.2, 2.4), material(Color("#C9BFAF"), 0.8))
	var leaves: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.45
	sphere.height = 0.9
	leaves.mesh = sphere
	leaves.material_override = material(PLANT, 0.9)
	leaves.position = Vector3(-3.5, 0.85, 2.4)
	root.add_child(leaves)
	computer_position = Vector3(-1.2, 1.0, -2.2)
	# Warm ceiling light and a cool screen glow.
	var lamp: OmniLight3D = OmniLight3D.new()
	lamp.position = Vector3(0.0, 2.7, 0.0)
	lamp.light_color = Color("#FFE3BF")
	lamp.light_energy = 1.4
	lamp.omni_range = 9.0
	lamp.shadow_enabled = true
	root.add_child(lamp)
	var glow: OmniLight3D = OmniLight3D.new()
	glow.position = Vector3(-1.2, 1.2, -2.3)
	glow.light_color = ACCENT
	glow.light_energy = 0.6
	glow.omni_range = 2.5
	root.add_child(glow)


func _street() -> void:
	box(Vector3(60.0, 0.2, 4.0), Vector3(0.0, -0.1, 5.2), material(PAVEMENT, 0.9))
	box(Vector3(60.0, 0.2, 8.0), Vector3(0.0, -0.15, 11.2), material(ROAD, 0.95))
	for i: int in range(-6, 7):
		box(Vector3(1.6, 0.01, 0.15), Vector3(i * 4.0, -0.04, 11.2), material(Color("#E6E1D3"), 0.9), false)
	box(Vector3(60.0, 0.2, 4.0), Vector3(0.0, -0.1, 17.2), material(PAVEMENT, 0.9))
	# Facades on both sides; lit windows make the block feel inhabited.
	var facade_colors: Array[Color] = [Color("#D9D3C7"), Color("#9FB0C2"), Color("#C7A98B"), Color("#E5E1DA"), Color("#7F8C99")]
	var window_mat: StandardMaterial3D = material(Color("#2B3442"), 0.2, 0.3)
	window_mat.emission_enabled = true
	window_mat.emission = Color("#FFD9A0")
	window_mat.emission_energy_multiplier = 0.35
	for i: int in range(5):
		var height: float = 9.0 + float((i * 7) % 5) * 2.5
		var x: float = -20.0 + i * 10.0
		box(Vector3(9.0, height, 8.0), Vector3(x, height / 2.0, 23.2), material(facade_colors[i], 0.85))
		for floor_i: int in range(1, int(height / 3.0)):
			for w: int in range(3):
				box(Vector3(1.6, 1.4, 0.05), Vector3(x - 3.0 + w * 3.0, floor_i * 3.0, 19.18), window_mat, false)
		if absf(x) > 6.0:
			box(Vector3(9.0, 7.0, 6.0), Vector3(x, 3.5, 0.0), material(facade_colors[(i + 2) % 5], 0.85))
	for i: int in range(-3, 4):
		box(Vector3(0.12, 4.0, 0.12), Vector3(i * 8.0 + 4.0, 2.0, 6.8), material(DARK, 0.4, 0.7))
		var light: OmniLight3D = OmniLight3D.new()
		light.position = Vector3(i * 8.0 + 4.0, 3.9, 6.8)
		light.light_color = Color("#FFE7C4")
		light.light_energy = 0.5
		light.omni_range = 6.0
		root.add_child(light)

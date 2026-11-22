class_name ParkBuilder
extends RefCounted
## Park & Sports: a lawn over the whole district with a promenade from Elm Street, a north-south
## path, a ring path around the great lawn (the City Park place), a pond, an outdoor court next to
## the gym, benches, park lamps and a deterministic scatter of trees, bushes and rocks.

const TREES: Array[String] = ["nature/tree_oak", "nature/tree_default", "nature/tree_detailed", "nature/tree_fat", "nature/tree_pineRoundA", "nature/tree_small", "nature/tree_pineTallA"]
const PATH_WIDTH: float = 4.0

var cells: CityCells
var lamps: CityLamps
var parent: Node3D
var reserved: Array[Rect2] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _paths: Array[Rect2] = []
var _keep_out: Array[Rect2] = []


func _init(city_cells: CityCells, city_lamps: CityLamps, sign_parent: Node3D) -> void:
	cells = city_cells
	lamps = city_lamps
	parent = sign_parent
	_rng.seed = 5150


## A wooden park bench (seat, back, two metal legs) facing `yaw_deg`.
static func bench(cells_ref: CityCells, at: Vector3, yaw_deg: float) -> void:
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var wood: Material = CityMaterials.get_material("wood")
	var metal: Material = CityMaterials.get_material("metal")
	cells_ref.mesh(Signage.box_mesh(Vector3(1.9, 0.08, 0.5)), Transform3D(basis, at + Vector3(0.0, 0.46, 0.0)), wood, "detail")
	cells_ref.mesh(Signage.box_mesh(Vector3(1.9, 0.42, 0.07)), Transform3D(basis, at + basis * Vector3(0.0, 0.74, -0.24)), wood, "detail")
	for side: float in [-0.8, 0.8]:
		cells_ref.mesh(Signage.box_mesh(Vector3(0.08, 0.46, 0.46)), Transform3D(basis, at + basis * Vector3(side, 0.23, 0.0)), metal, "detail")


func build(district: Dictionary, layout: Dictionary, avoid: Array[Rect2]) -> void:
	var area: Rect2 = CityLayout.rect(district.get("rect", {}))
	cells.slab(area, 0.012, 0.04, CityMaterials.get_material("lawn"))
	var lawn_place: Dictionary = CityLayout.place(layout, "park_lawn")
	var gym_place: Dictionary = CityLayout.place(layout, "gym")
	var lawn_center: Vector3 = CityLayout.point(lawn_place)
	var lawn_radius: float = float(lawn_place.get("radius", 15.0))
	# Promenade from the end of Elm Street to the west edge, past the gym.
	_path(Rect2(area.position.x + 4.0, 32.0, area.end.x - area.position.x - 4.0, PATH_WIDTH))
	# North-south path from the avenue side to the south edge, along the lawn.
	_path(Rect2(-202.0, area.position.y + 2.0, PATH_WIDTH, area.end.y - area.position.y - 4.0))
	# Ring around the great lawn.
	var ring: float = lawn_radius + 4.0
	_path(Rect2(lawn_center.x - ring, lawn_center.z - ring, ring * 2.0, PATH_WIDTH))
	_path(Rect2(lawn_center.x - ring, lawn_center.z + ring - PATH_WIDTH, ring * 2.0, PATH_WIDTH))
	_path(Rect2(lawn_center.x - ring, lawn_center.z - ring, PATH_WIDTH, ring * 2.0))
	_path(Rect2(lawn_center.x + ring - PATH_WIDTH, lawn_center.z - ring, PATH_WIDTH, ring * 2.0))
	_meadow(lawn_center, lawn_radius)
	var pond_center: Vector3 = Vector3(area.position.x + 42.0, 0.0, area.end.y - 30.0)
	_pond(pond_center, 11.0)
	var court: Rect2 = Rect2(CityLayout.point(gym_place).x - 26.0, 42.0, 15.0, 26.0)
	_court(court)
	_keep_out.append_array(avoid)
	_keep_out.append(Rect2(lawn_center.x - lawn_radius - 2.0, lawn_center.z - lawn_radius - 2.0, (lawn_radius + 2.0) * 2.0, (lawn_radius + 2.0) * 2.0))
	_keep_out.append(Rect2(pond_center.x - 13.0, pond_center.z - 13.0, 26.0, 26.0))
	_keep_out.append(court.grow(3.0))
	_trees(area.grow(-3.0))
	_benches_and_lamps()
	var sign_at: Vector3 = Vector3(area.end.x - 8.0, 0.0, 38.0)
	cells.box(sign_at + Vector3(0.0, 0.5, 0.0), Vector3(0.9, 1.0, 4.4), CityMaterials.get_material("concrete"), "near", 0.0, true)
	Signage.board(cells, parent, "City Park", sign_at + Vector3(0.48, 0.58, 0.0), 90.0, 4.0, Color(str(district.get("color", "#3CCB7F"))), 0.6)
	reserved.append(area)


func _path(r: Rect2) -> void:
	_paths.append(r)
	cells.slab(r, 0.03, 0.04, CityMaterials.get_material("path"))


func _meadow(center: Vector3, radius: float) -> void:
	var disc: CylinderMesh = PlazaBuilder._cylinder(radius, 0.02)
	cells.mesh(disc, Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.025, 0.0)), CityMaterials.flat(Color("#9CCB7E"), 1.0), "ground")
	var flowers: Array[String] = ["nature/flower_yellowA", "nature/flower_redA", "nature/flower_purpleA"]
	for i: int in range(26):
		var angle: float = _rng.randf_range(0.0, TAU)
		var r: float = radius - _rng.randf_range(0.3, 1.6)
		cells.place(flowers[i % flowers.size()], center + Vector3(cos(angle), 0.0, sin(angle)) * r, _rng.randf_range(0.0, 360.0), {"scale": 3.0}, "detail")


func _pond(center: Vector3, radius: float) -> void:
	cells.mesh(PlazaBuilder._cylinder(radius + 0.7, 0.3), Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.05, 0.0)), CityMaterials.get_material("concrete"), "near")
	cells.mesh(PlazaBuilder._cylinder(radius, 0.04), Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.2, 0.0)), CityMaterials.get_material("water"), "near")
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "PondCollider"
	var shape: CollisionShape3D = CollisionShape3D.new()
	var cylinder: CylinderShape3D = CylinderShape3D.new()
	cylinder.radius = radius + 0.4
	cylinder.height = 1.0
	shape.shape = cylinder
	body.add_child(shape)
	body.position = center + Vector3(0.0, 0.5, 0.0)
	parent.add_child(body)
	for i: int in range(7):
		var angle: float = TAU * i / 7.0 + 0.3
		cells.place("nature/rock_smallA", center + Vector3(cos(angle), 0.0, sin(angle)) * (radius + 1.2), i * 51.0, {"scale": 3.0}, "detail")


## An outdoor basketball court: coloured surface, white lines, two hoops.
func _court(r: Rect2) -> void:
	cells.slab(r, 0.04, 0.05, CityMaterials.get_material("court"))
	var line: Material = CityMaterials.get_material("court_line")
	var y: float = 0.046
	cells.slab(Rect2(r.position.x, r.position.y, r.size.x, 0.12), y, 0.006, line, "detail")
	cells.slab(Rect2(r.position.x, r.end.y - 0.12, r.size.x, 0.12), y, 0.006, line, "detail")
	cells.slab(Rect2(r.position.x, r.position.y, 0.12, r.size.y), y, 0.006, line, "detail")
	cells.slab(Rect2(r.end.x - 0.12, r.position.y, 0.12, r.size.y), y, 0.006, line, "detail")
	cells.slab(Rect2(r.position.x, r.get_center().y - 0.06, r.size.x, 0.12), y, 0.006, line, "detail")
	var metal: Material = CityMaterials.get_material("metal")
	for end: float in [r.position.y + 0.6, r.end.y - 0.6]:
		var at: Vector3 = Vector3(r.get_center().x, 0.0, end)
		cells.box(at + Vector3(0.0, 1.6, 0.0), Vector3(0.14, 3.2, 0.14), metal, "near", 0.0, true)
		cells.box(at + Vector3(0.0, 3.1, 0.35 if end < r.get_center().y else -0.35), Vector3(1.6, 1.0, 0.06), CityMaterials.flat(Color("#F2EEE6")), "near")


func _trees(area: Rect2) -> void:
	var spacing: float = 10.5
	var x: float = area.position.x + 4.0
	while x < area.end.x:
		var z: float = area.position.y + 4.0
		while z < area.end.y:
			var at: Vector3 = Vector3(x + _rng.randf_range(-3.5, 3.5), 0.0, z + _rng.randf_range(-3.5, 3.5))
			if _rng.randf() < 0.78 and _free(at, 3.0):
				var path: String = TREES[_rng.randi() % TREES.size()]
				cells.place(path, at, _rng.randf_range(0.0, 360.0), {"scale": _rng.randf_range(4.8, 6.6), "collider": Vector3(0.6, 4.0, 0.6)}, "near")
			elif _rng.randf() < 0.5 and _free(at, 1.5):
				cells.place("nature/plant_bushLarge", at, _rng.randf_range(0.0, 360.0), {"scale": _rng.randf_range(4.0, 6.0)}, "detail")
			z += spacing
		x += spacing


func _free(at: Vector3, margin: float) -> bool:
	var p: Vector2 = Vector2(at.x, at.z)
	for r: Rect2 in _paths:
		if r.grow(margin).has_point(p):
			return false
	for r: Rect2 in _keep_out:
		if r.grow(margin).has_point(p):
			return false
	return true


func _benches_and_lamps() -> void:
	var index: int = 0
	for r: Rect2 in _paths:
		var horizontal: bool = r.size.x > r.size.y
		var length: float = r.size.x if horizontal else r.size.y
		var t: float = 9.0
		while t < length - 6.0:
			var side: float = 1.0 if index % 2 == 0 else -1.0
			var along: Vector3
			if horizontal:
				along = Vector3(r.position.x + t, 0.0, r.get_center().y + side * (PATH_WIDTH * 0.5 + 0.9))
			else:
				along = Vector3(r.get_center().x + side * (PATH_WIDTH * 0.5 + 0.9), 0.0, r.position.y + t)
			var yaw: float
			if horizontal:
				yaw = 180.0 if side > 0.0 else 0.0
			else:
				yaw = 270.0 if side > 0.0 else 90.0
			if index % 3 == 0:
				# The lamp's arm reaches over the path (the arm points along the model's -z).
				cells.place("city/roads/light-square", along, yaw + 180.0, {"scale": 5.0, "collider": Vector3(0.3, 4.0, 0.3)}, "near")
				lamps.add_lamp(along + Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(0.0, 2.95, 0.8), cells)
			else:
				bench(cells, along, yaw)
			t += 13.0
			index += 1

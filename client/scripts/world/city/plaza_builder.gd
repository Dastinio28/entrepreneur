class_name PlazaBuilder
extends RefCounted
## Founders Plaza in Downtown: a paved square around a fountain, benches facing the water, trees in
## stone planters, plaza lamps and a stone with the plaza's name facing Market Street.

var cells: CityCells
var lamps: CityLamps
var parent: Node3D
var reserved: Array[Rect2] = []


func _init(city_cells: CityCells, city_lamps: CityLamps, sign_parent: Node3D) -> void:
	cells = city_cells
	lamps = city_lamps
	parent = sign_parent


func build(place: Dictionary, accent: Color) -> void:
	var center: Vector3 = CityLayout.point(place)
	var area: Rect2 = plaza_rect(center)
	reserved.append(area.grow(1.0))
	cells.slab(area, 0.035, 0.06, CityMaterials.get_material("plaza"))
	_fountain(center)
	_benches(center)
	_planters(area.grow(-3.5))
	for corner: Vector2 in [area.position, Vector2(area.end.x, area.position.y), Vector2(area.position.x, area.end.y), area.end]:
		var at: Vector3 = Vector3(lerpf(corner.x, center.x, 0.22), 0.0, lerpf(corner.y, area.get_center().y, 0.3))
		cells.place("city/roads/light-square", at, 0.0, {"scale": 5.6, "collider": Vector3(0.3, 4.0, 0.3)}, "near")
		lamps.add_lamp(at + Vector3(0.0, 3.3, -0.9), cells)
	var stone_at: Vector3 = Vector3(center.x, 0.0, area.end.y - 5.0)
	cells.box(stone_at + Vector3(0.0, 0.55, 0.0), Vector3(4.2, 1.1, 0.9), CityMaterials.get_material("concrete"), "near", 0.0, true)
	Signage.board(cells, parent, str(place.get("label", "")), stone_at + Vector3(0.0, 0.62, 0.48), 0.0, 3.8, accent, 0.62)


## The paved square: 40 m wide, from Harbor Street's sidewalk to Market Street's sidewalk.
static func plaza_rect(center: Vector3) -> Rect2:
	var north: float = center.z - 12.0
	var south: float = center.z + 26.0
	for seg: Dictionary in CityRoads.segments():
		if seg["id"] == "harbor_street":
			north = float(seg["at"]) + float(seg["width"]) * 0.5 + CityRoads.SIDEWALK
		elif seg["id"] == "market_street":
			south = float(seg["at"]) - float(seg["width"]) * 0.5 - CityRoads.SIDEWALK
	return Rect2(center.x - 20.0, north, 40.0, south - north)


func _fountain(center: Vector3) -> void:
	var stone: Material = CityMaterials.get_material("concrete")
	cells.mesh(_cylinder(4.0, 0.6), Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.3, 0.0)), stone, "near")
	cells.mesh(_cylinder(3.6, 0.04), Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.52, 0.0)), CityMaterials.get_material("water"), "near")
	cells.mesh(_cylinder(0.45, 1.9), Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.95, 0.0)), stone, "near")
	cells.mesh(_cylinder(1.3, 0.25), Transform3D(Basis.IDENTITY, center + Vector3(0.0, 1.9, 0.0)), stone, "near")
	cells.mesh(_cylinder(1.1, 0.04), Transform3D(Basis.IDENTITY, center + Vector3(0.0, 2.03, 0.0)), CityMaterials.get_material("water"), "near")
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "FountainCollider"
	var shape: CollisionShape3D = CollisionShape3D.new()
	var cylinder: CylinderShape3D = CylinderShape3D.new()
	cylinder.radius = 4.0
	cylinder.height = 1.2
	shape.shape = cylinder
	body.add_child(shape)
	body.position = center + Vector3(0.0, 0.6, 0.0)
	parent.add_child(body)


func _benches(center: Vector3) -> void:
	for i: int in range(8):
		var angle: float = TAU * (i + 0.5) / 8.0
		var at: Vector3 = center + Vector3(sin(angle), 0.0, cos(angle)) * 7.6
		ParkBuilder.bench(cells, at, rad_to_deg(angle) + 180.0)


func _planters(inner: Rect2) -> void:
	var trees: Array[String] = ["nature/tree_default", "nature/tree_oak"]
	var spots: Array[Vector2] = [inner.position, Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), inner.end,
		Vector2(inner.position.x, inner.get_center().y), Vector2(inner.end.x, inner.get_center().y)]
	var index: int = 0
	for spot: Vector2 in spots:
		var at: Vector3 = Vector3(spot.x, 0.0, spot.y)
		cells.box(at + Vector3(0.0, 0.3, 0.0), Vector3(2.6, 0.6, 2.6), CityMaterials.get_material("concrete"), "near", 0.0, true)
		cells.box(at + Vector3(0.0, 0.61, 0.0), Vector3(2.3, 0.04, 2.3), CityMaterials.get_material("hedge"), "near")
		cells.place(trees[index % trees.size()], at + Vector3(0.0, 0.6, 0.0), index * 47.0, {"scale": 5.0}, "near")
		index += 1


static func _cylinder(radius: float, height: float) -> CylinderMesh:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 28
	mesh.rings = 1
	return mesh

class_name StreetBuilder
extends RefCounted
## The street block outside the office door (+z side): sidewalk, a two-lane road with a zebra
## crossing in front of the door, a row of commercial buildings opposite, neighbouring houses
## either side of the office, street lamps, trees and parked cars. Kenney City Kit, Car Kit
## (CC0). City-kit pieces are 1 unit wide at source and are scaled by TILE (7 m per tile).

const TILE: float = 7.0
const CAR_SCALE: float = 1.2
## The office's outer wall plane: building fronts and the sidewalk start here.
const FRONT_Z: float = 3.2
const SIDEWALK_DEPTH: float = 3.6
const ROAD_Z: float = FRONT_Z + SIDEWALK_DEPTH + TILE * 0.5
const STREET_HALF_LENGTH: float = 31.5
const PLAY_BOUND_X: float = 29.0
const PLAY_BOUND_Z: float = 22.0

var root: Node3D


func _init(parent: Node3D) -> void:
	root = parent


func build() -> void:
	_ground()
	_roadway()
	_sidewalks()
	_office_side_row()
	_far_side_row()
	_skyline()
	_trees_and_lamps()
	_parked_cars()
	_invisible_bounds()


func _put(path: String, pos: Vector3, yaw: float = 0.0, opts: Dictionary = {}) -> Node3D:
	return AssetLibrary.place(root, path, pos, yaw, opts)


func _ground() -> void:
	# One walkable slab with a collider, and a large lawn-coloured plane so the horizon is calm.
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "StreetGround"
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(2.0 * (PLAY_BOUND_X + 4.0), 0.4, 60.0)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(0.0, -0.2, FRONT_Z + 28.0)
	root.add_child(body)
	var lawn: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(400.0, 400.0)
	lawn.mesh = plane
	var lawn_material: StandardMaterial3D = StandardMaterial3D.new()
	lawn_material.albedo_color = Color("#9DB890")
	lawn_material.roughness = 1.0
	lawn.material_override = lawn_material
	lawn.position = Vector3(0.0, -0.22, 20.0)
	lawn.name = "Lawn"
	root.add_child(lawn)


func _roadway() -> void:
	var count: int = int(STREET_HALF_LENGTH * 2.0 / TILE)
	var start_x: float = -STREET_HALF_LENGTH + TILE * 0.5
	for i: int in range(count):
		var x: float = start_x + i * TILE
		var piece: String = "city/roads/road-crossing" if i == 4 else "city/roads/road-straight"
		_put(piece, Vector3(x, -0.17, ROAD_Z), 90.0, {"scale": TILE})


func _sidewalks() -> void:
	var tile: Dictionary = {"scale": Vector3(TILE, TILE, SIDEWALK_DEPTH)}
	var far_z: float = ROAD_Z + TILE * 0.5 + SIDEWALK_DEPTH * 0.5
	var near_z: float = FRONT_Z + SIDEWALK_DEPTH * 0.5
	var count: int = int(STREET_HALF_LENGTH * 2.0 / TILE)
	for i: int in range(count):
		var x: float = -STREET_HALF_LENGTH + TILE * 0.5 + i * TILE
		_put("city/roads/tile-low", Vector3(x, -0.14, near_z), 0.0, tile)
		_put("city/roads/tile-low", Vector3(x, -0.14, far_z), 0.0, tile)


## Houses either side of the office: their front faces line up with the office wall.
func _office_side_row() -> void:
	var left: Array[String] = ["city/commercial/building-h", "city/commercial/building-c", "city/commercial/building-g", "city/commercial/building-a"]
	var right: Array[String] = ["city/commercial/building-d", "city/commercial/building-b", "city/commercial/building-f", "city/commercial/building-h"]
	_row(left, -6.4, -1.0, FRONT_Z, 0.0)
	_row(right, 6.4, 1.0, FRONT_Z, 0.0)
	# Back row behind the office so the camera never looks at an empty horizon.
	var back: Array[String] = ["city/commercial/building-n", "city/commercial/building-i", "city/commercial/building-l", "city/commercial/building-m", "city/commercial/building-j"]
	_row(back, -18.0, 1.0, -4.5, 0.0)


func _far_side_row() -> void:
	var z: float = ROAD_Z + TILE * 0.5 + SIDEWALK_DEPTH
	var row: Array[String] = ["city/commercial/building-e", "city/commercial/building-k", "city/commercial/building-b", "city/commercial/building-i", "city/commercial/building-f", "city/commercial/building-j", "city/commercial/building-a", "city/commercial/building-g", "city/commercial/building-l"]
	_row(row, -29.0, 1.0, z, 180.0)


func _skyline() -> void:
	var z: float = ROAD_Z + TILE * 0.5 + SIDEWALK_DEPTH + 16.0
	var towers: Array[String] = ["city/commercial/building-skyscraper-b", "city/commercial/building-skyscraper-d", "city/commercial/building-skyscraper-a", "city/commercial/building-skyscraper-e", "city/commercial/building-skyscraper-c", "city/commercial/building-skyscraper-d"]
	var x: float = -44.0
	for path: String in towers:
		var size: Vector3 = AssetLibrary.footprint(path, TILE)
		_put(path, Vector3(x + size.x * 0.5, 0.0, z), 180.0, {"scale": TILE, "solid": true})
		x += size.x + 6.0


## Places a row of buildings from `start_x`, advancing by `direction` (+1 right, -1 left),
## with every front face on the plane z = `front_z`.
func _row(paths: Array[String], start_x: float, direction: float, front_z: float, yaw: float) -> void:
	var x: float = start_x
	for path: String in paths:
		var size: Vector3 = AssetLibrary.footprint(path, TILE)
		var center_x: float = x + direction * size.x * 0.5
		# Buildings opposite the office (yaw 180) face -z, so their front plane is the near edge.
		_put(path, Vector3(center_x, 0.0, front_z), yaw, {"scale": TILE, "solid": true, "anchor": "front"})
		x += direction * (size.x + 0.5)


func _trees_and_lamps() -> void:
	var near_z: float = FRONT_Z + SIDEWALK_DEPTH - 0.8
	var far_z: float = ROAD_Z + TILE * 0.5 + 0.8
	var x: float = -28.0
	var index: int = 0
	while x <= 28.0:
		var tree: String = "city/suburban/tree-large" if index % 2 == 0 else "city/suburban/tree-small"
		_put(tree, Vector3(x + 3.0, 0.0, near_z), index * 47.0, {"scale": TILE, "collider": Vector3(0.5, 4.0, 0.5)})
		_put("city/roads/light-curved", Vector3(x, 0.0, far_z), 0.0 if index % 2 == 0 else 180.0, {"scale": TILE * 0.8, "collider": Vector3(0.3, 4.0, 0.3)})
		if index % 3 == 0:
			_put(tree, Vector3(x + 4.5, 0.0, far_z + 1.2), index * 31.0, {"scale": TILE, "collider": Vector3(0.5, 4.0, 0.5)})
		x += 9.0
		index += 1


func _parked_cars() -> void:
	var near_lane: float = ROAD_Z + 1.9
	var far_lane: float = ROAD_Z - 1.9
	var cars: Array = [
		["cars/sedan", -21.0, near_lane, 90.0], ["cars/suv", -12.0, near_lane, 90.0],
		["cars/taxi", 12.5, far_lane, 270.0], ["cars/hatchback-sports", 21.0, near_lane, 90.0],
		["cars/van", -4.0, far_lane, 270.0], ["cars/delivery", -24.0, far_lane, 270.0],
	]
	for car: Array in cars:
		_put(str(car[0]), Vector3(float(car[1]), 0.0, float(car[2])), float(car[3]), {"scale": CAR_SCALE, "solid": true})


## Invisible walls keep the player on the street block and out of the lawn void.
func _invisible_bounds() -> void:
	var length: float = 2.0 * PLAY_BOUND_X
	var depth: float = PLAY_BOUND_Z
	var thickness: float = 1.0
	var height: float = 6.0
	var specs: Array = [
		[Vector3(length, height, thickness), Vector3(0.0, height * 0.5, FRONT_Z + depth + thickness * 0.5)],
		[Vector3(thickness, height, depth), Vector3(-PLAY_BOUND_X - thickness * 0.5, height * 0.5, FRONT_Z + depth * 0.5)],
		[Vector3(thickness, height, depth), Vector3(PLAY_BOUND_X + thickness * 0.5, height * 0.5, FRONT_Z + depth * 0.5)],
	]
	for spec: Array in specs:
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "Bound"
		var shape: CollisionShape3D = CollisionShape3D.new()
		var box: BoxShape3D = BoxShape3D.new()
		box.size = spec[0]
		shape.shape = box
		body.add_child(shape)
		body.position = spec[1]
		root.add_child(body)

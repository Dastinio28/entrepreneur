class_name CityBuilder
extends RefCounted
## The city of the layout contract (res://data/city_layout.json): six districts, the avenues and
## streets between them, a landmark for every place, the founders' homes, taxi stands, ambient
## traffic and people, street lamps and the day/night cycle. Static geometry is merged per city
## cell (CityCells), so the whole map renders in a few hundred draw calls at most.
##
## Contract (round 4, §3.6): `build(root, quality)`, then `layout`, `district_at(pos)`,
## `place_nodes`, `taxi_stand_nodes`, `home_transform(slot)`, `build_home_interior(slot)` (the
## detailed home with the desk and the bed, positions in world space) and `day_night`.

var layout: Dictionary = {}
## The node holding the whole city (child of the root passed to build()).
var root: Node3D
## place id -> Node3D anchor at the place's door / counter (meta "place": the layout entry).
var place_nodes: Dictionary = {}
## taxi stand id -> Node3D anchor at the stand's sign (meta "stand": the layout entry).
var taxi_stand_nodes: Dictionary = {}
var day_night: DayNightCycle
var district_tracker: DistrictTracker
var lamps: CityLamps
var ambient: AmbientLife
## Sky, sun and post effects (built here unless the root already has a WorldEnvironment).
var sky: EnvironmentBuilder
var cells: CityCells
var homes: HomeBuilder
## The detailed home currently built (null until build_home_interior) and its slot.
var interior: OfficeBuilder
var interior_slot: int = -1
var buildings_placed: int = 0
var _interior_node: Node3D
var _roof_fader: RoofFader
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func build(parent: Node3D, quality: Dictionary) -> void:
	layout = CityLayout.load_layout()
	_rng.seed = 2026
	var world_env: WorldEnvironment = parent.get_node_or_null("WorldEnvironment")
	if world_env == null:
		sky = EnvironmentBuilder.new()
		sky.build(parent, quality)
	root = Node3D.new()
	root.name = "City"
	parent.add_child(root)
	cells = CityCells.new(root)
	lamps = CityLamps.new(int(quality.get("lamp_lights", 14)))
	root.add_child(lamps)
	var places_root: Node3D = _child("Places")
	var stands_root: Node3D = _child("TaxiStands")
	var signs_root: Node3D = _child("Signs")
	var homes_root: Node3D = _child("Homes")
	_ground()
	var reserved: Array[Rect2] = []
	var landmarks: LandmarkBuilder = LandmarkBuilder.new(cells, layout, places_root)
	landmarks.build()
	place_nodes = landmarks.anchors
	reserved.append_array(landmarks.reserved)
	var plaza: PlazaBuilder = PlazaBuilder.new(cells, lamps, signs_root)
	plaza.build(CityLayout.place(layout, "plaza"), _district_color("downtown"))
	reserved.append_array(plaza.reserved)
	var park: ParkBuilder = ParkBuilder.new(cells, lamps, signs_root)
	park.build(CityLayout.district(layout, "park"), layout, landmarks.reserved)
	reserved.append_array(park.reserved)
	homes = HomeBuilder.new(layout, homes_root, cells)
	homes.build()
	reserved.append_array(homes.reserved)
	var stands: TaxiStandBuilder = TaxiStandBuilder.new(cells, stands_root)
	stands.build(layout)
	taxi_stand_nodes = stands.anchors
	reserved.append_array(stands.keep_clear)
	var keep_clear: Array[Rect2] = stands.keep_clear.duplicate()
	keep_clear.append_array(landmarks.reserved)
	keep_clear.append_array(plaza.reserved)
	RoadBuilder.new(cells, lamps).build(keep_clear)
	var filler: BlockFiller = BlockFiller.new(cells, reserved)
	for district: Dictionary in layout.get("districts", []):
		filler.fill(district)
	buildings_placed = filler.placed
	_greenery(filler.occupied)
	_perimeter()
	_bounds()
	cells.finalize()
	ambient = AmbientLife.new()
	root.add_child(ambient)
	ambient.build(layout, int(quality.get("people_per_district", 4)))
	day_night = DayNightCycle.new()
	day_night.setup(_sun(parent), _environment(parent), lamps)
	root.add_child(day_night)
	district_tracker = DistrictTracker.new()
	district_tracker.setup(layout)
	root.add_child(district_tracker)


## District id at a world position ("" on the avenues).
func district_at(pos: Vector3) -> String:
	return CityLayout.district_at(layout, pos)


## Origin and facing of the home of a seat slot (+z of the home is its street side).
func home_transform(slot: int) -> Transform3D:
	return CityLayout.home_transform(layout, slot)


## Builds the detailed home (desk, computer, bed) at `slot` and returns its builder with every
## position, yaw and mesh in world space. Building another slot later restores the previous one's
## closed exterior. Returns the same builder when the slot is already built.
func build_home_interior(slot: int) -> OfficeBuilder:
	if slot == interior_slot and interior != null:
		return interior
	if _interior_node != null:
		_interior_node.get_parent().remove_child(_interior_node)
		_interior_node.queue_free()
		homes.build_exterior(interior_slot)
	if _roof_fader != null:
		_roof_fader.queue_free()
	var made: Array = homes.build_interior(slot)
	_interior_node = made[0]
	interior = made[1]
	interior_slot = slot
	var xform: Transform3D = home_transform(slot)
	var yaw: float = rad_to_deg(xform.basis.get_euler().y)
	interior.computer_position = xform * interior.computer_position
	interior.seat_position = xform * interior.seat_position
	interior.bed_position = xform * interior.bed_position
	interior.seat_yaw_deg += yaw
	interior.bed_yaw_deg += yaw
	_roof_fader = RoofFader.new()
	_roof_fader.setup(interior.roof, xform)
	root.add_child(_roof_fader)
	return interior


## Where a founder appears at home: inside, just behind the door.
func home_spawn(slot: int) -> Vector3:
	return home_transform(slot) * Vector3(OfficeBuilder.DOOR_X - 0.4, 0.05, OfficeBuilder.HALF_Z - 1.6)


func _child(child_name: String) -> Node3D:
	var node: Node3D = Node3D.new()
	node.name = child_name
	root.add_child(node)
	return node


func _district_color(district_id: String) -> Color:
	return Color(str(CityLayout.district(layout, district_id).get("color", "#FFFFFF")))


func _sun(parent: Node3D) -> DirectionalLight3D:
	return sky.sun if sky != null else parent.get_node_or_null("Sun") as DirectionalLight3D


func _environment(parent: Node3D) -> Environment:
	if sky != null:
		return sky.environment
	var world_env: WorldEnvironment = parent.get_node_or_null("WorldEnvironment")
	return world_env.environment if world_env != null else null


## Grass to the horizon, one walkable collider over the map, and the district grounds.
func _ground() -> void:
	var area: Rect2 = CityLayout.bounds(layout)
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(area.size.x + 900.0, area.size.y + 900.0)
	var lawn: MeshInstance3D = MeshInstance3D.new()
	lawn.name = "Countryside"
	lawn.mesh = plane
	lawn.material_override = CityMaterials.get_material("grass")
	lawn.position = Vector3(area.get_center().x, -0.03, area.get_center().y)
	lawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(lawn)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Ground"
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(area.size.x + 40.0, 1.0, area.size.y + 40.0)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(area.get_center().x, -0.5, area.get_center().y)
	root.add_child(body)
	var grounds: Dictionary = {"downtown": "paving", "business": "paving", "industrial": "concrete", "tech_campus": "lawn"}
	for district_id: String in grounds:
		var district: Dictionary = CityLayout.district(layout, district_id)
		if not district.is_empty():
			cells.slab(CityLayout.rect(district.get("rect", {})), 0.01, 0.04, CityMaterials.get_material(str(grounds[district_id])))


## Trees on the campus lawns and in the residential gardens, yard clutter in the industrial zone.
func _greenery(occupied: Array[Rect2]) -> void:
	var blocked: Array[Rect2] = occupied.duplicate()
	for seg: Dictionary in CityRoads.segments():
		blocked.append(CityRoads.outer_rect(seg))
	var tree_models: Array[String] = ["nature/tree_oak", "nature/tree_default", "nature/tree_fat", "nature/tree_detailed", "nature/tree_small"]
	_scatter(CityLayout.rect(CityLayout.district(layout, "tech_campus").get("rect", {})).grow(-3.0), 13.0, 0.55, tree_models, blocked, [4.5, 6.2], true)
	_scatter(CityLayout.rect(CityLayout.district(layout, "residential").get("rect", {})).grow(-3.0), 15.0, 0.45, tree_models, blocked, [4.5, 6.0], true)
	var yard: Array[String] = ["city/industrial/shipping-container-a", "city/industrial/shipping-container-b", "city/industrial/shipping-container-c"]
	_scatter(CityLayout.rect(CityLayout.district(layout, "industrial").get("rect", {})).grow(-4.0), 22.0, 0.45, yard, blocked, [6.0, 6.0], false)
	var downtown_trees: Array[String] = ["city/suburban/tree-large"]
	_street_trees(["central_avenue", "west_avenue", "east_avenue"], downtown_trees)


func _scatter(area: Rect2, spacing: float, chance: float, models: Array[String], blocked: Array[Rect2], scale_range: Array, trees: bool) -> void:
	var x: float = area.position.x + spacing * 0.5
	while x < area.end.x:
		var z: float = area.position.y + spacing * 0.5
		while z < area.end.y:
			var at: Vector3 = Vector3(x + _rng.randf_range(-spacing * 0.3, spacing * 0.3), 0.0, z + _rng.randf_range(-spacing * 0.3, spacing * 0.3))
			if _rng.randf() < chance and area.has_point(Vector2(at.x, at.z)) and not _hits(at, blocked, 4.0):
				var path: String = models[_rng.randi() % models.size()]
				var opts: Dictionary = {"scale": _rng.randf_range(float(scale_range[0]), float(scale_range[1]))}
				opts["collider" if trees else "solid"] = Vector3(0.6, 4.0, 0.6) if trees else true
				cells.place(path, at, _rng.randf_range(0.0, 360.0) if trees else float(_rng.randi() % 4) * 90.0, opts, "near")
				blocked.append(Rect2(at.x - 2.5, at.z - 2.5, 5.0, 5.0))
			z += spacing
		x += spacing


static func _hits(at: Vector3, blocked: Array[Rect2], margin: float) -> bool:
	var p: Vector2 = Vector2(at.x, at.z)
	for r: Rect2 in blocked:
		if r.grow(margin).has_point(p):
			return true
	return false


## Trees in the median and along the sidewalks of the avenues.
func _street_trees(segment_ids: Array, models: Array[String]) -> void:
	var all: Array[Dictionary] = CityRoads.segments()
	for seg: Dictionary in all:
		if not segment_ids.has(seg["id"]):
			continue
		var holes: Array[Vector2] = CityRoads.crossings(seg, all, CityRoads.SIDEWALK + 2.0)
		for span: Vector2 in CityRoads.subtract(float(seg["from"]), float(seg["to"]), holes):
			var t: float = span.x + 6.0
			while t < span.y - 4.0:
				for side: float in [-1.0, 1.0]:
					var at: Vector3 = CityRoads.point_on(seg, t, side * (float(seg["width"]) * 0.5 + CityRoads.SIDEWALK - 1.0))
					cells.place(models[0], at, _rng.randf_range(0.0, 360.0), {"scale": 5.6, "collider": Vector3(0.5, 4.0, 0.5)}, "near")
				t += 26.0


## A belt of trees outside the map edge and a distant skyline, so the horizon never looks empty.
func _perimeter() -> void:
	var area: Rect2 = CityLayout.bounds(layout)
	var tree_models: Array[String] = ["nature/tree_pineRoundA", "nature/tree_default", "nature/tree_oak", "nature/tree_pineTallA"]
	for ring: float in [5.0, 13.0, 22.0]:
		var outer: Rect2 = area.grow(ring)
		var step: float = 8.0 + ring * 0.2
		var t: float = 0.0
		var perimeter: float = (outer.size.x + outer.size.y) * 2.0
		while t < perimeter:
			var at: Vector3 = _on_rect(outer, t) + Vector3(_rng.randf_range(-2.0, 2.0), 0.0, _rng.randf_range(-2.0, 2.0))
			cells.place(tree_models[_rng.randi() % tree_models.size()], at, _rng.randf_range(0.0, 360.0), {"scale": _rng.randf_range(6.0, 8.5)}, "far")
			t += step
	var towers: Array[String] = ["city/commercial/building-skyscraper-a", "city/commercial/building-skyscraper-b", "city/commercial/building-skyscraper-c", "city/commercial/building-skyscraper-d", "city/commercial/building-skyscraper-e"]
	var x: float = area.position.x - 40.0
	while x < area.end.x + 40.0:
		cells.place(towers[_rng.randi() % towers.size()], Vector3(x, 0.0, area.position.y - _rng.randf_range(60.0, 110.0)), 180.0, {"scale": _rng.randf_range(9.0, 12.0)}, "far")
		x += _rng.randf_range(28.0, 46.0)


static func _on_rect(r: Rect2, t: float) -> Vector3:
	var w: float = r.size.x
	var h: float = r.size.y
	if t < w:
		return Vector3(r.position.x + t, 0.0, r.position.y)
	if t < w + h:
		return Vector3(r.end.x, 0.0, r.position.y + (t - w))
	if t < 2.0 * w + h:
		return Vector3(r.end.x - (t - w - h), 0.0, r.end.y)
	return Vector3(r.position.x, 0.0, r.end.y - (t - 2.0 * w - h))


## Invisible walls on the map bounds: the founder cannot leave the city.
func _bounds() -> void:
	var area: Rect2 = CityLayout.bounds(layout)
	var height: float = 12.0
	var thickness: float = 2.0
	var specs: Array = [
		[Vector3(area.size.x + 4.0, height, thickness), Vector3(area.get_center().x, height * 0.5, area.position.y - thickness * 0.5)],
		[Vector3(area.size.x + 4.0, height, thickness), Vector3(area.get_center().x, height * 0.5, area.end.y + thickness * 0.5)],
		[Vector3(thickness, height, area.size.y + 4.0), Vector3(area.position.x - thickness * 0.5, height * 0.5, area.get_center().y)],
		[Vector3(thickness, height, area.size.y + 4.0), Vector3(area.end.x + thickness * 0.5, height * 0.5, area.get_center().y)],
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

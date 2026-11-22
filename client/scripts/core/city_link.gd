class_name CityLink
extends RefCounted
## The world script's adapter to the 3D city of the world track (round 4 §3.6), written against
## the documented API only and resolved at run time, so this client works with or without that
## code in the checkout:
## - `WorldBuilder.city` when the world builder already built the city, otherwise a
##   `CityBuilder` (res://scripts/world/city/city_builder.gd) built here, when the script exists;
## - `build_home_interior(slot)` for the founder's home office with its bed, `place_nodes` and
##   `taxi_stand_nodes` for the anchors, `district_at(pos)`;
## - a `DayNightCycle` node (anything with `set_game_hours`) found in the scene.
## Without a city it falls back to the round 3 office (WorldBuilder) and the layout coordinates;
## only then is a stand-in bed added (StandinBed).

const CITY_SCRIPT: String = "res://scripts/world/city/city_builder.gd"
const STANDIN_BED_SPOT: Vector3 = Vector3(2.6, 0.0, -1.65)

var layout: LayoutView
var city: Object = null
var day_night: Node = null
var builder: WorldBuilder
var _homes: Dictionary = {} # slot -> home spot Dictionary
var _root: Node3D


func _init(city_layout: LayoutView) -> void:
	layout = city_layout


## Finds or builds the city after `world_builder.build()`; returns true when a city is present.
func attach(root: Node3D, world_builder: WorldBuilder, quality: Dictionary) -> bool:
	_root = root
	builder = world_builder
	if world_builder != null and "city" in world_builder and world_builder.get("city") != null:
		city = world_builder.get("city")
	elif ResourceLoader.exists(CITY_SCRIPT):
		var script: Script = load(CITY_SCRIPT) as Script
		if script != null and script.can_instantiate():
			city = script.new()
			if city.has_method("build"):
				city.call("build", root, quality)
	day_night = find_day_night(root)
	if day_night == null and city != null and "day_night" in city:
		day_night = city.get("day_night") as Node
	return city != null


func has_city() -> bool:
	return city != null


func has_day_night() -> bool:
	return day_night != null and is_instance_valid(day_night)


func set_game_hours(hours_of_day: float) -> void:
	if has_day_night():
		day_night.call("set_game_hours", hours_of_day)


## The first node under `root` that drives the day/night cycle.
static func find_day_night(root: Node) -> Node:
	if root == null:
		return null
	if root.has_method("set_game_hours"):
		return root
	for child: Node in root.get_children():
		var found: Node = find_day_night(child)
		if found != null:
			return found
	return null


## Everything the world needs about a home: `{computer_position, seat_position, seat_yaw_deg,
## bed_position, bed_yaw_deg, computer_meshes, bed_meshes, screen_material, spawn}`.
func home(slot: int) -> Dictionary:
	if _homes.has(slot):
		return _homes[slot]
	var spot: Dictionary = _city_home(slot) if has_city() and city.has_method("build_home_interior") else _office_home()
	_homes[slot] = spot
	return spot


func _city_home(slot: int) -> Dictionary:
	var interior: Object = city.call("build_home_interior", slot)
	var spot: Dictionary = _read_spot(interior)
	var door: Dictionary = layout.home(slot).get("door", {})
	spot["spawn"] = Vector3(float(door.get("x", spot["seat_position"].x)), 0.05, float(door.get("z", spot["seat_position"].z)) - 1.5)
	if not spot.has("bed_position"):
		_add_standin_bed(spot, Vector3(float(layout.home(slot).get("bed", {}).get("x", 0.0)), 0.0, float(layout.home(slot).get("bed", {}).get("z", 0.0))))
	return spot


func _office_home() -> Dictionary:
	var source: Object = builder.office if builder != null and builder.office != null else builder
	var spot: Dictionary = _read_spot(source)
	spot["spawn"] = Vector3(0.2, 0.05, 0.6)
	if not spot.has("bed_position"):
		_add_standin_bed(spot, STANDIN_BED_SPOT)
	return spot


func _add_standin_bed(spot: Dictionary, center: Vector3) -> void:
	var bed: StandinBed = StandinBed.new()
	bed.build(_root, center, 90.0)
	spot["bed_position"] = bed.bed_position
	spot["bed_yaw_deg"] = bed.bed_yaw_deg
	spot["bed_meshes"] = bed.bed_meshes
	spot["standin_bed"] = true


static func _read_spot(source: Object) -> Dictionary:
	var spot: Dictionary = {}
	if source == null:
		return spot
	for key: String in ["computer_position", "seat_position", "seat_yaw_deg", "screen_material", "computer_meshes", "bed_position", "bed_yaw_deg", "bed_meshes"]:
		if key in source and source.get(key) != null:
			spot[key] = source.get(key)
	return spot


## World position of a place's door/counter: the city's anchor node, or the layout coordinates.
func place_anchor(place: Dictionary) -> Vector3:
	var node: Node3D = _anchor("place_nodes", str(place.get("id", "")))
	return node.global_position if node != null else Vector3(float(place.get("x", 0)), 0.0, float(place.get("z", 0)))


func stand_anchor(stand: Dictionary) -> Vector3:
	var node: Node3D = _anchor("taxi_stand_nodes", str(stand.get("id", "")))
	return node.global_position if node != null else Vector3(float(stand.get("x", 0)), 0.0, float(stand.get("z", 0)))


func district_at(pos: Vector3) -> String:
	if has_city() and city.has_method("district_at"):
		return str(city.call("district_at", pos))
	return layout.district_at(pos.x, pos.z)


func _anchor(property: String, id: String) -> Node3D:
	if not has_city() or not (property in city):
		return null
	var nodes: Variant = city.get(property)
	if nodes is Dictionary and (nodes as Dictionary).get(id) is Node3D:
		var node: Node3D = (nodes as Dictionary)[id]
		return node if node.is_inside_tree() else null
	return null

class_name WorldBuilder
extends RefCounted
## Assembles the 3D world: environment (sky, sun, post), the home office and the street block.
## Units are metres. Every solid piece carries a collider; the economy never touches this.

var root: Node3D
var office: OfficeBuilder
var street: StreetBuilder
var sky: EnvironmentBuilder
## The district city (round 4); null until build_city() runs.
var city: CityBuilder
## Centre of the desk screens (world space).
var computer_position: Vector3 = Vector3.ZERO
## Where the founder sits when using the computer.
var seat_position: Vector3 = Vector3.ZERO
var seat_yaw_deg: float = 180.0
## Emissive material shared by the desk screens (the live state tints it).
var screen_material: StandardMaterial3D
var computer_meshes: Array[MeshInstance3D] = []


func _init(parent: Node3D) -> void:
	root = parent


func build(preset_name: String = "") -> void:
	var quality: Dictionary = WorldQuality.settings(preset_name)
	if root.is_inside_tree():
		WorldQuality.apply_to_viewport(root.get_viewport(), quality)
	sky = EnvironmentBuilder.new()
	sky.build(root, quality)
	office = OfficeBuilder.new(root)
	office.build()
	street = StreetBuilder.new(root)
	street.build()
	computer_position = office.computer_position
	seat_position = office.seat_position
	seat_yaw_deg = office.seat_yaw_deg
	screen_material = office.screen_material
	computer_meshes = office.computer_meshes


## Builds the district city (res://data/city_layout.json) instead of the single street block.
## Place anchors: city.place_nodes (group "city_place"), taxi anchors: city.taxi_stand_nodes
## (group "taxi_stand"), the founder's home and bed: city.build_home_interior(slot).
func build_city(preset_name: String = "") -> void:
	var quality: Dictionary = WorldQuality.settings(preset_name)
	if root.is_inside_tree():
		WorldQuality.apply_to_viewport(root.get_viewport(), quality)
	city = CityBuilder.new()
	city.build(root, quality)
	sky = city.sky

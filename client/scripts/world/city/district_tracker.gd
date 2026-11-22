class_name DistrictTracker
extends Node
## Tells the rest of the game which district the founder is in: emits `district_changed` when the
## founder (the "player" group, or the camera when there is no founder) crosses into another
## district or onto the avenues between them ("" = no district). Checked four times a second.

signal district_changed(district_id: String, district_name: String)

const INTERVAL: float = 0.25

var layout: Dictionary = {}
var current: String = "?"
var _timer: float = INTERVAL


func setup(city_layout: Dictionary) -> void:
	name = "DistrictTracker"
	layout = city_layout


## Display name of a district id ("" for the avenues).
func district_name(district_id: String) -> String:
	return str(CityLayout.district(layout, district_id).get("name", ""))


## Re-evaluates the district for `pos` and emits the signal when it changed.
func update_position(pos: Vector3) -> void:
	var id: String = CityLayout.district_at(layout, pos)
	if id == current:
		return
	current = id
	district_changed.emit(id, district_name(id))


func _process(delta: float) -> void:
	_timer += delta
	if _timer < INTERVAL:
		return
	_timer = 0.0
	var target: Node = get_tree().get_first_node_in_group("player")
	if target is Node3D:
		update_position((target as Node3D).global_position)
	elif get_viewport().get_camera_3d() != null:
		update_position(get_viewport().get_camera_3d().global_position)

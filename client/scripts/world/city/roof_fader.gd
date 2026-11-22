class_name RoofFader
extends Node
## Hides the roof of the founder's home while the founder (or the camera) is inside it, so the
## third-person camera can look down into the room; the roof is back as soon as both are outside.

const MARGIN: float = 0.6

var roof: Node3D
var home: Transform3D = Transform3D.IDENTITY
var half_extents: Vector2 = Vector2(OfficeBuilder.HALF_X, OfficeBuilder.HALF_Z)


func setup(roof_node: Node3D, home_transform: Transform3D) -> void:
	name = "RoofFader"
	roof = roof_node
	home = home_transform


## True when a world position lies inside the home's walls (plus a small margin).
static func is_inside(home_transform: Transform3D, extents: Vector2, pos: Vector3, margin: float = MARGIN) -> bool:
	var local: Vector3 = home_transform.affine_inverse() * pos
	return absf(local.x) <= extents.x + margin and absf(local.z) <= extents.y + margin


func _process(_delta: float) -> void:
	if roof == null:
		return
	var inside: bool = false
	var player: Node = get_tree().get_first_node_in_group("player")
	if player is Node3D:
		inside = is_inside(home, half_extents, (player as Node3D).global_position)
	var camera: Camera3D = get_viewport().get_camera_3d()
	if not inside and camera != null:
		inside = is_inside(home, half_extents, camera.global_position, 0.2) and camera.global_position.y < OfficeBuilder.ROOF_Y + 3.0
	roof.visible = not inside

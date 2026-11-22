class_name StandinBed
extends RefCounted
## A plain bed built from boxes, used ONLY when the world in this checkout has no home interior
## with a bed (the world track's `CityBuilder.build_home_interior()` provides the real one and
## then this is never built). It keeps the sleep flow usable and testable meanwhile.

const LENGTH: float = 2.0
const WIDTH: float = 1.05
const TOP_Y: float = 0.5

var bed_position: Vector3 = Vector3.ZERO
var bed_yaw_deg: float = 90.0
var bed_meshes: Array[MeshInstance3D] = []


## Builds the bed with its head towards local -z, turned by `yaw_deg`, centred on `center`.
func build(parent: Node3D, center: Vector3, yaw_deg: float) -> Node3D:
	bed_yaw_deg = yaw_deg
	bed_position = Vector3(center.x, TOP_Y, center.z)
	var holder: Node3D = Node3D.new()
	holder.name = "StandinBed"
	holder.position = Vector3(center.x, 0.0, center.z)
	holder.rotation_degrees.y = yaw_deg
	parent.add_child(holder)
	_box(holder, Vector3(WIDTH + 0.08, 0.32, LENGTH + 0.08), Vector3(0, 0.16, 0), Color("#5B4636"))
	_box(holder, Vector3(WIDTH, 0.18, LENGTH), Vector3(0, 0.41, 0), Color("#E9E4DA"))
	_box(holder, Vector3(WIDTH - 0.2, 0.1, 0.34), Vector3(0, 0.55, -LENGTH * 0.5 + 0.26), Color("#F5F2EC"))
	_box(holder, Vector3(WIDTH + 0.02, 0.06, LENGTH * 0.58), Vector3(0, 0.52, LENGTH * 0.2), Color("#3F5D86"))
	_box(holder, Vector3(WIDTH + 0.08, 0.7, 0.08), Vector3(0, 0.35, -LENGTH * 0.5 - 0.02), Color("#4A392C"))
	var body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(WIDTH + 0.08, 0.6, LENGTH + 0.1)
	shape.shape = box
	shape.position.y = 0.3
	body.add_child(shape)
	holder.add_child(body)
	return holder


func _box(holder: Node3D, size: Vector3, pos: Vector3, color: Color) -> void:
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position = pos
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.85
	mesh.material_override = mat
	holder.add_child(mesh)
	bed_meshes.append(mesh)

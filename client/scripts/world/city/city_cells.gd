class_name CityCells
extends RefCounted
## Spatial batching of the static city. Everything static is placed into a container per square
## cell and per layer; `finalize()` then merges each container into one mesh (MeshMerger), so the
## renderer draws a cell layer with one call per material and culls it as a unit by frustum and
## by the layer's visibility range. Colliders stay as separate static bodies.

const CELL_SIZE: float = 64.0
## layer -> [visibility range end in metres (0 = always), casts shadows]
const LAYERS: Dictionary = {
	"ground": [0.0, false],
	"far": [0.0, true],
	"near": [190.0, true],
	"detail": [110.0, false],
}

var root: Node3D
var _containers: Dictionary = {}
var merged_count: int = 0


func _init(parent: Node3D) -> void:
	root = parent


static func cell_of(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / CELL_SIZE), floori(pos.z / CELL_SIZE))


static func cell_center(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL_SIZE, 0.0, (cell.y + 0.5) * CELL_SIZE)


## The container of `layer` for the cell holding `pos` (created on demand, at the cell centre).
func container(pos: Vector3, layer: String) -> Node3D:
	var cell: Vector2i = cell_of(pos)
	var key: String = "%s:%d:%d" % [layer, cell.x, cell.y]
	if not _containers.has(key):
		var node: Node3D = Node3D.new()
		node.name = "Cell_%s_%d_%d" % [layer, cell.x, cell.y]
		node.position = cell_center(cell)
		node.set_meta("layer", layer)
		root.add_child(node)
		_containers[key] = node
	return _containers[key]


## Places a kit model (AssetLibrary.place options) at a world position in the right cell.
func place(path: String, pos: Vector3, yaw_deg: float = 0.0, opts: Dictionary = {}, layer: String = "near") -> Node3D:
	var parent: Node3D = container(pos, layer)
	return AssetLibrary.place(parent, path, pos - parent.position, yaw_deg, opts)


## Adds a box (world centre and size) with a shared material; `solid` adds a collider.
func box(center: Vector3, size: Vector3, material: Material, layer: String = "ground", yaw_deg: float = 0.0, solid: bool = false) -> MeshInstance3D:
	var parent: Node3D = container(center, layer)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = material
	mi.position = center - parent.position
	mi.rotation_degrees.y = yaw_deg
	parent.add_child(mi)
	if solid:
		var body: StaticBody3D = StaticBody3D.new()
		var shape: CollisionShape3D = CollisionShape3D.new()
		var box_shape: BoxShape3D = BoxShape3D.new()
		box_shape.size = size
		shape.shape = box_shape
		body.add_child(shape)
		body.position = mi.position
		body.rotation_degrees.y = yaw_deg
		parent.add_child(body)
	return mi


## Adds any mesh (cylinder, sphere, quad...) at a world transform.
func mesh(mesh_resource: Mesh, xform: Transform3D, material: Material, layer: String = "near") -> MeshInstance3D:
	var parent: Node3D = container(xform.origin, layer)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh_resource
	mi.material_override = material
	mi.transform = Transform3D(xform.basis, xform.origin - parent.position)
	parent.add_child(mi)
	return mi


## A ground rectangle (x, z) as a thin slab whose top sits at `top_y`; long rectangles are split
## at cell borders so every piece is culled with its own cell.
func slab(area: Rect2, top_y: float, thickness: float, material: Material, layer: String = "ground") -> void:
	var x: float = area.position.x
	while x < area.end.x - 0.001:
		var next_x: float = minf(area.end.x, (floorf(x / CELL_SIZE) + 1.0) * CELL_SIZE)
		var z: float = area.position.y
		while z < area.end.y - 0.001:
			var next_z: float = minf(area.end.y, (floorf(z / CELL_SIZE) + 1.0) * CELL_SIZE)
			var center: Vector3 = Vector3((x + next_x) * 0.5, top_y - thickness * 0.5, (z + next_z) * 0.5)
			box(center, Vector3(next_x - x, thickness, next_z - z), material, layer)
			z = next_z
		x = next_x


## Merges every container into one mesh per material and applies the layer's range and shadows.
func finalize() -> void:
	for key: String in _containers:
		var node: Node3D = _containers[key]
		var spec: Array = LAYERS.get(str(node.get_meta("layer")), [0.0, true])
		if MeshMerger.merge(node, bool(spec[1]), float(spec[0])) != null:
			merged_count += 1


func container_count() -> int:
	return _containers.size()

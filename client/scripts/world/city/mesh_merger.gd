class_name MeshMerger
extends RefCounted
## Bakes every static MeshInstance3D below a node into one mesh with one surface per material,
## so a whole city cell costs a handful of draw calls instead of one per model. Colliders and
## other nodes are left in place; nodes tagged with the meta "dynamic" are skipped entirely.


## Merges the meshes below `node` (in `node`'s space) into one MeshInstance3D child named
## "Merged" and frees the originals. Returns the new instance, or null when nothing was merged.
static func merge(node: Node3D, cast_shadows: bool = true, visibility_end: float = 0.0) -> MeshInstance3D:
	var tools: Dictionary = {}
	var materials: Dictionary = {}
	var order: Array[String] = []
	var sources: Array[MeshInstance3D] = []
	_collect(node, Transform3D.IDENTITY, tools, materials, order, sources)
	if order.is_empty():
		return null
	var mesh: ArrayMesh = ArrayMesh.new()
	for key: String in order:
		var tool: SurfaceTool = tools[key]
		tool.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, materials[key])
	for source: MeshInstance3D in sources:
		if not is_instance_valid(source):
			continue
		if source.get_parent() != null:
			source.get_parent().remove_child(source)
		source.free()
	var merged: MeshInstance3D = MeshInstance3D.new()
	merged.name = "Merged"
	merged.mesh = mesh
	merged.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if visibility_end > 0.0:
		merged.visibility_range_end = visibility_end
		merged.visibility_range_end_margin = 8.0
	node.add_child(merged)
	return merged


static func _collect(node: Node, xform: Transform3D, tools: Dictionary, materials: Dictionary, order: Array[String], sources: Array[MeshInstance3D]) -> void:
	for child: Node in node.get_children():
		if not (child is Node3D) or child.has_meta("dynamic"):
			continue
		var child_xform: Transform3D = xform * (child as Node3D).transform
		if child is MeshInstance3D and (child as MeshInstance3D).visible and (child as MeshInstance3D).mesh != null:
			var mi: MeshInstance3D = child
			for surface: int in range(mi.mesh.get_surface_count()):
				if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var material: Material = surface_material(mi, surface)
				var key: String = str(material.get_instance_id()) if material != null else "none"
				if not tools.has(key):
					var tool: SurfaceTool = SurfaceTool.new()
					tool.begin(Mesh.PRIMITIVE_TRIANGLES)
					tools[key] = tool
					materials[key] = material
					order.append(key)
				(tools[key] as SurfaceTool).append_from(mi.mesh, surface, child_xform)
			sources.append(mi)
		_collect(child, child_xform, tools, materials, order, sources)


## The material a surface is drawn with: the instance override, then the surface override, then
## the mesh's own (the engine's precedence).
static func surface_material(mi: MeshInstance3D, surface: int) -> Material:
	var material: Material = mi.material_override
	if material == null:
		material = mi.get_surface_override_material(surface)
	if material == null:
		material = mi.mesh.surface_get_material(surface)
	return material

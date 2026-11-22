class_name AssetLibrary
extends RefCounted
## Loads the CC0 model kits (Kenney, see assets/CREDITS.md), caches the scenes and places
## them with optional box colliders. Every placement is wrapped in a holder node so physics
## bodies are never scaled: the holder carries position and yaw, the model carries the scale.

const MODELS: String = "res://assets/models/"

static var _cache: Dictionary = {}


## Loads (and caches) a model scene. `path` is relative to assets/models/, without extension.
static func scene(path: String) -> PackedScene:
	if not _cache.has(path):
		_cache[path] = load("%s%s.glb" % [MODELS, path])
	return _cache[path]


## Places a model and returns its holder. The model's footprint is centred on `pos` (x and z)
## and its lowest point sits at `pos.y`; the holder is then turned by `yaw_deg`, so models
## rotate around their own centre. Options (all optional):
##   scale   model scale: a float, or a Vector3 for flat tiles (the furniture kit is authored
##           at half size: use 2.0)
##   solid   add a box collider fitted to the model's bounds
##   collider Vector3 size of a box collider centred on the footprint (overrides `solid`)
##   colliders Array of [size, centre] boxes in holder space (overrides both, e.g. a doorway)
##   inset   metres to shrink the collider on each horizontal side
##   recolor kit material name -> colour overrides (furniture kit only)
##   anchor  "center" (default) or "front": the model's front face (max z) sits on `pos.z`,
##           used for wall pieces so every finished face lies on one plane
static func place(parent: Node3D, path: String, pos: Vector3, yaw_deg: float = 0.0, opts: Dictionary = {}) -> Node3D:
	var packed: PackedScene = scene(path)
	assert(packed != null, "missing model %s" % path)
	var scale_opt: Variant = opts.get("scale", 1.0)
	var model_scale: Vector3 = scale_opt if scale_opt is Vector3 else Vector3.ONE * float(scale_opt)
	var holder: Node3D = Node3D.new()
	holder.name = path.get_file()
	holder.set_meta("model", path) # duplicate names get mangled by the engine; the path stays findable
	holder.position = pos
	holder.rotation_degrees.y = yaw_deg
	var model: Node3D = packed.instantiate()
	model.scale = model_scale
	var box: AABB = local_aabb(model)
	var center: Vector3 = box.get_center()
	var z_anchor: float = box.end.z if str(opts.get("anchor", "center")) == "front" else center.z
	model.position = Vector3(-center.x, -box.position.y, -z_anchor) * model_scale
	holder.add_child(model)
	if path.begins_with("furniture/"):
		WorldPalette.apply(model, opts.get("recolor", {}))
	elif path.begins_with("city/") or path.begins_with("cars/") or path.begins_with("nature/"):
		WorldPalette.warm(model, WindowGlow.kit_of(path))
	if opts.has("colliders"):
		for box_spec: Array in opts["colliders"]:
			add_box_collider(holder, box_spec[0], box_spec[1])
	elif opts.has("collider"):
		var custom: Vector3 = opts["collider"]
		add_box_collider(holder, custom, Vector3(0.0, custom.y * 0.5, (center.z - z_anchor) * model_scale.z))
	elif bool(opts.get("solid", false)):
		var inset: float = float(opts.get("inset", 0.0))
		var size: Vector3 = box.size * model_scale - Vector3(inset * 2.0, 0.0, inset * 2.0)
		if size.x > 0.02 and size.z > 0.02:
			add_box_collider(holder, size, Vector3(0.0, size.y * 0.5, (center.z - z_anchor) * model_scale.z))
	parent.add_child(holder)
	return holder


## Adds a static box collider as a child of `holder`.
static func add_box_collider(holder: Node3D, size: Vector3, center: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = center
	body.add_child(shape)
	holder.add_child(body)
	return body


## Combined bounds of every mesh below `node`, in the node's own space (scale of `node`
## excluded). Works before the node enters the tree.
static func local_aabb(node: Node3D) -> AABB:
	var parts: Array[AABB] = []
	_collect_bounds(node, Transform3D.IDENTITY, parts)
	if parts.is_empty():
		return AABB()
	var out: AABB = parts[0]
	for i: int in range(1, parts.size()):
		out = out.merge(parts[i])
	return out


static func _collect_bounds(node: Node, xform: Transform3D, parts: Array[AABB]) -> void:
	if node is MeshInstance3D:
		parts.append(xform * (node as MeshInstance3D).get_aabb())
	for child: Node in node.get_children():
		if child is Node3D:
			_collect_bounds(child, xform * (child as Node3D).transform, parts)


## All MeshInstance3D nodes below `node` (inclusive).
static func meshes_of(node: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		found.append(node)
	for child: Node in node.get_children():
		found.append_array(meshes_of(child))
	return found


## Footprint and height of a model at `model_scale`, without placing it.
static func footprint(path: String, model_scale: float = 1.0) -> Vector3:
	var instance: Node3D = scene(path).instantiate()
	var size: Vector3 = local_aabb(instance).size * model_scale
	instance.free()
	return size


## Turns shadow casting on or off for every mesh below `node` (distant props skip it).
static func set_casts_shadows(node: Node, enabled: bool) -> void:
	var mode: GeometryInstance3D.ShadowCastingSetting = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi: MeshInstance3D in meshes_of(node):
		mi.cast_shadow = mode

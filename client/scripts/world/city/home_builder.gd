class_name HomeBuilder
extends RefCounted
## The founders' homes in the Residential district: one studio per seat slot. Every slot gets the
## closed exterior (walls, opaque glass that glows at night, roof, shut door), merged into a few
## draw calls; the slot of the local founder is swapped for the detailed interior with the desk and
## the bed (`build_interior`). Front planters and a house number make each home recognisable.

const TRIMS: Array[Color] = [Color("#2F4A6B"), Color("#6B3F2F"), Color("#2F6B4F"), Color("#5B4A7A"), Color("#7A5B2F"), Color("#2F5F6B"), Color("#6B2F4A"), Color("#4A4F57")]

var layout: Dictionary
var parent: Node3D
var cells: CityCells
var exteriors: Dictionary = {}
var reserved: Array[Rect2] = []


func _init(city_layout: Dictionary, homes_parent: Node3D, city_cells: CityCells) -> void:
	layout = city_layout
	parent = homes_parent
	cells = city_cells


## Ground rectangle of a home (walls plus a small margin).
static func home_rect(xform: Transform3D, margin: float = 0.6) -> Rect2:
	var hx: float = OfficeBuilder.HALF_X + 0.25 + margin
	var hz: float = OfficeBuilder.HALF_Z + 0.25 + margin
	var r: Rect2 = Rect2(Vector2((xform * Vector3(-hx, 0.0, -hz)).x, (xform * Vector3(-hx, 0.0, -hz)).z), Vector2.ZERO)
	for corner: Vector3 in [Vector3(hx, 0.0, -hz), Vector3(-hx, 0.0, hz), Vector3(hx, 0.0, hz)]:
		var p: Vector3 = xform * corner
		r = r.expand(Vector2(p.x, p.z))
	return r


func build() -> void:
	for entry: Dictionary in layout.get("homes", []):
		var slot: int = int(entry.get("slot", 0))
		var xform: Transform3D = CityLayout.home_transform(layout, slot)
		reserved.append(home_rect(xform, 3.0))
		build_exterior(slot)
		_front(slot, xform)


## The closed exterior of `slot` (replaces nothing; call after freeing an interior).
func build_exterior(slot: int) -> Node3D:
	var node: Node3D = Node3D.new()
	node.name = "Home_%d" % slot
	node.transform = CityLayout.home_transform(layout, slot)
	node.set_meta("slot", slot)
	parent.add_child(node)
	var shell: OfficeBuilder = OfficeBuilder.new(node)
	shell.facade = TRIMS[slot % TRIMS.size()]
	shell.build_shell(true)
	MeshMerger.merge(node, true, 0.0)
	exteriors[slot] = node
	return node


## Removes the exterior of `slot` (before its interior is built).
func remove_exterior(slot: int) -> void:
	var node: Node3D = exteriors.get(slot)
	if node != null:
		node.get_parent().remove_child(node)
		node.queue_free()
	exteriors.erase(slot)


## The detailed home of `slot` (desk, computer, bed, lights), merged except the interactive meshes
## and the roof. Returns the builder with every position still in the home's local space.
func build_interior(slot: int) -> Array:
	remove_exterior(slot)
	var node: Node3D = Node3D.new()
	node.name = "HomeInterior_%d" % slot
	node.transform = CityLayout.home_transform(layout, slot)
	parent.add_child(node)
	var office: OfficeBuilder = OfficeBuilder.new(node)
	office.facade = TRIMS[slot % TRIMS.size()]
	office.build()
	office.roof.set_meta("dynamic", true)
	MeshMerger.merge(node, true, 0.0)
	return [node, office]


## Planters either side of the door and a lit house number above it.
func _front(slot: int, xform: Transform3D) -> void:
	for dx: float in [OfficeBuilder.DOOR_X - 1.1, OfficeBuilder.DOOR_X + 1.1]:
		if absf(dx) > OfficeBuilder.HALF_X:
			continue
		cells.place("city/suburban/planter", xform * Vector3(dx, 0.0, OfficeBuilder.HALF_Z + 0.55), rad_to_deg(xform.basis.get_euler().y), {"scale": 3.0, "solid": true}, "detail")
	var label: Label3D = Signage.text_label(str(slot + 1), 0.5, 0.36)
	label.position = xform * Vector3(OfficeBuilder.DOOR_X, 2.42, OfficeBuilder.HALF_Z + 0.27)
	label.rotation_degrees.y = rad_to_deg(xform.basis.get_euler().y)
	label.name = "HouseNumber_%d" % slot
	parent.add_child(label)

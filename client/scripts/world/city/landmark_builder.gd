class_name LandmarkBuilder
extends RefCounted
## One landmark building per place of the layout (except the plaza and the park, built by their
## own builders): the facade sits a few metres behind the place point (the door / counter), a sign
## with the place label hangs over the entrance, and a coloured disc marks the spot where E works.
## Each place also gets an anchor node at its point (CityBuilder.place_nodes).

## place id -> [model, scale, setback from the place point to the facade, yaw, extras]
const SPECS: Dictionary = {
	"career_center": ["city/commercial/building-n", 7.0, 2.0, 0.0, "plain"],
	"campus_cafe": ["city/commercial/building-c", 6.5, 3.0, 0.0, "cafe"],
	"central_cafe": ["city/commercial/building-e", 7.0, 4.5, 0.0, "cafe"],
	"marketing_agency": ["city/commercial/building-k", 7.0, 3.0, 0.0, "billboard"],
	"bank": ["city/commercial/building-i", 9.0, 2.0, 0.0, "plain"],
	"investor_hub": ["city/commercial/building-skyscraper-d", 8.0, 2.0, 0.0, "plain"],
	"coworking": ["city/commercial/building-j", 7.0, 6.0, 0.0, "terrace"],
	"client_meetings": ["city/commercial/building-skyscraper-a", 8.0, 2.0, 0.0, "plain"],
	"gym": ["city/industrial/building-s", 7.0, 1.6, 0.0, "gym"],
	"data_center": ["city/industrial/building-l", 9.0, 1.6, 180.0, "data_center"],
	"dev_studio": ["city/industrial/building-g", 7.0, 1.6, 0.0, "plain"],
}

var cells: CityCells
var layout: Dictionary
var parent: Node3D
## Ground rectangles taken by landmarks (buildings and forecourts): nothing else is built there.
var reserved: Array[Rect2] = []
var anchors: Dictionary = {}
var signs: Array[Label3D] = []


func _init(city_cells: CityCells, city_layout: Dictionary, sign_parent: Node3D) -> void:
	cells = city_cells
	layout = city_layout
	parent = sign_parent


func build() -> void:
	for place: Dictionary in layout.get("places", []):
		var id: String = str(place.get("id", ""))
		var anchor: Node3D = Node3D.new()
		anchor.name = id
		anchor.position = CityLayout.point(place)
		anchor.set_meta("place", place)
		anchor.add_to_group("city_place")
		parent.add_child(anchor)
		anchors[id] = anchor
		_marker(place)
		if SPECS.has(id):
			_landmark(place, SPECS[id])


## Footprint rectangle (x, z) of a model of `size` whose front face is at `facade`, turned by `yaw`.
static func footprint_rect(facade: Vector3, size: Vector3, yaw_deg: float) -> Rect2:
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var corners: Array[Vector3] = [
		facade + basis * Vector3(-size.x * 0.5, 0.0, 0.0), facade + basis * Vector3(size.x * 0.5, 0.0, 0.0),
		facade + basis * Vector3(-size.x * 0.5, 0.0, -size.z), facade + basis * Vector3(size.x * 0.5, 0.0, -size.z),
	]
	var r: Rect2 = Rect2(Vector2(corners[0].x, corners[0].z), Vector2.ZERO)
	for c: Vector3 in corners:
		r = r.expand(Vector2(c.x, c.z))
	return r


func _landmark(place: Dictionary, spec: Array) -> void:
	var path: String = spec[0]
	var model_scale: float = spec[1]
	var setback: float = spec[2]
	var yaw: float = spec[3]
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw))
	var forward: Vector3 = basis * Vector3.BACK
	var point: Vector3 = CityLayout.point(place)
	var facade: Vector3 = point - forward * setback
	var size: Vector3 = AssetLibrary.footprint(path, model_scale)
	cells.place(path, facade, yaw, {"scale": model_scale, "solid": true, "anchor": "front"}, "far")
	var rect: Rect2 = footprint_rect(facade, size, yaw)
	reserved.append(rect.grow(1.5).merge(Rect2(Vector2(point.x, point.z), Vector2.ZERO).grow(3.0)))
	var accent: Color = Color(str(CityLayout.district(layout, str(place.get("district", ""))).get("color", "#FFFFFF")))
	var sign_width: float = clampf(size.x * 0.72, 4.0, 9.5)
	var sign_y: float = minf(4.2, size.y - 1.2)
	signs.append(Signage.board(cells, parent, str(place.get("label", "")), facade + forward * 0.3 + Vector3(0.0, sign_y, 0.0), yaw, sign_width, accent))
	match str(spec[4]):
		"cafe":
			_cafe_terrace(point, facade, basis, size)
		"terrace":
			_parasols(point, basis, [-6.0, 6.0])
		"billboard":
			signs.append(Signage.board(cells, parent, str(place.get("label", "")).get_slice(" ", 0).to_upper(), facade - forward * size.z * 0.5 + Vector3(0.0, size.y + 2.4, 0.0), yaw, minf(size.x * 0.8, 11.0), accent, 2.6))
			cells.box(facade - forward * size.z * 0.5 + Vector3(-2.0, size.y + 0.6, 0.0), Vector3(0.2, 1.2, 0.2), CityMaterials.get_material("metal"), "near")
			cells.box(facade - forward * size.z * 0.5 + Vector3(2.0, size.y + 0.6, 0.0), Vector3(0.2, 1.2, 0.2), CityMaterials.get_material("metal"), "near")
		"gym":
			_pull_up_bars(point + basis * Vector3(6.5, 0.0, 1.0), yaw)
		"data_center":
			_data_center_yard(facade, basis, size)


## A small coloured disc on the ground where the place's E prompt works.
func _marker(place: Dictionary) -> void:
	var color: Color = Color(str(CityLayout.district(layout, str(place.get("district", ""))).get("color", "#FFFFFF")))
	var disc: CylinderMesh = CylinderMesh.new()
	disc.top_radius = 1.1
	disc.bottom_radius = 1.1
	disc.height = 0.02
	disc.radial_segments = 24
	disc.rings = 1
	var y: float = 0.085
	cells.mesh(disc, Transform3D(Basis.IDENTITY, CityLayout.point(place, y)), CityMaterials.emitter("marker_%s" % color.to_html(false), color.darkened(0.15), 0.25), "detail")


func _cafe_terrace(point: Vector3, facade: Vector3, basis: Basis, size: Vector3) -> void:
	var forward: Vector3 = basis * Vector3.BACK
	var awning_y: float = 2.7
	for side: float in [-1.0, 1.0]:
		var at: Vector3 = facade + basis * Vector3(side * size.x * 0.25, 0.0, 0.0) + Vector3(0.0, awning_y, 0.0)
		cells.place("city/commercial/detail-awning-wide", at, rad_to_deg(basis.get_euler().y), {"scale": 6.0, "anchor": "front"}, "near")
	_parasols(point + forward * 0.5, basis, [-4.2, 4.2])


func _parasols(point: Vector3, basis: Basis, offsets: Array) -> void:
	var yaw: float = rad_to_deg(basis.get_euler().y)
	var index: int = 0
	for lateral: float in offsets:
		var spot: Vector3 = point + basis * Vector3(lateral, 0.0, 0.0)
		var model: String = "city/commercial/detail-parasol-a" if index % 2 == 0 else "city/commercial/detail-parasol-b"
		cells.place(model, spot, yaw, {"scale": 6.0, "collider": Vector3(0.9, 1.2, 0.9)}, "near")
		for k: int in range(3):
			var angle: float = TAU * k / 3.0 + 0.4
			var seat: Vector3 = spot + Vector3(cos(angle), 0.0, sin(angle)) * 1.25
			cells.place("furniture/stoolBar", seat, rad_to_deg(-angle) + 90.0, {"scale": 1.6}, "detail")
		index += 1


func _pull_up_bars(base: Vector3, yaw: float) -> void:
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw))
	var metal: Material = CityMaterials.get_material("metal")
	for i: int in range(3):
		var x: float = i * 1.6
		cells.box(base + basis * Vector3(x, 1.2, 0.0), Vector3(0.1, 2.4, 0.1), metal, "near", yaw, true)
	cells.mesh(Signage.box_mesh(Vector3(3.3, 0.06, 0.06)), Transform3D(basis, base + basis * Vector3(1.6, 2.35, 0.0)), metal, "near")
	cells.mesh(Signage.box_mesh(Vector3(3.3, 0.06, 0.06)), Transform3D(basis, base + basis * Vector3(1.6, 1.6, 0.0)), metal, "near")


## Cooling tanks and a row of solar panels beside the data hall.
func _data_center_yard(facade: Vector3, basis: Basis, size: Vector3) -> void:
	var yaw: float = rad_to_deg(basis.get_euler().y)
	for i: int in range(3):
		var at: Vector3 = facade + basis * Vector3(size.x * 0.5 + 6.0, 0.0, -4.0 - i * 9.0)
		cells.place("city/industrial/detail-tank-large", at, yaw, {"scale": 5.0, "solid": true}, "far")
	reserved.append(Rect2(Vector2(facade.x, facade.z), Vector2.ZERO).expand(Vector2((facade + basis * Vector3(size.x * 0.5 + 12.0, 0.0, -size.z - 4.0)).x, (facade + basis * Vector3(size.x * 0.5 + 12.0, 0.0, -size.z - 4.0)).z)).grow(1.0))

class_name RoadBuilder
extends RefCounted
## Builds the road network of CityRoads: asphalt, sidewalks with curbs, lane markings, zebra
## crossings at junctions, street lamps (registered for the night) and parked cars. Everything is
## static and goes into the merged city cells.

const ASPHALT_TOP: float = 0.025
const SIDEWALK_TOP: float = 0.07
const LAMP_SPACING: float = 26.0
const LAMP_SCALE: float = 5.6
const CAR_SCALE: float = 1.2
const PARKED_CARS: Array[String] = ["cars/sedan", "cars/suv", "cars/van", "cars/hatchback-sports", "cars/delivery", "cars/sedan-sports", "cars/suv-luxury"]

var cells: CityCells
var lamps: CityLamps
var segments: Array[Dictionary] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(city_cells: CityCells, city_lamps: CityLamps) -> void:
	cells = city_cells
	lamps = city_lamps
	segments = CityRoads.segments()
	_rng.seed = 1337


func build(keep_clear: Array[Rect2]) -> void:
	for seg: Dictionary in segments:
		_asphalt(seg)
		_markings(seg)
		for side: float in [-1.0, 1.0]:
			_sidewalk(seg, side, keep_clear)
	_crossings()


## Rectangle of one sidewalk of a segment (side -1 = towards -z / -x).
static func sidewalk_rect(seg: Dictionary, side: float) -> Rect2:
	var half: float = float(seg["width"]) * 0.5
	var near: float = float(seg["at"]) + side * half
	var far: float = near + side * CityRoads.SIDEWALK
	var a: float = minf(near, far)
	var length: float = float(seg["to"]) - float(seg["from"])
	if str(seg["axis"]) == "x":
		return Rect2(float(seg["from"]), a, length, CityRoads.SIDEWALK)
	return Rect2(a, float(seg["from"]), CityRoads.SIDEWALK, length)


## Intervals along `seg` covered by perpendicular roads inside `area` (their asphalt, or asphalt
## plus sidewalks when `with_sidewalks`).
func _holes(seg: Dictionary, area: Rect2, with_sidewalks: bool) -> Array[Vector2]:
	var spans: Array[Vector2] = []
	for other: Dictionary in segments:
		if other["axis"] == seg["axis"]:
			continue
		var r: Rect2 = CityRoads.outer_rect(other) if with_sidewalks else CityRoads.asphalt_rect(other)
		if not r.intersects(area):
			continue
		spans.append(Vector2(r.position.x, r.end.x) if str(seg["axis"]) == "x" else Vector2(r.position.y, r.end.y))
	return CityRoads.merge_spans(spans)


func _piece_rect(seg: Dictionary, span: Vector2, across_min: float, across_size: float) -> Rect2:
	if str(seg["axis"]) == "x":
		return Rect2(span.x, across_min, span.y - span.x, across_size)
	return Rect2(across_min, span.x, across_size, span.y - span.x)


func _asphalt(seg: Dictionary) -> void:
	var area: Rect2 = CityRoads.asphalt_rect(seg)
	var holes: Array[Vector2] = []
	if str(seg["axis"]) != "x":
		holes = _holes(seg, area, false)
	var half: float = float(seg["width"]) * 0.5
	for span: Vector2 in CityRoads.subtract(float(seg["from"]), float(seg["to"]), holes):
		cells.slab(_piece_rect(seg, span, float(seg["at"]) - half, half * 2.0), ASPHALT_TOP, 0.1, CityMaterials.get_material("asphalt"))


func _sidewalk(seg: Dictionary, side: float, keep_clear: Array[Rect2]) -> void:
	var area: Rect2 = sidewalk_rect(seg, side)
	var holes: Array[Vector2] = _holes(seg, area, str(seg["axis"]) == "z")
	var across_min: float = area.position.y if str(seg["axis"]) == "x" else area.position.x
	var curb_at: float = float(seg["at"]) + side * (float(seg["width"]) * 0.5 + 0.15)
	var lamp_at: float = float(seg["at"]) + side * (float(seg["width"]) * 0.5 + 0.7)
	for span: Vector2 in CityRoads.subtract(float(seg["from"]), float(seg["to"]), holes):
		cells.slab(_piece_rect(seg, span, across_min, CityRoads.SIDEWALK), SIDEWALK_TOP, 0.14, CityMaterials.get_material("sidewalk"))
		cells.slab(_piece_rect(seg, span, curb_at - 0.15, 0.3), SIDEWALK_TOP + 0.01, 0.16, CityMaterials.get_material("curb"))
		_lamps_along(seg, span, side, lamp_at, keep_clear)
		_parked_cars(seg, span, side, keep_clear)


func _lamps_along(seg: Dictionary, span: Vector2, side: float, across: float, keep_clear: Array[Rect2]) -> void:
	var length: float = span.y - span.x
	if length < 10.0:
		return
	var count: int = maxi(1, int(length / LAMP_SPACING))
	var step: float = length / count
	var yaw: float
	if str(seg["axis"]) == "x":
		yaw = 0.0 if side > 0.0 else 180.0
	else:
		yaw = 90.0 if side > 0.0 else 270.0
	# Stagger the two sides so the light pools alternate.
	var shift: float = step * (0.25 if side > 0.0 else 0.75)
	for i: int in range(count):
		var t: float = span.x + shift + i * step
		var pos: Vector3 = CityRoads.point_on(seg, t, across - float(seg["at"]))
		if _blocked(pos, keep_clear, 1.5):
			continue
		cells.place("city/roads/light-curved", pos, yaw, {"scale": LAMP_SCALE, "collider": Vector3(0.3, 4.0, 0.3)}, "near")
		var to_road: Vector3 = CityRoads.point_on(seg, t, 0.0) - pos
		to_road.y = 0.0
		var head: Vector3 = pos + to_road.normalized() * 1.05
		head.y = 3.62
		lamps.add_lamp(head, cells)


func _parked_cars(seg: Dictionary, span: Vector2, side: float, keep_clear: Array[Rect2]) -> void:
	if seg["kind"] == "avenue":
		return
	var lane: float = side * (float(seg["width"]) * 0.5 - 1.0)
	var t: float = span.x + 12.0
	while t < span.y - 12.0:
		if _rng.randf() < 0.38:
			var pos: Vector3 = CityRoads.point_on(seg, t, lane)
			if not _blocked(pos, keep_clear, 3.0):
				var path: String = PARKED_CARS[_rng.randi() % PARKED_CARS.size()]
				var yaw: float = CityRoads.heading_yaw(seg, side)
				cells.place(path, pos, yaw, {"scale": CAR_SCALE, "solid": true}, "near")
		t += 7.0


func _markings(seg: Dictionary) -> void:
	var area: Rect2 = CityRoads.asphalt_rect(seg)
	var holes: Array[Vector2] = []
	for hole: Vector2 in _holes(seg, area.grow(2.0), false):
		holes.append(Vector2(hole.x - 4.0, hole.y + 4.0))
	var paint: Material = CityMaterials.get_material("paint")
	var yellow: Material = CityMaterials.get_material("paint_yellow")
	var y: float = ASPHALT_TOP + 0.006
	for span: Vector2 in CityRoads.subtract(float(seg["from"]), float(seg["to"]), CityRoads.merge_spans(holes)):
		if seg["kind"] == "avenue":
			for offset: float in [-0.18, 0.18]:
				_line(seg, span, offset, 0.14, yellow, y)
			for offset: float in [-3.5, 3.5]:
				_dashes(seg, span, offset, paint, y)
		else:
			_dashes(seg, span, 0.0, paint, y)


func _line(seg: Dictionary, span: Vector2, offset: float, width: float, material: Material, y: float) -> void:
	var center_t: float = (span.x + span.y) * 0.5
	var length: float = span.y - span.x
	var center: Vector3 = CityRoads.point_on(seg, center_t, offset, y)
	var size: Vector3 = Vector3(length, 0.01, width) if str(seg["axis"]) == "x" else Vector3(width, 0.01, length)
	# Long lines are split by the slab helper so each piece culls with its cell.
	cells.slab(Rect2(center.x - size.x * 0.5, center.z - size.z * 0.5, size.x, size.z), y + 0.005, 0.01, material, "detail")


func _dashes(seg: Dictionary, span: Vector2, offset: float, material: Material, y: float) -> void:
	var t: float = span.x + 1.5
	while t + 3.0 < span.y:
		var center: Vector3 = CityRoads.point_on(seg, t + 1.5, offset, y)
		var size: Vector3 = Vector3(3.0, 0.01, 0.15) if str(seg["axis"]) == "x" else Vector3(0.15, 0.01, 3.0)
		cells.box(center, size, material, "detail")
		t += 7.0


## Zebra crossings on every street arm just outside each junction.
func _crossings() -> void:
	var paint: Material = CityMaterials.get_material("paint")
	for seg: Dictionary in segments:
		var area: Rect2 = CityRoads.asphalt_rect(seg)
		for hole: Vector2 in _holes(seg, area.grow(2.0), false):
			for edge: float in [hole.x - 2.4, hole.y + 2.4]:
				if edge < float(seg["from"]) + 1.0 or edge > float(seg["to"]) - 1.0:
					continue
				var half: float = float(seg["width"]) * 0.5 - 0.6
				var across: float = -half
				while across <= half:
					var center: Vector3 = CityRoads.point_on(seg, edge, across, ASPHALT_TOP + 0.008)
					var size: Vector3 = Vector3(2.8, 0.01, 0.55) if str(seg["axis"]) == "x" else Vector3(0.55, 0.01, 2.8)
					cells.box(center, size, paint, "detail")
					across += 1.1


static func _blocked(pos: Vector3, keep_clear: Array[Rect2], margin: float) -> bool:
	var p: Vector2 = Vector2(pos.x, pos.z)
	for area: Rect2 in keep_clear:
		if area.grow(margin).has_point(p):
			return true
	return false

class_name BlockFiller
extends RefCounted
## Lines the streets of a district with buildings: walks along both sides of every road segment
## and drops kit buildings with their front on the sidewalk edge (plus the district's setback),
## skipping anything reserved (roads, landmarks, plazas, parks, homes) or already built, and never
## leaving the district rectangle. Deterministic for a given seed.

## district id -> style: models [[path, scale]], setback, gap [min, max], skip chance, depth limit
const STYLES: Dictionary = {
	"downtown": {
		"models": [["city/commercial/building-f", 7.5], ["city/commercial/building-g", 7.5], ["city/commercial/building-l", 7.5], ["city/commercial/building-m", 7.0], ["city/commercial/building-a", 7.5], ["city/commercial/building-h", 7.5], ["city/commercial/building-skyscraper-b", 7.5], ["city/commercial/building-skyscraper-e", 7.5], ["city/commercial/building-d", 7.5]],
		"setback": 0.4, "gap": [0.6, 2.5], "skip": 0.05, "max_depth": 18.0,
	},
	"business": {
		"models": [["city/commercial/building-skyscraper-a", 8.5], ["city/commercial/building-skyscraper-b", 8.5], ["city/commercial/building-skyscraper-c", 8.5], ["city/commercial/building-skyscraper-e", 8.5], ["city/commercial/building-m", 8.0], ["city/commercial/building-l", 8.0]],
		"setback": 2.0, "gap": [3.0, 7.0], "skip": 0.08, "max_depth": 18.0,
	},
	"tech_campus": {
		"models": [["city/commercial/building-b", 7.0], ["city/commercial/building-c", 7.0], ["city/commercial/building-e", 7.0], ["city/commercial/building-k", 7.0], ["city/commercial/building-h", 7.0], ["city/commercial/building-j", 6.5]],
		"setback": 5.0, "gap": [8.0, 16.0], "skip": 0.2, "max_depth": 16.0,
	},
	"residential": {
		"models": [["city/suburban/building-type-a", 6.0], ["city/suburban/building-type-b", 6.0], ["city/suburban/building-type-c", 6.0], ["city/suburban/building-type-d", 6.0], ["city/suburban/building-type-f", 6.0], ["city/suburban/building-type-h", 6.0], ["city/suburban/building-type-k", 6.0], ["city/suburban/building-type-m", 6.0], ["city/suburban/building-type-o", 6.0], ["city/suburban/building-type-r", 6.0]],
		"setback": 3.5, "gap": [3.5, 6.0], "skip": 0.05, "max_depth": 12.0,
	},
	"industrial": {
		"models": [["city/industrial/building-a", 7.0], ["city/industrial/building-b", 7.0], ["city/industrial/building-c", 7.0], ["city/industrial/building-e", 7.0], ["city/industrial/building-j", 7.0], ["city/industrial/building-n", 7.0], ["city/industrial/building-q", 7.0]],
		"setback": 4.0, "gap": [5.0, 12.0], "skip": 0.12, "max_depth": 18.0,
	},
}

var cells: CityCells
var occupied: Array[Rect2] = []
var placed: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _sizes: Dictionary = {}


func _init(city_cells: CityCells, reserved: Array[Rect2], seed_value: int = 90210) -> void:
	cells = city_cells
	occupied = reserved.duplicate()
	for seg: Dictionary in CityRoads.segments():
		occupied.append(CityRoads.outer_rect(seg))
	_rng.seed = seed_value


## Fills the frontages of one district.
func fill(district: Dictionary) -> void:
	var id: String = str(district.get("id", ""))
	if not STYLES.has(id):
		return
	var style: Dictionary = STYLES[id]
	var area: Rect2 = CityLayout.rect(district.get("rect", {})).grow(-1.0)
	for seg: Dictionary in CityRoads.segments():
		for side: float in [-1.0, 1.0]:
			_frontage(seg, side, area, style)


func _size(path: String, model_scale: float) -> Vector3:
	var key: String = "%s@%.2f" % [path, model_scale]
	if not _sizes.has(key):
		_sizes[key] = AssetLibrary.footprint(path, model_scale)
	return _sizes[key]


## Yaw that turns a building on `side` of `seg` to face the road.
static func facing_yaw(seg: Dictionary, side: float) -> float:
	if str(seg["axis"]) == "x":
		return 180.0 if side > 0.0 else 0.0
	return 270.0 if side > 0.0 else 90.0


func _frontage(seg: Dictionary, side: float, area: Rect2, style: Dictionary) -> void:
	var front_line: float = float(seg["at"]) + side * (float(seg["width"]) * 0.5 + CityRoads.SIDEWALK + float(style["setback"]))
	var along_min: float = maxf(float(seg["from"]), area.position.x if str(seg["axis"]) == "x" else area.position.y)
	var along_max: float = minf(float(seg["to"]), area.end.x if str(seg["axis"]) == "x" else area.end.y)
	# Skip roads that do not touch this district at all.
	var probe: Vector3 = CityRoads.point_on(seg, (along_min + along_max) * 0.5, front_line - float(seg["at"]) + side * 2.0)
	if along_max - along_min < 8.0 or not area.has_point(Vector2(probe.x, probe.z)):
		return
	var yaw: float = facing_yaw(seg, side)
	var models: Array = style["models"]
	var gap: Array = style["gap"]
	var t: float = along_min + _rng.randf_range(0.0, float(gap[1]))
	while t < along_max:
		var choice: Array = models[_rng.randi() % models.size()]
		var size: Vector3 = _size(str(choice[0]), float(choice[1]))
		if size.z > float(style["max_depth"]):
			t += 2.0
			continue
		var center_t: float = t + size.x * 0.5
		var facade: Vector3 = CityRoads.point_on(seg, center_t, front_line - float(seg["at"]))
		var rect: Rect2 = LandmarkBuilder.footprint_rect(facade, size, yaw)
		if center_t + size.x * 0.5 > along_max or not area.encloses(rect) or _collides(rect):
			t += 3.0
			continue
		occupied.append(rect)
		if _rng.randf() >= float(style["skip"]):
			cells.place(str(choice[0]), facade, yaw, {"scale": float(choice[1]), "solid": true, "anchor": "front"}, "far")
			placed += 1
		t += size.x + _rng.randf_range(float(gap[0]), float(gap[1]))


func _collides(rect: Rect2) -> bool:
	var shrunk: Rect2 = rect.grow(-0.2)
	for other: Rect2 in occupied:
		if other.intersects(shrunk):
			return true
	return false

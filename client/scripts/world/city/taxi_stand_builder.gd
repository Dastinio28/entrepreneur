class_name TaxiStandBuilder
extends RefCounted
## Taxi stands: a yellow TAXI sign on a post at the stand point (on a sidewalk), a taxi waiting at
## the curb beside it, a bench and a painted bay on the road. Each stand gets an anchor node.

const SIGN_YELLOW: Color = Color("#F2C230")
const SIGN_TEXT: Color = Color("#1A1D22")

var cells: CityCells
var parent: Node3D
var anchors: Dictionary = {}
## Areas kept free of parked cars and street lamps.
var keep_clear: Array[Rect2] = []


func _init(city_cells: CityCells, anchor_parent: Node3D) -> void:
	cells = city_cells
	parent = anchor_parent


## The road segment a stand stands beside (nearest asphalt) and the side it is on.
static func road_for(pos: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_distance: float = INF
	for seg: Dictionary in CityRoads.segments():
		var r: Rect2 = CityRoads.asphalt_rect(seg)
		var dx: float = maxf(maxf(r.position.x - pos.x, 0.0), pos.x - r.end.x)
		var dz: float = maxf(maxf(r.position.y - pos.z, 0.0), pos.z - r.end.y)
		var d: float = Vector2(dx, dz).length()
		if d < best_distance:
			best_distance = d
			best = seg
	if best.is_empty():
		return {}
	var across: float = pos.z if str(best["axis"]) == "x" else pos.x
	return {"segment": best, "side": 1.0 if across >= float(best["at"]) else -1.0, "distance": best_distance}


func build(layout: Dictionary) -> void:
	for stand: Dictionary in layout.get("taxiStands", []):
		var id: String = str(stand.get("id", ""))
		var pos: Vector3 = CityLayout.point(stand)
		var anchor: Node3D = Node3D.new()
		anchor.name = id
		anchor.position = pos
		anchor.set_meta("stand", stand)
		anchor.add_to_group("taxi_stand")
		parent.add_child(anchor)
		anchors[id] = anchor
		keep_clear.append(Rect2(pos.x - 9.0, pos.z - 9.0, 18.0, 18.0))
		var road: Dictionary = road_for(pos)
		if road.is_empty():
			continue
		var seg: Dictionary = road["segment"]
		var side: float = road["side"]
		var face_road: float = BlockFiller.facing_yaw(seg, side)
		Signage.post_sign(cells, parent, "TAXI", pos, face_road, SIGN_YELLOW, SIGN_TEXT)
		var t: float = pos.x if str(seg["axis"]) == "x" else pos.z
		var curb: float = side * (float(seg["width"]) * 0.5 - 1.0)
		var taxi_at: Vector3 = CityRoads.point_on(seg, t + 1.5, curb)
		cells.place("cars/taxi", taxi_at, CityRoads.heading_yaw(seg, side), {"scale": TrafficCar.CAR_SCALE, "solid": true}, "near")
		_bay(seg, t, side)
		ParkBuilder.bench(cells, CityRoads.point_on(seg, t - 2.6, side * (float(seg["width"]) * 0.5 + CityRoads.SIDEWALK - 0.7)), face_road)


## Yellow dashed outline of the taxi bay on the asphalt.
func _bay(seg: Dictionary, t: float, side: float) -> void:
	var paint: Material = CityMaterials.get_material("paint_yellow")
	var inner: float = side * (float(seg["width"]) * 0.5 - 2.6)
	var y: float = 0.042
	for k: int in range(5):
		var center: Vector3 = CityRoads.point_on(seg, t - 4.0 + k * 2.2, inner, y)
		var size: Vector3 = Vector3(1.2, 0.01, 0.14) if str(seg["axis"]) == "x" else Vector3(0.14, 0.01, 1.2)
		cells.box(center, size, paint, "detail")

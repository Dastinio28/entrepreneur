class_name CityRoads
extends RefCounted
## The road network of the city as plain data: straight, axis-aligned segments (avenues between the
## districts, streets inside them) with their asphalt width and a sidewalk on each side. Shared by
## the road geometry, the building placement (nothing is built on a road), the traffic lanes and the
## minimap. Pure functions, unit tested.

const SIDEWALK: float = 4.0
const AVENUE_WIDTH: float = 14.0
const STREET_WIDTH: float = 8.0

## [id, display name, runs along ("x" or "z"), centre line on the other axis, from, to, asphalt width]
const SEGMENTS: Array = [
	["central_avenue", "Central Avenue", "x", -40.0, -300.0, 300.0, AVENUE_WIDTH],
	["west_avenue", "West Avenue", "z", -100.0, -240.0, 160.0, AVENUE_WIDTH],
	["east_avenue", "East Avenue", "z", 100.0, -240.0, 160.0, AVENUE_WIDTH],
	["market_street", "Market Street", "x", -106.0, -300.0, 300.0, STREET_WIDTH],
	["harbor_street", "Harbor Street", "x", -160.0, -300.0, 300.0, STREET_WIDTH],
	["campus_way", "Campus Way", "z", -160.0, -240.0, -40.0, STREET_WIDTH],
	["gallery_row", "Gallery Row", "z", -60.0, -240.0, -40.0, STREET_WIDTH],
	["exchange_row", "Exchange Row", "z", 60.0, -240.0, -40.0, STREET_WIDTH],
	["ledger_way", "Ledger Way", "z", 210.0, -240.0, -40.0, STREET_WIDTH],
	["elm_street", "Elm Street", "x", 31.5, -140.0, 300.0, STREET_WIDTH],
	["oak_street", "Oak Street", "x", 101.5, -100.0, 300.0, STREET_WIDTH],
	["maple_lane", "Maple Lane", "z", 0.0, -40.0, 101.5, STREET_WIDTH],
	["foundry_road", "Foundry Road", "z", 250.0, -40.0, 160.0, STREET_WIDTH],
]


## Every segment as a dictionary {id, name, axis, at, from, to, width, kind}.
static func segments() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec: Array in SEGMENTS:
		out.append({
			"id": spec[0], "name": spec[1], "axis": spec[2], "at": float(spec[3]),
			"from": float(spec[4]), "to": float(spec[5]), "width": float(spec[6]),
			"kind": "avenue" if float(spec[6]) >= AVENUE_WIDTH else "street",
		})
	return out


## Ground rectangle (x, z) of the asphalt, optionally grown by `margin` across the road.
static func asphalt_rect(seg: Dictionary, margin: float = 0.0) -> Rect2:
	var half: float = float(seg["width"]) * 0.5 + margin
	var length: float = float(seg["to"]) - float(seg["from"])
	if str(seg["axis"]) == "x":
		return Rect2(float(seg["from"]), float(seg["at"]) - half, length, half * 2.0)
	return Rect2(float(seg["at"]) - half, float(seg["from"]), half * 2.0, length)


## Asphalt plus both sidewalks.
static func outer_rect(seg: Dictionary) -> Rect2:
	return asphalt_rect(seg, SIDEWALK)


## Intervals [start, end] along `seg` where perpendicular roads cross it, measured on the
## perpendicular roads' asphalt grown by `margin`. Sorted, merged.
static func crossings(seg: Dictionary, all: Array[Dictionary], margin: float = 0.0) -> Array[Vector2]:
	var spans: Array[Vector2] = []
	var axis: String = str(seg["axis"])
	var own: Rect2 = outer_rect(seg)
	for other: Dictionary in all:
		if str(other["axis"]) == axis or other["id"] == seg["id"]:
			continue
		var cross: Rect2 = asphalt_rect(other, margin)
		if not cross.intersects(own):
			continue
		if axis == "x":
			spans.append(Vector2(cross.position.x, cross.end.x))
		else:
			spans.append(Vector2(cross.position.y, cross.end.y))
	return merge_spans(spans)


## Pieces of [from, to] that are not covered by `holes`.
static func subtract(from: float, to: float, holes: Array[Vector2]) -> Array[Vector2]:
	var pieces: Array[Vector2] = []
	var cursor: float = from
	for hole: Vector2 in holes:
		if hole.y <= cursor or hole.x >= to:
			continue
		if hole.x > cursor:
			pieces.append(Vector2(cursor, hole.x))
		cursor = maxf(cursor, hole.y)
	if cursor < to:
		pieces.append(Vector2(cursor, to))
	return pieces


static func merge_spans(spans: Array[Vector2]) -> Array[Vector2]:
	spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var merged: Array[Vector2] = []
	for span: Vector2 in spans:
		if not merged.is_empty() and span.x <= merged[-1].y:
			merged[-1] = Vector2(merged[-1].x, maxf(merged[-1].y, span.y))
		else:
			merged.append(span)
	return merged


## A point on the segment: `t` along it, `offset` across it (positive = +z for x roads, +x for z roads).
static func point_on(seg: Dictionary, t: float, offset: float = 0.0, y: float = 0.0) -> Vector3:
	if str(seg["axis"]) == "x":
		return Vector3(t, y, float(seg["at"]) + offset)
	return Vector3(float(seg["at"]) + offset, y, t)


## Yaw (degrees) of something driving along the segment toward +t.
static func heading_yaw(seg: Dictionary, direction: float) -> float:
	if str(seg["axis"]) == "x":
		return 90.0 if direction > 0.0 else 270.0
	return 0.0 if direction > 0.0 else 180.0


## True when `pos` lies on any asphalt (grown by `margin`).
static func on_asphalt(pos: Vector3, margin: float = 0.0) -> bool:
	for seg: Dictionary in segments():
		if asphalt_rect(seg, margin).has_point(Vector2(pos.x, pos.z)):
			return true
	return false


## Distance on the ground from `pos` to the nearest asphalt edge (0 when on the asphalt).
static func distance_to_asphalt(pos: Vector3) -> float:
	var best: float = INF
	var p: Vector2 = Vector2(pos.x, pos.z)
	for seg: Dictionary in segments():
		var r: Rect2 = asphalt_rect(seg)
		var dx: float = maxf(maxf(r.position.x - p.x, 0.0), p.x - r.end.x)
		var dz: float = maxf(maxf(r.position.y - p.y, 0.0), p.y - r.end.y)
		best = minf(best, Vector2(dx, dz).length())
	return best

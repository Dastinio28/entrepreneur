class_name CityLayout
extends RefCounted
## The city layout contract (res://data/city_layout.json; the server reads an identical copy at
## data/world/city_layout.json). Metres, x east, z south, y up; yaw in degrees, 0 = the door faces
## +z, 90 = +x. Pure helpers over the parsed dictionary: no nodes, unit tested.

const PATH: String = "res://data/city_layout.json"

static var _cached: Dictionary = {}


## Parses the layout file. The default path is parsed once and cached; returns {} on error.
static func load_layout(path: String = PATH) -> Dictionary:
	if path == PATH and not _cached.is_empty():
		return _cached
	if not FileAccess.file_exists(path):
		push_error("city layout missing: %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_error("city layout is not a JSON object: %s" % path)
		return {}
	if path == PATH:
		_cached = parsed
	return parsed


## A {minX, maxX, minZ, maxZ} dictionary as a Rect2 on the ground plane (x, z).
static func rect(spec: Dictionary) -> Rect2:
	var min_x: float = float(spec.get("minX", 0.0))
	var min_z: float = float(spec.get("minZ", 0.0))
	return Rect2(min_x, min_z, float(spec.get("maxX", 0.0)) - min_x, float(spec.get("maxZ", 0.0)) - min_z)


static func bounds(layout: Dictionary) -> Rect2:
	return rect(layout.get("bounds", {}))


static func flat(pos: Vector3) -> Vector2:
	return Vector2(pos.x, pos.z)


## Id of the district containing `pos`, or "" on the avenues between districts.
static func district_at(layout: Dictionary, pos: Vector3) -> String:
	var point: Vector2 = flat(pos)
	for district: Dictionary in layout.get("districts", []):
		if rect(district.get("rect", {})).has_point(point):
			return str(district.get("id", ""))
	return ""


static func district(layout: Dictionary, district_id: String) -> Dictionary:
	return _find(layout.get("districts", []), "id", district_id)


static func place(layout: Dictionary, place_id: String) -> Dictionary:
	return _find(layout.get("places", []), "id", place_id)


static func taxi_stand(layout: Dictionary, stand_id: String) -> Dictionary:
	return _find(layout.get("taxiStands", []), "id", stand_id)


static func home(layout: Dictionary, slot: int) -> Dictionary:
	for entry: Dictionary in layout.get("homes", []):
		if int(entry.get("slot", -1)) == slot:
			return entry
	return {}


static func home_count(layout: Dictionary) -> int:
	return (layout.get("homes", []) as Array).size()


## Origin and facing of a home (the home's local +z is the street side).
static func home_transform(layout: Dictionary, slot: int) -> Transform3D:
	var entry: Dictionary = home(layout, slot)
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(float(entry.get("yawDeg", 0.0))))
	return Transform3D(basis, Vector3(float(entry.get("x", 0.0)), 0.0, float(entry.get("z", 0.0))))


## A layout point {x, z} as a ground position.
static func point(spec: Dictionary, y: float = 0.0) -> Vector3:
	return Vector3(float(spec.get("x", 0.0)), y, float(spec.get("z", 0.0)))


static func movement(layout: Dictionary, key: String, fallback: float) -> float:
	return float(layout.get("movement", {}).get(key, fallback))


## Problems with the layout itself (empty when sound): overlapping districts, things outside the
## bounds or outside their own district.
static func validate(layout: Dictionary) -> PackedStringArray:
	var errors: PackedStringArray = PackedStringArray()
	var area: Rect2 = bounds(layout)
	var districts: Array = layout.get("districts", [])
	for i: int in range(districts.size()):
		var a: Rect2 = rect(districts[i].get("rect", {}))
		if not area.encloses(a):
			errors.append("district %s leaves the bounds" % districts[i].get("id"))
		for j: int in range(i + 1, districts.size()):
			if a.intersects(rect(districts[j].get("rect", {}))):
				errors.append("districts %s and %s overlap" % [districts[i].get("id"), districts[j].get("id")])
	for entry: Dictionary in layout.get("places", []):
		if district_at(layout, point(entry)) != str(entry.get("district", "")):
			errors.append("place %s is not inside %s" % [entry.get("id"), entry.get("district")])
	for entry: Dictionary in layout.get("taxiStands", []):
		if not area.has_point(flat(point(entry))):
			errors.append("taxi stand %s is outside the bounds" % entry.get("id"))
	for entry: Dictionary in layout.get("homes", []):
		if district_at(layout, point(entry)) != "residential":
			errors.append("home %d is not in the residential district" % int(entry.get("slot", -1)))
	return errors


static func _find(entries: Array, key: String, value: String) -> Dictionary:
	for entry: Dictionary in entries:
		if str(entry.get(key, "")) == value:
			return entry
	return {}

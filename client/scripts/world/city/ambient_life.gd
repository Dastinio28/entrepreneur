class_name AmbientLife
extends Node3D
## Background life of the city: cars driving the lanes of every road and people walking the
## sidewalks of each district or chatting at cafés, the plaza and the park. Purely cosmetic and
## local. Actors far from the camera are hidden and frozen (no animation, no physics), so only the
## few near the founder cost anything.

const PEOPLE_RANGE: float = 75.0
const CAR_RANGE: float = 130.0
const REFRESH_SECONDS: float = 0.3
const VARIANTS: Array[String] = ["female-a", "male-c", "female-b", "male-d", "female-c", "male-e", "male-f"]
const CARS: Array[String] = ["cars/sedan", "cars/suv", "cars/hatchback-sports", "cars/sedan-sports", "cars/suv-luxury", "cars/taxi", "cars/van", "cars/delivery"]
## Places where a few people stand and talk: place id -> people.
const GATHERINGS: Dictionary = {"plaza": 4, "central_cafe": 2, "campus_cafe": 2, "coworking": 2, "park_lawn": 3, "gym": 1, "career_center": 1}

var actors: Array[Node3D] = []
var ranges: PackedFloat32Array = PackedFloat32Array()
var people_per_district: int = 4
var _timer: float = REFRESH_SECONDS
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init() -> void:
	name = "AmbientLife"
	_rng.seed = 777


func build(layout: Dictionary, people: int = 4) -> void:
	people_per_district = people
	_traffic()
	for district: Dictionary in layout.get("districts", []):
		_walkers(CityLayout.rect(district.get("rect", {})))
	_gatherings(layout)


## Lanes a segment carries in each direction and their offset from the centre line.
static func lane_offset(seg: Dictionary, drive_direction: float) -> float:
	var lane: float = 1.9 if seg["kind"] == "avenue" else 1.2
	var side: float = drive_direction if str(seg["axis"]) == "x" else -drive_direction
	return side * lane


func _traffic() -> void:
	for seg: Dictionary in CityRoads.segments():
		var length: float = float(seg["to"]) - float(seg["from"])
		var count: int = 4 if length > 500.0 else (2 if length > 150.0 else 1)
		for i: int in range(count):
			var dir: float = 1.0 if i % 2 == 0 else -1.0
			var t: float = float(seg["from"]) + length * (float(i) + 0.5) / count
			var start: Vector3 = CityRoads.point_on(seg, t, lane_offset(seg, dir))
			var car: TrafficCar = TrafficCar.new()
			car.setup(CARS[_rng.randi() % CARS.size()], start, str(seg["axis"]), dir, _rng.randf_range(5.5, 8.5), float(seg["from"]) + 2.0, float(seg["to"]) - 2.0)
			_add(car, CAR_RANGE)


func _walkers(area: Rect2) -> void:
	var made: int = 0
	for seg: Dictionary in CityRoads.segments():
		if made >= people_per_district:
			return
		for side: float in [-1.0, 1.0]:
			if made >= people_per_district:
				break
			var offset: float = side * (float(seg["width"]) * 0.5 + CityRoads.SIDEWALK * 0.5)
			var along_min: float = maxf(float(seg["from"]), area.position.x if str(seg["axis"]) == "x" else area.position.y)
			var along_max: float = minf(float(seg["to"]), area.end.x if str(seg["axis"]) == "x" else area.end.y)
			var probe: Vector3 = CityRoads.point_on(seg, (along_min + along_max) * 0.5, offset + side * 6.0)
			if along_max - along_min < 40.0 or not area.has_point(Vector2(probe.x, probe.z)):
				continue
			var a: float = _rng.randf_range(along_min, along_min + (along_max - along_min) * 0.4)
			var b: float = _rng.randf_range(along_min + (along_max - along_min) * 0.6, along_max)
			var lateral: float = _rng.randf_range(-0.8, 0.8)
			var person: Pedestrian = Pedestrian.new()
			var from: Vector3 = CityRoads.point_on(seg, a, offset + lateral)
			var to: Vector3 = CityRoads.point_on(seg, b, offset + lateral)
			person.setup(VARIANTS[_rng.randi() % VARIANTS.size()], from, to, _rng.randf_range(1.1, 1.6))
			_add(person, PEOPLE_RANGE)
			made += 1


func _gatherings(layout: Dictionary) -> void:
	for place_id: String in GATHERINGS:
		var place: Dictionary = CityLayout.place(layout, place_id)
		if place.is_empty():
			continue
		var center: Vector3 = CityLayout.point(place)
		var count: int = int(GATHERINGS[place_id])
		var radius: float = clampf(float(place.get("radius", 4.0)) * 0.6, 2.2, 7.0)
		var spot: Vector3 = center + Vector3(_rng.randf_range(-radius, radius), 0.0, _rng.randf_range(0.5, radius))
		for i: int in range(count):
			var angle: float = TAU * i / maxf(count, 1)
			var pos: Vector3 = spot + Vector3(cos(angle), 0.0, sin(angle)) * (0.9 if count > 1 else 0.0)
			var facing: float = rad_to_deg(Player.facing_yaw(spot - pos)) if count > 1 else _rng.randf_range(0.0, 360.0)
			var person: Pedestrian = Pedestrian.new()
			person.setup(VARIANTS[_rng.randi() % VARIANTS.size()], pos, pos, 0.0, facing)
			_add(person, PEOPLE_RANGE)


func _add(actor: Node3D, active_range: float) -> void:
	actor.set_meta("dynamic", true)
	add_child(actor)
	actors.append(actor)
	ranges.append(active_range)


## Shows and runs only the actors within their range of `from`; returns how many are active.
func refresh(from: Vector3) -> int:
	var active: int = 0
	for i: int in range(actors.size()):
		var actor: Node3D = actors[i]
		var on: bool = actor.position.distance_squared_to(from) < ranges[i] * ranges[i]
		if on:
			active += 1
		if actor.visible != on:
			actor.visible = on
			actor.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	return active


func _process(delta: float) -> void:
	_timer += delta
	if _timer < REFRESH_SECONDS:
		return
	_timer = 0.0
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera != null:
		refresh(camera.global_position)

class_name CityLamps
extends Node3D
## Street lamps at night. Every lamp head gets an emissive glow box (merged with its city cell);
## real light comes from a small pool of OmniLight3D that follow the lamps nearest to the camera,
## so the cost stays flat however many lamps the city has.

const LIGHT_RANGE: float = 12.0
const LIGHT_ENERGY: float = 1.7
const LIGHT_COLOR: Color = Color(1.0, 0.82, 0.58)
const REFRESH_SECONDS: float = 0.35

var heads: PackedVector3Array = PackedVector3Array()
var pool_size: int = 14
var lit: bool = false
var _lights: Array[OmniLight3D] = []
var _timer: float = 0.0


func _init(lights_in_pool: int = 14) -> void:
	name = "CityLamps"
	pool_size = lights_in_pool


## Registers a lamp head and adds its glow box to the city cell.
func add_lamp(head: Vector3, cells: CityCells) -> void:
	heads.append(head)
	cells.box(head + Vector3(0.0, -0.06, 0.0), Vector3(0.62, 0.1, 0.34), CityMaterials.emitter("lamp", Color(1.0, 0.86, 0.6), 0.0), "near")


func _ready() -> void:
	for i: int in range(pool_size):
		var light: OmniLight3D = OmniLight3D.new()
		light.light_color = LIGHT_COLOR
		light.light_energy = LIGHT_ENERGY
		light.omni_range = LIGHT_RANGE
		light.omni_attenuation = 1.3
		light.shadow_enabled = false
		light.light_specular = 0.3
		light.visible = false
		add_child(light)
		_lights.append(light)
	set_process(lit)


## Switches the lamps on or off (the glow boxes follow CityMaterials.set_night_glow).
func set_lit(on: bool) -> void:
	if on == lit and is_inside_tree():
		return
	lit = on
	for light: OmniLight3D in _lights:
		light.visible = false
	_timer = REFRESH_SECONDS
	set_process(on)


## Indices of the `count` lamp heads nearest to `from` (closest first).
static func nearest(points: PackedVector3Array, from: Vector3, count: int) -> Array[int]:
	var order: Array[int] = []
	for i: int in range(points.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return points[a].distance_squared_to(from) < points[b].distance_squared_to(from))
	return order.slice(0, mini(count, order.size()))


func _process(delta: float) -> void:
	_timer += delta
	if _timer < REFRESH_SECONDS:
		return
	_timer = 0.0
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	var picks: Array[int] = nearest(heads, camera.global_position, _lights.size())
	for i: int in range(_lights.size()):
		var light: OmniLight3D = _lights[i]
		light.visible = i < picks.size()
		if light.visible:
			light.global_position = heads[picks[i]]

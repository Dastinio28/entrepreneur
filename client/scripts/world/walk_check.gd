class_name WalkCheck
extends Node
## Developer check (ENTREPRENEUR_WALKCHECK=1): drives the founder through the real physics with
## synthetic key presses along a route that leaves the office by the door, crosses the street
## and returns, then prints whether every waypoint was reached and quits.

const ROUTE: Array[Vector3] = [
	Vector3(3.0, 0.0, 1.2), Vector3(3.0, 0.0, 5.0), Vector3(3.0, 0.0, 9.0), Vector3(12.0, 0.0, 5.0),
	Vector3(3.0, 0.0, 5.0), Vector3(3.0, 0.0, 1.2), Vector3(-1.8, 0.0, -0.6),
]
const REACH: float = 0.5
const LEG_TIMEOUT: float = 9.0

var player: Player
var _leg: int = 0
var _leg_time: float = 0.0
var _results: Array[String] = []
var _held: Dictionary = {}


## Which of W/A/S/D must be held to walk from `from` toward `to` when the camera yaw is 0.
static func keys_for(from: Vector3, to: Vector3) -> Array[int]:
	var keys: Array[int] = []
	var d: Vector3 = to - from
	if d.z < -0.2:
		keys.append(KEY_W)
	elif d.z > 0.2:
		keys.append(KEY_S)
	if d.x > 0.2:
		keys.append(KEY_D)
	elif d.x < -0.2:
		keys.append(KEY_A)
	return keys


func _physics_process(delta: float) -> void:
	if _leg >= ROUTE.size():
		_finish()
		return
	_leg_time += delta
	var target: Vector3 = ROUTE[_leg]
	var flat: Vector3 = Vector3(player.global_position.x, 0.0, player.global_position.z)
	if flat.distance_to(Vector3(target.x, 0.0, target.z)) < REACH:
		_results.append("leg %d reached in %.1fs" % [_leg, _leg_time])
		_leg += 1
		_leg_time = 0.0
		_hold([])
		return
	if _leg_time > LEG_TIMEOUT:
		_results.append("leg %d FAILED (stuck at %s)" % [_leg, str(player.global_position)])
		_leg += 1
		_leg_time = 0.0
		return
	_hold(keys_for(flat, target))


func _hold(keys: Array[int]) -> void:
	for key: int in [KEY_W, KEY_A, KEY_S, KEY_D]:
		var want: bool = keys.has(key)
		if want != bool(_held.get(key, false)):
			var event: InputEventKey = InputEventKey.new()
			event.physical_keycode = key as Key
			event.keycode = key as Key
			event.pressed = want
			Input.parse_input_event(event)
			_held[key] = want


func _finish() -> void:
	_hold([])
	var failed: bool = false
	for line: String in _results:
		print("WALKCHECK ", line)
		failed = failed or line.contains("FAILED")
	print("WALKCHECK %s" % ("FAILED" if failed else "ok"))
	get_tree().quit(1 if failed else 0)

class_name TrafficCar
extends AnimatableBody3D
## A car that drives along one lane of a straight road and wraps around at the road's ends.
## Kinematic and solid: it carries or blocks the founder instead of passing through.

const CAR_SCALE: float = 1.2

var speed: float = 4.0
var direction: float = 1.0
## "x" or "z": the axis the road runs along.
var axis: String = "x"
var lower: float = -34.0
var upper: float = 34.0


## Drives along `road_axis` from `start` (whose other coordinate is the lane); `drive_direction` +1
## drives toward the positive end. The model's front is turned to match.
func setup(model_path: String, start: Vector3, road_axis: String, drive_direction: float, drive_speed: float, lower_bound: float, upper_bound: float) -> void:
	name = "TrafficCar"
	axis = road_axis
	direction = drive_direction
	speed = drive_speed
	lower = lower_bound
	upper = upper_bound
	position = start
	sync_to_physics = true
	var yaw: float
	if axis == "x":
		yaw = 90.0 if direction > 0.0 else 270.0
	else:
		yaw = 0.0 if direction > 0.0 else 180.0
	var visual: Node3D = AssetLibrary.place(self, model_path, Vector3.ZERO, yaw, {"scale": CAR_SCALE, "solid": true})
	visual.name = "Car"


## New coordinate after driving for `delta` seconds, wrapping around the road ends.
static func advance(x: float, drive_direction: float, drive_speed: float, delta: float, lower_bound: float, upper_bound: float) -> float:
	var next: float = x + drive_direction * drive_speed * delta
	if next > upper_bound:
		return lower_bound
	if next < lower_bound:
		return upper_bound
	return next


func _physics_process(delta: float) -> void:
	if axis == "x":
		position.x = advance(position.x, direction, speed, delta, lower, upper)
	else:
		position.z = advance(position.z, direction, speed, delta, lower, upper)

class_name TrafficCar
extends AnimatableBody3D
## A car that drives along one lane of the street and wraps around at the ends of the block.
## Kinematic and solid: it carries or blocks the founder instead of passing through.

var speed: float = 4.0
var direction: float = 1.0
var x_min: float = -34.0
var x_max: float = 34.0


## `direction` +1 drives toward +x, -1 toward -x. The model's front is turned to match.
func setup(model_path: String, lane_z: float, drive_direction: float, drive_speed: float, start_x: float, bounds_x: float) -> void:
	name = "TrafficCar"
	direction = drive_direction
	speed = drive_speed
	x_min = -bounds_x
	x_max = bounds_x
	position = Vector3(start_x, 0.0, lane_z)
	sync_to_physics = true
	var yaw: float = 90.0 if direction > 0.0 else 270.0
	var visual: Node3D = AssetLibrary.place(self, model_path, Vector3.ZERO, yaw, {"scale": StreetBuilder.CAR_SCALE, "solid": true})
	visual.name = "Car"


## New x after driving for `delta` seconds, wrapping around the block ends.
static func advance(x: float, drive_direction: float, drive_speed: float, delta: float, lower: float, upper: float) -> float:
	var next: float = x + drive_direction * drive_speed * delta
	if next > upper:
		return lower
	if next < lower:
		return upper
	return next


func _physics_process(delta: float) -> void:
	position.x = advance(position.x, direction, speed, delta, x_min, x_max)

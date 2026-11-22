class_name ShotRig
extends RefCounted
## Developer camera for documentation screenshots and visual checks. Set the environment
## variable ENTREPRENEUR_SHOT to a shot name before launching the world scene; the interface
## is hidden and a fixed camera takes over. Used with Godot's movie maker:
##   godot --path client --write-movie out.png --fixed-fps 30 --quit-after 90

## name -> [camera position, look-at target, vertical field of view in degrees]
const SHOTS: Dictionary = {
	"office": [Vector3(3.6, 2.0, 2.45), Vector3(-1.4, 0.75, -1.2), 68.0],
	"walk": [Vector3(0.9, 1.2, 2.7), Vector3(1.0, 0.75, 0.5), 50.0],
	"office_hero": [Vector3(2.5, 1.7, 1.6), Vector3(-1.5, 0.8, -1.9), 68.0],
	"office_top": [Vector3(0.0, 9.5, 5.5), Vector3(0.0, 0.0, -0.4), 52.0],
	"desk": [Vector3(-0.6, 1.5, -0.6), Vector3(-1.8, 0.95, -2.7), 62.0],
	"lounge": [Vector3(0.0, 1.9, 2.4), Vector3(3.2, 0.6, 0.2), 70.0],
	"street": [Vector3(-3.0, 1.7, 5.0), Vector3(8.0, 2.2, 14.0), 66.0],
	"street_wide": [Vector3(-10.0, 3.2, 5.5), Vector3(8.0, 3.0, 12.0), 64.0],
	"founder": [Vector3(0.0, 1.1, -0.9), Vector3(0.2, 0.75, 0.6), 50.0],
	"founder_side": [Vector3(2.0, 1.1, 0.6), Vector3(0.2, 0.75, 0.6), 50.0],
	"seat_side": [Vector3(-0.2, 1.3, -1.5), Vector3(-1.8, 0.85, -2.2), 55.0],
	"seat_wide": [Vector3(0.6, 1.5, -0.4), Vector3(-1.8, 0.8, -2.3), 55.0],
	"seat_front": [Vector3(-1.8, 1.1, -3.0), Vector3(-1.8, 0.8, -1.9), 50.0],
	"street_hero": [Vector3(-8.5, 2.1, 15.2), Vector3(2.5, 1.5, 4.5), 58.0],
	"street_hero2": [Vector3(9.0, 2.0, 14.5), Vector3(-1.0, 1.4, 4.5), 58.0],
	"outside": [Vector3(-6.0, 2.6, 12.5), Vector3(0.0, 1.5, 3.0), 62.0],
}


static func requested() -> String:
	return OS.get_environment("ENTREPRENEUR_SHOT")


## Switches to the named shot camera. Returns false for an unknown name.
static func apply(parent: Node3D, shot_name: String) -> bool:
	if not SHOTS.has(shot_name):
		return false
	var spec: Array = SHOTS[shot_name]
	var camera: Camera3D = Camera3D.new()
	camera.name = "ShotCamera"
	camera.fov = float(spec[2])
	parent.add_child(camera)
	camera.look_at_from_position(spec[0], spec[1], Vector3.UP)
	camera.current = true
	return true

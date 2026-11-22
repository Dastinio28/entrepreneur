class_name Pedestrian
extends AnimatableBody3D
## A background character on the sidewalk: walks back and forth between two points with the
## walk clip, or stands idle. Solid for the player (kinematic body), purely cosmetic otherwise.

const WALK_ANIMATION_SPEED: float = CharacterRig.WALK_SPEED

var rig: CharacterRig
var footsteps: FootstepEmitter
var walk_speed: float = 0.0
var _from: Vector3
var _to: Vector3
var _heading_to: bool = true


## `speed` of 0 makes the pedestrian stand still, facing `idle_yaw_deg` (0 faces +Z).
func setup(variant: String, from: Vector3, to: Vector3, speed: float, idle_yaw_deg: float = 0.0) -> void:
	name = "Pedestrian_%s" % variant
	_from = from
	_to = to
	walk_speed = speed
	position = from
	sync_to_physics = true
	var shape: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.28
	capsule.height = 1.5
	shape.shape = capsule
	shape.position.y = 0.75
	add_child(shape)
	rig = CharacterRig.new(variant)
	rig.rotation.y = deg_to_rad(idle_yaw_deg)
	add_child(rig)
	# Other people's steps are 3D: heard from the pavement, fading with distance, never the lead sound.
	footsteps = FootstepEmitter.new()
	footsteps.name = "Footsteps"
	footsteps.rig = rig
	footsteps.positional = true
	add_child(footsteps)


## Next position when moving from `current` toward `target` at `speed` for `delta` seconds;
## the second element tells whether the target was reached.
static func step_toward(current: Vector3, target: Vector3, speed: float, delta: float) -> Array:
	var offset: Vector3 = target - current
	offset.y = 0.0
	var step: float = speed * delta
	if offset.length() <= step:
		return [Vector3(target.x, current.y, target.z), true]
	return [current + offset.normalized() * step, false]


func _ready() -> void:
	if walk_speed > 0.0:
		rig.set_speed(WALK_ANIMATION_SPEED)
	else:
		rig.set_speed(0.0)


func _physics_process(delta: float) -> void:
	if walk_speed <= 0.0:
		return
	var target: Vector3 = _to if _heading_to else _from
	var result: Array = step_toward(position, target, walk_speed, delta)
	var heading: Vector3 = target - position
	if heading.length() > 0.01:
		rig.rotation.y = lerp_angle(rig.rotation.y, Player.facing_yaw(heading), minf(1.0, 8.0 * delta))
	position = result[0]
	if bool(result[1]):
		_heading_to = not _heading_to
	footsteps.update(delta, WALK_ANIMATION_SPEED, true, global_position if is_inside_tree() else position)

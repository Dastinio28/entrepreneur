class_name FootstepEmitter
extends Node
## Drives footsteps for a walking body: feed it the ground speed each physics tick and it asks
## the AudioManager for a step on the floor material under the founder when a foot lands.

var steps_played: int = 0
var _phase: float = 0.5


## Returns true when a footfall was triggered this tick.
func update(delta: float, ground_speed: float, on_floor: bool, position: Vector3) -> bool:
	if not on_floor:
		_phase = 0.5
		return false
	var result: Array = FootstepLogic.advance(_phase, delta, ground_speed)
	_phase = float(result[0])
	if not bool(result[1]):
		return false
	steps_played += 1
	var manager: Node = get_node_or_null("/root/AudioManager") if is_inside_tree() else null
	if manager != null:
		manager.play_footstep(AudioZones.surface_at(position), ground_speed)
	return true

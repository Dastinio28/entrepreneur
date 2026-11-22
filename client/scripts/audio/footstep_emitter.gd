class_name FootstepEmitter
extends Node
## Drives footsteps for a walking body: feed it the ground speed each physics tick and it asks
## the AudioManager for a step on the floor material under the walker when a foot lands.
##
## With a `rig` the steps are locked to the animation: a footfall fires when the locomotion cycle
## crosses phase 0.0 or 0.5 (FootstepLogic.footfall_crossed), so sound and feet cannot drift apart.
## Without a rig, or while the animation phase is unavailable, the cadence is derived from the
## clip lengths and the ground speed (FootstepLogic.advance).
##
## `positional` makes the steps 3D sounds at the walker's position (other people), quieter than
## the founder's own steps by `gain_db` on top of the manager's offset.

var steps_played: int = 0
var rig: CharacterRig
var positional: bool = false
var gain_db: float = 0.0
var _phase: float = 0.5
var _anim_phase: float = -1.0


## Returns true when a footfall was triggered this tick.
func update(delta: float, ground_speed: float, on_floor: bool, position: Vector3) -> bool:
	if not on_floor:
		_phase = 0.5
		_anim_phase = -1.0
		return false
	var landed: bool = false
	var anim: float = rig.locomotion_phase() if rig != null else -1.0
	if anim >= 0.0 and ground_speed >= FootstepLogic.MIN_SPEED:
		landed = _anim_phase >= 0.0 and FootstepLogic.footfall_crossed(_anim_phase, anim)
		_anim_phase = anim
		_phase = 0.5
	else:
		_anim_phase = -1.0
		var result: Array = FootstepLogic.advance(_phase, delta, ground_speed)
		_phase = float(result[0])
		landed = bool(result[1])
	if not landed:
		return false
	steps_played += 1
	var manager: Node = get_node_or_null("/root/AudioManager") if is_inside_tree() else null
	if manager != null:
		var surface: String = AudioZones.surface_at(position)
		if positional:
			manager.play_footstep_at(surface, position, gain_db)
		else:
			manager.play_footstep(surface, ground_speed)
	return true

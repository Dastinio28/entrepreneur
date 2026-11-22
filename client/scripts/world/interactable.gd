class_name Interactable
extends Node3D
## Something the founder can use by pressing E. It lives at a world position, has a reach
## radius on the floor plane, and highlights its meshes with a pulsing accent rim while it is
## the focused interactable.

signal activated

const HIGHLIGHT_SHADER: Shader = preload("res://assets/materials/interact_highlight.gdshader")
const PULSE_SPEED: float = 3.2

var prompt_text: String = "Use"
var key_label: String = "E"
## Reach radius on the floor plane (metres).
var reach: float = 2.3
var focused: bool = false:
	set = _set_focused
var _meshes: Array[MeshInstance3D] = []
var _overlay: ShaderMaterial
var _time: float = 0.0


func setup(text: String, world_position: Vector3, reach_metres: float, highlight_meshes: Array[MeshInstance3D]) -> void:
	prompt_text = text
	position = world_position
	reach = reach_metres
	_meshes = highlight_meshes
	_overlay = ShaderMaterial.new()
	_overlay.shader = HIGHLIGHT_SHADER
	_overlay.set_shader_parameter("strength", 0.0)
	set_process(false)


## True when `player_pos` is inside the reach radius (height is ignored).
func in_reach(player_pos: Vector3) -> bool:
	return flat_distance(player_pos, world_position()) <= reach


## Position in world space (falls back to the local position before the node is in a tree).
func world_position() -> Vector3:
	return global_position if is_inside_tree() else position


func activate() -> void:
	activated.emit()


static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The nearest interactable whose reach contains `player_pos`, or null.
static func pick(player_pos: Vector3, candidates: Array[Interactable]) -> Interactable:
	var best: Interactable = null
	var best_distance: float = INF
	for candidate: Interactable in candidates:
		var d: float = flat_distance(player_pos, candidate.world_position())
		if d <= candidate.reach and d < best_distance:
			best = candidate
			best_distance = d
	return best


func _set_focused(value: bool) -> void:
	focused = value
	if _overlay == null:
		return
	for mesh: MeshInstance3D in _meshes:
		mesh.material_overlay = _overlay if value else null
	_overlay.set_shader_parameter("strength", 1.0 if value else 0.0)
	set_process(value)


func _process(delta: float) -> void:
	_time += delta
	_overlay.set_shader_parameter("strength", 0.75 + 0.25 * sin(_time * PULSE_SPEED))

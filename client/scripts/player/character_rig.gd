class_name CharacterRig
extends Node3D
## Animated founder (Kenney Mini Characters, CC0). Locomotion is a blend space over the ground
## speed (idle, walk, sprint); a separate state plays the seated pose at the desk. The imported
## clips are looped here because the source files do not mark them as loops.

const MODEL_ROOT: String = "res://assets/models/characters/character-%s.glb"
const MODEL_SCALE: float = 2.0
const WALK_SPEED: float = 3.2
const RUN_SPEED: float = 6.0
const CROSSFADE: float = 0.22
const LOOPED: Array[String] = ["idle", "walk", "sprint", "sit"]
## One-shot gesture clips (Kenney Mini Characters) played for the emotes of the shared world.
const EMOTE_CLIPS: Dictionary = {
	"wave": "interact-right", "thumbs_up": "emote-yes", "laugh": "emote-yes",
	"clap": "interact-left", "shrug": "emote-no", "angry": "emote-no",
}
## The lying pose in bed: the fall clip held on its last frame.
const SLEEP_CLIP: String = "die"

## Kenney variants shipped in assets/models/characters, with the founder-picker names.
const VARIANTS: Dictionary = {
	"female-a": "Ava", "female-b": "Bea", "female-c": "Cleo",
	"male-c": "Cal", "male-d": "Dan", "male-e": "Eli", "male-f": "Finn",
}

## Which character variant to show (a key of VARIANTS).
var variant: String = "male-d"
var model: Node3D
var animation_player: AnimationPlayer
var _tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback


func _init(character_variant: String = "male-d") -> void:
	variant = character_variant
	name = "CharacterRig"


func _ready() -> void:
	_build()


func _build() -> void:
	var packed: PackedScene = load(MODEL_ROOT % variant) as PackedScene
	assert(packed != null, "missing character %s" % variant)
	model = packed.instantiate()
	model.scale = Vector3.ONE * MODEL_SCALE
	add_child(model)
	animation_player = _find_animation_player(model)
	if animation_player == null:
		return
	for clip: String in LOOPED:
		if animation_player.has_animation(clip):
			animation_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_tree = AnimationTree.new()
	_tree.name = "AnimationTree"
	_tree.tree_root = _build_graph()
	add_child(_tree)
	_tree.anim_player = _tree.get_path_to(animation_player)
	_tree.active = true
	_playback = _tree.get("parameters/playback")


## Swaps the character model live (settings menu), keeping the seated or standing state and
## the current speed. Returns false for an unknown variant or when nothing changed.
func set_variant(new_variant: String) -> bool:
	if not VARIANTS.has(new_variant) or new_variant == variant:
		return false
	var was_sitting: bool = is_sitting()
	var blend: float = 0.0
	if _tree != null:
		blend = float(_tree.get("parameters/locomotion/blend_position"))
		remove_child(_tree)
		_tree.free()
		_tree = null
		_playback = null
	if model != null:
		remove_child(model)
		model.free()
		model = null
	animation_player = null
	variant = new_variant
	_build()
	set_speed(blend)
	if was_sitting:
		sit()
	return true


## Feeds the horizontal ground speed (m/s) into the locomotion blend.
func set_speed(speed: float) -> void:
	if _tree != null:
		_tree.set("parameters/locomotion/blend_position", clampf(speed, 0.0, RUN_SPEED))


## Phase (0..1) of the locomotion cycle as the animation tree is playing it now, or -1.0 when it
## is not available: no tree, seated, or the state machine is not on the locomotion blend.
func locomotion_phase() -> float:
	if _playback == null or not is_inside_tree() or _playback.get_current_node() != &"locomotion":
		return -1.0
	var length: float = _playback.get_current_length()
	if length <= 0.0:
		return -1.0
	return clampf(_playback.get_current_play_position() / length, 0.0, 0.9999)


func sit() -> void:
	if _playback != null:
		_playback.travel("sit")


func stand() -> void:
	if _playback != null:
		_playback.travel("locomotion")


func is_sitting() -> bool:
	return _playback != null and _playback.get_current_node() == "sit"


## Plays an emote gesture once, then returns to walking/idle. False for an unknown emote or while
## seated or lying (the bubble over the head still shows it).
func play_emote(emote_id: String) -> bool:
	if not EMOTE_CLIPS.has(emote_id) or _playback == null:
		return false
	if _playback.get_current_node() != &"locomotion":
		return false
	_playback.travel(StringName(state_for_clip(str(EMOTE_CLIPS[emote_id]))))
	return true


## Lies down (bed): the fall clip held on its last frame.
func lie_down() -> void:
	if _playback != null:
		_playback.travel("sleep")


func is_lying() -> bool:
	return _playback != null and _playback.get_current_node() == "sleep"


## State-machine node name of a gesture clip ("emote-yes" -> "emote_yes").
static func state_for_clip(clip: String) -> String:
	return clip.replace("-", "_")


## Blend-space positions for a speed in m/s: idle at 0, walk at WALK_SPEED, sprint at RUN_SPEED.
static func blend_position(speed: float) -> float:
	return clampf(speed, 0.0, RUN_SPEED)


static func _build_graph() -> AnimationNodeStateMachine:
	var graph: AnimationNodeStateMachine = AnimationNodeStateMachine.new()
	var locomotion: AnimationNodeBlendSpace1D = AnimationNodeBlendSpace1D.new()
	locomotion.min_space = 0.0
	locomotion.max_space = RUN_SPEED
	# Synchronised blend points share one cycle phase, so walk and sprint land their feet together
	# and the playback position is meaningful for footsteps (see locomotion_phase).
	locomotion.sync = true
	var points: Array = [["idle", 0.0], ["walk", WALK_SPEED], ["sprint", RUN_SPEED]]
	for point: Array in points:
		var clip: AnimationNodeAnimation = AnimationNodeAnimation.new()
		clip.animation = StringName(point[0])
		locomotion.add_blend_point(clip, float(point[1]), -1, StringName(point[0]))
	graph.add_node("locomotion", locomotion)
	var seated: AnimationNodeAnimation = AnimationNodeAnimation.new()
	seated.animation = &"sit"
	graph.add_node("sit", seated)
	graph.add_transition("Start", "locomotion", _transition(AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO))
	graph.add_transition("locomotion", "sit", _transition(AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED))
	graph.add_transition("sit", "locomotion", _transition(AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED))
	var gestures: Array[String] = []
	for clip: Variant in EMOTE_CLIPS.values():
		if not gestures.has(str(clip)):
			gestures.append(str(clip))
	for clip: String in gestures:
		var gesture: AnimationNodeAnimation = AnimationNodeAnimation.new()
		gesture.animation = StringName(clip)
		var state_name: String = state_for_clip(clip)
		graph.add_node(state_name, gesture)
		graph.add_transition("locomotion", state_name, _transition(AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED))
		var back: AnimationNodeStateMachineTransition = _transition(AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO)
		back.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END
		graph.add_transition(state_name, "locomotion", back)
	var lying: AnimationNodeAnimation = AnimationNodeAnimation.new()
	lying.animation = StringName(SLEEP_CLIP)
	graph.add_node("sleep", lying)
	graph.add_transition("locomotion", "sleep", _transition(AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED))
	graph.add_transition("sleep", "locomotion", _transition(AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED))
	return graph


static func _transition(mode: AnimationNodeStateMachineTransition.AdvanceMode) -> AnimationNodeStateMachineTransition:
	var t: AnimationNodeStateMachineTransition = AnimationNodeStateMachineTransition.new()
	t.advance_mode = mode
	t.xfade_time = CROSSFADE
	t.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
	return t


static func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child: Node in node.get_children():
		var found: AnimationPlayer = _find_animation_player(child)
		if found != null:
			return found
	return null

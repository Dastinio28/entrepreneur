extends TestCase
## The animated founder: clips, loops, locomotion blend and the seated state.


func _rig() -> CharacterRig:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var rig: CharacterRig = CharacterRig.new("male-d")
	tree.root.add_child(rig)
	if not rig.is_node_ready():
		rig._ready() # the test runner runs before the first frame, so _ready has not fired yet
	return rig


func test_rig_loads_model_and_required_clips() -> void:
	var rig: CharacterRig = _rig()
	assert_true(rig.model != null, "model instanced")
	assert_true(rig.animation_player != null, "animation player found")
	for clip: String in ["idle", "walk", "sprint", "sit"]:
		assert_true(rig.animation_player.has_animation(clip), "clip %s exists" % clip)
		assert_eq(rig.animation_player.get_animation(clip).loop_mode, Animation.LOOP_LINEAR, "%s loops" % clip)
	rig.free()


func test_locomotion_blend_position_is_clamped_to_the_run_speed() -> void:
	assert_eq(CharacterRig.blend_position(-3.0), 0.0, "never negative")
	assert_eq(CharacterRig.blend_position(3.2), 3.2, "walk speed passes through")
	assert_eq(CharacterRig.blend_position(99.0), CharacterRig.RUN_SPEED, "capped at sprint")


func test_locomotion_parameter_follows_set_speed() -> void:
	var rig: CharacterRig = _rig()
	rig.set_speed(4.5)
	var tree: AnimationTree = rig.get_node("AnimationTree")
	assert_true(absf(float(tree.get("parameters/locomotion/blend_position")) - 4.5) < 0.001, "blend position set")
	rig.set_speed(100.0)
	assert_eq(float(tree.get("parameters/locomotion/blend_position")), CharacterRig.RUN_SPEED, "clamped")
	rig.free()


func test_state_machine_has_locomotion_and_sit_states() -> void:
	var rig: CharacterRig = _rig()
	var tree: AnimationTree = rig.get_node("AnimationTree")
	var graph: AnimationNodeStateMachine = tree.tree_root
	assert_true(graph.has_node("locomotion") and graph.has_node("sit"), "both states exist")
	assert_true(tree.active, "tree is running")
	assert_true(tree.anim_player != NodePath(), "tree is bound to the animation player")
	rig.free()


func test_every_variant_used_by_the_world_exists() -> void:
	for variant: String in ["male-d", "female-a", "female-b", "female-c", "male-c", "male-e", "male-f"]:
		assert_true(ResourceLoader.exists(CharacterRig.MODEL_ROOT % variant), "character %s exists" % variant)

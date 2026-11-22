extends TestCase
## Founder appearance: the rig swaps its model live and keeps its animation state.


func _rig(variant: String) -> CharacterRig:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var rig: CharacterRig = CharacterRig.new(variant)
	tree.root.add_child(rig)
	if not rig.is_node_ready():
		rig._ready()
	return rig


func test_every_listed_variant_has_a_model() -> void:
	assert_eq(CharacterRig.VARIANTS.size(), 7, "seven looks")
	for variant: String in CharacterRig.VARIANTS:
		assert_true(ResourceLoader.exists(CharacterRig.MODEL_ROOT % variant), "model for %s" % variant)
	assert_true(CharacterRig.VARIANTS.has(GameSettings.DEFAULT_APPEARANCE), "default look is listed")


func test_set_variant_swaps_the_model_and_rebuilds_the_animation_tree() -> void:
	var rig: CharacterRig = _rig("male-d")
	var old_model: Node3D = rig.model
	assert_true(rig.set_variant("female-a"), "swap accepted")
	assert_eq(rig.variant, "female-a", "variant stored")
	assert_true(rig.model != old_model, "new model instance")
	assert_true(rig.animation_player != null and rig.animation_player.has_animation("walk"), "clips available")
	assert_eq(rig.find_children("*", "AnimationTree", false, false).size(), 1, "exactly one animation tree")
	rig.set_speed(3.0)
	var tree: AnimationTree = rig.get_node("AnimationTree")
	assert_true(absf(float(tree.get("parameters/locomotion/blend_position")) - 3.0) < 0.001, "locomotion still driven")
	rig.free()


func test_set_variant_refuses_unknown_and_same() -> void:
	var rig: CharacterRig = _rig("male-d")
	assert_false(rig.set_variant("male-d"), "same variant is a no-op")
	assert_false(rig.set_variant("alien"), "unknown variant refused")
	assert_eq(rig.variant, "male-d", "unchanged")
	rig.free()


func test_player_applies_appearance_to_its_rig() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var player: Player = Player.new()
	player.appearance = "female-b"
	tree.root.add_child(player)
	if not player.is_node_ready():
		player._ready() # the test runner runs before the first frame
	assert_eq(player.rig.variant, "female-b", "starts with the saved look")
	assert_true(player.apply_appearance("male-f"), "applied live")
	assert_eq(player.rig.variant, "male-f", "rig swapped")
	assert_eq(player.appearance, "male-f", "player remembers it")
	assert_false(player.apply_appearance("nope"), "unknown refused")
	assert_true(player.is_in_group("player"), "player is in the player group")
	tree.root.remove_child(player)
	player.free()

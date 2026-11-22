extends TestCase
## Asset placement, colour grading, quality presets and procedural textures.


func test_place_centres_footprint_and_rests_on_floor() -> void:
	var root: Node3D = Node3D.new()
	var holder: Node3D = AssetLibrary.place(root, "furniture/desk", Vector3(2.0, 0.5, -1.0), 0.0, {"scale": 2.0})
	var model: Node3D = holder.get_child(0)
	var bounds: AABB = AssetLibrary.local_aabb(model)
	var world_min_y: float = holder.position.y + (model.position.y + bounds.position.y * model.scale.y)
	var world_center_x: float = holder.position.x + model.position.x + bounds.get_center().x * model.scale.x
	assert_true(absf(world_min_y - 0.5) < 0.001, "lowest point sits at the requested height")
	assert_true(absf(world_center_x - 2.0) < 0.001, "footprint is centred on x")
	root.free()


func test_front_anchor_puts_front_face_on_the_plane() -> void:
	var root: Node3D = Node3D.new()
	var holder: Node3D = AssetLibrary.place(root, "furniture/wall", Vector3(0.0, 0.0, -3.0), 0.0, {"scale": 2.0, "anchor": "front"})
	var model: Node3D = holder.get_child(0)
	var bounds: AABB = AssetLibrary.local_aabb(model)
	var front_z: float = holder.position.z + model.position.z + bounds.end.z * model.scale.z
	assert_true(absf(front_z + 3.0) < 0.001, "front face on the plane")
	root.free()


func test_solid_placement_adds_one_box_collider_fitted_to_the_model() -> void:
	var root: Node3D = Node3D.new()
	var holder: Node3D = AssetLibrary.place(root, "furniture/desk", Vector3.ZERO, 0.0, {"scale": 2.0, "solid": true})
	var bodies: int = 0
	for child: Node in holder.get_children():
		if child is StaticBody3D:
			bodies += 1
			var shape: BoxShape3D = (child.get_child(0) as CollisionShape3D).shape
			assert_true(shape.size.x > 1.2 and shape.size.x < 1.8, "desk collider is about 1.5 m wide")
	assert_eq(bodies, 1, "one collider")
	var plain: Node3D = AssetLibrary.place(root, "furniture/desk", Vector3.ZERO, 0.0, {"scale": 2.0})
	for child: Node in plain.get_children():
		assert_false(child is StaticBody3D, "no collider unless requested")
	root.free()


func test_custom_colliders_leave_a_doorway_open() -> void:
	var root: Node3D = Node3D.new()
	var jamb_a: Array = [Vector3(0.5, 2.6, 0.2), Vector3(0.75, 1.3, -0.1)]
	var jamb_b: Array = [Vector3(0.5, 2.6, 0.2), Vector3(-0.75, 1.3, -0.1)]
	var holder: Node3D = AssetLibrary.place(root, "furniture/wallDoorway", Vector3.ZERO, 0.0, {"scale": 2.0, "colliders": [jamb_a, jamb_b]})
	var xs: Array[float] = []
	for child: Node in holder.get_children():
		if child is StaticBody3D:
			xs.append((child.get_child(0) as CollisionShape3D).position.x)
	assert_eq(xs.size(), 2, "two jambs")
	assert_true(xs.has(0.75) and xs.has(-0.75), "centre stays open")
	root.free()


func test_footprint_scales_with_the_model() -> void:
	var small: Vector3 = AssetLibrary.footprint("furniture/desk", 1.0)
	var big: Vector3 = AssetLibrary.footprint("furniture/desk", 2.0)
	assert_true(absf(big.x - small.x * 2.0) < 0.001, "footprint doubles")
	assert_true(big.y > 0.7 and big.y < 0.85, "desk is about 77 cm high at 2x")


func test_palette_regrades_kit_colours_and_honours_overrides() -> void:
	var root: Node3D = Node3D.new()
	var sofa: Node3D = AssetLibrary.place(root, "furniture/loungeSofa", Vector3.ZERO, 0.0, {"scale": 2.0, "recolor": {"carpet": Color("#112233")}})
	var found_custom: bool = false
	var found_default_wood: bool = false
	for mi: MeshInstance3D in AssetLibrary.meshes_of(sofa):
		for i: int in mi.mesh.get_surface_count():
			var graded: StandardMaterial3D = mi.get_surface_override_material(i) as StandardMaterial3D
			if graded == null:
				continue
			var source_name: String = mi.mesh.surface_get_material(i).resource_name
			if source_name == "carpet":
				found_custom = graded.albedo_color.is_equal_approx(Color("#112233"))
			elif source_name == "wood":
				found_default_wood = graded.albedo_color.is_equal_approx(WorldPalette.OAK)
	assert_true(found_custom, "per-placement override wins")
	assert_true(found_default_wood, "defaults apply to the rest")
	root.free()


func test_palette_warms_city_models_without_touching_the_source_material() -> void:
	var root: Node3D = Node3D.new()
	var building: Node3D = AssetLibrary.place(root, "city/commercial/building-a", Vector3.ZERO, 0.0, {"scale": 7.0})
	var mi: MeshInstance3D = AssetLibrary.meshes_of(building)[0]
	var tinted: StandardMaterial3D = mi.get_surface_override_material(0) as StandardMaterial3D
	assert_true(tinted != null and tinted.albedo_color.is_equal_approx(WorldPalette.WARM_TINT), "tinted override")
	var source: BaseMaterial3D = mi.mesh.surface_get_material(0) as BaseMaterial3D
	assert_true(source.albedo_color.is_equal_approx(Color.WHITE), "source material untouched")
	root.free()


func test_quality_presets_are_complete_and_unknown_names_fall_back() -> void:
	for preset: String in ["low", "medium", "high"]:
		var settings: Dictionary = WorldQuality.settings(preset)
		for key: String in ["ssao", "ssao_quality", "glow", "shadow_size", "shadow_splits", "shadow_distance", "msaa", "fxaa"]:
			assert_true(settings.has(key), "%s has %s" % [preset, key])
	assert_eq(WorldQuality.settings("nonsense"), WorldQuality.settings(WorldQuality.active_name()), "fallback")
	assert_true(WorldQuality.settings("high")["shadow_distance"] > WorldQuality.settings("low")["shadow_distance"], "high sees further")


func test_oak_texture_is_deterministic_and_square() -> void:
	var a: ImageTexture = ProceduralTextures.oak_planks(Color("#A8825B"), 7, 128)
	var b: ImageTexture = ProceduralTextures.oak_planks(Color("#A8825B"), 7, 128)
	assert_eq(a.get_width(), 128, "size")
	assert_eq(a.get_image().get_data(), b.get_image().get_data(), "same seed, same pixels")


func test_dashboard_panel_has_bright_chart_pixels_on_a_dark_ground() -> void:
	var image: Image = ProceduralTextures.dashboard_panel(256, 144).get_image()
	image.decompress()
	var brightest: float = 0.0
	for y: int in range(0, 144, 3):
		for x: int in range(0, 256, 3):
			brightest = maxf(brightest, image.get_pixel(x, y).get_luminance())
	assert_true(brightest > 0.9, "chart line is bright")
	assert_true(image.get_pixel(250, 140).get_luminance() < 0.2, "corner is dark")

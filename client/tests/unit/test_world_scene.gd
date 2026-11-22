extends TestCase
## The assembled world: office layout, street, interaction wiring, dev tools.

const MAIN_SCRIPT: String = "res://scripts/world/main.gd"


func _build() -> Array:
	var root: Node3D = Node3D.new()
	var builder: WorldBuilder = WorldBuilder.new(root)
	builder.build("low")
	return [root, builder]


func test_world_builds_office_street_and_environment() -> void:
	var made: Array = _build()
	var root: Node3D = made[0]
	var builder: WorldBuilder = made[1]
	assert_true(root.get_child_count() > 150, "office and street are populated")
	assert_true(root.get_node_or_null("WorldEnvironment") != null, "environment")
	assert_true(root.get_node_or_null("Sun") != null, "sun")
	assert_true(builder.computer_position.y > 0.8 and builder.computer_position.y < 1.4, "computer sits at desk height")
	assert_true(builder.screen_material != null, "screen material exists")
	assert_eq(builder.computer_meshes.size(), 2, "two desk screens highlight together")
	root.free()


func test_seat_is_inside_the_room_facing_the_desk() -> void:
	var made: Array = _build()
	var builder: WorldBuilder = made[1]
	assert_true(absf(builder.seat_position.x) < OfficeBuilder.HALF_X and absf(builder.seat_position.z) < OfficeBuilder.HALF_Z, "seat is in the room")
	assert_true(builder.seat_position.z > builder.computer_position.z, "seat is in front of the screens")
	assert_eq(builder.seat_yaw_deg, 180.0, "looks along -z at the desk")
	(made[0] as Node3D).free()


func test_office_has_warm_lights_and_a_door_that_stays_open() -> void:
	var made: Array = _build()
	var root: Node3D = made[0]
	var lights: int = 0
	var doorway: Node3D = null
	for child: Node in root.get_children():
		if child is OmniLight3D:
			lights += 1
		if child.get_meta("model", "") == "furniture/wallDoorway":
			doorway = child
	assert_true(lights >= 4, "interior lights")
	assert_true(doorway != null, "doorway piece placed")
	var bodies: Array[Vector3] = []
	for child: Node in doorway.get_children():
		if child is StaticBody3D:
			bodies.append((child.get_child(0) as CollisionShape3D).position)
	assert_eq(bodies.size(), 2, "only the two jambs are solid")
	for centre: Vector3 in bodies:
		assert_true(absf(centre.x) > 0.5, "nothing solid in the middle of the opening")
	root.free()


func test_main_furniture_stays_inside_the_room() -> void:
	var made: Array = _build()
	var root: Node3D = made[0]
	var checked: int = 0
	for child: Node in root.get_children():
		if ["furniture/desk", "furniture/loungeSofa", "furniture/chairDesk", "furniture/tableCoffee"].has(child.get_meta("model", "")):
			var node: Node3D = child
			checked += 1
			assert_true(absf(node.position.x) <= OfficeBuilder.HALF_X and absf(node.position.z) <= OfficeBuilder.HALF_Z, "%s is inside the walls" % node.name)
	assert_eq(checked, 4, "all four key pieces were found")
	root.free()


func test_street_has_road_sidewalks_traffic_and_pedestrians() -> void:
	var made: Array = _build()
	var root: Node3D = made[0]
	var cars: int = 0
	var people: int = 0
	var roads: int = 0
	for child: Node in root.get_children():
		if child is TrafficCar:
			cars += 1
		elif child is Pedestrian:
			people += 1
		elif str(child.get_meta("model", "")).begins_with("city/roads/road-"):
			roads += 1
	assert_eq(cars, 2, "two cars drive")
	assert_true(people >= 5, "pedestrians on the sidewalks")
	assert_true(roads >= 8, "road tiles")
	root.free()


func test_pedestrian_and_car_motion_helpers() -> void:
	var step: Array = Pedestrian.step_toward(Vector3.ZERO, Vector3(10.0, 0.0, 0.0), 2.0, 0.5)
	assert_true((step[0] as Vector3).is_equal_approx(Vector3(1.0, 0.0, 0.0)), "moves speed * delta")
	assert_false(bool(step[1]), "not there yet")
	var arrive: Array = Pedestrian.step_toward(Vector3(9.8, 0.0, 0.0), Vector3(10.0, 0.0, 0.0), 2.0, 0.5)
	assert_true(bool(arrive[1]), "arrives without overshooting")
	assert_true((arrive[0] as Vector3).is_equal_approx(Vector3(10.0, 0.0, 0.0)), "lands on the target")
	assert_eq(TrafficCar.advance(33.9, 1.0, 4.0, 0.1, -34.0, 34.0), -34.0, "wraps past the far end")
	assert_true(absf(TrafficCar.advance(0.0, -1.0, 4.0, 0.5, -34.0, 34.0) + 2.0) < 0.001, "drives toward -x")


func test_interactable_pick_chooses_nearest_in_reach() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var near: Interactable = Interactable.new()
	var far: Interactable = Interactable.new()
	tree.root.add_child(near)
	tree.root.add_child(far)
	var no_meshes: Array[MeshInstance3D] = []
	near.setup("Use computer", Vector3(0.0, 1.0, 0.0), 2.0, no_meshes)
	far.setup("Use thing", Vector3(1.5, 1.0, 0.0), 2.0, no_meshes)
	var list: Array[Interactable] = [far, near]
	assert_eq(Interactable.pick(Vector3(0.2, 0.0, 0.0), list), near, "nearest wins")
	assert_eq(Interactable.pick(Vector3(5.0, 0.0, 5.0), list), null, "nothing out of reach")
	assert_true(near.in_reach(Vector3(1.9, 0.0, 0.0)), "reach is a floor-plane radius")
	assert_false(near.in_reach(Vector3(2.1, 0.0, 0.0)), "just outside")
	assert_true(near.in_reach(Vector3(0.0, 40.0, 1.0)), "height is ignored")
	near.free()
	far.free()


func test_interaction_system_focus_follows_the_player() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var system: InteractionSystem = InteractionSystem.new()
	var target: Interactable = Interactable.new()
	tree.root.add_child(system)
	tree.root.add_child(target)
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	tree.root.add_child(mesh)
	var meshes: Array[MeshInstance3D] = [mesh]
	target.setup("Use computer", Vector3.ZERO, 2.0, meshes)
	system.register(target)
	var changes: Array[Interactable] = []
	system.focus_changed.connect(func(t: Interactable) -> void: changes.append(t))
	system.update(Vector3(1.0, 0.0, 0.0))
	assert_eq(system.focus, target, "focused when near")
	assert_true(target.focused and mesh.material_overlay != null, "highlight overlay is on")
	system.update(Vector3(1.2, 0.0, 0.0))
	assert_eq(changes.size(), 1, "no repeated signal while focus is unchanged")
	assert_true(system.try_activate(), "E activates the focused target")
	system.update(Vector3(9.0, 0.0, 0.0))
	assert_eq(system.focus, null, "focus lost when walking away")
	assert_true(mesh.material_overlay == null, "highlight removed")
	assert_false(system.try_activate(), "nothing to activate")
	assert_eq(changes.size(), 2, "one signal per change")
	system.free()
	target.free()
	mesh.free()


func test_computer_reach_helper_is_kept_for_the_ui() -> void:
	var main_script: GDScript = load(MAIN_SCRIPT)
	var computer: Vector3 = Vector3(-1.8, 1.1, -2.7)
	assert_true(main_script.can_use_computer(Vector3(-1.8, 0.0, -1.0), computer), "in front of the desk")
	assert_false(main_script.can_use_computer(Vector3(2.0, 0.0, 2.0), computer), "across the room")


func test_prompt_text_and_screen_clamping() -> void:
	assert_eq(InteractionPrompt.prompt_text("E", "Use computer"), "E — Use computer", "prompt wording")
	var panel: Vector2 = Vector2(240.0, 52.0)
	var screen: Vector2 = Vector2(1920.0, 1080.0)
	var inside: Vector2 = InteractionPrompt.clamp_to_screen(Vector2(960.0, 500.0), panel, screen)
	assert_eq(inside, Vector2(960.0, 500.0), "inside points are unchanged")
	var corner: Vector2 = InteractionPrompt.clamp_to_screen(Vector2(-300.0, -50.0), panel, screen)
	assert_true(corner.x >= panel.x * 0.5 and corner.y >= panel.y, "kept on screen at the top-left")
	var far: Vector2 = InteractionPrompt.clamp_to_screen(Vector2(5000.0, 5000.0), panel, screen)
	assert_true(far.x <= screen.x - panel.x * 0.5 and far.y <= screen.y, "kept on screen at the bottom-right")


func test_hud_status_text_never_invents_numbers() -> void:
	assert_eq(WorldHud.status_text(12, 1000000, true), "Day 12   ·   €10,000.00", "cash from state")
	assert_eq(WorldHud.status_text(0, 0, false), "Day 0   ·   no company yet", "explicit empty state")


func test_shot_rig_definitions_are_well_formed() -> void:
	assert_true(ShotRig.SHOTS.has("office") and ShotRig.SHOTS.has("street"), "documentation shots exist")
	for shot_name: String in ShotRig.SHOTS:
		var spec: Array = ShotRig.SHOTS[shot_name]
		assert_eq(spec.size(), 3, "%s has position, target, fov" % shot_name)
		assert_true(spec[0] is Vector3 and spec[1] is Vector3 and spec[2] is float, "%s types" % shot_name)
		assert_true((spec[0] as Vector3).distance_to(spec[1] as Vector3) > 0.5, "%s camera is not on its target" % shot_name)


func test_perf_probe_summary_and_walk_check_keys() -> void:
	var times: PackedFloat32Array = PackedFloat32Array([0.01, 0.01, 0.02, 0.01])
	var summary: Dictionary = PerfProbe.summarize(times)
	assert_eq(int(summary["frames"]), 4, "frame count")
	assert_true(absf(float(summary["avg_fps"]) - 80.0) < 0.5, "average fps is frames over seconds")
	assert_true(absf(float(summary["worst_ms"]) - 20.0) < 0.1, "worst frame")
	assert_eq(WalkCheck.keys_for(Vector3.ZERO, Vector3(0.0, 0.0, -5.0)), [KEY_W] as Array[int], "forward")
	assert_eq(WalkCheck.keys_for(Vector3.ZERO, Vector3(5.0, 0.0, 5.0)), [KEY_S, KEY_D] as Array[int], "back and right")

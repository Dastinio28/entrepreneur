extends TestCase
## Phase 1 logic: movement direction, interaction reach, world construction.

const MAIN_SCRIPT: String = "res://scripts/world/main.gd"


func test_move_direction_is_camera_relative_and_normalized() -> void:
	assert_eq(Player.move_direction(Vector2.ZERO, 0.0), Vector3.ZERO, "no input, no motion")
	var forward: Vector3 = Player.move_direction(Vector2(0.0, -1.0), 0.0)
	assert_true(forward.is_equal_approx(Vector3(0.0, 0.0, -1.0)), "W goes forward")
	var diagonal: Vector3 = Player.move_direction(Vector2(1.0, -1.0), 0.0)
	assert_true(absf(diagonal.length() - 1.0) < 0.001, "diagonal is not faster")
	var turned: Vector3 = Player.move_direction(Vector2(0.0, -1.0), PI / 2.0)
	assert_true(turned.is_equal_approx(Vector3(-1.0, 0.0, 0.0)), "forward follows the camera yaw")


func test_computer_reach() -> void:
	var main_script: GDScript = load(MAIN_SCRIPT)
	var computer: Vector3 = Vector3(-1.2, 1.0, -2.2)
	assert_true(main_script.can_use_computer(Vector3(-1.2, 0.0, -1.0), computer), "in front of the desk")
	assert_true(not main_script.can_use_computer(Vector3(2.0, 0.0, 2.0), computer), "across the room")


func test_world_builder_places_office_and_computer() -> void:
	var root: Node3D = Node3D.new()
	var builder: WorldBuilder = WorldBuilder.new(root)
	builder.build()
	assert_true(root.get_child_count() > 40, "office and street geometry built")
	assert_true(builder.computer_position.y > 0.5, "computer sits on the desk")
	assert_true(builder.screen_material != null, "screen material exists")
	root.free()


func test_gait_swing_is_still_at_rest_and_bounded() -> void:
	assert_eq(Player.gait_swing(1.0, 0.0), 0.0, "no swing when standing")
	assert_true(absf(Player.gait_swing(PI / 2.0, 3.2)) > 0.3, "visible swing when walking")
	assert_true(absf(Player.gait_swing(PI / 2.0, 100.0)) <= 0.8, "swing is bounded")
	assert_true(absf(Player.gait_swing(PI / 2.0, 6.0)) > absf(Player.gait_swing(PI / 2.0, 3.2)), "running swings more")

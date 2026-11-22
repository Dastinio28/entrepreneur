extends TestCase
## Founder movement, camera maths and the desk session helpers.


func test_move_direction_is_camera_relative_and_normalized() -> void:
	assert_eq(Player.move_direction(Vector2.ZERO, 0.0), Vector3.ZERO, "no input, no motion")
	var forward: Vector3 = Player.move_direction(Vector2(0.0, -1.0), 0.0)
	assert_true(forward.is_equal_approx(Vector3(0.0, 0.0, -1.0)), "W goes forward")
	var diagonal: Vector3 = Player.move_direction(Vector2(1.0, -1.0), 0.0)
	assert_true(absf(diagonal.length() - 1.0) < 0.001, "diagonal is not faster")
	var turned: Vector3 = Player.move_direction(Vector2(0.0, -1.0), PI / 2.0)
	assert_true(turned.is_equal_approx(Vector3(-1.0, 0.0, 0.0)), "forward follows the camera yaw")


func test_zoom_steps_stay_inside_the_limits() -> void:
	assert_true(Player.stepped_zoom(Player.ZOOM_MIN, -1) >= Player.ZOOM_MIN, "cannot zoom in past the minimum")
	assert_true(Player.stepped_zoom(Player.ZOOM_MAX, 1) <= Player.ZOOM_MAX, "cannot zoom out past the maximum")
	assert_true(Player.stepped_zoom(3.4, 1) > 3.4, "wheel down zooms out")
	assert_true(Player.stepped_zoom(3.4, -1) < 3.4, "wheel up zooms in")
	var value: float = Player.ZOOM_DEFAULT
	for i: int in range(50):
		value = Player.stepped_zoom(value, 1)
	assert_eq(value, Player.ZOOM_MAX, "repeated steps stop at the maximum")


func test_pitch_is_clamped_so_the_camera_never_flips() -> void:
	assert_eq(Player.clamped_pitch(0.0, -100000.0, 0.01), Player.PITCH_MAX, "looking up stops at the limit")
	assert_eq(Player.clamped_pitch(0.0, 100000.0, 0.01), Player.PITCH_MIN, "looking down stops at the limit")
	assert_true(absf(Player.clamped_pitch(-0.3, 10.0, 0.001) - (-0.31)) < 0.0001, "small moves are exact")


func test_smoothing_converges_without_overshoot_and_is_frame_rate_independent() -> void:
	var one_step: float = Player.smooth_toward(0.0, 10.0, 12.0, 1.0 / 30.0)
	var two_steps: float = Player.smooth_toward(Player.smooth_toward(0.0, 10.0, 12.0, 1.0 / 60.0), 10.0, 12.0, 1.0 / 60.0)
	assert_true(absf(one_step - two_steps) < 0.0001, "same result at 30 and 2x60 fps")
	var value: float = 0.0
	for i: int in range(200):
		value = Player.smooth_toward(value, 10.0, 12.0, 1.0 / 60.0)
		assert_true(value <= 10.0, "never overshoots")
	assert_true(absf(value - 10.0) < 0.001, "converges")


func test_facing_yaw_turns_the_model_front_toward_the_velocity() -> void:
	# The character model faces +Z at rest: +Z velocity needs yaw 0 and -Z needs a half turn.
	assert_true(absf(Player.facing_yaw(Vector3(0.0, 0.0, 1.0))) < 0.001, "walking toward +z")
	assert_true(absf(absf(Player.facing_yaw(Vector3(0.0, 0.0, -1.0))) - PI) < 0.001, "walking toward -z")
	assert_true(absf(Player.facing_yaw(Vector3(1.0, 0.0, 0.0)) - PI / 2.0) < 0.001, "walking toward +x")


func test_stand_position_is_behind_the_chair_on_the_floor() -> void:
	var seat: Vector3 = Vector3(-1.8, 0.2, -2.14)
	var exit_spot: Vector3 = Player.stand_position(seat, 180.0)
	assert_true(exit_spot.z > seat.z + 0.5, "stands up away from the desk (toward +z)")
	assert_true(absf(exit_spot.x - seat.x) < 0.001, "straight back")
	assert_true(exit_spot.y < 0.1, "feet on the floor, not at seat height")


func test_player_builds_camera_arm_and_character() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var player: Player = Player.new()
	tree.root.add_child(player)
	if not player.is_node_ready():
		player._ready() # the test runner runs before the first frame, so _ready has not fired yet
		player.rig._ready()
	assert_true(player.camera != null and player.camera.current, "camera is current")
	assert_true(player.rig != null and player.rig.model != null, "animated character loaded")
	assert_false(player.is_seated, "starts standing")
	var arm: SpringArm3D = null
	for node: Node in player.find_children("*", "SpringArm3D", true, false):
		arm = node
	assert_true(arm != null, "spring arm for wall collision")
	assert_eq(arm.collision_mask, 1, "collides with the world layer")
	assert_true(arm.spring_length >= Player.ZOOM_MIN and arm.spring_length <= Player.ZOOM_MAX, "zoom inside limits")
	player.free()

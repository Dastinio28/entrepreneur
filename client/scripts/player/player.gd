class_name Player
extends CharacterBody3D
## Third-person founder: WASD to move, Shift to run, mouse to orbit, wheel to zoom.
## The camera hangs on a SpringArm3D, so walls push it in instead of letting it clip, and
## follows through exponential smoothing. At the desk the founder sits down and the camera
## glides to a close view of the screens (see sit_down / stand_up).

signal seated
signal stood_up

const WALK_SPEED: float = 3.2
const RUN_SPEED: float = 6.0
const ACCELERATION: float = 14.0
const DECELERATION: float = 18.0
const GRAVITY: float = 18.0
const ZOOM_MIN: float = 1.8
const ZOOM_MAX: float = 6.0
const ZOOM_DEFAULT: float = 3.4
const ZOOM_STEP: float = 0.35
const PITCH_MIN: float = -1.2
const PITCH_MAX: float = 0.35
const CAMERA_FOCUS_HEIGHT: float = 1.25
const CAMERA_FOLLOW_RATE: float = 14.0
const CAMERA_TURN_RATE: float = 28.0
const CAMERA_ZOOM_RATE: float = 10.0
const TURN_RATE: float = 12.0
const NORMAL_FOV: float = 65.0
const DESK_FOV: float = 48.0
const SIT_DURATION: float = 0.7
const STAND_DISTANCE: float = 0.95

var input_enabled: bool = true
## Radians per pixel of mouse motion; set from GameSettings.
var mouse_sensitivity: float = GameSettings.DEFAULT_SENSITIVITY
## Founder look (a key of CharacterRig.VARIANTS); set before the player enters the tree.
var appearance: String = GameSettings.DEFAULT_APPEARANCE
var rig: CharacterRig
var footsteps: FootstepEmitter
var camera: Camera3D
var is_seated: bool = false
## True while the founder lies in bed (sleep flow); `is_seated` is also true then (no walking).
var is_lying: bool = false
var _yaw: float = 0.0
var _pitch: float = -0.35
var _yaw_view: float = 0.0
var _pitch_view: float = -0.35
var _zoom_target: float = ZOOM_DEFAULT
var _pivot: Node3D
var _arm: SpringArm3D
var _mount: Node3D
var _shape: CollisionShape3D
var _camera_held: bool = false
var _tween: Tween


func _ready() -> void:
	add_to_group("player")
	_shape = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.5
	_shape.shape = capsule
	_shape.position.y = 0.75
	add_child(_shape)
	rig = CharacterRig.new(appearance)
	add_child(rig)
	footsteps = FootstepEmitter.new()
	footsteps.name = "Footsteps"
	footsteps.rig = rig
	add_child(footsteps)
	rig.rotation.y = PI # the model's front is +Z; start facing the desk (-Z)
	# The pivot follows the founder with smoothing, so it is detached from the body transform.
	_pivot = Node3D.new()
	_pivot.name = "CameraPivot"
	_pivot.top_level = true
	add_child(_pivot)
	_pivot.position = (global_position if is_inside_tree() else position) + Vector3(0.0, CAMERA_FOCUS_HEIGHT, 0.0)
	_arm = SpringArm3D.new()
	_arm.spring_length = ZOOM_DEFAULT
	_arm.margin = 0.25
	_arm.collision_mask = 1
	var probe: SphereShape3D = SphereShape3D.new()
	probe.radius = 0.22
	_arm.shape = probe
	_arm.add_excluded_object(get_rid())
	_pivot.add_child(_arm)
	_mount = Node3D.new()
	_mount.name = "CameraMount"
	_arm.add_child(_mount)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = NORMAL_FOV
	camera.current = true
	_mount.add_child(camera)
	_apply_orbit()


# ---------------------------------------------------------------------------------------
# Pure helpers (unit tested)
# ---------------------------------------------------------------------------------------

## Converts 2D input into a camera-relative world direction (unit length or zero).
static func move_direction(input: Vector2, yaw: float) -> Vector3:
	if input.length_squared() < 0.0001:
		return Vector3.ZERO
	var dir: Vector3 = Vector3(input.x, 0.0, input.y).rotated(Vector3.UP, yaw)
	return dir.normalized()


## Zoom distance after one wheel step: wheel up (-1) zooms in, wheel down (+1) zooms out.
static func stepped_zoom(current: float, wheel_direction: int) -> float:
	return clampf(current + wheel_direction * ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)


## Frame-rate independent exponential smoothing of `current` toward `target`.
static func smooth_toward(current: float, target: float, rate: float, delta: float) -> float:
	return lerpf(current, target, 1.0 - exp(-rate * delta))


## Mouse look: new pitch after a vertical mouse movement, kept inside the allowed range.
static func clamped_pitch(pitch: float, mouse_dy: float, sensitivity: float) -> float:
	return clampf(pitch - mouse_dy * sensitivity, PITCH_MIN, PITCH_MAX)


## Yaw (radians) at which a model whose front is +Z faces the horizontal velocity `flat`.
static func facing_yaw(flat: Vector3) -> float:
	return atan2(flat.x, flat.z)


## Floor spot where the founder stands up: straight back from the desk, away from it.
static func stand_position(seat_pos: Vector3, yaw_deg: float) -> Vector3:
	var facing: Vector3 = Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, deg_to_rad(yaw_deg))
	var spot: Vector3 = seat_pos - facing * STAND_DISTANCE
	spot.y = 0.05
	return spot


# ---------------------------------------------------------------------------------------
# Input and movement
# ---------------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch = clamped_pitch(_pitch, event.relative.y, mouse_sensitivity)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_target = stepped_zoom(_zoom_target, -1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_target = stepped_zoom(_zoom_target, 1)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _apply_orbit() -> void:
	_pivot.rotation = Vector3(_pitch_view, _yaw_view, 0.0)


func _physics_process(delta: float) -> void:
	if is_seated:
		return
	var input: Vector2 = Vector2.ZERO
	if input_enabled:
		input = Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var dir: Vector3 = move_direction(input, _yaw_view)
	var speed: float = RUN_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else WALK_SPEED
	var target: Vector3 = dir * speed
	var rate: float = ACCELERATION if dir != Vector3.ZERO else DECELERATION
	velocity.x = move_toward(velocity.x, target.x, rate * delta)
	velocity.z = move_toward(velocity.z, target.z, rate * delta)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	var flat: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if flat.length() > 0.2:
		rig.rotation.y = lerp_angle(rig.rotation.y, facing_yaw(flat), minf(1.0, TURN_RATE * delta))
	rig.set_speed(flat.length())
	footsteps.update(delta, flat.length(), is_on_floor(), global_position)


## Changes the founder's look live (settings menu). Returns false for an unknown variant.
func apply_appearance(variant: String) -> bool:
	if not CharacterRig.VARIANTS.has(variant):
		return false
	appearance = variant
	return rig.set_variant(variant) if rig != null else true


func _process(delta: float) -> void:
	# Smoothed camera: the view angles, the follow point and the zoom all ease toward targets.
	_yaw_view = lerp_angle(_yaw_view, _yaw, 1.0 - exp(-CAMERA_TURN_RATE * delta))
	_pitch_view = smooth_toward(_pitch_view, _pitch, CAMERA_TURN_RATE, delta)
	_apply_orbit()
	var follow: Vector3 = global_position + Vector3(0.0, CAMERA_FOCUS_HEIGHT, 0.0)
	_pivot.global_position = _pivot.global_position.lerp(follow, 1.0 - exp(-CAMERA_FOLLOW_RATE * delta))
	_arm.spring_length = smooth_toward(_arm.spring_length, _zoom_target, CAMERA_ZOOM_RATE, delta)


# ---------------------------------------------------------------------------------------
# Desk session: sit down, camera to the screens, stand up again
# ---------------------------------------------------------------------------------------

## Walks the founder onto the chair and glides the camera to the screens. Awaitable.
func sit_down(seat_pos: Vector3, yaw_deg: float, look_target: Vector3, duration: float = SIT_DURATION) -> void:
	is_seated = true
	input_enabled = false
	_shape.disabled = true
	velocity = Vector3.ZERO
	rig.set_speed(0.0)
	rig.sit()
	var rig_yaw: float = deg_to_rad(yaw_deg)
	var rig_from: float = rig.rotation.y
	var camera_target: Transform3D = _desk_camera(seat_pos, look_target)
	_hold_camera()
	_kill_tween()
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "global_position", seat_pos, duration)
	_tween.tween_method(func(t: float) -> void: rig.rotation.y = lerp_angle(rig_from, rig_yaw, t), 0.0, 1.0, duration)
	var from: Transform3D = camera.global_transform
	_tween.tween_method(func(t: float) -> void: camera.global_transform = from.interpolate_with(camera_target, t), 0.0, 1.0, duration)
	_tween.tween_property(camera, "fov", DESK_FOV, duration)
	await _tween.finished
	seated.emit()


## Gets up, returns the camera to the follow view and gives control back. Awaitable.
func stand_up(seat_pos: Vector3, yaw_deg: float, duration: float = SIT_DURATION * 0.8) -> void:
	rig.stand()
	var exit_pos: Vector3 = stand_position(seat_pos, yaw_deg)
	_kill_tween()
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "global_position", exit_pos, duration)
	_tween.tween_property(camera, "fov", NORMAL_FOV, duration)
	var from: Transform3D = camera.global_transform
	_tween.tween_method(func(t: float) -> void: camera.global_transform = from.interpolate_with(_mount.global_transform, t), 0.0, 1.0, duration)
	await _tween.finished
	_release_camera()
	_shape.disabled = false
	is_seated = false
	input_enabled = true
	stood_up.emit()


## Immediately seated with the camera on the screens (automated screenshots, no animation).
func snap_to_seat(seat_pos: Vector3, yaw_deg: float, look_target: Vector3) -> void:
	is_seated = true
	input_enabled = false
	_shape.disabled = true
	global_position = seat_pos
	rig.rotation.y = deg_to_rad(yaw_deg)
	rig.sit()
	_hold_camera()
	camera.global_transform = _desk_camera(seat_pos, look_target)
	camera.fov = DESK_FOV


func _desk_camera(seat_pos: Vector3, look_target: Vector3) -> Transform3D:
	var flat: Vector3 = Vector3(look_target.x - seat_pos.x, 0.0, look_target.z - seat_pos.z).normalized()
	var eye: Vector3 = seat_pos + Vector3(0.0, 1.55, 0.0) - flat * 0.75 + flat.cross(Vector3.UP) * 0.35
	return Transform3D(Basis(), eye).looking_at(look_target, Vector3.UP)


func _hold_camera() -> void:
	if _camera_held:
		return
	var current: Transform3D = camera.global_transform
	camera.top_level = true
	camera.global_transform = current
	_camera_held = true


func _release_camera() -> void:
	if not _camera_held:
		return
	camera.top_level = false
	camera.transform = Transform3D.IDENTITY
	camera.fov = NORMAL_FOV
	_camera_held = false


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()


# ---------------------------------------------------------------------------------------
# Shared world (round 4): presence, corrections, emotes, sleeping in bed
# ---------------------------------------------------------------------------------------

## Facing in degrees for the `presence` message (0 = model front towards +z).
func facing_yaw_deg() -> float:
	return rad_to_deg(rig.rotation.y) if rig != null else 0.0


func ground_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## Moves the founder at once (server correction, taxi ride), keeping the floor height.
func teleport(target: Vector3) -> void:
	velocity = Vector3.ZERO
	global_position = Vector3(target.x, global_position.y if is_inside_tree() else target.y, target.z)
	if _pivot != null:
		_pivot.global_position = global_position + Vector3(0.0, CAMERA_FOCUS_HEIGHT, 0.0)


func play_emote(emote_id: String) -> bool:
	return rig.play_emote(emote_id) if rig != null and not is_seated else false


## Lies down in bed with a calm camera above it. Awaitable.
func lie_down(bed_pos: Vector3, yaw_deg: float, duration: float = SIT_DURATION) -> void:
	is_seated = true
	is_lying = true
	input_enabled = false
	_shape.disabled = true
	velocity = Vector3.ZERO
	rig.set_speed(0.0)
	rig.lie_down()
	_hold_camera()
	_kill_tween()
	var view: Transform3D = sleep_camera(bed_pos, yaw_deg)
	var from: Transform3D = camera.global_transform
	var rig_from: float = rig.rotation.y
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "global_position", bed_pos, duration)
	_tween.tween_method(func(t: float) -> void: rig.rotation.y = lerp_angle(rig_from, deg_to_rad(yaw_deg), t), 0.0, 1.0, duration)
	_tween.tween_method(func(t: float) -> void: camera.global_transform = from.interpolate_with(view, t), 0.0, 1.0, duration * 1.6)
	await _tween.finished


## Gets out of bed next to it and gives control back. Awaitable.
func get_up(bed_pos: Vector3, yaw_deg: float, duration: float = SIT_DURATION) -> void:
	rig.stand()
	var side: Vector3 = Vector3(1.0, 0.0, 0.0).rotated(Vector3.UP, deg_to_rad(yaw_deg)) * 1.1
	var exit_pos: Vector3 = Vector3(bed_pos.x + side.x, 0.05, bed_pos.z + side.z)
	_kill_tween()
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "global_position", exit_pos, duration)
	var from: Transform3D = camera.global_transform
	_tween.tween_method(func(t: float) -> void: camera.global_transform = from.interpolate_with(_mount.global_transform, t), 0.0, 1.0, duration)
	await _tween.finished
	_release_camera()
	_shape.disabled = false
	is_lying = false
	is_seated = false
	input_enabled = true
	stood_up.emit()


## Camera for the sleep time-lapse: high above the foot of the bed, looking down at the pillow.
static func sleep_camera(bed_pos: Vector3, yaw_deg: float) -> Transform3D:
	var along: Vector3 = Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, deg_to_rad(yaw_deg))
	var eye: Vector3 = bed_pos + Vector3(0.0, 2.3, 0.0) + along * 1.9 + along.cross(Vector3.UP) * 0.6
	return Transform3D(Basis(), eye).looking_at(bed_pos + Vector3(0.0, 0.4, 0.0), Vector3.UP)

class_name Player
extends CharacterBody3D
## Third-person founder: WASD to move, Shift to run, mouse to orbit, wheel to zoom.
## The camera sits on a SpringArm3D so walls push it in instead of clipping.

const WALK_SPEED: float = 3.2
const RUN_SPEED: float = 6.0
const ACCELERATION: float = 14.0
const DECELERATION: float = 18.0
const GRAVITY: float = 18.0
const ZOOM_MIN: float = 1.8
const ZOOM_MAX: float = 6.0

var input_enabled: bool = true
## Radians per pixel of mouse motion; set from GameSettings.
var mouse_sensitivity: float = GameSettings.DEFAULT_SENSITIVITY
var _yaw: float = 0.0
var _pitch: float = -0.35
var _pivot: Node3D
var _arm: SpringArm3D
var _body: Node3D
var _bob: float = 0.0
var _breath: float = 0.0
var _left_leg: Node3D
var _right_leg: Node3D
var _left_arm: Node3D
var _right_arm: Node3D
var _torso: Node3D


func _ready() -> void:
	var shape: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.75
	shape.shape = capsule
	shape.position.y = 0.875
	add_child(shape)
	_body = _build_body()
	add_child(_body)
	_pivot = Node3D.new()
	_pivot.position.y = 1.5
	add_child(_pivot)
	_arm = SpringArm3D.new()
	_arm.spring_length = 3.6
	_arm.margin = 0.2
	var probe: SphereShape3D = SphereShape3D.new()
	probe.radius = 0.2
	_arm.shape = probe
	_arm.add_excluded_object(get_rid())
	_pivot.add_child(_arm)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 65.0
	camera.current = true
	_arm.add_child(camera)
	_apply_orbit()


## Stylized founder: rounded body, head, and a contrasting jacket. Primitive meshes keep the
## silhouette clean until a CC0 character is imported (docs/ASSETS.md).
func _build_body() -> Node3D:
	var root: Node3D = Node3D.new()
	var jacket: StandardMaterial3D = StandardMaterial3D.new()
	jacket.albedo_color = Color("#2E3A59")
	jacket.roughness = 0.7
	var skin: StandardMaterial3D = StandardMaterial3D.new()
	skin.albedo_color = Color("#E0B48F")
	skin.roughness = 0.6
	var trousers: StandardMaterial3D = StandardMaterial3D.new()
	trousers.albedo_color = Color("#1B1F27")
	var torso: MeshInstance3D = MeshInstance3D.new()
	var torso_mesh: CapsuleMesh = CapsuleMesh.new()
	torso_mesh.radius = 0.28
	torso_mesh.height = 0.85
	torso.mesh = torso_mesh
	torso.material_override = jacket
	torso.position.y = 1.12
	root.add_child(torso)
	# Limbs hang from pivots at the hips and shoulders so the gait can swing them.
	_left_leg = _limb(root, Vector3(-0.11, 0.86, 0.0), 0.1, 0.84, trousers)
	_right_leg = _limb(root, Vector3(0.11, 0.86, 0.0), 0.1, 0.84, trousers)
	_left_arm = _limb(root, Vector3(-0.33, 1.44, 0.0), 0.07, 0.66, jacket)
	_right_arm = _limb(root, Vector3(0.33, 1.44, 0.0), 0.07, 0.66, jacket)
	_torso = torso
	var head: MeshInstance3D = MeshInstance3D.new()
	var head_mesh: SphereMesh = SphereMesh.new()
	head_mesh.radius = 0.16
	head_mesh.height = 0.34
	head.mesh = head_mesh
	head.material_override = skin
	head.position.y = 1.72
	root.add_child(head)
	return root


func _limb(root: Node3D, pivot_pos: Vector3, radius: float, length: float, material: Material) -> Node3D:
	var pivot: Node3D = Node3D.new()
	pivot.position = pivot_pos
	root.add_child(pivot)
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	var mesh: CapsuleMesh = CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = length
	mesh_instance.mesh = mesh
	mesh_instance.material_override = material
	mesh_instance.position.y = -length / 2.0
	pivot.add_child(mesh_instance)
	return pivot


## Limb swing in radians for a gait phase and horizontal speed: walking swings about 0.5 rad,
## running a little more; standing still returns zero.
static func gait_swing(phase: float, speed: float) -> float:
	if speed < 0.2:
		return 0.0
	var amplitude: float = clampf(0.18 + speed * 0.1, 0.0, 0.8)
	return sin(phase) * amplitude


func _animate(delta: float, speed: float) -> void:
	_breath += delta * 1.6
	var swing: float = gait_swing(_bob, speed)
	var k: float = minf(1.0, 14.0 * delta)
	_left_leg.rotation.x = lerpf(_left_leg.rotation.x, swing, k)
	_right_leg.rotation.x = lerpf(_right_leg.rotation.x, -swing, k)
	_left_arm.rotation.x = lerpf(_left_arm.rotation.x, -swing * 0.8, k)
	_right_arm.rotation.x = lerpf(_right_arm.rotation.x, swing * 0.8, k)
	# Idle: a slow breath; moving: a slight forward lean.
	var lean: float = -clampf(speed * 0.025, 0.0, 0.15)
	_torso.rotation.x = lerpf(_torso.rotation.x, lean, k)
	_torso.scale = Vector3.ONE * (1.0 + (sin(_breath) * 0.012 if speed < 0.2 else 0.0))


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity, -1.2, 0.35)
		_apply_orbit()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_arm.spring_length = clampf(_arm.spring_length - 0.3, ZOOM_MIN, ZOOM_MAX)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_arm.spring_length = clampf(_arm.spring_length + 0.3, ZOOM_MIN, ZOOM_MAX)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _apply_orbit() -> void:
	_pivot.rotation = Vector3(_pitch, _yaw, 0.0)


## Converts 2D input into a camera-relative world direction (unit length or zero).
static func move_direction(input: Vector2, yaw: float) -> Vector3:
	if input.length_squared() < 0.0001:
		return Vector3.ZERO
	var dir: Vector3 = Vector3(input.x, 0.0, input.y).rotated(Vector3.UP, yaw)
	return dir.normalized()


func _physics_process(delta: float) -> void:
	var input: Vector2 = Vector2.ZERO
	if input_enabled:
		input = Vector2(
			float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
			float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var dir: Vector3 = move_direction(input, _yaw)
	var speed: float = RUN_SPEED if Input.is_physical_key_pressed(KEY_SHIFT) else WALK_SPEED
	var target: Vector3 = dir * speed
	var rate: float = ACCELERATION if dir != Vector3.ZERO else DECELERATION
	velocity.x = move_toward(velocity.x, target.x, rate * delta)
	velocity.z = move_toward(velocity.z, target.z, rate * delta)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	var flat: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if flat.length() > 0.2:
		_body.rotation.y = lerp_angle(_body.rotation.y, atan2(-flat.x, -flat.z), 10.0 * delta)
		_bob += delta * flat.length() * 2.4
		_body.position.y = absf(sin(_bob)) * 0.05
	else:
		_body.position.y = lerpf(_body.position.y, 0.0, 10.0 * delta)
	_animate(delta, flat.length())

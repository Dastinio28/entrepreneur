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
	var legs: MeshInstance3D = MeshInstance3D.new()
	var legs_mesh: CapsuleMesh = CapsuleMesh.new()
	legs_mesh.radius = 0.22
	legs_mesh.height = 0.85
	legs.mesh = legs_mesh
	legs.material_override = trousers
	legs.position.y = 0.45
	root.add_child(legs)
	var head: MeshInstance3D = MeshInstance3D.new()
	var head_mesh: SphereMesh = SphereMesh.new()
	head_mesh.radius = 0.16
	head_mesh.height = 0.34
	head.mesh = head_mesh
	head.material_override = skin
	head.position.y = 1.72
	root.add_child(head)
	return root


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

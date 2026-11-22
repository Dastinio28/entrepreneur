class_name OfficeBuilder
extends RefCounted
## The founder's home: an 8 m x 6 m studio (x in [-4, 4], z in [-3, 3]) built from the CC0 Kenney
## Furniture Kit at 2x scale, with the work corner (desk and computer against the back wall, -z)
## and a bed on the right. The street lies on the +z side; the door is the right-hand front piece.
## Everything is in the local space of `root` (the home node, placed and turned by the city).
## Facing: a model's front looks along +z at yaw 0; yaw 90 looks along +x, yaw 180 along -z,
## yaw 270 along -x. `build_shell(true)` builds only the closed exterior used for the neighbours.

const S: float = 2.0
const HALF_X: float = 4.0
const HALF_Z: float = 3.0
const WALL_HEIGHT: float = 2.58
const DESK_Y: float = 0.77
const FACADE: Color = Color("#2F4A6B")
const ROOF_Y: float = WALL_HEIGHT + 0.08
## Local x of the door opening in the front wall (the right-hand wall piece).
const DOOR_X: float = 3.0

var root: Node3D
## Trim colour of the window frames and door (varies per home).
var facade: Color = FACADE
## Centre of the desk screens (world space): where the interaction prompt and camera look.
var computer_position: Vector3 = Vector3(-1.8, 1.1, -2.7)
## Chair seat: where the founder sits while using the computer.
var seat_position: Vector3 = Vector3(-1.8, 0.2, -2.14)
var seat_yaw_deg: float = 180.0
var screen_material: StandardMaterial3D
## Meshes that glow when the computer is the focused interactable.
var computer_meshes: Array[MeshInstance3D] = []
## Where the founder lies down (mattress height) and the way the body faces (feet toward +z).
var bed_position: Vector3 = Vector3(2.6, 0.62, -1.6)
var bed_yaw_deg: float = 0.0
## Meshes that glow when the bed is the focused interactable.
var bed_meshes: Array[MeshInstance3D] = []
var lights: Array[Light3D] = []
## The flat roof (hidden while the founder is inside, see RoofFader).
var roof: MeshInstance3D


func _init(parent: Node3D) -> void:
	root = parent


## The full home: shell, furniture, bed, lights.
func build() -> void:
	build_shell(false)
	_sign()
	_work_corner()
	_bedroom()
	_shelving()
	_books()
	_lounge()
	_entry_and_corners()
	_whiteboard()
	_wall_art()
	_lighting()


## Floor, walls, coping and roof. `closed` (the neighbours' homes) shuts the door and makes the
## windows opaque glass that glows at night instead of showing an empty room.
func build_shell(closed: bool) -> void:
	_shell(closed)
	_coping()
	_roof()
	if closed:
		_closed_door()


static var _floor_cache: StandardMaterial3D


static func _floor_material() -> StandardMaterial3D:
	if _floor_cache == null:
		_floor_cache = StandardMaterial3D.new()
		_floor_cache.albedo_texture = ProceduralTextures.oak_planks(Color("#A8825B"))
		_floor_cache.uv1_scale = Vector3((2.0 * HALF_X + 0.4) / 2.0, (2.0 * HALF_Z + 0.4) / 2.0, 1.0)
		_floor_cache.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_floor_cache.roughness = 0.5
		_floor_cache.metallic_specular = 0.6
	return _floor_cache


func _put(path: String, x: float, z: float, yaw: float = 0.0, y: float = 0.0, opts: Dictionary = {}) -> Node3D:
	var merged: Dictionary = {"scale": S}
	merged.merge(opts, true)
	return AssetLibrary.place(root, path, Vector3(x, y, z), yaw, merged)


func _shell(closed: bool = false) -> void:
	# Floor: one collider, 2 m oak tiles on top.
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.name = "FloorCollider"
	var floor_shape: CollisionShape3D = CollisionShape3D.new()
	var floor_box: BoxShape3D = BoxShape3D.new()
	floor_box.size = Vector3(2.0 * HALF_X + 0.4, 0.4, 2.0 * HALF_Z + 0.4)
	floor_shape.shape = floor_box
	floor_body.add_child(floor_shape)
	floor_body.position = Vector3(0.0, -0.2, 0.0)
	root.add_child(floor_body)
	if not closed:
		var floor_mesh: MeshInstance3D = MeshInstance3D.new()
		floor_mesh.name = "Floor"
		var plane: PlaneMesh = PlaneMesh.new()
		plane.size = Vector2(2.0 * HALF_X + 0.4, 2.0 * HALF_Z + 0.4)
		floor_mesh.mesh = plane
		floor_mesh.material_override = _floor_material()
		floor_mesh.position = Vector3(0.0, 0.002, 0.0)
		root.add_child(floor_mesh)
	# Walls: finished faces lie on the room's boundary planes; thickness goes outside.
	var wall_opts: Dictionary = {"anchor": "front", "solid": true, "recolor": {"metalDark": facade}}
	var accent_wall: Dictionary = {"anchor": "front", "solid": true, "recolor": {"_defaultMat": Color("#3F4C60"), "metalDark": facade}}
	if closed:
		wall_opts["recolor"]["glass"] = WorldPalette.OPAQUE_GLASS
		accent_wall = wall_opts
	for ix: int in range(4):
		var x: float = -3.0 + 2.0 * ix
		_put("furniture/wall", x, -HALF_Z, 0.0, 0.0, accent_wall if ix < 2 else wall_opts)
		if ix == 3:
			# The doorway piece keeps a 1 m opening: only the two jambs are solid.
			var jamb: Array = [Vector3(0.5, WALL_HEIGHT, 0.18), Vector3(0.75, WALL_HEIGHT * 0.5, -0.09)]
			var other_jamb: Array = [Vector3(0.5, WALL_HEIGHT, 0.18), Vector3(-0.75, WALL_HEIGHT * 0.5, -0.09)]
			_put("furniture/wallDoorway", DOOR_X, HALF_Z, 180.0, 0.0, {"anchor": "front", "colliders": [jamb, other_jamb], "recolor": {"metalDark": facade}})
		else:
			_put("furniture/wallWindow", x, HALF_Z, 180.0, 0.0, wall_opts)
	_put("furniture/wall", -HALF_X, -2.0, 90.0, 0.0, wall_opts)
	_put("furniture/wallWindow", -HALF_X, 0.0, 90.0, 0.0, wall_opts)
	_put("furniture/wall", -HALF_X, 2.0, 90.0, 0.0, wall_opts)
	for iz: int in range(3):
		_put("furniture/wall", HALF_X, -2.0 + 2.0 * iz, 270.0, 0.0, wall_opts)
	# Corner posts close the gaps where wall thickness meets.
	var post_material: StandardMaterial3D = StandardMaterial3D.new()
	post_material.albedo_color = WorldPalette.PAINT
	post_material.roughness = 0.9
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var post: MeshInstance3D = MeshInstance3D.new()
			var mesh: BoxMesh = BoxMesh.new()
			mesh.size = Vector3(0.2, WALL_HEIGHT, 0.2)
			post.mesh = mesh
			post.material_override = post_material
			post.position = Vector3(sx * (HALF_X + 0.1), WALL_HEIGHT / 2.0, sz * (HALF_Z + 0.1))
			root.add_child(post)


## Name plate above the street windows: the studio's only bit of branding.
func _sign() -> void:
	var plate_material: StandardMaterial3D = StandardMaterial3D.new()
	plate_material.albedo_color = Color("#161B22")
	plate_material.roughness = 0.5
	_box_mesh(Vector3(3.4, 0.36, 0.06), Vector3(-1.0, 2.28, HALF_Z + 0.21), plate_material)
	var label: Label3D = Label3D.new()
	label.text = "ENTREPRENEUR"
	label.font_size = 96
	label.pixel_size = 0.0036
	label.modulate = Color("#E8EDF2")
	label.outline_size = 0
	label.shaded = false
	label.position = Vector3(-1.0, 2.28, HALF_Z + 0.25)
	root.add_child(label)


func _coping() -> void:
	# A slim charcoal cap along the top of every wall gives the open-roof box a finished edge.
	var cap_material: StandardMaterial3D = StandardMaterial3D.new()
	cap_material.albedo_color = Color("#2A2E35")
	cap_material.roughness = 0.6
	var y: float = WALL_HEIGHT + 0.04
	_box_mesh(Vector3(2.0 * HALF_X + 0.5, 0.08, 0.34), Vector3(0.0, y, HALF_Z + 0.09), cap_material)
	_box_mesh(Vector3(2.0 * HALF_X + 0.5, 0.08, 0.34), Vector3(0.0, y, -HALF_Z - 0.09), cap_material)
	_box_mesh(Vector3(0.34, 0.08, 2.0 * HALF_Z + 0.5), Vector3(HALF_X + 0.09, y, 0.0), cap_material)
	_box_mesh(Vector3(0.34, 0.08, 2.0 * HALF_Z + 0.5), Vector3(-HALF_X - 0.09, y, 0.0), cap_material)


## Flat roof slab resting on the coping; its own mesh so it can be hidden from inside.
func _roof() -> void:
	roof = _box_mesh(Vector3(2.0 * HALF_X + 0.6, 0.18, 2.0 * HALF_Z + 0.6), Vector3(0.0, ROOF_Y + 0.09, 0.0), CityMaterials.get_material("roof"))
	roof.name = "Roof"


## A shut door panel in the doorway of the neighbours' homes.
func _closed_door() -> void:
	var door: MeshInstance3D = _box_mesh(Vector3(0.98, 2.1, 0.06), Vector3(DOOR_X, 1.05, HALF_Z + 0.05), CityMaterials.flat(Color("#5A3E2B"), 0.6))
	door.name = "Door"
	AssetLibrary.add_box_collider(root, Vector3(1.0, 2.1, 0.12), Vector3(DOOR_X, 1.05, HALF_Z + 0.05))


func _work_corner() -> void:
	_put("furniture/desk", -1.8, -2.61, 0.0, 0.0, {"solid": true})
	_put("furniture/chairDesk", seat_position.x, seat_position.z + 0.08, 180.0, 0.0, {"recolor": {"carpet": Color("#2A2E35"), "metalMedium": Color("#8A9099")}})
	for dx: float in [-0.42, 0.42]:
		var screen: Node3D = _put("furniture/computerScreen", -1.8 + dx, -2.82, -dx * 36.0, DESK_Y)
		screen.set_meta("dynamic", true)
		_make_screen(screen)
	_put("furniture/computerKeyboard", -1.8, -2.4, 0.0, DESK_Y)
	_put("furniture/computerMouse", -1.2, -2.4, -8.0, DESK_Y)
	_put("furniture/lampSquareTable", -2.45, -2.85, 20.0, DESK_Y)
	_put("furniture/books", -1.1, -2.85, 12.0, DESK_Y)
	_put("furniture/plantSmall2", -2.5, -2.4, 0.0, DESK_Y)
	_put("furniture/rugRounded", -1.8, -1.75, 0.0, 0.0, {"recolor": {"carpet": Color("#6B7A90"), "carpetDarker": Color("#56647A")}})
	_put("furniture/trashcan", -2.95, -2.7, 0.0, 0.0, {"solid": true})


## The bed against the back wall on the right, a bedside table and its lamp.
func _bedroom() -> void:
	var bed: Node3D = _put("furniture/bedDouble", bed_position.x, -HALF_Z + 1.125, 0.0, 0.0, {"solid": true, "inset": 0.05, "recolor": {"carpet": Color("#3F4B5F"), "carpetWhite": Color("#ECE7DF")}})
	bed.name = "Bed"
	bed.set_meta("dynamic", true)
	bed_meshes = AssetLibrary.meshes_of(bed)
	_put("furniture/cabinetBedDrawerTable", 1.15, -2.75, 0.0, 0.0, {"solid": true})
	_put("furniture/lampRoundTable", 1.15, -2.78, 0.0, 0.53)
	_put("furniture/rugRectangle", bed_position.x, 0.05, 90.0, 0.0, {"recolor": {"carpet": Color("#D9CDBA"), "carpetDarker": Color("#B9A793")}})


func _make_screen(screen: Node3D) -> void:
	if screen_material == null:
		screen_material = StandardMaterial3D.new()
		var panel: ImageTexture = ProceduralTextures.dashboard_panel()
		screen_material.albedo_color = Color("#0B0F16")
		screen_material.roughness = 0.45
		screen_material.emission_enabled = true
		screen_material.emission = WorldPalette.ACCENT
		screen_material.emission_texture = panel
		screen_material.emission_energy_multiplier = 1.3
		# The kit's monitor quad samples a colour atlas; remap its UV range to 0..1 for our image.
		screen_material.uv1_scale = Vector3(1.0 / 14.9274, 1.0 / 9.1992, 1.0)
		screen_material.uv1_offset = Vector3(-0.26638 / 14.9274, 10.56257 / 9.1992, 0.0)
		screen_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	for mi: MeshInstance3D in AssetLibrary.meshes_of(screen):
		# Surface 1 of the kit's monitor is the display panel (a single quad).
		if mi.mesh != null and mi.mesh.get_surface_count() >= 2:
			mi.set_surface_override_material(1, screen_material)
			computer_meshes.append(mi)


func _shelving() -> void:
	var z: float = -2.72
	var open_recolor: Dictionary = {"wood": Color("#D3AB7A")}
	_put("furniture/bookcaseOpen", -0.4, z, 0.0, 0.0, {"solid": true, "recolor": open_recolor})
	_put("furniture/bookcaseOpen", 0.4, z, 0.0, 0.0, {"solid": true, "recolor": open_recolor})
	_put("furniture/books", 0.2, z, 0.0, 1.76)
	_put("furniture/plantSmall1", -0.55, z, 0.0, 1.76)


## Fills the shelves with rows of books (one MultiMesh, one draw call). Deterministic.
func _books() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 21
	var palette: Array[Color] = [Color("#C46A49"), Color("#4C8DFF"), Color("#E8A33D"), Color("#3F4B5F"), Color("#EDE8E0"), Color("#5E9E6B"), Color("#8E5A7C"), Color("#2A2E35")]
	var cases: Array = [
		[-0.8, 0.0, [0.26, 0.74, 1.22]], [0.0, 0.8, [0.26, 0.74, 1.22, 1.70]],
	]
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	for entry: Array in cases:
		for level: float in entry[2]:
			var cursor: float = float(entry[0]) + 0.07
			var limit: float = float(entry[1]) - 0.07
			if rng.randf() < 0.25:
				cursor += rng.randf_range(0.2, 0.5)
			while cursor < limit - 0.06:
				var w: float = rng.randf_range(0.035, 0.075)
				var h: float = rng.randf_range(0.2, 0.34)
				var d: float = rng.randf_range(0.17, 0.24)
				var tilt: float = 0.0
				if rng.randf() < 0.04:
					tilt = rng.randf_range(-0.35, -0.2)
				var basis: Basis = Basis(Vector3.BACK, tilt)
				var origin: Vector3 = Vector3(cursor + w * 0.5, level + h * 0.5, -2.72)
				transforms.append(Transform3D(basis.scaled(Vector3(w, h, d)), origin))
				colors.append(palette[rng.randi() % palette.size()])
				cursor += w + rng.randf_range(0.0, 0.012)
				if rng.randf() < 0.07:
					cursor += rng.randf_range(0.1, 0.3)
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3.ONE
	var multi: MultiMesh = MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = mesh
	multi.instance_count = transforms.size()
	for i: int in range(transforms.size()):
		multi.set_instance_transform(i, transforms[i])
		multi.set_instance_color(i, colors[i])
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.8
	mesh.material = material
	var books: MultiMeshInstance3D = MultiMeshInstance3D.new()
	books.name = "Books"
	books.multimesh = multi
	books.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(books)


## Sofa corner on the left (facing the room), armchair and a floor lamp by the bed.
func _lounge() -> void:
	_put("furniture/rugRectangle", -2.35, 1.05, 90.0, 0.0, {"recolor": {"carpet": Color("#9AA7B8"), "carpetDarker": Color("#7D8A9C")}})
	_put("furniture/loungeSofa", -3.55, 1.05, 90.0, 0.0, {"solid": true, "recolor": {"carpet": Color("#3F4B5F")}})
	_put("furniture/pillow", -3.5, 0.5, 78.0, 0.42, {"recolor": {"carpet": Color("#E8A33D")}})
	_put("furniture/pillowBlue", -3.5, 1.65, 102.0, 0.42, {"recolor": {"carpetBlue": Color("#C46A49")}})
	_put("furniture/tableCoffee", -2.3, 1.05, 90.0, 0.0, {"solid": true})
	_put("furniture/loungeChair", -0.9, 2.15, 210.0, 0.0, {"solid": true, "recolor": {"carpet": Color("#C46A49")}})
	_put("furniture/sideTable", -3.65, -0.45, 90.0, 0.0, {"solid": true})
	_put("furniture/lampRoundTable", -3.65, -0.45, 0.0, 0.76)
	_put("furniture/lampRoundFloor", 3.65, 0.35, 0.0, 0.0, {"solid": true})


func _entry_and_corners() -> void:
	_put("furniture/pottedPlant", -3.55, -2.45, 0.0, 0.0, {"solid": true})
	_put("furniture/pottedPlant", 1.2, 2.55, 0.0, 0.0, {"solid": true})
	_put("furniture/pottedPlant", -3.6, 2.55, 0.0, 0.0, {"solid": true})
	_put("furniture/coatRackStanding", 2.0, 2.6, 0.0, 0.0, {"solid": true})
	_put("furniture/cardboardBoxClosed", -3.45, -1.35, 20.0, 0.0, {"solid": true})
	_put("furniture/cardboardBoxClosed", -3.45, -1.35, 5.0, 0.56)


func _whiteboard() -> void:
	# A flat whiteboard on the left wall with a few sticky notes: pure geometry, no text.
	var board_material: StandardMaterial3D = StandardMaterial3D.new()
	board_material.albedo_color = Color("#F6F7F8")
	board_material.roughness = 0.35
	var frame_material: StandardMaterial3D = StandardMaterial3D.new()
	frame_material.albedo_color = WorldPalette.CHARCOAL
	frame_material.roughness = 0.5
	_box_mesh(Vector3(0.05, 1.3, 2.2), Vector3(-HALF_X + 0.03, 1.55, -1.7), frame_material)
	_box_mesh(Vector3(0.02, 1.2, 2.1), Vector3(-HALF_X + 0.06, 1.55, -1.7), board_material)
	var note_colors: Array[Color] = [Color("#FFD166"), Color("#7CC6FE"), Color("#F28B82"), Color("#8EE3B0"), Color("#FFD166"), Color("#7CC6FE")]
	for i: int in range(note_colors.size()):
		var note_material: StandardMaterial3D = StandardMaterial3D.new()
		note_material.albedo_color = note_colors[i]
		note_material.roughness = 0.8
		var col: int = i % 3
		var row: int = i / 3
		var note: MeshInstance3D = _box_mesh(Vector3(0.01, 0.22, 0.22), Vector3(-HALF_X + 0.08, 1.8 - row * 0.45, -2.25 + col * 0.55 + row * 0.12), note_material)
		note.rotation_degrees.x = (col - 1) * 4.0


func _box_mesh(size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	root.add_child(mi)
	return mi


## Three framed abstract prints above the sofa and one above the armchair (flat quads, our own art).
func _wall_art() -> void:
	var frame_material: StandardMaterial3D = StandardMaterial3D.new()
	frame_material.albedo_color = WorldPalette.CHARCOAL
	frame_material.roughness = 0.5
	var prints: Array = [
		[Vector3(HALF_X - 0.03, 1.75, -0.35), 270.0, Vector2(0.9, 0.68), 0], [Vector3(HALF_X - 0.03, 1.75, 0.75), 270.0, Vector2(0.62, 0.46), 1],
		[Vector3(-1.0, 1.85, -HALF_Z + 0.03), 0.0, Vector2(0.8, 0.6), 2],
	]
	for spec: Array in prints:
		var size: Vector2 = spec[2]
		var holder: Node3D = Node3D.new()
		holder.position = spec[0]
		holder.rotation_degrees.y = float(spec[1])
		var frame: MeshInstance3D = MeshInstance3D.new()
		var frame_mesh: BoxMesh = BoxMesh.new()
		frame_mesh.size = Vector3(size.x + 0.08, size.y + 0.08, 0.04)
		frame.mesh = frame_mesh
		frame.material_override = frame_material
		holder.add_child(frame)
		var picture: MeshInstance3D = MeshInstance3D.new()
		var quad: QuadMesh = QuadMesh.new()
		quad.size = size
		picture.mesh = quad
		var picture_material: StandardMaterial3D = StandardMaterial3D.new()
		picture_material.albedo_texture = ProceduralTextures.art_print(int(spec[3]))
		picture_material.roughness = 0.6
		picture.material_override = picture_material
		picture.position.z = 0.021
		holder.add_child(picture)
		root.add_child(holder)


func _lighting() -> void:
	_light(Vector3(-2.45, 1.25, -2.7), Color("#FFC98A"), 0.9, 3.2)
	_light(Vector3(3.65, 1.6, 0.35), Color("#FFC98A"), 1.0, 4.5)
	_light(Vector3(-3.65, 1.0, -0.45), Color("#FFC98A"), 0.6, 3.0)
	_light(Vector3(1.15, 0.95, -2.75), Color("#FFC98A"), 0.5, 2.6)
	_light(Vector3(-1.8, 1.2, -2.3), WorldPalette.ACCENT, 0.5, 2.4)
	# Soft fill so the room never goes muddy (stands in for bounced light).
	_light(Vector3(0.0, 2.3, 0.0), Color("#FFF1DC"), 0.5, 9.0)


func _light(pos: Vector3, color: Color, energy: float, light_range: float) -> void:
	var light: OmniLight3D = OmniLight3D.new()
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.shadow_enabled = false
	light.omni_attenuation = 1.4
	root.add_child(light)
	lights.append(light)

class_name Signage
extends RefCounted
## Readable signs for the landmarks and taxi stands: a dark plate (merged with its city cell), an
## accent strip in the district colour that glows at night, and the label as unshaded 3D text so it
## stays legible by day and night. Text nodes are culled beyond SIGN_RANGE.

const FONT_PATH: String = "res://assets/fonts/Inter-SemiBold.ttf"
const SIGN_RANGE: float = 140.0
const TEXT_COLOR: Color = Color("#F4F1EA")

static var _font: Font


static func font() -> Font:
	if _font == null and ResourceLoader.exists(FONT_PATH):
		_font = load(FONT_PATH) as Font
	return _font


## A wall or free-standing sign board centred at `center`, facing along `yaw_deg` (0 = +z).
## Returns the text node.
static func board(cells: CityCells, parent: Node3D, text: String, center: Vector3, yaw_deg: float, width: float, accent: Color, height: float = 1.1) -> Label3D:
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var forward: Vector3 = basis * Vector3.BACK
	cells.mesh(box_mesh(Vector3(width, height, 0.16)), Transform3D(basis, center), CityMaterials.get_material("sign_plate"), "near")
	var strip: Vector3 = center + Vector3(0.0, -height * 0.5 - 0.07, 0.0) + forward * 0.02
	cells.mesh(box_mesh(Vector3(width, 0.12, 0.17)), Transform3D(basis, strip), CityMaterials.emitter("accent_%s" % accent.to_html(false), accent, 0.35), "near")
	var label: Label3D = text_label(text, width * 0.88, height * 0.62)
	label.position = center + forward * 0.1
	label.rotation_degrees.y = yaw_deg
	parent.add_child(label)
	return label


## Unshaded 3D text sized to fit `max_width` x `max_height` metres.
static func text_label(text: String, max_width: float, max_height: float) -> Label3D:
	var label: Label3D = Label3D.new()
	label.name = "Sign_%s" % text.validate_node_name()
	label.text = text
	label.font_size = 96
	var loaded: Font = font()
	if loaded != null:
		label.font = loaded
	label.modulate = TEXT_COLOR
	label.outline_size = 0
	label.shaded = false
	label.double_sided = false
	label.no_depth_test = false
	label.visibility_range_end = SIGN_RANGE
	# Roughly 0.6 em per glyph: pick the pixel size that fits both the width and the height.
	var glyph_width: float = 96.0 * 0.6 * maxi(text.length(), 1)
	label.pixel_size = minf(max_width / glyph_width, max_height / 96.0)
	return label


## A post with a plate on top (taxi stands, park signs): returns the text node.
static func post_sign(cells: CityCells, parent: Node3D, text: String, base: Vector3, yaw_deg: float, plate_color: Color, text_color: Color) -> Label3D:
	cells.box(base + Vector3(0.0, 1.3, 0.0), Vector3(0.12, 2.6, 0.12), CityMaterials.get_material("metal"), "near", 0.0, true)
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var plate_center: Vector3 = base + Vector3(0.0, 2.75, 0.0)
	cells.mesh(box_mesh(Vector3(1.5, 0.6, 0.1)), Transform3D(basis, plate_center), CityMaterials.emitter("plate_%s" % plate_color.to_html(false), plate_color, 0.15), "near")
	var label: Label3D = text_label(text, 1.3, 0.4)
	label.modulate = text_color
	label.position = plate_center + basis * Vector3(0.0, 0.0, 0.07)
	label.rotation_degrees.y = yaw_deg
	parent.add_child(label)
	# The same text on the back face.
	var back: Label3D = text_label(text, 1.3, 0.4)
	back.modulate = text_color
	back.position = plate_center + basis * Vector3(0.0, 0.0, -0.07)
	back.rotation_degrees.y = yaw_deg + 180.0
	parent.add_child(back)
	return label


static func box_mesh(size: Vector3) -> BoxMesh:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	return mesh

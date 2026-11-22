class_name Minimap
extends Control
## The city map in the HUD corner (M toggles it): the six districts in their colours, the places
## and taxi stands, the other founders (coloured by relation tier) and our own arrow.

const MAP_WIDTH: float = 300.0
const MARGIN: float = 24.0

var layout: LayoutView
var player_pos: Vector2 = Vector2.ZERO
var player_yaw_deg: float = 0.0
## Other founders: [{x, z, tier}].
var others: Array[Dictionary] = []
var _font: Font


func _init(city: LayoutView = null) -> void:
	layout = city
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	custom_minimum_size = map_size()
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -MAP_WIDTH - MARGIN
	offset_right = -MARGIN
	offset_top = MARGIN
	offset_bottom = MARGIN + map_size().y


func map_size() -> Vector2:
	var b: Rect2 = layout.bounds() if layout != null else Rect2(0, 0, 600, 400)
	return Vector2(MAP_WIDTH, MAP_WIDTH * b.size.y / maxf(b.size.x, 1.0))


## World floor point (x, z) to a point on the map.
func to_map(x: float, z: float) -> Vector2:
	var b: Rect2 = layout.bounds() if layout != null else Rect2(0, 0, 600, 400)
	var s: Vector2 = map_size()
	return Vector2((x - b.position.x) / b.size.x * s.x, (z - b.position.y) / b.size.y * s.y)


func update_positions(pos: Vector3, yaw_deg: float, founders: Array[Dictionary]) -> void:
	player_pos = Vector2(pos.x, pos.z)
	player_yaw_deg = yaw_deg
	others = founders
	if visible:
		queue_redraw()


func _draw() -> void:
	var s: Vector2 = map_size()
	draw_rect(Rect2(Vector2.ZERO, s), Color(0.0863, 0.1059, 0.1333, 0.86))
	draw_rect(Rect2(Vector2.ZERO, s), Color("#2A313C"), false, 1.0)
	if layout == null:
		return
	for d: Variant in layout.districts():
		var dd: Dictionary = d
		var r: Dictionary = dd.get("rect", {})
		var a: Vector2 = to_map(float(r.get("minX", 0)), float(r.get("minZ", 0)))
		var b: Vector2 = to_map(float(r.get("maxX", 0)), float(r.get("maxZ", 0)))
		var color: Color = Color(str(dd.get("color", "#888888")))
		draw_rect(Rect2(a, b - a), Color(color, 0.28))
		draw_rect(Rect2(a, b - a), Color(color, 0.7), false, 1.0)
		draw_string(_font, a + Vector2(4, 13), str(dd.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, b.x - a.x - 6, 9, Color(1, 1, 1, 0.8))
	for p: Variant in layout.places():
		var pd: Dictionary = p
		draw_circle(to_map(float(pd.get("x", 0)), float(pd.get("z", 0))), 2.2, Color("#E8EDF2"))
	for t: Variant in layout.taxi_stands():
		var td: Dictionary = t
		var c: Vector2 = to_map(float(td.get("x", 0)), float(td.get("z", 0)))
		draw_rect(Rect2(c - Vector2(3, 3), Vector2(6, 6)), Color("#FFC857"))
	for o: Dictionary in others:
		draw_circle(to_map(float(o.get("x", 0.0)), float(o.get("z", 0.0))), 3.2, RelationTiers.color(str(o.get("tier", "neutral"))))
	var me: Vector2 = to_map(player_pos.x, player_pos.y)
	var dir: Vector2 = Vector2(sin(deg_to_rad(player_yaw_deg)), cos(deg_to_rad(player_yaw_deg)))
	var side: Vector2 = Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([me + dir * 7.0, me - dir * 4.0 + side * 4.5, me - dir * 4.0 - side * 4.5]), Color("#4C8DFF"))

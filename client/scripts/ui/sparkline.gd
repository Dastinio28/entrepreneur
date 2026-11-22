class_name Sparkline
extends Control
## Tiny trend line with a gradient fill under it, for KPI tiles. No axes, no labels.

var line_color: Color = UITheme.ACCENT
var _values: Array[float] = []


func _init(color: Color = UITheme.ACCENT) -> void:
	line_color = color
	custom_minimum_size = Vector2(0, 34)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_values(values: Array) -> void:
	_values.clear()
	for v: Variant in values:
		_values.append(float(v))
	queue_redraw()


## Points scaled into 0..1 on both axes (y = 1 is the top). One value gives a flat middle line.
static func normalize(values: Array[float]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if values.is_empty():
		return out
	var lo: float = values.min()
	var hi: float = values.max()
	var span: float = hi - lo
	for i: int in range(values.size()):
		var x: float = 0.0 if values.size() == 1 else float(i) / float(values.size() - 1)
		out.append(Vector2(x, 0.5 if span <= 0.0 else (values[i] - lo) / span))
	return out


func _draw() -> void:
	if _values.size() < 2:
		draw_line(Vector2(0, size.y - 2), Vector2(size.x, size.y - 2), Color(1, 1, 1, 0.10), 1.5)
		return
	var pad: float = 3.0
	var pts: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in normalize(_values):
		pts.append(Vector2(p.x * (size.x - 2.0 * pad) + pad, size.y - pad - p.y * (size.y - 2.0 * pad)))
	var fill: PackedVector2Array = pts.duplicate()
	fill.append(Vector2(pts[pts.size() - 1].x, size.y))
	fill.append(Vector2(pts[0].x, size.y))
	var colors: PackedColorArray = PackedColorArray()
	for i: int in range(pts.size()):
		colors.append(Color(line_color.r, line_color.g, line_color.b, 0.30 * (1.0 - (pts[i].y / size.y) * 0.6)))
	colors.append(Color(line_color.r, line_color.g, line_color.b, 0.0))
	colors.append(Color(line_color.r, line_color.g, line_color.b, 0.0))
	draw_polygon(fill, colors)
	draw_polyline(pts, line_color, 2.0, true)
	draw_circle(pts[pts.size() - 1], 3.0, line_color)

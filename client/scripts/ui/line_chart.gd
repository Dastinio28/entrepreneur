class_name LineChart
extends Control
## Small custom line chart (no addons): grid, nice axis ticks, gradient area, animated reveal and a
## hover read-out. Values are plain numbers (cents, counts); `formatter` turns one into text.

const PAD_LEFT_MIN: float = 36.0
const PAD_RIGHT: float = 14.0
const PAD_TOP: float = 14.0
const PAD_BOTTOM: float = 26.0

var line_color: Color = UITheme.ACCENT
var include_zero: bool = true
var empty_text: String = "No data yet"
var formatter: Callable = Callable()
## Reveal the line with a short animation when the chart appears (apps turn this off on live refreshes).
var animate_reveal: bool = true

var _values: Array[float] = []
var _labels: Array[String] = []
var _hover: int = -1
var _reveal: float = 1.0
var _range: Dictionary = {"min": 0.0, "max": 1.0, "step": 1.0}


func _init() -> void:
	custom_minimum_size = Vector2(240, 200)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP


## Replaces the data. `labels` (same length) name each point on the x axis and in the read-out.
func set_data(values: Array, labels: Array = [], animate: bool = true) -> void:
	_values.clear()
	for v: Variant in values:
		_values.append(float(v))
	_labels.clear()
	for l: Variant in labels:
		_labels.append(str(l))
	var lo: float = INF
	var hi: float = -INF
	for v: float in _values:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	if _values.is_empty():
		lo = 0.0
		hi = 1.0
	if include_zero:
		lo = minf(lo, 0.0)
		hi = maxf(hi, 0.0)
	_range = nice_range(lo, hi, 4)
	_hover = -1
	if animate and animate_reveal and is_inside_tree() and _values.size() > 1:
		_reveal = 0.0
		var tween: Tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_method(_set_reveal, 0.0, 1.0, 0.45)
	else:
		_reveal = 1.0
	queue_redraw()


func _ready() -> void:
	if animate_reveal and _values.size() > 1:
		_reveal = 0.0
		var tween: Tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_method(_set_reveal, 0.0, 1.0, 0.45)


func value_count() -> int:
	return _values.size()


func _set_reveal(v: float) -> void:
	_reveal = v
	queue_redraw()


## Round axis bounds: returns {min, max, step} with `max - min` divisible by `step`.
static func nice_range(lo: float, hi: float, ticks: int) -> Dictionary:
	if hi - lo < 1e-9:
		hi = lo + 1.0
	var raw: float = (hi - lo) / float(maxi(ticks, 1))
	var magnitude: float = pow(10.0, floor(log(raw) / log(10.0)))
	var norm: float = raw / magnitude
	var nice: float = 10.0
	for candidate: float in [1.0, 2.0, 2.5, 5.0, 10.0]:
		if norm <= candidate:
			nice = candidate
			break
	var step: float = nice * magnitude
	return {"min": floor(lo / step) * step, "max": ceil(hi / step) * step, "step": step}


func _format(v: float) -> String:
	if formatter.is_valid():
		return str(formatter.call(int(round(v))))
	return UIKit.count(int(round(v)))


func _font() -> Font:
	return get_theme_font("font", "Caption")


func _plot_rect() -> Rect2:
	var font: Font = _font()
	var widest: float = PAD_LEFT_MIN
	var lo: float = float(_range["min"])
	var hi: float = float(_range["max"])
	for v: float in [lo, hi]:
		widest = maxf(widest, font.get_string_size(_format(v), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14.0)
	return Rect2(widest, PAD_TOP, maxf(size.x - widest - PAD_RIGHT, 10.0), maxf(size.y - PAD_TOP - PAD_BOTTOM, 10.0))


func _point(i: int, plot: Rect2) -> Vector2:
	var n: int = _values.size()
	var x: float = plot.position.x + (plot.size.x * 0.5 if n == 1 else plot.size.x * float(i) / float(n - 1))
	var lo: float = float(_range["min"])
	var span: float = float(_range["max"]) - lo
	var y: float = plot.end.y - plot.size.y * (_values[i] - lo) / span
	return Vector2(x, y)


func _draw() -> void:
	var plot: Rect2 = _plot_rect()
	var font: Font = _font()
	var lo: float = float(_range["min"])
	var hi: float = float(_range["max"])
	var step: float = float(_range["step"])
	var value: float = lo
	while value <= hi + step * 0.001:
		var y: float = plot.end.y - plot.size.y * (value - lo) / (hi - lo)
		var zero_line: bool = absf(value) < 1e-9 and lo < 0.0
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), Color("#3A4453") if zero_line else UITheme.LINE, 1.0)
		var text: String = _format(value)
		var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(font, Vector2(plot.position.x - w - 8.0, y + 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.FAINT)
		value += step
	if _values.is_empty():
		var msg_w: float = font.get_string_size(empty_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string(font, Vector2(plot.position.x + (plot.size.x - msg_w) * 0.5, plot.position.y + plot.size.y * 0.5), empty_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UITheme.MUTED)
		return
	_draw_x_labels(plot, font)
	_draw_series(plot)
	_draw_hover(plot, font)


func _draw_x_labels(plot: Rect2, font: Font) -> void:
	if _labels.size() != _values.size():
		return
	var n: int = _values.size()
	var every: int = maxi(1, int(ceil(float(n) / 7.0)))
	for i: int in range(0, n, every):
		var text: String = _labels[i]
		var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var x: float = clampf(_point(i, plot).x - w * 0.5, 0.0, size.x - w)
		draw_string(font, Vector2(x, size.y - 6.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.FAINT)


func _draw_series(plot: Rect2) -> void:
	var n: int = _values.size()
	var points: PackedVector2Array = PackedVector2Array()
	var limit: float = _reveal * float(n - 1)
	for i: int in range(n):
		if float(i) <= limit or n == 1:
			points.append(_point(i, plot))
		else:
			var prev: Vector2 = _point(i - 1, plot)
			var next: Vector2 = _point(i, plot)
			points.append(prev.lerp(next, limit - float(i - 1)))
			break
	if points.size() >= 2:
		var area: PackedVector2Array = points.duplicate()
		area.append(Vector2(points[points.size() - 1].x, plot.end.y))
		area.append(Vector2(points[0].x, plot.end.y))
		var colors: PackedColorArray = PackedColorArray()
		for p: Vector2 in area:
			var t: float = clampf((p.y - plot.position.y) / plot.size.y, 0.0, 1.0)
			colors.append(Color(line_color.r, line_color.g, line_color.b, 0.28 * (1.0 - t)))
		draw_polygon(area, colors)
		draw_polyline(points, line_color, 2.5, true)
	var tip: Vector2 = points[points.size() - 1]
	draw_circle(tip, 6.0, Color(line_color.r, line_color.g, line_color.b, 0.25))
	draw_circle(tip, 3.5, line_color)


func _draw_hover(plot: Rect2, font: Font) -> void:
	if _hover < 0 or _hover >= _values.size():
		return
	var p: Vector2 = _point(_hover, plot)
	draw_line(Vector2(p.x, plot.position.y), Vector2(p.x, plot.end.y), Color(1, 1, 1, 0.18), 1.0)
	draw_circle(p, 5.0, UITheme.SURFACE)
	draw_circle(p, 3.5, line_color)
	var title: String = _labels[_hover] if _labels.size() == _values.size() else ""
	var body: String = _format(_values[_hover])
	var tw: float = maxf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x, font.get_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
	var box: Vector2 = Vector2(tw + 20.0, 46.0 if title != "" else 30.0)
	var origin: Vector2 = Vector2(clampf(p.x - box.x * 0.5, 0.0, size.x - box.x), maxf(p.y - box.y - 12.0, 0.0))
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = UITheme.SURFACE_RAISED
	style.border_color = Color("#3A4453")
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	draw_style_box(style, Rect2(origin, box))
	var y: float = origin.y + 17.0
	if title != "":
		draw_string(font, Vector2(origin.x + 10.0, y), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.MUTED)
		y += 20.0
	draw_string(font, Vector2(origin.x + 10.0, y), body, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UITheme.TEXT)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and not _values.is_empty():
		var plot: Rect2 = _plot_rect()
		var n: int = _values.size()
		var idx: int = 0 if n == 1 else clampi(int(round((event.position.x - plot.position.x) / plot.size.x * float(n - 1))), 0, n - 1)
		if idx != _hover:
			_hover = idx
			queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover != -1:
		_hover = -1
		queue_redraw()
	elif what == NOTIFICATION_RESIZED:
		queue_redraw()

class_name ServerStatusPill
extends PanelContainer
## Rounded pill with a spinner (working), a green dot (ready) or a red dot (failed) and a short text.

enum Kind { CHECKING, READY, FAILED }

var kind: Kind = Kind.CHECKING
var _dot: Control
var _label: Label
var _phase: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot = Control.new()
	_dot.custom_minimum_size = Vector2(16, 16)
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dot.draw.connect(_draw_dot)
	row.add_child(_dot)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 13)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_label)
	add_child(row)
	set_status(Kind.CHECKING, "Checking the server...")


func set_status(new_kind: Kind, text: String) -> void:
	kind = new_kind
	_label.text = text
	var color: Color = color_for(kind)
	_label.add_theme_color_override("font_color", color)
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(color.r, color.g, color.b, 0.12)
	box.border_color = Color(color.r, color.g, color.b, 0.35)
	box.set_border_width_all(1)
	box.set_corner_radius_all(14)
	box.content_margin_left = 12
	box.content_margin_right = 14
	box.content_margin_top = 5
	box.content_margin_bottom = 5
	add_theme_stylebox_override("panel", box)
	set_process(kind == Kind.CHECKING)
	_dot.queue_redraw()


static func color_for(k: Kind) -> Color:
	match k:
		Kind.READY: return UITheme.PROFIT
		Kind.FAILED: return UITheme.LOSS
	return UITheme.WARNING


func text() -> String:
	return _label.text


func _process(delta: float) -> void:
	_phase = fmod(_phase + delta * 5.0, TAU)
	_dot.queue_redraw()


func _draw_dot() -> void:
	var c: Vector2 = _dot.size * 0.5
	var color: Color = color_for(kind)
	if kind == Kind.CHECKING:
		_dot.draw_arc(c, 6.0, _phase, _phase + PI * 1.4, 18, color, 2.5, true)
	else:
		_dot.draw_circle(c, 9.0, Color(color.r, color.g, color.b, 0.22))
		_dot.draw_circle(c, 5.0, color)

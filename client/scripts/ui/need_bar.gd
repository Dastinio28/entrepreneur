class_name NeedBar
extends VBoxContainer
## One founder need in the HUD (Energy, Physical, Mental): caption, value and a slim bar that turns
## amber below 40 and red below 20 (FounderStatus). Shows "-" until the server sent the value.

const BAR_HEIGHT: float = 7.0
const TRACK: Color = Color(1, 1, 1, 0.10)

var caption: String = ""
var value: int = -1
var _caption_label: Label
var _value_label: Label
var _bar: ProgressBar
var _fill: StyleBoxFlat


func _init(caption_text: String = "") -> void:
	caption = caption_text
	add_theme_constant_override("separation", 3)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption_label = _text(caption, Color("#9AA4B2"))
	_caption_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_caption_label)
	_value_label = _text("-", Color("#E8EDF2"))
	row.add_child(_value_label)
	add_child(row)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.min_value = 0
	_bar.max_value = 100
	_bar.custom_minimum_size = Vector2(0, BAR_HEIGHT)
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var track: StyleBoxFlat = StyleBoxFlat.new()
	track.bg_color = TRACK
	track.set_corner_radius_all(4)
	_fill = StyleBoxFlat.new()
	_fill.set_corner_radius_all(4)
	_bar.add_theme_stylebox_override("background", track)
	_bar.add_theme_stylebox_override("fill", _fill)
	add_child(_bar)
	set_value(-1)


## 0..100, or -1 for "not known yet".
func set_value(v: int) -> void:
	value = v
	var known: bool = v >= 0
	_value_label.text = str(v) if known else "-"
	_bar.value = clampi(v, 0, 100) if known else 0
	_fill.bg_color = FounderStatus.bar_color(v) if known else TRACK
	_value_label.add_theme_color_override("font_color", FounderStatus.bar_color(v) if known and v < FounderStatus.AMBER_BELOW else Color("#E8EDF2"))


func fill_color() -> Color:
	return _fill.bg_color


static func _text(text: String, color: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

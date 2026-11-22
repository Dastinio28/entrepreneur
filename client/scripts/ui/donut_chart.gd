class_name DonutChart
extends Control
## Donut of labelled slices with a title and total in the hole. Slices are `{label, value, color}`;
## `legend()` builds the matching colour-dot rows.

const GAP: float = 0.03

var center_title: String = ""
var center_value: String = ""
var thickness: float = 18.0
var _slices: Array[Dictionary] = []


func _init() -> void:
	custom_minimum_size = Vector2(170, 170)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_slices(slices: Array) -> void:
	_slices.clear()
	for s: Variant in slices:
		if s is Dictionary and float((s as Dictionary).get("value", 0)) > 0.0:
			_slices.append(s as Dictionary)
	queue_redraw()


func slice_count() -> int:
	return _slices.size()


## Share of each value in the total (sums to 1; all zeros when there is nothing).
static func fractions(values: Array) -> Array[float]:
	var total: float = 0.0
	for v: Variant in values:
		total += maxf(float(v), 0.0)
	var out: Array[float] = []
	for v: Variant in values:
		out.append(0.0 if total <= 0.0 else maxf(float(v), 0.0) / total)
	return out


func _slice_values() -> Array:
	var values: Array = []
	for s: Dictionary in _slices:
		values.append(s.get("value", 0))
	return values


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.5 - thickness * 0.5 - 2.0
	draw_arc(center, radius, 0.0, TAU, 64, Color(1, 1, 1, 0.07), thickness, true)
	var fracs: Array[float] = fractions(_slice_values())
	var angle: float = -PI * 0.5
	for i: int in range(_slices.size()):
		var sweep: float = TAU * fracs[i]
		var gap: float = GAP if _slices.size() > 1 else 0.0
		if sweep > gap * 2.0:
			draw_arc(center, radius, angle + gap, angle + sweep - gap, maxi(6, int(sweep * 14.0)), _slices[i].get("color", UITheme.ACCENT), thickness, true)
		angle += sweep
	var font: Font = get_theme_default_font()
	if center_value != "":
		var w: float = font.get_string_size(center_value, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		draw_string(font, center + Vector2(-w * 0.5, 4.0), center_value, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, UITheme.TEXT)
	if center_title != "":
		var w2: float = font.get_string_size(center_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(font, center + Vector2(-w2 * 0.5, 22.0), center_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.MUTED)


## Rows "dot  label  value · share" for the slices; `value_text` (Callable float -> String) formats values.
func legend(value_text: Callable) -> VBoxContainer:
	var box: VBoxContainer = UIKit.vbox(UITheme.S8)
	var fracs: Array[float] = fractions(_slice_values())
	for i: int in range(_slices.size()):
		var row: HBoxContainer = UIKit.hbox(UITheme.S8)
		var dot: ColorRect = ColorRect.new()
		dot.color = _slices[i].get("color", UITheme.ACCENT)
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		var name_label: Label = UIKit.label(str(_slices[i].get("label", "")), "Muted")
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		row.add_child(UIKit.label("%s  ·  %d%%" % [str(value_text.call(float(_slices[i].get("value", 0)))), int(round(fracs[i] * 100.0))], "NumMuted"))
		box.add_child(row)
	return box

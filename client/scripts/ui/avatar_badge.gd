class_name AvatarBadge
extends Control
## Round avatar with the initial of a name, coloured from the name so each person keeps their hue.

const HUES: Array[Color] = [Color("#4C8DFF"), Color("#7C5CFF"), Color("#3DDC97"), Color("#FF8A5C"), Color("#FFB547"), Color("#2EC4D6"), Color("#E879A8")]

var initial: String = "?"
var tint: Color = HUES[0]
var diameter: float = 36.0


func _init(person_name: String = "", size_px: float = 36.0) -> void:
	diameter = size_px
	custom_minimum_size = Vector2(size_px, size_px)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_person(person_name)


func set_person(person_name: String) -> void:
	initial = initial_of(person_name)
	tint = color_for(person_name)
	tooltip_text = person_name
	queue_redraw()


static func initial_of(person_name: String) -> String:
	var trimmed: String = person_name.strip_edges()
	return trimmed.substr(0, 1).to_upper() if trimmed != "" else "?"


static func color_for(person_name: String) -> Color:
	return HUES[absi(person_name.strip_edges().to_lower().hash()) % HUES.size()]


func _draw() -> void:
	var c: Vector2 = Vector2(diameter, diameter) * 0.5
	draw_circle(c, diameter * 0.5, Color(tint.r, tint.g, tint.b, 0.20))
	draw_arc(c, diameter * 0.5 - 1.0, 0.0, TAU, 32, Color(tint.r, tint.g, tint.b, 0.65), 1.5, true)
	var font: Font = get_theme_default_font()
	var fs: int = int(diameter * 0.42)
	var w: float = font.get_string_size(initial, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(c.x - w * 0.5, c.y + fs * 0.36), initial, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tint.lightened(0.25))

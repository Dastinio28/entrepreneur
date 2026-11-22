class_name RelationBar
extends Control
## Relation meter from -100 (enemy) to +100 (ally): a centre tick, green to the right, red to the left.

var score: int = 0


func _init(value: int = 0) -> void:
	custom_minimum_size = Vector2(110, 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_score(value)


func set_score(value: int) -> void:
	score = clamp_score(value)
	queue_redraw()


static func clamp_score(value: int) -> int:
	return clampi(value, -100, 100)


## Fill extent as -1..1 (negative = towards the red side).
static func fill_fraction(value: int) -> float:
	return clamp_score(value) / 100.0


func _draw() -> void:
	var h: float = size.y
	var track: StyleBoxFlat = StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.08)
	track.set_corner_radius_all(int(h * 0.5))
	draw_style_box(track, Rect2(Vector2.ZERO, size))
	var mid: float = size.x * 0.5
	var f: float = fill_fraction(score)
	if f != 0.0:
		var fill: StyleBoxFlat = StyleBoxFlat.new()
		fill.bg_color = UITheme.PROFIT if f > 0.0 else UITheme.LOSS
		fill.set_corner_radius_all(int(h * 0.5))
		var w: float = absf(f) * mid
		draw_style_box(fill, Rect2(mid if f > 0.0 else mid - w, 0.0, maxf(w, h), h))
	draw_line(Vector2(mid, -1.0), Vector2(mid, h + 1.0), Color(1, 1, 1, 0.45), 1.5)

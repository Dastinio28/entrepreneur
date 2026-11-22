class_name DayNightIcon
extends Control
## The HUD clock badge: a drawn sun (day) or crescent moon (night, 22:00-06:00) inside a thin arc
## that fills as the game day goes by (`progress` 0..1, -1 hides it).

const SUN: Color = Color("#FFC857")
const MOON: Color = Color("#C9D6FF")

var night: bool = false:
	set(value):
		if value != night:
			night = value
			queue_redraw()

var progress: float = -1.0:
	set(value):
		if not is_equal_approx(value, progress):
			progress = value
			queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(32, 32)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Share of the game day (0..1) for an hour of the day, or -1 when the hour is unknown.
static func progress_for(hour: float) -> float:
	if hour < 0.0:
		return -1.0
	return clampf(fposmod(hour, 24.0) / 24.0, 0.0, 1.0)


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.5
	var tint: Color = MOON if night else SUN
	if progress >= 0.0:
		draw_arc(c, r - 1.5, 0.0, TAU, 40, Color(1, 1, 1, 0.12), 2.0, true)
		if progress > 0.002:
			draw_arc(c, r - 1.5, -PI * 0.5, -PI * 0.5 + TAU * progress, 40, tint, 2.5, true)
	var ir: float = r * 0.62
	if night:
		draw_circle(c, ir * 0.72, MOON)
		draw_circle(c + Vector2(ir * 0.38, -ir * 0.3), ir * 0.62, Color("#161B22"))
		return
	draw_circle(c, ir * 0.42, SUN)
	for i: int in range(8):
		var dir: Vector2 = Vector2.RIGHT.rotated(TAU * i / 8.0)
		draw_line(c + dir * ir * 0.62, c + dir * ir * 0.95, SUN, 1.8, true)

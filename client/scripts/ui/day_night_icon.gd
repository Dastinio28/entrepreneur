class_name DayNightIcon
extends Control
## A small drawn sun (day) or crescent moon (night, 22:00-06:00) next to the HUD clock.

const SUN: Color = Color("#FFC857")
const MOON: Color = Color("#C9D6FF")

var night: bool = false:
	set(value):
		if value != night:
			night = value
			queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(20, 20)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.5
	if night:
		draw_circle(c, r * 0.72, MOON)
		draw_circle(c + Vector2(r * 0.38, -r * 0.3), r * 0.62, Color("#161B22"))
		return
	draw_circle(c, r * 0.42, SUN)
	for i: int in range(8):
		var dir: Vector2 = Vector2.RIGHT.rotated(TAU * i / 8.0)
		draw_line(c + dir * r * 0.62, c + dir * r * 0.95, SUN, 2.0, true)

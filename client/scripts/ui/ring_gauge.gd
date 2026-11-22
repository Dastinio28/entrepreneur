class_name RingGauge
extends Control
## Circular progress ring with an icon in the middle and the value under it (WHOOP / Apple Health
## style). The colour slides green -> amber -> red as the value drops, the arc tweens to a new value
## and the ring pulses while the value is under `PULSE_BELOW`. -1 means "not known yet".

const TRACK: Color = Color(1, 1, 1, 0.09)
const GOOD: Color = Color("#3DDC97")
const AMBER: Color = Color("#FFB547")
const RED: Color = Color("#FF5C5C")
const PULSE_BELOW: int = 25
const TWEEN_SECONDS: float = 0.5

var caption: String = ""
var icon_name: String = ""
var value: int = -1
var ring_size: float = 64.0
var thickness: float = 7.0

var _shown: float = 0.0
var _phase: float = 0.0
var _tween: Tween


func _init(icon: String = "", caption_text: String = "", diameter: float = 64.0) -> void:
	icon_name = icon
	caption = caption_text
	tooltip_text = caption_text
	ring_size = diameter
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(diameter + 8.0, diameter + 26.0)
	set_process(false)


## `v` 0..100, or -1 for unknown. Out-of-range numbers are clamped.
static func clamp_value(v: int) -> int:
	return -1 if v < 0 else mini(v, 100)


## Ring colour for a value: green from 60, amber around 35, red from 15 down, blended in between.
static func color_for(v: int) -> Color:
	if v < 0:
		return TRACK
	if v >= 60:
		return GOOD
	if v >= 35:
		return AMBER.lerp(GOOD, (v - 35) / 25.0)
	if v >= 15:
		return RED.lerp(AMBER, (v - 15) / 20.0)
	return RED


static func is_critical(v: int) -> bool:
	return v >= 0 and v < PULSE_BELOW


func set_value(v: int) -> void:
	value = clamp_value(v)
	if _tween != null and _tween.is_valid():
		_tween.kill()
	var target: float = maxf(value, 0.0)
	if is_inside_tree() and absf(target - _shown) > 0.5:
		_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_method(_set_shown, _shown, target, TWEEN_SECONDS)
	else:
		_set_shown(target)
	set_process(is_critical(value) and is_inside_tree())
	queue_redraw()


func fill_color() -> Color:
	return color_for(value)


func shown_value() -> float:
	return _shown


func _set_shown(v: float) -> void:
	_shown = v
	queue_redraw()


func _process(delta: float) -> void:
	_phase = fmod(_phase + delta * 3.2, TAU)
	queue_redraw()


func _draw() -> void:
	var center: Vector2 = Vector2(size.x * 0.5, ring_size * 0.5 + 4.0)
	var radius: float = ring_size * 0.5 - thickness * 0.5 - 1.0
	var color: Color = color_for(value)
	if is_critical(value):
		var glow: float = 0.5 + 0.5 * sin(_phase)
		draw_arc(center, radius + 2.0, 0.0, TAU, 48, Color(color.r, color.g, color.b, 0.10 + 0.22 * glow), thickness + 4.0 + 3.0 * glow, true)
	draw_arc(center, radius, 0.0, TAU, 48, TRACK, thickness, true)
	if value >= 0 and _shown > 0.3:
		var sweep: float = TAU * clampf(_shown / 100.0, 0.0, 1.0)
		var start: float = -PI * 0.5
		draw_arc(center, radius, start, start + sweep, maxi(8, int(sweep * 12.0)), color, thickness, true)
		draw_circle(center + Vector2.from_angle(start) * radius, thickness * 0.5, color)
		draw_circle(center + Vector2.from_angle(start + sweep) * radius, thickness * 0.5, color)
	var icon: Texture2D = UIIcons.get_icon(icon_name)
	if icon != null:
		var s: float = ring_size * 0.36
		draw_texture_rect(icon, Rect2(center - Vector2(s, s) * 0.5, Vector2(s, s)), false, color if value >= 0 else Color(1, 1, 1, 0.35))
	var font: Font = get_theme_default_font()
	var text: String = str(value) if value >= 0 else "-"
	var fs: int = 15
	var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var text_color: Color = Color("#E8EDF2") if (value >= PULSE_BELOW or value < 0) else color
	draw_string(font, Vector2(center.x - w * 0.5, ring_size + 18.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, text_color)

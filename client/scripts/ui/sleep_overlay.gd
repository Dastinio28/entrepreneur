class_name SleepOverlay
extends Control
## The night in bed (round 4 §3.7): the screen fades to dark over the time-lapse view of the
## bedroom, a large clock runs (one game hour every 12.5 s), the energy bar refills from the
## server's view, and any key wakes the founder (or 07:00 does). Also the 2-second taxi fade.

signal wake_requested

const FADE_SECONDS: float = 0.8
const NIGHT_ALPHA: float = 0.72

var sleeping: bool = false
var _dark: ColorRect
var _box: VBoxContainer
var _clock: Label
var _energy: NeedBar
var _hint: Label
var _tween: Tween


func _init() -> void:
	theme = UITheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark = ColorRect.new()
	_dark.color = Color(0.01, 0.015, 0.035, 0.0)
	_dark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dark)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_box = UIKit.vbox(UITheme.S12)
	_box.custom_minimum_size.x = 360
	_box.alignment = BoxContainer.ALIGNMENT_CENTER
	var title: Label = UIKit.label("Sleeping", "Title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(title)
	_clock = UIKit.label("", "Title")
	_clock.add_theme_font_size_override("font_size", 44)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(_clock)
	_energy = NeedBar.new("Energy")
	_box.add_child(_energy)
	_hint = UIKit.label("Press any key to get up. You wake at 07:00. Asleep, you do not work.", "Muted", true)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(_hint)
	_box.modulate.a = 0.0
	center.add_child(_box)
	visible = false


func begin_sleep() -> void:
	sleeping = true
	visible = true
	_fade_to(NIGHT_ALPHA, 1.0)


func end_sleep() -> void:
	sleeping = false
	_fade_to(0.0, 0.0, true)


## Clock text ("Day 13 · 03:20") and energy (-1 unknown) while asleep.
func update_status(clock_text: String, energy: int) -> void:
	_clock.text = clock_text
	_energy.set_value(energy)


func clock_text() -> String:
	return _clock.text


## Full black fade for a taxi ride: `fade_out(true)` before, `fade_out(false)` after.
func fade_out(dark: bool) -> void:
	if dark:
		visible = true
		_box.modulate.a = 0.0
		_fade_to(1.0, 0.0)
	else:
		_fade_to(0.0, 0.0, true)


func _fade_to(alpha: float, box_alpha: float, hide_after: bool = false) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if not is_inside_tree():
		_dark.color.a = alpha
		_box.modulate.a = box_alpha
		visible = not hide_after
		return
	_tween = create_tween().set_parallel(true)
	_tween.tween_property(_dark, "color:a", alpha, FADE_SECONDS)
	_tween.tween_property(_box, "modulate:a", box_alpha, FADE_SECONDS)
	if hide_after:
		_tween.chain().tween_callback(func() -> void: visible = false)


func _unhandled_input(event: InputEvent) -> void:
	if not sleeping:
		return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		wake_requested.emit()

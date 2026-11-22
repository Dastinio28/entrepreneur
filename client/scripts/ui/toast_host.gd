class_name ToastHost
extends Control
## Bottom-right notification stack: toasts slide in (200 ms ease-out), wait, then fade away.

const MAX_TOASTS: int = 4
const WIDTH: float = 380.0

var _stack: VBoxContainer


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack = VBoxContainer.new()
	_stack.add_theme_constant_override("separation", UITheme.S8)
	_stack.alignment = BoxContainer.ALIGNMENT_END
	_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stack.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_stack.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_stack.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_stack.offset_left = -WIDTH - UITheme.S24
	_stack.offset_right = -UITheme.S24
	_stack.offset_bottom = -UITheme.S24
	add_child(_stack)


func toast_count() -> int:
	return _stack.get_child_count()


## Shows a message; `tone` is "good", "bad", "warn" or "info".
func show_toast(text: String, tone: String = "info") -> void:
	while _stack.get_child_count() >= MAX_TOASTS:
		var oldest: Node = _stack.get_child(0)
		_stack.remove_child(oldest)
		oldest.queue_free()
	var toast: PanelContainer = PanelContainer.new()
	toast.theme_type_variation = "Toast"
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	var icons: Dictionary = {"good": "circle-check", "bad": "circle-x", "warn": "alert-triangle", "info": "info-circle"}
	var stripe: StyleBoxFlat = (toast.get_theme_stylebox("panel", "Toast") as StyleBoxFlat).duplicate() as StyleBoxFlat
	stripe.border_color = UITheme.tone_color(tone)
	stripe.border_width_left = 5
	stripe.shadow_color = Color(0, 0, 0, 0.35)
	stripe.shadow_size = 8
	toast.add_theme_stylebox_override("panel", stripe)
	var icon: PanelContainer = UIKit.icon_chip(icons.get(tone, "info-circle"), tone, 34)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var label: Label = UIKit.label(text, "Subheading", true)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	toast.add_child(row)
	toast.modulate.a = 0.0
	_stack.add_child(toast)
	var lifetime: float = 6.0 if tone == "bad" else 3.5
	var tween: Tween = toast.create_tween()
	tween.tween_property(toast, "modulate:a", 1.0, UITheme.MOTION_BASE).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_interval(lifetime)
	tween.tween_property(toast, "modulate:a", 0.0, UITheme.MOTION_SLOW).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(toast.queue_free)

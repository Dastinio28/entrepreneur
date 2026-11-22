class_name SettingsMenu
extends Control
## Esc menu over the 3D world: resume, mouse sensitivity, volume, fullscreen, quit.

signal resumed

var settings: GameSettings
var _sensitivity: HSlider
var _volume: HSlider
var _fullscreen: Button


func setup(s: GameSettings) -> void:
	settings = s
	theme = UITheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade: PanelContainer = PanelContainer.new()
	shade.theme_type_variation = "Overlay"
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = "Modal"
	panel.custom_minimum_size = Vector2(520, 0)
	center.add_child(panel)
	var box: VBoxContainer = UIKit.vbox(UITheme.S16)
	panel.add_child(box)
	box.add_child(UIKit.label("Paused", "Title"))
	box.add_child(UIKit.label("The season keeps running on the server while this menu is open.", "Muted", true))
	_sensitivity = _slider(GameSettings.SENSITIVITY_MIN, GameSettings.SENSITIVITY_MAX, 0.0001, s.mouse_sensitivity)
	box.add_child(_field("Mouse sensitivity", _sensitivity))
	_volume = _slider(0.0, 1.0, 0.05, s.master_volume)
	box.add_child(_field("Master volume", _volume))
	_fullscreen = UIKit.chip("Fullscreen", s.fullscreen)
	_fullscreen.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(_field("Display", _fullscreen))
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	row.add_child(UIKit.button("Resume", "PrimaryButton", "", close))
	row.add_child(UIKit.button("Quit to desktop", "DangerButton", "power", _quit))
	box.add_child(row)
	_sensitivity.value_changed.connect(_on_sensitivity)
	_volume.value_changed.connect(_on_volume)
	_fullscreen.toggled.connect(_on_fullscreen)
	UIKit.fade_in(self, UITheme.MOTION_BASE)


func open() -> void:
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	hide()
	resumed.emit()


func _on_sensitivity(v: float) -> void:
	settings.mouse_sensitivity = v
	_commit()


func _on_volume(v: float) -> void:
	settings.master_volume = v
	_commit()


func _on_fullscreen(on: bool) -> void:
	settings.fullscreen = on
	_commit()


func _quit() -> void:
	get_tree().quit()


func _commit() -> void:
	settings.apply()
	settings.save_to()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func _slider(lo: float, hi: float, step: float, value: float) -> HSlider:
	var s: HSlider = HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(220, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return s


func _field(caption: String, control: Control) -> HBoxContainer:
	var row: HBoxContainer = UIKit.hbox(UITheme.S16)
	var l: Label = UIKit.label(caption, "Subheading")
	l.custom_minimum_size.x = 170
	row.add_child(l)
	row.add_child(control)
	return row

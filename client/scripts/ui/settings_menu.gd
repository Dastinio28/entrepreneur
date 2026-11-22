class_name SettingsMenu
extends Control
## Esc menu over the 3D world: resume, mouse sensitivity, volume, fullscreen, quit.

signal resumed

const SHADE: Color = Color(0.06, 0.08, 0.11, 0.72)
const PANEL: Color = Color("#171E2A")
const TEXT: Color = Color("#E8EDF2")
const MUTED: Color = Color("#9AA4B2")

var settings: GameSettings
var _sensitivity: HSlider
var _volume: HSlider
var _fullscreen: CheckButton


func setup(s: GameSettings) -> void:
	settings = s
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade: ColorRect = ColorRect.new()
	shade.color = SHADE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_corner_radius_all(14)
	style.set_content_margin_all(32)
	panel.add_theme_stylebox_override("panel", style)
	panel.custom_minimum_size = Vector2(460, 0)
	center.add_child(panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)
	box.add_child(_label("Paused", 28, TEXT))
	box.add_child(_label("The season keeps running on the server while this menu is open.", 14, MUTED))
	_sensitivity = _slider(GameSettings.SENSITIVITY_MIN, GameSettings.SENSITIVITY_MAX, 0.0001, s.mouse_sensitivity)
	box.add_child(_field("Mouse sensitivity", _sensitivity))
	_volume = _slider(0.0, 1.0, 0.05, s.master_volume)
	box.add_child(_field("Master volume", _volume))
	_fullscreen = CheckButton.new()
	_fullscreen.text = "Fullscreen"
	_fullscreen.button_pressed = s.fullscreen
	_fullscreen.add_theme_color_override("font_color", TEXT)
	box.add_child(_fullscreen)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var resume: Button = Button.new()
	resume.text = "Resume"
	resume.custom_minimum_size = Vector2(140, 40)
	resume.pressed.connect(close)
	row.add_child(resume)
	var quit: Button = Button.new()
	quit.text = "Quit to desktop"
	quit.custom_minimum_size = Vector2(160, 40)
	quit.pressed.connect(_quit)
	row.add_child(quit)
	box.add_child(row)
	_sensitivity.value_changed.connect(_on_sensitivity)
	_volume.value_changed.connect(_on_volume)
	_fullscreen.toggled.connect(_on_fullscreen)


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


func _label(text: String, size_px: int, color: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	return l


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
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var l: Label = _label(caption, 16, TEXT)
	l.custom_minimum_size.x = 170
	row.add_child(l)
	row.add_child(control)
	return row

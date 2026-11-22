class_name SettingsMenu
extends Control
## Esc menu over the 3D world: resume, mouse sensitivity, the four volume sliders (Master, SFX,
## Ambience, UI), the founder's look, fullscreen and quit. Every change is applied live and
## written to user://settings.cfg.

signal resumed
## Emitted when the founder look changes; the world applies it to the player rig.
signal appearance_changed(variant: String)

## [caption, GameSettings property]
const VOLUMES: Array = [
	["Master volume", "master_volume"],
	["Sound effects", "sfx_volume"],
	["Ambience", "ambience_volume"],
	["Interface sounds", "ui_volume"],
]

var settings: GameSettings
## Where changes are saved; tests point it at a scratch file.
var save_path: String = GameSettings.PATH
var sliders: Dictionary = {} # GameSettings property -> HSlider
var appearance_chips: Dictionary = {} # variant -> Button
var _sensitivity: HSlider
var _panel: PanelContainer
var _fullscreen: Button
var _value_labels: Dictionary = {} # GameSettings property -> Label


func setup(s: GameSettings) -> void:
	settings = s
	theme = UITheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UIKit.blur_backdrop(Color(0.03, 0.04, 0.06, 0.62)))
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.theme_type_variation = "Modal"
	panel.custom_minimum_size = Vector2(620, 0)
	center.add_child(panel)
	_panel = panel
	var box: VBoxContainer = UIKit.vbox(UITheme.S12)
	panel.add_child(box)
	var head: HBoxContainer = UIKit.hbox(UITheme.S12)
	head.add_child(UIKit.icon_chip("clock", "info", 48))
	var titles: VBoxContainer = UIKit.vbox(2)
	titles.add_child(UIKit.label("Paused", "Title"))
	titles.add_child(UIKit.label("The season keeps running on the server while this menu is open.", "Muted", true))
	head.add_child(titles)
	box.add_child(head)
	_sensitivity = _slider(GameSettings.SENSITIVITY_MIN, GameSettings.SENSITIVITY_MAX, 0.0001, s.mouse_sensitivity)
	var sensitivity_row: HBoxContainer = UIKit.hbox(UITheme.S12)
	sensitivity_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sensitivity_row.add_child(_sensitivity)
	var gutter: Control = Control.new() # lines the slider up with the volume rows below
	gutter.custom_minimum_size.x = 44
	sensitivity_row.add_child(gutter)
	box.add_child(_field("Mouse sensitivity", sensitivity_row))
	_sensitivity.value_changed.connect(_on_sensitivity)
	box.add_child(UIKit.label("Sound", "Subheading"))
	for entry: Array in VOLUMES:
		_add_volume_row(box, str(entry[0]), str(entry[1]))
	box.add_child(UIKit.label("Founder", "Subheading"))
	box.add_child(_appearance_picker())
	_fullscreen = UIKit.chip("Fullscreen", s.fullscreen)
	_fullscreen.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(_field("Display", _fullscreen))
	_fullscreen.toggled.connect(_on_fullscreen)
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	row.add_child(UIKit.button("Resume", "PrimaryButton", "", close))
	row.add_child(UIKit.button("Quit to desktop", "DangerButton", "power", _quit))
	box.add_child(row)
	UIKit.fade_in(self, UITheme.MOTION_BASE)


func open() -> void:
	show()
	if _panel != null:
		UIKit.pop_in(_panel, UITheme.MOTION_BASE)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	hide()
	resumed.emit()


func _add_volume_row(box: VBoxContainer, caption: String, property: String) -> void:
	var slider: HSlider = _slider(0.0, 1.0, 0.05, float(settings.get(property)))
	var value_label: Label = UIKit.label(_percent(slider.value), "Num")
	value_label.custom_minimum_size.x = 44
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var holder: HBoxContainer = UIKit.hbox(UITheme.S12)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.add_child(slider)
	holder.add_child(value_label)
	box.add_child(_field(caption, holder))
	sliders[property] = slider
	_value_labels[property] = value_label
	slider.value_changed.connect(_on_volume.bind(property))


func _appearance_picker() -> Control:
	var flow: HFlowContainer = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", UITheme.S8)
	flow.add_theme_constant_override("v_separation", UITheme.S8)
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var group: ButtonGroup = ButtonGroup.new()
	for variant: String in CharacterRig.VARIANTS:
		var chip: Button = UIKit.chip(str(CharacterRig.VARIANTS[variant]), variant == settings.appearance)
		chip.button_group = group
		chip.toggled.connect(_on_appearance.bind(variant))
		flow.add_child(chip)
		appearance_chips[variant] = chip
	return _field("Look", flow)


static func _percent(v: float) -> String:
	return "%d%%" % int(round(v * 100.0))


func _on_sensitivity(v: float) -> void:
	settings.mouse_sensitivity = v
	_commit()


func _on_volume(v: float, property: String) -> void:
	settings.set(property, v)
	(_value_labels[property] as Label).text = _percent(v)
	_commit()


func _on_appearance(on: bool, variant: String) -> void:
	if not on or variant == settings.appearance:
		return
	settings.appearance = variant
	_commit()
	appearance_changed.emit(variant)


func _on_fullscreen(on: bool) -> void:
	settings.fullscreen = on
	_commit()


func _quit() -> void:
	get_tree().quit()


func _commit() -> void:
	settings.apply()
	settings.save_to(save_path)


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
	var l: Label = UIKit.label(caption, "Caption")
	l.custom_minimum_size.x = 130
	row.add_child(l)
	row.add_child(control)
	return row

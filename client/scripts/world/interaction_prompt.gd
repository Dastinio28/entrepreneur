class_name InteractionPrompt
extends Control
## Floating "E - Use computer" hint that follows the focused object on screen. Palette from
## the GDD (surface #161B22, line #2A313C, accent #4C8DFF).

const SURFACE: Color = Color(0.0863, 0.1059, 0.1333, 0.93)
const LINE: Color = Color("#2A313C")
const TEXT: Color = Color("#E8EDF2")
const ACCENT: Color = Color("#4C8DFF")
const FADE_TIME: float = 0.18
const SCREEN_MARGIN: float = 28.0

var _panel: PanelContainer
var _key_label: Label
var _text_label: Label
var _tween: Tween
var _shown: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_stylebox_override("panel", _box(SURFACE, LINE, 1, 14, 10, 16))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(row)
	var keycap: PanelContainer = PanelContainer.new()
	keycap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	keycap.add_theme_stylebox_override("panel", _box(Color(ACCENT, 0.18), ACCENT, 1, 8, 2, 11))
	_key_label = Label.new()
	_key_label.add_theme_font_size_override("font_size", 20)
	_key_label.add_theme_color_override("font_color", TEXT)
	keycap.add_child(_key_label)
	row.add_child(keycap)
	_text_label = Label.new()
	_text_label.add_theme_font_size_override("font_size", 20)
	_text_label.add_theme_color_override("font_color", TEXT)
	_text_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_text_label)
	add_child(_panel)
	_panel.modulate.a = 0.0
	_panel.hide()


## Text shown for a target, e.g. "E — Use computer".
static func prompt_text(key_label: String, action: String) -> String:
	return "%s — %s" % [key_label, action]


## Clamps a screen point so a panel of `panel_size` stays fully inside `viewport_size`.
static func clamp_to_screen(point: Vector2, panel_size: Vector2, viewport_size: Vector2) -> Vector2:
	var half: Vector2 = panel_size * 0.5
	return Vector2(
		clampf(point.x, half.x + SCREEN_MARGIN, viewport_size.x - half.x - SCREEN_MARGIN),
		clampf(point.y, panel_size.y + SCREEN_MARGIN, viewport_size.y - SCREEN_MARGIN))


func show_for(target: Interactable) -> void:
	_key_label.text = target.key_label
	_text_label.text = target.prompt_text
	_fade(true)


func hide_prompt() -> void:
	_fade(false)


## Moves the hint above `world_point` as seen by `camera` (call every frame while shown).
func track(camera: Camera3D, world_point: Vector3) -> void:
	if not _shown or camera == null:
		return
	if camera.is_position_behind(world_point):
		_panel.modulate.a = 0.0
		return
	var screen_point: Vector2 = camera.unproject_position(world_point)
	var panel_size: Vector2 = _panel.get_combined_minimum_size()
	_panel.size = panel_size
	var anchor: Vector2 = clamp_to_screen(screen_point - Vector2(0.0, 18.0), panel_size, get_viewport_rect().size)
	_panel.position = anchor - Vector2(panel_size.x * 0.5, panel_size.y)
	if _tween == null or not _tween.is_running():
		_panel.modulate.a = 1.0


func _fade(visible_now: bool) -> void:
	if visible_now == _shown:
		return
	_shown = visible_now
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if visible_now:
		_panel.show()
	_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_panel, "modulate:a", 1.0 if visible_now else 0.0, FADE_TIME)
	if not visible_now:
		_tween.tween_callback(_panel.hide)


static func _box(fill: Color, border: Color, border_width: int, radius: int, pad_v: int, pad_h: int) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.content_margin_top = pad_v
	box.content_margin_bottom = pad_v
	box.content_margin_left = pad_h
	box.content_margin_right = pad_h
	return box

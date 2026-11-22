class_name WorldHud
extends Control
## Light heads-up display over the 3D world: a status pill (game day and company cash from
## the live server state) and a control hint that fades out after a few seconds.

const SURFACE: Color = Color(0.0863, 0.1059, 0.1333, 0.82)
const LINE: Color = Color("#2A313C")
const TEXT: Color = Color("#E8EDF2")
const MUTED: Color = Color("#9AA4B2")
const HINT: String = "WASD move   ·   Shift run   ·   Click then mouse to look   ·   Wheel zoom   ·   Esc menu"
const HINT_SECONDS: float = 9.0

var _status: Label
var _hint_panel: PanelContainer


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var pill: PanelContainer = _pill()
	pill.position = Vector2(24.0, 20.0)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 16)
	_status.add_theme_color_override("font_color", TEXT)
	pill.add_child(_status)
	add_child(pill)
	show_offline()
	_hint_panel = _pill()
	var hint: Label = Label.new()
	hint.text = HINT
	hint.add_theme_font_size_override("font_size", 15)
	hint.add_theme_color_override("font_color", MUTED)
	_hint_panel.add_child(hint)
	# Bottom-centre placement through containers, so it adapts to any window size.
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_bottom", 28)
	var column: VBoxContainer = VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(_hint_panel)
	margin.add_child(column)
	add_child(margin)
	var fade: Tween = create_tween()
	fade.tween_interval(HINT_SECONDS)
	fade.tween_property(_hint_panel, "modulate:a", 0.0, 1.2)


func show_offline() -> void:
	_status.text = "Not connected"


## Status text for the pill: "Day 12 · €10,000.00" (cash of the participant's company).
static func status_text(day: int, cash_cents: int, has_company: bool) -> String:
	var cash: String = MoneyFormat.format_cents(cash_cents) if has_company else "no company yet"
	return "Day %d   ·   %s" % [day, cash]


func show_state(state: Dictionary) -> void:
	var company: Variant = state.get("company")
	var has_company: bool = company is Dictionary
	var cash: int = int(company.get("balance", {}).get("cashCents", 0)) if has_company else 0
	_status.text = status_text(int(state.get("day", 0)), cash, has_company)


func _pill() -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = SURFACE
	box.border_color = LINE
	box.set_border_width_all(1)
	box.set_corner_radius_all(18)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", box)
	return panel

class_name WorldHud
extends Control
## Heads-up display over the 3D city (round 4 §3.7): a status card with the game clock
## ("Day 12 · 07:45" and a sun or moon), the company cash, the three founder bars (Energy,
## Physical, Mental; amber below 40, red below 20) and the activity the server derived; a banner
## with the district name when the founder walks into one; and a control hint that fades out.

const SURFACE: Color = Color(0.0863, 0.1059, 0.1333, 0.82)
const LINE: Color = Color("#2A313C")
const TEXT: Color = Color("#E8EDF2")
const MUTED: Color = Color("#9AA4B2")
const HINT: String = "WASD move  ·  Shift run  ·  E use  ·  Tab social  ·  Enter chat  ·  1-6 emotes  ·  M map  ·  Esc menu"
const HINT_SECONDS: float = 9.0
const BANNER_SECONDS: float = 3.0
const CARD_WIDTH: float = 270.0

var _clock_label: Label
var _sun: DayNightIcon
var _status: Label
var _activity: Label
var _productivity: Label
var _bars: Dictionary = {} # need key -> RingGauge
var _chip: PanelContainer
var _hint_panel: PanelContainer
var _banner: PanelContainer
var _banner_title: Label
var _banner_text: Label
var _banner_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_build_card())
	_build_hint()
	_build_banner()
	show_offline()


func _build_card() -> PanelContainer:
	var card: PanelContainer = _pill(18)
	card.position = Vector2(24.0, 20.0)
	card.custom_minimum_size.x = CARD_WIDTH
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sun = DayNightIcon.new()
	top.add_child(_sun)
	_clock_label = _label("Day - · --:--", 17, TEXT)
	_clock_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clock_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_clock_label)
	_productivity = _label("", 12, TEXT)
	_chip = PanelContainer.new()
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var chip_box: StyleBoxFlat = StyleBoxFlat.new()
	chip_box.bg_color = Color(0.298, 0.553, 1.0, 0.16)
	chip_box.border_color = Color(0.298, 0.553, 1.0, 0.4)
	chip_box.set_border_width_all(1)
	chip_box.set_corner_radius_all(10)
	chip_box.content_margin_left = 8
	chip_box.content_margin_right = 8
	chip_box.content_margin_top = 2
	chip_box.content_margin_bottom = 2
	_chip.add_theme_stylebox_override("panel", chip_box)
	_chip.add_child(_productivity)
	_chip.visible = false
	top.add_child(_chip)
	col.add_child(top)
	var rings: HBoxContainer = HBoxContainer.new()
	rings.alignment = BoxContainer.ALIGNMENT_CENTER
	rings.add_theme_constant_override("separation", 14)
	rings.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for entry: Array in [["energy", "bolt", "Energy"], ["physical", "heart", "Physical health"], ["mental", "bulb", "Mental health"]]:
		var ring: RingGauge = RingGauge.new(str(entry[1]), str(entry[2]), 62.0)
		_bars[str(entry[0])] = ring
		rings.add_child(ring)
	col.add_child(rings)
	var cash_row: HBoxContainer = HBoxContainer.new()
	cash_row.add_theme_constant_override("separation", 8)
	cash_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cash_row.add_child(UIIcons.rect("coins", 18, Color("#3DDC97")))
	_status = _label("", 15, TEXT)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cash_row.add_child(_status)
	col.add_child(cash_row)
	_activity = _label("", 13, Color("#6BA0FF"))
	col.add_child(_activity)
	card.add_child(col)
	return card


func _build_hint() -> void:
	_hint_panel = _pill(18)
	_hint_panel.add_child(_label(HINT, 15, MUTED))
	# Bottom-centre placement through containers, so it adapts to any window size.
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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


func _build_banner() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_top", 26)
	var column: VBoxContainer = VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner = _pill(16)
	_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var inner: VBoxContainer = VBoxContainer.new()
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_title = _label("", 24, TEXT)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(_banner_title)
	_banner_text = _label("", 14, MUTED)
	_banner_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(_banner_text)
	_banner.add_child(inner)
	_banner.modulate.a = 0.0
	column.add_child(_banner)
	margin.add_child(column)
	add_child(margin)


func show_offline() -> void:
	_status.text = "Not connected"


## Status text: "Day 12   ·   €10,000.00" (kept for the round 1 pill and its tests).
static func status_text(day: int, cash_cents: int, has_company: bool) -> String:
	var cash: String = MoneyFormat.format_cents(cash_cents) if has_company else "no company yet"
	return "Day %d   ·   %s" % [day, cash]


## The cash line of the card: "Cash €10,000.00", or the personal cash before a company exists.
static func cash_text(state: Dictionary) -> String:
	var company: Variant = state.get("company")
	if company is Dictionary:
		return "Company cash  %s" % MoneyFormat.format_cents(int((company as Dictionary).get("balance", {}).get("cashCents", 0)))
	var me: Variant = state.get("me")
	if me is Dictionary and (me as Dictionary).has("personalCashCents"):
		return "Personal cash  %s" % MoneyFormat.format_cents(int((me as Dictionary)["personalCashCents"]))
	return "No company yet"


func show_state(state: Dictionary) -> void:
	_status.text = cash_text(state)
	for key: String in _bars:
		(_bars[key] as RingGauge).set_value(FounderStatus.need(state, key))
	var founder: Dictionary = FounderStatus.founder(state)
	var burnout: String = FounderStatus.burnout_text(state)
	_activity.text = burnout if burnout != "" else (FounderStatus.activity_label(str(founder.get("activity", ""))) if not founder.is_empty() else "")
	_productivity.text = FounderStatus.productivity_text(state)
	_chip.visible = _productivity.text != ""
	if not founder.is_empty() and _clock_label.text.begins_with("Day -"):
		_clock_label.text = "Day %d" % int(state.get("day", 0))


## The clock line, refreshed by the world a few times a second from ApiClient.clock.
func set_clock(text: String, is_night: bool, hour: float = -1.0) -> void:
	if text != "":
		_clock_label.text = text
	_sun.night = is_night
	_sun.progress = DayNightIcon.progress_for(hour)


## "Downtown" banner with the district description, shown for a few seconds.
func show_district(title: String, description: String = "") -> void:
	if title == "":
		return
	_banner_title.text = title
	_banner_text.text = description
	_banner_text.visible = description != ""
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	if not is_inside_tree():
		_banner.modulate.a = 1.0
		return
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.35)
	_banner_tween.tween_interval(BANNER_SECONDS)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.8)


func clock_text() -> String:
	return _clock_label.text


func activity_text() -> String:
	return _activity.text


func bar(key: String) -> RingGauge:
	return _bars.get(key)


func banner_text() -> String:
	return _banner_title.text


func _label(text: String, size_px: int, color: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _pill(radius: int) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = SURFACE
	box.border_color = Color(1, 1, 1, 0.10)
	box.shadow_color = Color(0, 0, 0, 0.30)
	box.shadow_size = 10
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", box)
	return panel

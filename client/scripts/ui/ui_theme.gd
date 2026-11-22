class_name UITheme
extends RefCounted
## Entrepreneur OS design tokens and the Theme that applies them (GDD palette, Inter, 4/8/12/16/24
## spacing, 150-250 ms ease-out motion). `build()` is the single source of truth; the committed
## resource `res://themes/entrepreneur_os.tres` is generated from it by `theme_export.gd`.

const THEME_PATH: String = "res://themes/entrepreneur_os.tres"
const FONT_DIR: String = "res://assets/fonts/"

# Palette (GDD section visual identity) plus derived steps.
const BG: Color = Color("#0E1116")
const SURFACE: Color = Color("#161B22")
const SURFACE_RAISED: Color = Color("#1C232D")
const SURFACE_HOVER: Color = Color("#222B37")
const LINE: Color = Color("#2A313C")
const TEXT: Color = Color("#E8EDF2")
const MUTED: Color = Color("#9AA4B2")
const FAINT: Color = Color("#6B7686")
const ACCENT: Color = Color("#4C8DFF")
const ACCENT_HOVER: Color = Color("#6BA0FF")
const ACCENT_SOFT: Color = Color(0.298, 0.553, 1.0, 0.16)
const PROFIT: Color = Color("#3DDC97")
const LOSS: Color = Color("#FF5C5C")
const WARNING: Color = Color("#FFB547")

# Spacing scale.
const S4: int = 4
const S8: int = 8
const S12: int = 12
const S16: int = 16
const S24: int = 24

# Motion.
const MOTION_FAST: float = 0.15
const MOTION_BASE: float = 0.2
const MOTION_SLOW: float = 0.25

const RADIUS: int = 10
const RADIUS_SMALL: int = 8

static var _cached: Theme = null


## The committed theme resource, or a freshly built one when the resource is missing.
static func load_theme() -> Theme:
	if _cached == null:
		if ResourceLoader.exists(THEME_PATH):
			_cached = load(THEME_PATH) as Theme
		if _cached == null:
			_cached = build()
	return _cached


## Colour for a tone name: "good", "bad", "warn", "info" (accent) or anything else (text).
static func tone_color(tone: String) -> Color:
	match tone:
		"good": return PROFIT
		"bad": return LOSS
		"warn": return WARNING
		"info": return ACCENT
		"muted": return MUTED
	return TEXT


static func build() -> Theme:
	var t: Theme = Theme.new()
	var regular: Font = _font("Inter-Regular.ttf", false)
	t.default_font = regular
	t.default_font_size = 15
	t.set_font("font", "Label", regular)
	t.set_font_size("font_size", "Label", 15)
	t.set_color("font_color", "Label", TEXT)
	_labels(t)
	_buttons(t)
	_inputs(t)
	_panels(t)
	_scroll_and_misc(t)
	return t


static func _font(file: String, tabular: bool) -> Font:
	var base: Font = load(FONT_DIR + file) as Font
	if not tabular:
		return base
	var v: FontVariation = FontVariation.new()
	v.base_font = base
	v.opentype_features = {"tnum": 1, "cv11": 1}
	return v


static func _variation(t: Theme, name: String, base: String) -> void:
	t.set_type_variation(name, base)


static func _label_variant(t: Theme, name: String, file: String, size: int, color: Color, tabular: bool = false) -> void:
	_variation(t, name, "Label")
	t.set_font("font", name, _font(file, tabular))
	t.set_font_size("font_size", name, size)
	t.set_color("font_color", name, color)


static func _labels(t: Theme) -> void:
	_label_variant(t, "Title", "Inter-SemiBold.ttf", 28, TEXT)
	_label_variant(t, "Heading", "Inter-SemiBold.ttf", 18, TEXT)
	_label_variant(t, "Subheading", "Inter-Medium.ttf", 15, TEXT)
	_label_variant(t, "Caption", "Inter-Medium.ttf", 12, MUTED)
	_label_variant(t, "Muted", "Inter-Regular.ttf", 14, MUTED)
	_label_variant(t, "Faint", "Inter-Regular.ttf", 13, FAINT)
	_label_variant(t, "Num", "Inter-Medium.ttf", 15, TEXT, true)
	_label_variant(t, "NumMuted", "Inter-Regular.ttf", 14, MUTED, true)
	_label_variant(t, "KpiValue", "Inter-SemiBold.ttf", 30, TEXT, true)
	_label_variant(t, "TopbarValue", "Inter-SemiBold.ttf", 17, TEXT, true)
	_label_variant(t, "Wordmark", "Inter-Bold.ttf", 15, TEXT)
	_label_variant(t, "DockLabel", "Inter-Medium.ttf", 12, MUTED)
	_label_variant(t, "PillLabel", "Inter-SemiBold.ttf", 12, TEXT)


static func _box(bg: Color, radius: int = RADIUS, border: Color = Color(0, 0, 0, 0), border_w: int = 0, margin_h: int = 0, margin_v: int = 0) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	if border_w > 0:
		s.border_color = border
		s.set_border_width_all(border_w)
	s.content_margin_left = margin_h
	s.content_margin_right = margin_h
	s.content_margin_top = margin_v
	s.content_margin_bottom = margin_v
	s.anti_aliasing = true
	return s


static func _outline(radius: int = RADIUS_SMALL) -> StyleBoxFlat:
	var s: StyleBoxFlat = _box(Color(0, 0, 0, 0), radius, ACCENT, 2)
	s.draw_center = false
	return s


static func _button_set(t: Theme, type_name: String, normal: StyleBox, hover: StyleBox, pressed: StyleBox, disabled: StyleBox, font_color: Color, hover_color: Color, disabled_color: Color) -> void:
	t.set_stylebox("normal", type_name, normal)
	t.set_stylebox("hover", type_name, hover)
	t.set_stylebox("pressed", type_name, pressed)
	t.set_stylebox("hover_pressed", type_name, pressed)
	t.set_stylebox("disabled", type_name, disabled)
	t.set_stylebox("focus", type_name, _outline())
	t.set_color("font_color", type_name, font_color)
	t.set_color("font_hover_color", type_name, hover_color)
	t.set_color("font_pressed_color", type_name, hover_color)
	t.set_color("font_hover_pressed_color", type_name, hover_color)
	t.set_color("font_focus_color", type_name, font_color)
	t.set_color("font_disabled_color", type_name, disabled_color)
	t.set_color("icon_normal_color", type_name, font_color)
	t.set_color("icon_hover_color", type_name, hover_color)
	t.set_color("icon_pressed_color", type_name, hover_color)
	t.set_color("icon_hover_pressed_color", type_name, hover_color)
	t.set_color("icon_focus_color", type_name, font_color)
	t.set_color("icon_disabled_color", type_name, disabled_color)


static func _buttons(t: Theme) -> void:
	var semi: Font = _font("Inter-SemiBold.ttf", false)
	var medium: Font = _font("Inter-Medium.ttf", false)
	t.set_font("font", "Button", semi)
	t.set_font_size("font_size", "Button", 14)
	t.set_constant("h_separation", "Button", S8)
	t.set_constant("icon_max_width", "Button", 20)
	var empty: StyleBoxEmpty = StyleBoxEmpty.new()
	# Default (secondary) button.
	_button_set(t, "Button",
		_box(SURFACE_RAISED, RADIUS_SMALL, LINE, 1, S16, 9),
		_box(SURFACE_HOVER, RADIUS_SMALL, Color("#3A4453"), 1, S16, 9),
		_box(LINE, RADIUS_SMALL, Color("#3A4453"), 1, S16, 9),
		_box(SURFACE, RADIUS_SMALL, LINE, 1, S16, 9),
		TEXT, Color.WHITE, FAINT)
	# Primary action.
	_variation(t, "PrimaryButton", "Button")
	_button_set(t, "PrimaryButton",
		_box(ACCENT, RADIUS_SMALL, ACCENT, 1, S16, 9),
		_box(ACCENT_HOVER, RADIUS_SMALL, ACCENT_HOVER, 1, S16, 9),
		_box(Color("#3A74D6"), RADIUS_SMALL, Color("#3A74D6"), 1, S16, 9),
		_box(Color("#243247"), RADIUS_SMALL, Color("#243247"), 1, S16, 9),
		Color("#06101F"), Color("#06101F"), FAINT)
	# Destructive action.
	_variation(t, "DangerButton", "Button")
	_button_set(t, "DangerButton",
		_box(Color(1, 0.36, 0.36, 0.10), RADIUS_SMALL, Color(1, 0.36, 0.36, 0.45), 1, S16, 9),
		_box(Color(1, 0.36, 0.36, 0.22), RADIUS_SMALL, LOSS, 1, S16, 9),
		_box(Color(1, 0.36, 0.36, 0.34), RADIUS_SMALL, LOSS, 1, S16, 9),
		_box(SURFACE, RADIUS_SMALL, LINE, 1, S16, 9),
		LOSS, Color("#FF8080"), FAINT)
	# Quiet, borderless button.
	_variation(t, "GhostButton", "Button")
	_button_set(t, "GhostButton", empty, _box(SURFACE_HOVER, RADIUS_SMALL, Color(0, 0, 0, 0), 0, S12, 8),
		_box(LINE, RADIUS_SMALL, Color(0, 0, 0, 0), 0, S12, 8), empty, MUTED, TEXT, FAINT)
	t.set_stylebox("normal", "GhostButton", _box(Color(0, 0, 0, 0), RADIUS_SMALL, Color(0, 0, 0, 0), 0, S12, 8))
	# Dock entry: icon above a small label, selected state through toggle_mode.
	_variation(t, "DockButton", "Button")
	t.set_font("font", "DockButton", medium)
	t.set_font_size("font_size", "DockButton", 12)
	t.set_constant("h_separation", "DockButton", 0)
	t.set_constant("icon_max_width", "DockButton", 24)
	_button_set(t, "DockButton",
		_box(Color(0, 0, 0, 0), RADIUS, Color(0, 0, 0, 0), 0, S4, 10),
		_box(SURFACE_HOVER, RADIUS, Color(0, 0, 0, 0), 0, S4, 10),
		_box(ACCENT_SOFT, RADIUS, Color(0, 0, 0, 0), 0, S4, 10),
		_box(Color(0, 0, 0, 0), RADIUS, Color(0, 0, 0, 0), 0, S4, 10),
		MUTED, TEXT, FAINT)
	t.set_color("font_pressed_color", "DockButton", ACCENT_HOVER)
	t.set_color("font_hover_pressed_color", "DockButton", ACCENT_HOVER)
	t.set_color("icon_pressed_color", "DockButton", ACCENT_HOVER)
	t.set_color("icon_hover_pressed_color", "DockButton", ACCENT_HOVER)
	# Toggle chip (segment pickers).
	_variation(t, "ChipButton", "Button")
	t.set_font("font", "ChipButton", medium)
	t.set_font_size("font_size", "ChipButton", 13)
	_button_set(t, "ChipButton",
		_box(SURFACE_RAISED, 999, LINE, 1, S12, 6),
		_box(SURFACE_HOVER, 999, Color("#3A4453"), 1, S12, 6),
		_box(ACCENT_SOFT, 999, ACCENT, 1, S12, 6),
		_box(SURFACE, 999, LINE, 1, S12, 6),
		MUTED, TEXT, FAINT)
	t.set_color("font_pressed_color", "ChipButton", ACCENT_HOVER)
	t.set_color("font_hover_pressed_color", "ChipButton", ACCENT_HOVER)
	t.set_color("icon_pressed_color", "ChipButton", ACCENT_HOVER)


static func _inputs(t: Theme) -> void:
	var field: StyleBoxFlat = _box(BG, RADIUS_SMALL, LINE, 1, S12, 8)
	var field_focus: StyleBoxFlat = _box(BG, RADIUS_SMALL, ACCENT, 1, S12, 8)
	var field_ro: StyleBoxFlat = _box(SURFACE, RADIUS_SMALL, LINE, 1, S12, 8)
	t.set_font("font", "LineEdit", _font("Inter-Medium.ttf", true))
	t.set_font_size("font_size", "LineEdit", 15)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field_focus)
	t.set_stylebox("read_only", "LineEdit", field_ro)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", FAINT)
	t.set_color("font_uneditable_color", "LineEdit", MUTED)
	t.set_color("caret_color", "LineEdit", ACCENT_HOVER)
	t.set_color("selection_color", "LineEdit", Color(0.298, 0.553, 1.0, 0.35))
	t.set_constant("minimum_character_width", "LineEdit", 4)
	t.set_font("font", "SpinBox", _font("Inter-Medium.ttf", true))
	t.set_constant("buttons_width", "SpinBox", 18)
	t.set_font("font", "CheckBox", _font("Inter-Medium.ttf", false))
	t.set_font_size("font_size", "CheckBox", 14)
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_color("font_pressed_color", "CheckBox", TEXT)
	t.set_stylebox("focus", "CheckBox", _outline())
	t.set_color("font_color", "CheckButton", TEXT)
	# Sliders (settings menu).
	var track: StyleBoxFlat = _box(LINE, 4)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill: StyleBoxFlat = _box(ACCENT, 4)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	# Progress bars (quality, motivation, loan repayment).
	t.set_stylebox("background", "ProgressBar", _box(LINE, 4))
	t.set_stylebox("fill", "ProgressBar", _box(ACCENT, 4))
	t.set_constant("outline_size", "ProgressBar", 0)
	for tone: String in ["Good", "Warn", "Bad"]:
		var name: String = "Bar" + tone
		_variation(t, name, "ProgressBar")
		var c: Color = PROFIT if tone == "Good" else (WARNING if tone == "Warn" else LOSS)
		t.set_stylebox("fill", name, _box(c, 4))
		t.set_stylebox("background", name, _box(LINE, 4))


static func _panels(t: Theme) -> void:
	var card: StyleBoxFlat = _box(SURFACE, 14, LINE, 1, S16, S16)
	card.shadow_color = Color(0, 0, 0, 0.28)
	card.shadow_size = 10
	card.shadow_offset = Vector2(0, 3)
	_panel(t, "Card", card)
	_panel(t, "Inset", _box(BG, RADIUS, LINE, 1, S12, S12))
	_panel(t, "Topbar", _bordered(SURFACE, "bottom"))
	_panel(t, "Dock", _bordered(SURFACE, "right"))
	_panel(t, "Toast", _box(SURFACE_RAISED, RADIUS, Color("#3A4453"), 1, S16, S12))
	_panel(t, "TableHead", _box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, S12, 8))
	_panel(t, "TableRow", _bordered(Color(0, 0, 0, 0), "bottom", S12, 10))
	_panel(t, "TableRowMe", _bordered(ACCENT_SOFT, "bottom", S12, 10))
	_panel(t, "Pill", _box(SURFACE_RAISED, 999, LINE, 1, S8, 3))
	_panel(t, "PillGood", _box(Color(0.239, 0.863, 0.592, 0.14), 999, Color(0.239, 0.863, 0.592, 0.4), 1, S8, 3))
	_panel(t, "PillBad", _box(Color(1, 0.36, 0.36, 0.14), 999, Color(1, 0.36, 0.36, 0.4), 1, S8, 3))
	_panel(t, "PillWarn", _box(Color(1, 0.71, 0.28, 0.14), 999, Color(1, 0.71, 0.28, 0.4), 1, S8, 3))
	_panel(t, "PillInfo", _box(ACCENT_SOFT, 999, Color(0.298, 0.553, 1.0, 0.45), 1, S8, 3))
	_panel(t, "BannerGood", _box(Color(0.239, 0.863, 0.592, 0.10), RADIUS, Color(0.239, 0.863, 0.592, 0.35), 1, S16, S12))
	_panel(t, "BannerBad", _box(Color(1, 0.36, 0.36, 0.10), RADIUS, Color(1, 0.36, 0.36, 0.35), 1, S16, S12))
	_panel(t, "BannerWarn", _box(Color(1, 0.71, 0.28, 0.10), RADIUS, Color(1, 0.71, 0.28, 0.35), 1, S16, S12))
	_panel(t, "BannerInfo", _box(ACCENT_SOFT, RADIUS, Color(0.298, 0.553, 1.0, 0.35), 1, S16, S12))
	_panel(t, "Overlay", _box(Color(0.04, 0.05, 0.07, 0.78), 0))
	_panel(t, "Modal", _box(SURFACE, 16, LINE, 1, 32, 28))
	t.set_stylebox("panel", "PanelContainer", _box(SURFACE, RADIUS, LINE, 1, S16, S16))
	t.set_stylebox("panel", "Panel", _box(BG, 0))
	t.set_stylebox("separator", "HSeparator", _line(true))
	t.set_stylebox("separator", "VSeparator", _line(false))
	t.set_constant("separation", "HSeparator", 1)
	t.set_constant("separation", "VSeparator", 1)


static func _panel(t: Theme, name: String, style: StyleBox) -> void:
	_variation(t, name, "PanelContainer")
	t.set_stylebox("panel", name, style)


static func _bordered(bg: Color, side: String, margin_h: int = 0, margin_v: int = 0) -> StyleBoxFlat:
	var s: StyleBoxFlat = _box(bg, 0, LINE, 0, margin_h, margin_v)
	s.border_color = LINE
	match side:
		"bottom": s.border_width_bottom = 1
		"right": s.border_width_right = 1
	return s


static func _line(horizontal: bool) -> StyleBoxLine:
	var s: StyleBoxLine = StyleBoxLine.new()
	s.color = LINE
	s.thickness = 1
	s.vertical = not horizontal
	return s


static func _scroll_and_misc(t: Theme) -> void:
	for kind: String in ["VScrollBar", "HScrollBar"]:
		var empty: StyleBoxEmpty = StyleBoxEmpty.new()
		t.set_stylebox("scroll", kind, empty)
		t.set_stylebox("scroll_focus", kind, empty)
		t.set_stylebox("grabber", kind, _box(Color("#323B48"), 6))
		t.set_stylebox("grabber_highlight", kind, _box(Color("#46515F"), 6))
		t.set_stylebox("grabber_pressed", kind, _box(ACCENT, 6))
	t.set_constant("h_separation", "GridContainer", S16)
	t.set_constant("v_separation", "GridContainer", S16)
	t.set_constant("separation", "VBoxContainer", S12)
	t.set_constant("separation", "HBoxContainer", S12)
	t.set_constant("h_separation", "HFlowContainer", S12)
	t.set_constant("v_separation", "HFlowContainer", S12)
	t.set_stylebox("panel", "TooltipPanel", _box(SURFACE_RAISED, RADIUS_SMALL, Color("#3A4453"), 1, S12, S8))
	t.set_font("font", "TooltipLabel", _font("Inter-Medium.ttf", false))
	t.set_font_size("font_size", "TooltipLabel", 13)
	t.set_color("font_color", "TooltipLabel", TEXT)

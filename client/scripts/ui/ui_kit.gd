class_name UIKit
extends RefCounted
## Widget factory for the Entrepreneur OS apps: every control is styled through theme type
## variations from `UITheme`, so apps only choose a variant name and never hard-code colours.


## A titled surface. Children go into `body`; `header` holds the title row (add actions to it) and
## is null for an untitled card.
class Card extends PanelContainer:
	var body: VBoxContainer
	var header: HBoxContainer


# ------------------------------------------------------------------ formatting
static func money(cents: Variant) -> String:
	return MoneyFormat.format_cents(int(cents))


static func compact(cents: Variant) -> String:
	return MoneyFormat.format_compact(int(cents))


static func percent_bp(bp: Variant) -> String:
	return MoneyFormat.format_bp_percent(int(bp))


## Integer with thousands separators.
static func count(value: Variant) -> String:
	var n: int = int(value)
	var digits: String = str(absi(n))
	var out: String = ""
	for i: int in range(digits.length()):
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += ","
		out += digits[i]
	return ("-" if n < 0 else "") + out


## "Segment id" to "Segment id" display text: small_business -> "Small business".
static func nice(text: Variant) -> String:
	var s: String = str(text).replace("_", " ")
	return s.substr(0, 1).to_upper() + s.substr(1)


# ------------------------------------------------------------------ text
static func label(text: String, variant: String = "", wrap: bool = false) -> Label:
	var l: Label = Label.new()
	l.text = text
	if variant != "":
		l.theme_type_variation = variant
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func tone_label(text: String, tone: String, variant: String = "Num") -> Label:
	var l: Label = label(text, variant)
	l.add_theme_color_override("font_color", UITheme.tone_color(tone))
	return l


static func hbox(separation: int = 12) -> HBoxContainer:
	var b: HBoxContainer = HBoxContainer.new()
	b.add_theme_constant_override("separation", separation)
	return b


static func vbox(separation: int = 12) -> VBoxContainer:
	var b: VBoxContainer = VBoxContainer.new()
	b.add_theme_constant_override("separation", separation)
	return b


static func spacer() -> Control:
	var c: Control = Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func pill(text: String, tone: String = "") -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	var variants: Dictionary = {"good": "PillGood", "bad": "PillBad", "warn": "PillWarn", "info": "PillInfo"}
	p.theme_type_variation = variants.get(tone, "Pill")
	var l: Label = label(text, "PillLabel")
	if tone != "":
		l.add_theme_color_override("font_color", UITheme.tone_color(tone))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	p.custom_minimum_size.x = 40
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


# ------------------------------------------------------------------ containers
static func card(title: String = "", subtitle: String = "") -> Card:
	var c: Card = Card.new()
	c.theme_type_variation = "Card"
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.body = vbox(UITheme.S12)
	c.add_child(c.body)
	if title != "":
		c.header = hbox(UITheme.S12)
		var titles: VBoxContainer = vbox(2)
		titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		titles.add_child(label(title, "Heading"))
		if subtitle != "":
			titles.add_child(label(subtitle, "Muted", true))
		c.header.add_child(titles)
		c.body.add_child(c.header)
	return c


## A grid that picks its column count from its own width: as many columns as fit `min_cell`.
static func responsive_grid(min_cell: int, max_columns: int) -> ResponsiveGrid:
	var g: ResponsiveGrid = ResponsiveGrid.new()
	g.min_cell = min_cell
	g.max_columns = max_columns
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return g


class ResponsiveGrid extends GridContainer:
	var min_cell: int = 240
	var max_columns: int = 4

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED or what == NOTIFICATION_SORT_CHILDREN:
			var gap: int = get_theme_constant("h_separation")
			var fit: int = clampi(int((size.x + gap) / float(min_cell + gap)), 1, max_columns)
			if fit != columns:
				columns = fit


@warning_ignore("integer_division")
static func icon_chip(icon_name: String, tone: String = "info", size_px: int = 36) -> PanelContainer:
	var chip: PanelContainer = PanelContainer.new()
	chip.custom_minimum_size = Vector2(size_px, size_px)
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	chip.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var color: Color = UITheme.tone_color(tone)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(color.r, color.g, color.b, 0.14)
	style.border_color = Color(color.r, color.g, color.b, 0.35)
	style.set_border_width_all(1)
	style.set_corner_radius_all(maxi(8, size_px / 4))
	style.anti_aliasing = true
	chip.add_theme_stylebox_override("panel", style)
	var center: CenterContainer = CenterContainer.new()
	center.add_child(UIIcons.rect(icon_name, int(size_px * 0.5), color))
	chip.add_child(center)
	return chip


## KPI tile: icon badge, caption, big value, optional sparkline, and a one-line context (delta with
## an arrow icon, rank, hint). `spark` takes the monthly history; `delta_tone` "good"/"bad" adds the arrow.
static func kpi_card(title: String, value: String, icon_name: String, sub: String = "", sub_tone: String = "muted", value_tone: String = "", spark: Array = [], delta_tone: String = "") -> Card:
	var c: Card = card()
	c.body.add_theme_constant_override("separation", UITheme.S8)
	var top: HBoxContainer = hbox(UITheme.S12)
	top.add_child(icon_chip(icon_name, "info" if value_tone == "" else value_tone))
	var titles: VBoxContainer = vbox(0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	titles.add_child(label(title, "Caption"))
	top.add_child(titles)
	c.body.add_child(top)
	var v: Label = label(value, "KpiValue")
	v.clip_text = true
	if value_tone != "":
		v.add_theme_color_override("font_color", UITheme.tone_color(value_tone))
	c.body.add_child(v)
	if spark.size() >= 2:
		var line: Sparkline = Sparkline.new(UITheme.tone_color(value_tone if value_tone != "" else "info"))
		line.set_values(spark)
		c.body.add_child(line)
	var s: Label = tone_label(sub if sub != "" else " ", sub_tone, "Muted")
	s.clip_text = true
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if delta_tone == "good" or delta_tone == "bad":
		var row: HBoxContainer = hbox(UITheme.S4)
		row.add_child(UIIcons.rect("trending-up" if delta_tone == "good" else "trending-down", 16, UITheme.tone_color(delta_tone)))
		row.add_child(s)
		c.body.add_child(row)
	else:
		c.body.add_child(s)
	return c


# ------------------------------------------------------------------ inputs
## Button with optional variant ("PrimaryButton", "DangerButton", "GhostButton"), icon and action.
static func button(text: String, variant: String = "", icon_name: String = "", action: Callable = Callable()) -> Button:
	var b: Button = Button.new()
	b.text = text
	if variant != "":
		b.theme_type_variation = variant
	if icon_name != "":
		b.icon = UIIcons.get_icon(icon_name)
	b.custom_minimum_size = Vector2(0, 40)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.focus_mode = Control.FOCUS_NONE
	if action.is_valid():
		b.pressed.connect(action)
	return b


## Whole-euro input; the value is in euros, apps multiply by 100 when building commands.
## Destructive action that asks for a second click ("Confirm?") before it runs.
static func confirm_button(text: String, action: Callable, icon_name: String = "") -> Button:
	var b: Button = button(text, "DangerButton", icon_name)
	b.pressed.connect(func() -> void:
		if b.has_meta("armed"):
			b.remove_meta("armed")
			action.call()
			return
		b.set_meta("armed", true)
		b.text = "Confirm?"
		if b.is_inside_tree():
			b.create_tween().tween_interval(3.0).finished.connect(func() -> void:
				if is_instance_valid(b) and b.has_meta("armed"):
					b.remove_meta("armed")
					b.text = text))
	return b


static func euro_spin(min_value: int, max_value: int, value: int, step: int = 1) -> SpinBox:
	var sp: SpinBox = SpinBox.new()
	sp.min_value = min_value
	sp.max_value = maxi(max_value, min_value)
	sp.step = step
	sp.value = clampi(value, min_value, maxi(max_value, min_value))
	sp.prefix = "€"
	sp.update_on_text_changed = true
	sp.select_all_on_focus = true
	sp.custom_minimum_size = Vector2(160, 40)
	sp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return sp


static func line_edit(placeholder: String, text: String = "", max_length: int = 40) -> LineEdit:
	var e: LineEdit = LineEdit.new()
	e.placeholder_text = placeholder
	e.text = text
	e.max_length = max_length
	e.custom_minimum_size = Vector2(320, 40)
	e.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return e


static func chip(text: String, pressed: bool = false) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.theme_type_variation = "ChipButton"
	b.toggle_mode = true
	b.button_pressed = pressed
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


## A label above an input, for forms.
static func field(caption: String, input: Control, hint: String = "") -> VBoxContainer:
	var box: VBoxContainer = vbox(UITheme.S4)
	box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(label(caption, "Caption"))
	box.add_child(input)
	if hint != "":
		var h: Label = label(hint, "Faint", true)
		h.custom_minimum_size.x = 320
		box.add_child(h)
	return box


# ------------------------------------------------------------------ data display
## Slim progress bar. `tone` colours the fill; `marker` (0..1) draws a threshold tick.
static func bar(value: float, max_value: float, tone: String = "", marker: float = -1.0, height: int = 8) -> ProgressBar:
	var p: ProgressBar = ProgressBar.new()
	p.min_value = 0.0
	p.max_value = maxf(max_value, 0.0001)
	p.value = clampf(value, 0.0, p.max_value)
	p.show_percentage = false
	p.custom_minimum_size = Vector2(60, height)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var variants: Dictionary = {"good": "BarGood", "warn": "BarWarn", "bad": "BarBad"}
	if variants.has(tone):
		p.theme_type_variation = variants[tone]
	if marker >= 0.0:
		var tick: ColorRect = ColorRect.new()
		tick.color = UITheme.TEXT
		tick.anchor_left = clampf(marker, 0.0, 1.0)
		tick.anchor_right = tick.anchor_left
		tick.anchor_top = -0.4
		tick.anchor_bottom = 1.4
		tick.offset_right = 2
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(tick)
	return p


## Key/value line: caption on the left, tabular value on the right.
static func stat_row(caption: String, value: String, tone: String = "") -> HBoxContainer:
	var row: HBoxContainer = hbox(UITheme.S12)
	var k: Label = label(caption, "Muted")
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(k)
	var v: Label = tone_label(value, tone) if tone != "" else label(value, "Num")
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	return row


## Table with proportional columns. `columns`: [{title, ratio, align: left|right|center, num: bool}].
## `rows`: Array of Arrays whose cells are Strings or Controls. `highlight` marks one row.
static func table(columns: Array, rows: Array, highlight: int = -1) -> VBoxContainer:
	var t: VBoxContainer = vbox(0)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head: PanelContainer = PanelContainer.new()
	head.theme_type_variation = "TableHead"
	var head_row: HBoxContainer = hbox(UITheme.S12)
	head.add_child(head_row)
	for col: Dictionary in columns:
		head_row.add_child(_cell(str(col.get("title", "")), col, true))
	t.add_child(head)
	for i: int in range(rows.size()):
		var panel: PanelContainer = PanelContainer.new()
		panel.theme_type_variation = "TableRowMe" if i == highlight else "TableRow"
		var row: HBoxContainer = hbox(UITheme.S12)
		panel.add_child(row)
		var cells: Array = rows[i]
		for j: int in range(columns.size()):
			var value: Variant = cells[j] if j < cells.size() else ""
			row.add_child(_cell(value, columns[j], false))
		t.add_child(panel)
	return t


static func _cell(value: Variant, col: Dictionary, header: bool) -> Control:
	var ratio: float = float(col.get("ratio", 1.0))
	var align: String = str(col.get("align", "left"))
	var node: Control
	if value is Control:
		var wrap: HBoxContainer = hbox(0)
		wrap.alignment = BoxContainer.ALIGNMENT_END if align == "right" else (BoxContainer.ALIGNMENT_CENTER if align == "center" else BoxContainer.ALIGNMENT_BEGIN)
		wrap.add_child(value as Control)
		node = wrap
	else:
		var l: Label = label(str(value), "Caption" if header else ("Num" if bool(col.get("num", false)) else ""))
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if align == "right" else (HORIZONTAL_ALIGNMENT_CENTER if align == "center" else HORIZONTAL_ALIGNMENT_LEFT)
		l.tooltip_text = str(value) if not header else ""
		node = l
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.size_flags_stretch_ratio = ratio
	node.custom_minimum_size.x = 0
	return node


## Explicit empty state: a muted icon, what is missing, and (optionally) the way out.
static func empty_state(icon_name: String, title: String, text: String, action_text: String = "", action: Callable = Callable()) -> Card:
	var c: Card = card()
	c.body.alignment = BoxContainer.ALIGNMENT_CENTER
	c.body.add_theme_constant_override("separation", UITheme.S12)
	var holder: CenterContainer = CenterContainer.new()
	holder.add_child(icon_chip(icon_name, "info", 52))
	c.body.add_child(holder)
	var t: Label = label(title, "Heading")
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.body.add_child(t)
	var d: Label = label(text, "Muted", true)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d.custom_minimum_size.x = 380
	c.body.add_child(d)
	if action_text != "":
		var row: CenterContainer = CenterContainer.new()
		row.add_child(button(action_text, "PrimaryButton", "", action))
		c.body.add_child(row)
	return c


# ------------------------------------------------------------------ motion
## Fades and lifts a node into place (ease-out, `duration` seconds).
static func fade_in(node: Control, duration: float = UITheme.MOTION_BASE, lift: float = 0.0) -> void:
	if not node.is_inside_tree():
		return
	node.modulate.a = 0.0
	var tween: Tween = node.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "modulate:a", 1.0, duration)
	if lift != 0.0:
		var home: Vector2 = node.position
		node.position = home + Vector2(0, lift)
		tween.tween_property(node, "position", home, duration)


## Dimmed, blurred backdrop for modals: blurs whatever is behind it (screen texture, low mip) and
## tints it. Falls back to a plain dim colour where the renderer has no screen texture (headless).
static func blur_backdrop(tint: Color = Color(0.03, 0.04, 0.06, 0.55)) -> ColorRect:
	var rect: ColorRect = ColorRect.new()
	rect.color = tint
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if DisplayServer.get_name() != "headless":
		var shader: Shader = Shader.new()
		shader.code = BLUR_SHADER
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("tint", tint)
		rect.material = mat
	return rect


const BLUR_SHADER: String = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float lod : hint_range(0.0, 6.0) = 2.6;
uniform vec4 tint : source_color = vec4(0.03, 0.04, 0.06, 0.55);
void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, lod).rgb;
	COLOR = vec4(mix(c, tint.rgb, tint.a), 1.0);
}
"""


## Pops a panel in: fade plus a small scale-up from its centre.
static func pop_in(node: Control, duration: float = UITheme.MOTION_BASE) -> void:
	if not node.is_inside_tree():
		return
	node.pivot_offset = node.get_combined_minimum_size() * 0.5
	node.modulate.a = 0.0
	node.scale = Vector2(0.94, 0.94)
	var tween: Tween = node.create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", Vector2.ONE, duration)
	tween.tween_property(node, "modulate:a", 1.0, duration * 0.8).set_trans(Tween.TRANS_CUBIC)

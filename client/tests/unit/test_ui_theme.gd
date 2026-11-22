extends TestCase
## The Entrepreneur OS theme: palette from the GDD, Inter fonts, spacing scale and committed resource.


func test_palette_matches_the_design_document() -> void:
	assert_eq(UITheme.BG, Color("#0E1116"), "background")
	assert_eq(UITheme.SURFACE, Color("#161B22"), "surface")
	assert_eq(UITheme.LINE, Color("#2A313C"), "line")
	assert_eq(UITheme.TEXT, Color("#E8EDF2"), "text")
	assert_eq(UITheme.MUTED, Color("#9AA4B2"), "muted")
	assert_eq(UITheme.ACCENT, Color("#4C8DFF"), "accent")
	assert_eq(UITheme.PROFIT, Color("#3DDC97"), "profit")
	assert_eq(UITheme.LOSS, Color("#FF5C5C"), "loss")
	assert_eq(UITheme.WARNING, Color("#FFB547"), "warning")


func test_spacing_scale_and_motion_ranges() -> void:
	assert_eq([UITheme.S4, UITheme.S8, UITheme.S12, UITheme.S16, UITheme.S24], [4, 8, 12, 16, 24], "spacing scale")
	for duration: float in [UITheme.MOTION_FAST, UITheme.MOTION_BASE, UITheme.MOTION_SLOW]:
		assert_true(duration >= 0.15 and duration <= 0.25, "motion within 150-250 ms")


func test_committed_resource_loads_with_inter_and_variations() -> void:
	assert_true(ResourceLoader.exists(UITheme.THEME_PATH), "themes/entrepreneur_os.tres is committed")
	var theme: Theme = load(UITheme.THEME_PATH) as Theme
	assert_true(theme != null, "resource is a Theme")
	assert_true(theme.default_font != null, "default font")
	assert_true(theme.default_font.get_font_name().contains("Inter"), "default font is Inter")
	for variation: String in ["Title", "Heading", "KpiValue", "Num", "Card", "Topbar", "Dock", "Toast", "PrimaryButton", "DangerButton", "DockButton", "TableRowMe"]:
		assert_true(theme.get_type_list().has(variation), "type variation %s" % variation)


func test_numbers_use_tabular_figures() -> void:
	var theme: Theme = UITheme.build()
	for variation: String in ["Num", "KpiValue", "TopbarValue"]:
		var font: Font = theme.get_font("font", variation)
		assert_true(font is FontVariation, "%s is a font variation" % variation)
		var features: Dictionary = (font as FontVariation).opentype_features
		assert_eq(int(features.get("tnum", 0)), 1, "%s enables tnum" % variation)


func test_card_and_buttons_use_palette_styles() -> void:
	var theme: Theme = UITheme.build()
	var card: StyleBoxFlat = theme.get_stylebox("panel", "Card") as StyleBoxFlat
	assert_eq(card.bg_color, UITheme.SURFACE, "card surface")
	assert_eq(card.border_color, UITheme.LINE, "card border")
	var primary: StyleBoxFlat = theme.get_stylebox("normal", "PrimaryButton") as StyleBoxFlat
	assert_eq(primary.bg_color, UITheme.ACCENT, "primary button accent")
	var field: StyleBoxFlat = theme.get_stylebox("focus", "LineEdit") as StyleBoxFlat
	assert_eq(field.border_color, UITheme.ACCENT, "focused input is accented")


func test_tone_colors() -> void:
	assert_eq(UITheme.tone_color("good"), UITheme.PROFIT, "good")
	assert_eq(UITheme.tone_color("bad"), UITheme.LOSS, "bad")
	assert_eq(UITheme.tone_color("warn"), UITheme.WARNING, "warn")
	assert_eq(UITheme.tone_color("info"), UITheme.ACCENT, "info")
	assert_eq(UITheme.tone_color(""), UITheme.TEXT, "default")


func test_icons_resolve() -> void:
	for icon: String in ["layout-dashboard", "building-skyscraper", "package", "users", "chart-pie", "report-money", "coins", "trophy", "news"]:
		assert_true(UIIcons.get_icon(icon) != null, "dock icon %s imports" % icon)
	assert_true(UIIcons.get_icon("does-not-exist") == null, "unknown icon is null")

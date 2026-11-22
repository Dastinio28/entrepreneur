extends TestCase
## UIKit widget factory: formatting, tables, forms and the confirm-before-destroy button.


var _calls: int = 0


func test_number_formatting() -> void:
	assert_eq(UIKit.count(0), "0", "zero")
	assert_eq(UIKit.count(1234567), "1,234,567", "grouping")
	assert_eq(UIKit.count(-9876), "-9,876", "negative")
	assert_eq(UIKit.money(123456), "€1,234.56", "money")
	assert_eq(UIKit.compact(125_000_000), "€1.25M", "compact")
	assert_eq(UIKit.percent_bp(410), "4.10%", "basis points")
	assert_eq(UIKit.nice("small_business"), "Small business", "ids read as words")


func test_table_builds_header_and_rows_and_highlights_one() -> void:
	var table: VBoxContainer = UIKit.table([{"title": "Name"}, {"title": "Value", "align": "right", "num": true}], [["A", "1"], ["B", "2"], ["C", "3"]], 1)
	assert_eq(table.get_child_count(), 4, "header plus three rows")
	assert_eq(str((table.get_child(2) as PanelContainer).theme_type_variation), "TableRowMe", "highlighted row")
	assert_eq(str((table.get_child(1) as PanelContainer).theme_type_variation), "TableRow", "plain row")
	assert_true(UIFixture.all_text(table).contains("Value"), "header text")
	table.free()


func test_table_accepts_control_cells() -> void:
	var button: Button = UIKit.button("Hire")
	var table: VBoxContainer = UIKit.table([{"title": "Who"}, {"title": ""}], [["Ada", button]])
	assert_true(table.is_ancestor_of(button), "control cell is inside the table")
	table.free()


func test_confirm_button_needs_two_presses() -> void:
	_calls = 0
	var b: Button = UIKit.confirm_button("Fire", func() -> void: _calls += 1)
	b.pressed.emit()
	assert_eq(_calls, 0, "first press only arms the button")
	assert_eq(b.text, "Confirm?", "asks for confirmation")
	b.pressed.emit()
	assert_eq(_calls, 1, "second press runs the action")
	b.free()


func test_euro_spin_respects_bounds() -> void:
	var sp: SpinBox = UIKit.euro_spin(10, 50, 999)
	assert_eq(int(sp.value), 50, "value clamped to the maximum")
	assert_eq(sp.prefix, "€", "euro prefix")
	var degenerate: SpinBox = UIKit.euro_spin(100, 20, 5)
	assert_true(degenerate.max_value >= degenerate.min_value, "max never below min")
	sp.free()
	degenerate.free()


func test_bar_clamps_and_marks() -> void:
	var bar: ProgressBar = UIKit.bar(900.0, 100.0, "good", 0.15)
	assert_eq(bar.value, 100.0, "clamped to max")
	assert_eq(bar.get_child_count(), 1, "threshold marker added")
	assert_eq(str(bar.theme_type_variation), "BarGood", "tone variation")
	bar.free()


func test_empty_state_has_message_and_optional_action() -> void:
	var plain: UIKit.Card = UIKit.empty_state("package", "Nothing here", "Explain how to fix it.")
	assert_eq(UIFixture.find_buttons(plain, "Go").size(), 0, "no action without a label")
	var with_action: UIKit.Card = UIKit.empty_state("package", "Nothing here", "Explain how to fix it.", "Go", func() -> void: _calls += 1)
	var buttons: Array[Button] = UIFixture.find_buttons(with_action, "Go")
	assert_eq(buttons.size(), 1, "action button")
	_calls = 0
	buttons[0].pressed.emit()
	assert_eq(_calls, 1, "action runs")
	plain.free()
	with_action.free()


func test_kpi_card_shows_title_value_and_context() -> void:
	var card: UIKit.Card = UIKit.kpi_card("Cash", "€4,781.10", "coins", "Burn €1.1k / month")
	var text: String = UIFixture.all_text(card)
	assert_true(text.contains("Cash") and text.contains("€4,781.10") and text.contains("Burn €1.1k / month"), "kpi content")
	card.free()


func test_pill_and_chip() -> void:
	var pill: PanelContainer = UIKit.pill("Live", "good")
	assert_eq(str(pill.theme_type_variation), "PillGood", "tone styles the pill")
	var chip: Button = UIKit.chip("Freelancers", true)
	assert_true(chip.toggle_mode and chip.button_pressed, "chip is a pressed toggle")
	pill.free()
	chip.free()

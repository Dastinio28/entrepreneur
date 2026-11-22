class_name FinanceApp
extends UIApp
## Finance: income statement (month to date and since founding), balance items, history charts, loans.

const PNL_LINES: Array = [
	["Revenue", "revenueCents", false], ["Cost of revenue", "costOfRevenueCents", false], ["Gross profit", "grossProfitCents", true],
	["Operating expenses", "operatingExpensesCents", false], ["Operating profit", "operatingProfitCents", true],
	["Interest expense", "interestExpenseCents", false], ["Income tax", "incomeTaxCents", false], ["Net income", "netIncomeCents", true],
]


func _init() -> void:
	super()
	app_id = "finance"
	app_title = "Finance"
	app_subtitle = "Income statement, balance and borrowing"
	app_icon = "report-money"


func _build() -> void:
	if not require_company():
		return
	var c: Dictionary = UIViewModel.company(state)
	var top: UIKit.ResponsiveGrid = UIKit.responsive_grid(520, 2)
	top.add_child(_income_card(c))
	top.add_child(_balance_card(c))
	add_child(top)
	var charts: UIKit.ResponsiveGrid = UIKit.responsive_grid(480, 2)
	charts.add_child(_chart_card("Monthly revenue", "revenueCents", UITheme.ACCENT))
	charts.add_child(_chart_card("Monthly operating profit", "operatingProfitCents", UITheme.PROFIT))
	add_child(charts)
	add_child(_loans_card(c))
	var delays: Dictionary = UIViewModel.distress_delays(state)
	if not delays.is_empty():
		add_child(_distress_card(c, delays))


func _signed_label(cents: int, bold: bool) -> Label:
	var tone: String = ("good" if cents > 0 else ("bad" if cents < 0 else "")) if bold else ""
	var l: Label = UIKit.tone_label(UIKit.money(cents), tone, "TopbarValue" if bold else "Num") if tone != "" else UIKit.label(UIKit.money(cents), "TopbarValue" if bold else "Num")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return l


func _income_card(c: Dictionary) -> UIKit.Card:
	var month: Dictionary = c.get("monthToDate", {})
	var total: Dictionary = c.get("sinceFounding", {})
	var card: UIKit.Card = UIKit.card("Income statement", "Current month so far and the whole season")
	var rows: Array = []
	for line: Array in PNL_LINES:
		var key: String = str(line[1])
		var bold: bool = bool(line[2])
		var title: Label = UIKit.label(str(line[0]), "Subheading" if bold else "Muted")
		rows.append([title, _signed_label(int(month.get(key, 0)), bold), _signed_label(int(total.get(key, 0)), bold)])
	card.body.add_child(UIKit.table([
		{"title": "", "ratio": 2.0}, {"title": "This month", "ratio": 1.5, "align": "right"}, {"title": "Since founding", "ratio": 1.5, "align": "right"},
	], rows))
	return card


func _balance_card(c: Dictionary) -> UIKit.Card:
	var b: Dictionary = c.get("balance", {})
	var card: UIKit.Card = UIKit.card("Balance items", "What the company holds and owes today")
	var cash: int = int(b.get("cashCents", 0))
	card.body.add_child(UIKit.stat_row("Cash", UIKit.money(cash), "bad" if cash < 0 else "good"))
	card.body.add_child(UIKit.stat_row("Receivables (customers owe you)", UIKit.money(b.get("receivablesCents", 0))))
	card.body.add_child(UIKit.stat_row("Payables (hosting bills)", UIKit.money(b.get("payablesCents", 0))))
	card.body.add_child(UIKit.stat_row("Accrued payroll", UIKit.money(b.get("accruedPayrollCents", 0))))
	card.body.add_child(UIKit.stat_row("Share capital", UIKit.money(b.get("shareCapitalCents", 0))))
	card.body.add_child(UIKit.stat_row("Outsourced development", "%s / month" % UIKit.money(c.get("outsourcedMonthlyCents", 0))))
	return card


func _chart_card(title: String, key: String, color: Color) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card(title, "At each monthly close")
	var chart: LineChart = LineChart.new()
	chart.line_color = color
	chart.formatter = UIKit.compact
	chart.custom_minimum_size.y = 200
	chart.empty_text = "The first point appears at the month-end close (day 30)"
	chart.animate_reveal = animate_in
	chart.set_data(UIViewModel.series(state, key), UIViewModel.month_labels(state))
	card.body.add_child(chart)
	return card


## What happens when the company cannot pay: the delays come straight from the server's rules.
func _distress_card(c: Dictionary, delays: Dictionary) -> UIKit.Card:
	var card: UIKit.Card = UIKit.card("If the company cannot pay", "Unpaid payroll or loans start a countdown")
	var overdue: Variant = c.get("payrollOverdueSinceDay")
	var elapsed: int = int(state.get("day", 0)) - int(overdue) if overdue != null else -1
	for key: Variant in delays:
		var days: int = int(delays[key])
		var tone: String = ""
		var value: String = "%d days" % days
		if elapsed >= 0:
			value = "%d days (%d left)" % [days, maxi(0, days - elapsed)]
			tone = "bad" if days - elapsed <= 7 else "warn"
		card.body.add_child(UIKit.stat_row(UIViewModel.delay_label(str(key)), value, tone))
	if overdue == null:
		card.body.add_child(UIKit.label("Payroll is up to date. Keep enough cash for the next pay day.", "Faint", true))
	return card


## Loan terms for the card header, built only from what the server published.
func _loan_subtitle(lr: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if bool(lr.has_min) and bool(lr.has_max):
		parts.append("%s to %s" % [UIKit.money(int(lr.minCents)), UIKit.money(int(lr.maxCents))])
	elif bool(lr.has_max):
		parts.append("Up to %s" % UIKit.money(int(lr.maxCents)))
	var terms: Array = lr.terms
	if not terms.is_empty():
		var shown: PackedStringArray = PackedStringArray()
		for t: Variant in terms:
			shown.append(str(int(t)))
		parts.append("%s months" % " / ".join(shown))
	if str(lr.rate_text) != "":
		parts.append(str(lr.rate_text))
	return ", ".join(parts) if not parts.is_empty() else "Borrow against your recurring revenue; the bank sets the terms per offer"


@warning_ignore("integer_division")
func _loans_card(c: Dictionary) -> UIKit.Card:
	var lr: Dictionary = UIViewModel.loan_rules(state)
	var card: UIKit.Card = UIKit.card("Bank loans", _loan_subtitle(lr))
	var loans: Array = c.get("loans", [])
	if loans.is_empty():
		card.body.add_child(UIKit.label("No loan outstanding.", "Muted"))
	for l: Variant in loans:
		var loan: Dictionary = l
		var row: VBoxContainer = UIKit.vbox(UITheme.S4)
		row.add_child(UIKit.stat_row("%s outstanding of %s" % [UIKit.money(loan.get("outstandingCents", 0)), UIKit.money(loan.get("principalCents", 0))],
			"%d / %d instalments paid" % [int(loan.get("monthsPaid", 0)), int(loan.get("termMonths", 24))]))
		row.add_child(UIKit.bar(int(loan.get("monthsPaid", 0)), maxi(int(loan.get("termMonths", 24)), 1), "good", -1.0, 6))
		card.body.add_child(row)
	var form: HBoxContainer = UIKit.hbox(UITheme.S12)
	var lo: int = ceili(int(lr.minCents) / 100.0)
	var hi: int = maxi(int(lr.maxCents) / 100, lo)
	var amount: SpinBox = draft_spin("loan_amount", lo, hi, clampi(5_000, lo, hi), 500)
	form.add_child(UIKit.field("Borrow", amount))
	var borrow: Button = UIKit.button("Request loan", "PrimaryButton", "cash", func() -> void:
		send({"type": "REQUEST_LOAN", "amountCents": int(amount.value) * 100}, "Loan requested")
		clear_draft("loan_"))
	borrow.size_flags_vertical = Control.SIZE_SHRINK_END
	form.add_child(borrow)
	card.body.add_child(form)
	return card

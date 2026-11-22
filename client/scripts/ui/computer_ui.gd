class_name ComputerUI
extends Control
## The desk computer: the company's management interface. Every number shown comes from the
## server state; every button sends a command to the server and shows its answer.

signal closed

const BG: Color = Color("#0F141C")
const PANEL: Color = Color("#171E2A")
const TEXT: Color = Color("#E8EDF2")
const MUTED: Color = Color("#9AA4B2")
const ACCENT: Color = Color("#4C8DFF")
const GOOD: Color = Color("#3CCB7F")
const BAD: Color = Color("#FF6B6B")
const TABS: Array[String] = ["Company", "Product", "Team", "Market", "Rankings", "News"]
const SEGMENTS: Array[String] = ["freelancers", "small_business", "medium_business"]

var api: ApiClient
var _tab: String = "Company"
var _header: Label
var _status: Label
var _content: VBoxContainer
var _toast: Label


func setup(client: ApiClient) -> void:
	api = client
	api.state_updated.connect(func(_s: Dictionary) -> void: _refresh(false))
	api.connection_changed.connect(func(_on: bool, msg: String) -> void: _status.text = msg)
	api.command_finished.connect(_on_command)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg: ColorRect = ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)
	var layout: VBoxContainer = VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	margin.add_child(layout)
	var top: HBoxContainer = HBoxContainer.new()
	layout.add_child(top)
	_header = _label("ENTREPRENEUR OS", 22, TEXT)
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_header)
	_header.autowrap_mode = TextServer.AUTOWRAP_OFF
	_status = _label("Offline", 14, MUTED)
	_status.autowrap_mode = TextServer.AUTOWRAP_OFF
	top.add_child(_status)
	var close_btn: Button = _button("Close  (Esc)", func() -> void: closed.emit())
	top.add_child(close_btn)
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	layout.add_child(body)
	var nav: VBoxContainer = VBoxContainer.new()
	nav.custom_minimum_size.x = 170
	body.add_child(nav)
	for tab: String in TABS:
		var b: Button = _button(tab, func() -> void:
			_tab = tab
			_refresh(true))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nav.add_child(b)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 10)
	scroll.add_child(_content)
	_toast = _label("", 15, ACCENT)
	layout.add_child(_toast)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func open() -> void:
	show()
	_refresh(true)


# ------------------------------------------------------------------ rendering
func _refresh(force: bool) -> void:
	if not visible or api == null:
		return
	var focus: Control = get_viewport().gui_get_focus_owner()
	if not force and focus is LineEdit or not force and focus is SpinBox or not force and (focus != null and focus.get_parent() is SpinBox):
		return # do not rebuild under the player's fingers
	var s: Dictionary = api.state
	if not s.is_empty():
		var company: Variant = s.get("company")
		var title: String = company.get("name") if company is Dictionary else "No company yet"
		_header.text = "%s   ·   Day %d / %d" % [title, int(s.get("day", 0)), int(s.get("endDay", 720))]
	for child: Node in _content.get_children():
		child.queue_free()
	if api.token == "":
		_login_view()
		return
	if s.is_empty():
		_content.add_child(_label("Waiting for the server…", 16, MUTED))
		return
	match _tab:
		"Company": _company_view(s)
		"Product": _product_view(s)
		"Team": _team_view(s)
		"Market": _market_view(s)
		"Rankings": _rankings_view(s)
		"News": _news_view(s)


func _login_view() -> void:
	_content.add_child(_title("Sign in to the season"))
	_content.add_child(_label("Your name reserves a seat in the current season. You reconnect to the same company from this PC.", 15, MUTED))
	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "Founder name"
	name_edit.text = api.player_name()
	name_edit.custom_minimum_size.x = 320
	_content.add_child(name_edit)
	_content.add_child(_button("Connect", func() -> void: api.login(name_edit.text)))


func _company_view(s: Dictionary) -> void:
	var company: Variant = s.get("company")
	var me: Dictionary = s.get("me", {})
	var tip: String = Onboarding.next_step(company)
	if tip != "":
		_content.add_child(_label(tip, 16, ACCENT))
	if not company is Dictionary:
		_content.add_child(_title("Found your company"))
		_content.add_child(_label("Personal cash: %s. The contribution moves into the company as share capital; €250 goes to the incorporation fee." % MoneyFormat.format_cents(int(me.get("personalCashCents", 0))), 15, MUTED))
		var name_edit: LineEdit = LineEdit.new()
		name_edit.placeholder_text = "Company name"
		name_edit.custom_minimum_size.x = 320
		name_edit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_content.add_child(name_edit)
		var amount: SpinBox = _euros_spin(1_000, 10_000, 8_000)
		_content.add_child(_row([_label("Contribution (€)", 15, TEXT), amount]))
		_content.add_child(_button("Create company", func() -> void:
			api.send_command({"type": "CREATE_COMPANY", "name": name_edit.text, "contributionCents": int(amount.value) * 100})))
		return
	var k: Dictionary = company.get("kpis", {})
	var bal: Dictionary = company.get("balance", {})
	var month: Dictionary = company.get("monthToDate", {})
	var total: Dictionary = company.get("sinceFounding", {})
	_content.add_child(_title("Dashboard"))
	_content.add_child(_grid([
		["Cash", _money(bal.get("cashCents", 0))], ["MRR", _money(k.get("mrrCents", 0))],
		["Customers", str(int(k.get("customers", 0)))], ["Valuation", _money(k.get("valuationCents", 0))],
		["Monthly burn", _money(company.get("monthlyBurnCents", 0))], ["Runway", "%.1f months" % float(k.get("runwayMonths", 0))],
		["Market share", MoneyFormat.format_bp_percent(int(k.get("marketShareBp", 0)))], ["Personal cash", _money(me.get("personalCashCents", 0))],
	]))
	if company.get("payrollOverdueSinceDay") != null:
		_content.add_child(_label("Payroll overdue since day %d — the company goes bankrupt after 60 days." % int(company.get("payrollOverdueSinceDay")), 15, BAD))
	_content.add_child(_title("Income statement"))
	var rows: Array = [["", "This month", "Since founding"]]
	for pair: Array in [["Revenue", "revenueCents"], ["Cost of revenue", "costOfRevenueCents"], ["Gross profit", "grossProfitCents"], ["Operating expenses", "operatingExpensesCents"], ["Operating profit", "operatingProfitCents"], ["Net income", "netIncomeCents"]]:
		rows.append([pair[0], _money(month.get(pair[1], 0)), _money(total.get(pair[1], 0))])
	_content.add_child(_table(rows))
	_content.add_child(_title("Balance sheet"))
	_content.add_child(_grid([
		["Receivables", _money(bal.get("receivablesCents", 0))], ["Payables", _money(bal.get("payablesCents", 0))],
		["Accrued payroll", _money(bal.get("accruedPayrollCents", 0))], ["Share capital", _money(bal.get("shareCapitalCents", 0))],
	]))
	_content.add_child(_title("Investors — you own %s" % MoneyFormat.format_bp_percent(int(company.get("founderStakeBp", 10000)))))
	for offer: Dictionary in company.get("offers", []):
		var oid: String = str(offer.get("id"))
		_content.add_child(_row([_label("%s offers %s for %s (pre-money %s), until day %d" % [offer.get("investorName"), _money(offer.get("amountCents", 0)), MoneyFormat.format_bp_percent(int(offer.get("stakeBp", 0))), _money(offer.get("preMoneyCents", 0)), int(offer.get("expiresDay", 0))], 15, TEXT),
			_button("Accept", func() -> void: api.send_command({"type": "ACCEPT_OFFER", "offerId": oid})),
			_button("Decline", func() -> void: api.send_command({"type": "DECLINE_OFFER", "offerId": oid}))]))
	for loan: Dictionary in company.get("loans", []):
		_content.add_child(_label("Bank loan: %s outstanding of %s, %d / %d instalments paid, 8%% a year" % [_money(loan.get("outstandingCents", 0)), _money(loan.get("principalCents", 0)), int(loan.get("monthsPaid", 0)), int(loan.get("termMonths", 24))], 15, TEXT))
	var loan_spin: SpinBox = _euros_spin(1_000, 100_000, 5_000)
	_content.add_child(_row([_label("Bank loan (up to 6 months of MRR, 24 months at 8%)", 15, TEXT), loan_spin,
		_button("Borrow", func() -> void: api.send_command({"type": "REQUEST_LOAN", "amountCents": int(loan_spin.value) * 100}))]))
	for inv: Dictionary in company.get("investors", []):
		var aid: String = str(inv.get("id"))
		var amount_spin: SpinBox = _euros_spin(int(inv.get("amountMinCents", 0)) / 100, int(inv.get("amountMaxCents", 0)) / 100, int(inv.get("amountMinCents", 0)) / 100)
		_content.add_child(_row([_label("%s (%s – %s)" % [inv.get("name"), _money(inv.get("amountMinCents", 0)), _money(inv.get("amountMaxCents", 0))], 15, TEXT), amount_spin,
			_button("Pitch", func() -> void: api.send_command({"type": "REQUEST_FINANCING", "archetypeId": aid, "amountCents": int(amount_spin.value) * 100}))]))


func _product_view(s: Dictionary) -> void:
	var company: Variant = s.get("company")
	if not company is Dictionary:
		_content.add_child(_label("Create a company first (Company tab).", 16, MUTED))
		return
	var products: Array = company.get("products", [])
	for p: Dictionary in products:
		_content.add_child(_title("%s — %s" % [p.get("name"), str(p.get("status")).replace("_", " ")]))
		var segs: Array = p.get("segments", [])
		var customers: Dictionary = p.get("customers", {})
		var awareness: Dictionary = p.get("awarenessBp", {})
		var lines: Array = [["Segment", "Customers", "Awareness"]]
		for seg: String in segs:
			lines.append([seg.replace("_", " "), str(int(customers.get(seg, 0))), MoneyFormat.format_bp_percent(int(awareness.get(seg, 0)))])
		_content.add_child(_label("Quality %d / 1000 · price %s per month" % [int(p.get("quality", 0)), _money(p.get("priceCents", 0))], 16, TEXT))
		_content.add_child(_table(lines))
		var pid: String = str(p.get("id"))
		var price: SpinBox = _euros_spin(1, 2_000, int(p.get("priceCents", 0)) / 100)
		_content.add_child(_row([_label("Price (€ / month)", 15, TEXT), price, _button("Set price", func() -> void:
			api.send_command({"type": "SET_PRODUCT_PRICE", "productId": pid, "priceCents": int(price.value) * 100}))]))
		var budget: SpinBox = _euros_spin(0, 5_000, int(p.get("marketingDailyCents", 0)) / 100)
		_content.add_child(_row([_label("Marketing (€ / day)", 15, TEXT), budget, _button("Set budget", func() -> void:
			api.send_command({"type": "SET_MARKETING_BUDGET", "productId": pid, "dailyBudgetCents": int(budget.value) * 100}))]))
		if p.get("status") == "in_development":
			var launch: Button = _button("Launch product", func() -> void: api.send_command({"type": "LAUNCH_PRODUCT", "productId": pid}))
			launch.disabled = int(p.get("quality", 0)) < 150
			_content.add_child(_row([launch, _label("Needs quality 150. Development is done by you and your developers every day.", 14, MUTED)]))
	if products.size() > 0:
		_content.add_child(_title("Outsourced development"))
		var outsourced: SpinBox = _euros_spin(0, 20_000, int(company.get("outsourcedMonthlyCents", 0)) / 100)
		_content.add_child(_row([_label("Agency budget (€ / month)", 15, TEXT), outsourced, _button("Set budget", func() -> void:
			api.send_command({"type": "SET_OUTSOURCED_DEV_BUDGET", "monthlyBudgetCents": int(outsourced.value) * 100}))]))
		_content.add_child(_label("Paid daily from company cash: €30 per development point up to €3,000 a month, €45 above. Skipped on days the company cannot pay.", 14, MUTED))
	if products.size() < 3:
		_content.add_child(_title("New SaaS product"))
		var name_edit: LineEdit = LineEdit.new()
		name_edit.placeholder_text = "Product name"
		name_edit.custom_minimum_size.x = 320
		name_edit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_content.add_child(name_edit)
		var checks: Array[CheckBox] = []
		var row: HBoxContainer = HBoxContainer.new()
		for seg: String in SEGMENTS:
			var c: CheckBox = CheckBox.new()
			c.text = seg.replace("_", " ")
			c.button_pressed = seg == "freelancers"
			checks.append(c)
			row.add_child(c)
		_content.add_child(row)
		var price_new: SpinBox = _euros_spin(1, 2_000, 19)
		_content.add_child(_row([_label("Price (€ / month)", 15, TEXT), price_new]))
		_content.add_child(_button("Create product", func() -> void:
			var chosen: Array[String] = []
			for i: int in range(SEGMENTS.size()):
				if checks[i].button_pressed:
					chosen.append(SEGMENTS[i])
			api.send_command({"type": "CREATE_PRODUCT", "name": name_edit.text, "segments": chosen, "priceCents": int(price_new.value) * 100})))


func _team_view(s: Dictionary) -> void:
	var company: Variant = s.get("company")
	if not company is Dictionary:
		_content.add_child(_label("Create a company first (Company tab).", 16, MUTED))
		return
	_content.add_child(_title("Your team"))
	var employees: Array = company.get("employees", [])
	if employees.is_empty():
		_content.add_child(_label("Just you. Hiring costs one month of salary as a recruitment fee; payroll adds 30% employer costs. Pay above the market raises motivation; a pay cut hurts it at once.", 15, MUTED))
	for e: Dictionary in employees:
		var eid: String = str(e.get("id"))
		_content.add_child(_row([_label("%s · %s · skill %d · motivation %d · %s / month" % [e.get("name"), str(e.get("role")).replace("_", " "), int(e.get("skill")), int(e.get("motivation")), _money(e.get("salaryCents", 0))], 15, TEXT),
			_button("Fire", func() -> void: api.send_command({"type": "FIRE_EMPLOYEE", "employeeId": eid}))]))
		var salary: SpinBox = _euros_spin(1_000, 15_000, int(e.get("salaryCents", 0)) / 100)
		_content.add_child(_row([_label("Monthly salary (€)", 14, MUTED), salary, _button("Set salary", func() -> void:
			api.send_command({"type": "SET_EMPLOYEE_SALARY", "employeeId": eid, "salaryCents": int(salary.value) * 100}))]))
	_content.add_child(_title("Candidates (shared with every company)"))
	for c: Dictionary in s.get("candidates", []):
		var cid: String = str(c.get("id"))
		_content.add_child(_row([_label("%s · %s · skill %d · %d yrs · asks %s" % [c.get("name"), str(c.get("role")).replace("_", " "), int(c.get("skill")), int(c.get("experienceYears")), _money(c.get("askingSalaryCents", 0))], 15, TEXT),
			_button("Hire", func() -> void: api.send_command({"type": "HIRE_CANDIDATE", "candidateId": cid}))]))


func _market_view(s: Dictionary) -> void:
	for seg: Dictionary in s.get("market", []):
		_content.add_child(_title("%s — %d potential customers" % [seg.get("name"), int(seg.get("potentialCustomers", 0))]))
		_content.add_child(_label("Reference price %s · quality expected %d · sales team: %s" % [_money(seg.get("referencePriceCents", 0)), int(seg.get("qualityExpectation", 0)), seg.get("salesRequirement")], 14, MUTED))
		var rows: Array = [["Product", "Company", "Price", "Customers"]]
		for p: Dictionary in seg.get("products", []):
			rows.append([p.get("name"), p.get("company"), _money(p.get("priceCents", 0)), str(int(p.get("customers", 0)))])
		_content.add_child(_table(rows))


func _rankings_view(s: Dictionary) -> void:
	var r: Dictionary = s.get("rankings", {})
	_content.add_child(_title("Season ranking"))
	var rows: Array = [["#", "Company", "Founder", "Score", "MRR", "Valuation", "Share"]]
	for row: Dictionary in r.get("overall", []):
		var tag: String = " (you)" if row.get("isMe") else (" · AI" if row.get("kind") == "ai" else "")
		var status: String = " · bankrupt" if row.get("status") == "bankrupt" else ""
		rows.append([str(int(row.get("rank"))), str(row.get("companyName")) + tag + status, row.get("founder"), str(int(row.get("score"))), _money(row.get("mrrCents", 0)), _money(row.get("valuationCents", 0)), MoneyFormat.format_bp_percent(int(row.get("marketShareBp", 0)))])
	_content.add_child(_table(rows))
	var secondary: Dictionary = r.get("secondary", {})
	for key: String in secondary.keys():
		var list: Array = secondary[key]
		if not list.is_empty():
			_content.add_child(_label("%s: %s" % [key.replace("_", " ").capitalize(), list[0].get("companyName")], 15, TEXT))
	var archive: Array = s.get("archive", [])
	if not archive.is_empty():
		_content.add_child(_title("Past seasons"))
		for a: Dictionary in archive:
			var ranks: Array = a.get("rankings", [])
			if not ranks.is_empty():
				_content.add_child(_label("%s — winner: %s" % [a.get("seasonId"), ranks[0].get("companyName")], 15, MUTED))


func _news_view(s: Dictionary) -> void:
	_content.add_child(_title("Market events"))
	var events: Array = s.get("events", [])
	if events.is_empty():
		_content.add_child(_label("No active event.", 15, MUTED))
	for e: Dictionary in events:
		_content.add_child(_label("%s — %s (until day %d)" % [e.get("name"), e.get("description"), int(e.get("endDay"))], 15, TEXT))
	_content.add_child(_title("News"))
	for n: Dictionary in s.get("news", []):
		_content.add_child(_label("Day %d · %s" % [int(n.get("day")), n.get("text")], 15, TEXT))


func _on_command(result: Dictionary) -> void:
	if result.get("ok", false):
		_toast.add_theme_color_override("font_color", GOOD)
		_toast.text = "Done."
	else:
		_toast.add_theme_color_override("font_color", BAD)
		_toast.text = str(result.get("message", "Refused"))
	_refresh(true)


# ------------------------------------------------------------------ widgets
func _money(v: Variant) -> String:
	return MoneyFormat.format_cents(int(v))


func _label(text: String, size_px: int, color: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	return l


func _title(text: String) -> Label:
	var l: Label = _label(text, 19, ACCENT)
	return l


func _button(text: String, action: Callable) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(action)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.custom_minimum_size = Vector2(120, 34)
	return b


func _euros_spin(min_value: int, max_value: int, value: int) -> SpinBox:
	var sp: SpinBox = SpinBox.new()
	sp.min_value = min_value
	sp.max_value = max_value
	sp.value = value
	sp.custom_minimum_size.x = 140
	return sp


func _row(children: Array) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	for c: Control in children:
		if c is Label:
			c.custom_minimum_size.x = maxf(c.custom_minimum_size.x, 300.0)
		row.add_child(c)
	return row


func _grid(pairs: Array) -> GridContainer:
	var g: GridContainer = GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 28)
	for pair: Array in pairs:
		for cell: Label in [_label(str(pair[0]), 14, MUTED), _label(str(pair[1]), 18, TEXT)]:
			cell.autowrap_mode = TextServer.AUTOWRAP_OFF
			g.add_child(cell)
	return g


func _table(rows: Array) -> GridContainer:
	var g: GridContainer = GridContainer.new()
	g.columns = (rows[0] as Array).size()
	g.add_theme_constant_override("h_separation", 26)
	for i: int in range(rows.size()):
		for cell: Variant in rows[i]:
			var cell_label: Label = _label(str(cell), 14 if i == 0 else 15, MUTED if i == 0 else TEXT)
			cell_label.autowrap_mode = TextServer.AUTOWRAP_OFF
			g.add_child(cell_label)
	return g

extends TestCase
## The ten desktop apps rendered against sample server views: content, empty states and the
## exact commands their buttons send (money always in integer cents).

var _sent: Array[Dictionary] = []
var _went: Array[String] = []


func _make(script_class: GDScript, view: Dictionary) -> UIApp:
	var app: UIApp = script_class.new()
	app.command_requested.connect(func(c: Dictionary, _ok: String) -> void: _sent.append(c))
	app.navigate.connect(func(target: String) -> void: _went.append(target))
	app.render(view, true)
	return app


func _apps() -> Array[GDScript]:
	return [DashboardApp, CompanyApp, ProductApp, TeamApp, MarketApp, FinanceApp, InvestorsApp, RankingsApp, SeasonsApp, NewsApp]


func test_every_app_renders_a_full_view() -> void:
	for script_class: GDScript in _apps():
		var app: UIApp = _make(script_class, UIFixture.state())
		assert_true(app.get_child_count() > 0, "%s renders content" % app.app_title)
		assert_true(app.app_title != "" and app.app_icon != "" and app.app_subtitle != "", "%s has metadata" % app.app_id)
		assert_true(UIIcons.get_icon(app.app_icon) != null, "%s icon exists" % app.app_id)
		app.free()


func test_every_app_has_an_explicit_empty_state_without_a_company() -> void:
	for script_class: GDScript in _apps():
		var app: UIApp = _make(script_class, UIFixture.state_without_company())
		assert_true(app.get_child_count() > 0, "%s renders without a company" % app.app_title)
		app.free()
	for script_class: GDScript in [ProductApp, TeamApp, FinanceApp, InvestorsApp]:
		var app: UIApp = _make(script_class, UIFixture.state_without_company())
		assert_true(UIFixture.all_text(app).contains("No company yet"), "%s explains that a company is needed" % app.app_title)
		app.free()


func test_apps_show_waiting_state_before_the_first_view() -> void:
	var app: UIApp = _make(DashboardApp, {})
	assert_true(UIFixture.all_text(app).contains("Waiting for the server"), "no data, no invented numbers")
	app.free()


func test_dashboard_shows_live_numbers_and_alerts() -> void:
	var app: UIApp = _make(DashboardApp, UIFixture.state())
	var text: String = UIFixture.all_text(app)
	for expected: String in ["€9,000.00", "€800.00", "24", "8.5 months", "#2", "1 investor offer waiting", "Beacon Mail is ready to launch", "Leaderboard"]:
		assert_true(text.contains(expected), "dashboard shows %s" % expected)
	app.free()


func test_dashboard_without_history_has_no_chart_points() -> void:
	var view: Dictionary = UIFixture.state()
	view.company.history = []
	var app: UIApp = _make(DashboardApp, view)
	assert_true(UIFixture.all_text(app).contains("Burn"), "kpis still render")
	app.free()


func test_company_found_form_sends_integer_cents() -> void:
	_sent.clear()
	var app: UIApp = _make(CompanyApp, UIFixture.state_without_company())
	var spins: Array[SpinBox] = UIFixture.find_spins(app)
	assert_eq(spins.size(), 1, "one contribution field")
	spins[0].value = 900
	UIFixture.find_buttons(app, "Create company")[0].pressed.emit()
	assert_eq(_sent.size(), 1, "one command")
	assert_eq(_sent[0].type, "CREATE_COMPANY", "type")
	assert_eq(int(_sent[0].contributionCents), 90_000, "euros become cents")
	app.free()


func test_company_cap_table_and_top_up() -> void:
	_sent.clear()
	var app: UIApp = _make(CompanyApp, UIFixture.state())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("70.00%") and text.contains("30.00%"), "founder and outside stakes")
	var spins: Array[SpinBox] = UIFixture.find_spins(app)
	spins[0].value = 300
	UIFixture.find_buttons(app, "Contribute")[0].pressed.emit()
	assert_eq(_sent[0].type, "TOP_UP_CAPITAL", "top up")
	assert_eq(int(_sent[0].amountCents), 30_000, "cents")
	app.free()


func test_product_actions_send_the_right_commands() -> void:
	_sent.clear()
	var app: UIApp = _make(ProductApp, UIFixture.state())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("Beacon CRM") and text.contains("467 / 1000") and text.contains("Freelancers"), "product details")
	UIFixture.find_buttons(app, "Set price")[0].pressed.emit()
	assert_eq(_sent[0].type, "SET_PRODUCT_PRICE", "price")
	assert_eq(int(_sent[0].priceCents), 2900, "unchanged price is sent back in cents")
	UIFixture.find_buttons(app, "Launch product")[0].pressed.emit()
	assert_eq(_sent[1].type, "LAUNCH_PRODUCT", "launch")
	assert_eq(str(_sent[1].productId), "product_2", "the development product")
	assert_false(UIFixture.find_buttons(app, "Launch product")[0].disabled, "quality 180 allows launch")
	app.free()


func test_launch_is_disabled_below_the_quality_threshold() -> void:
	var view: Dictionary = UIFixture.state()
	view.company.products[1].quality = 60
	var app: UIApp = _make(ProductApp, view)
	assert_true(UIFixture.find_buttons(app, "Launch product")[0].disabled, "needs quality 150")
	app.free()


func test_create_product_sends_chosen_segments() -> void:
	_sent.clear()
	var view: Dictionary = UIFixture.state()
	view.company.products = []
	var app: UIApp = _make(ProductApp, view)
	assert_true(UIFixture.all_text(app).contains("No product yet"), "empty state")
	UIFixture.find_buttons(app, "Create product")[0].pressed.emit()
	assert_eq(_sent[0].type, "CREATE_PRODUCT", "create")
	assert_eq(_sent[0].segments, ["freelancers"], "first segment preselected")
	assert_eq(int(_sent[0].priceCents), 1900, "default price in cents")
	app.free()


func test_team_hire_and_two_step_fire() -> void:
	_sent.clear()
	var app: UIApp = _make(TeamApp, UIFixture.state())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("Luca Singh") and text.contains("91.00%") and text.contains("Valentina Dlamini"), "team and candidates")
	UIFixture.find_buttons(app, "Hire")[0].pressed.emit()
	assert_eq(_sent[0].type, "HIRE_CANDIDATE", "hire")
	assert_eq(str(_sent[0].candidateId), "cand_1", "best skill first")
	var fire: Button = UIFixture.find_buttons(app, "Fire")[0]
	fire.pressed.emit()
	assert_eq(_sent.size(), 1, "firing needs a confirmation")
	fire.pressed.emit()
	assert_eq(_sent[1].type, "FIRE_EMPLOYEE", "fire after confirmation")
	UIFixture.find_buttons(app, "Set")[0].pressed.emit()
	assert_eq(_sent[2].type, "SET_EMPLOYEE_SALARY", "salary")
	assert_eq(int(_sent[2].salaryCents), 500_000, "salary in cents")
	app.free()


func test_team_empty_states() -> void:
	var view: Dictionary = UIFixture.state()
	view.company.employees = []
	view.candidates = []
	var app: UIApp = _make(TeamApp, view)
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("Just you for now") and text.contains("No candidates"), "explicit empty states")
	app.free()


func test_market_marks_the_players_product() -> void:
	var app: UIApp = _make(MarketApp, UIFixture.state())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("Plumeline Solo") and text.contains("You") and text.contains("124,884"), "market content")
	assert_true(text.contains("No live product competes here yet"), "empty segment")
	app.free()


func test_finance_loan_request_sends_cents() -> void:
	_sent.clear()
	var app: UIApp = _make(FinanceApp, UIFixture.state())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("-€5,090.00") and text.contains("€4,000.00") and text.contains("5 / 24"), "statement and loan")
	UIFixture.find_buttons(app, "Request loan")[0].pressed.emit()
	assert_eq(_sent[0].type, "REQUEST_LOAN", "loan")
	assert_eq(int(_sent[0].amountCents), 500_000, "default 5,000 euros in cents")
	app.free()


func test_investor_offer_and_pitch_commands() -> void:
	_sent.clear()
	var app: UIApp = _make(InvestorsApp, UIFixture.state())
	UIFixture.find_buttons(app, "Accept")[0].pressed.emit()
	UIFixture.find_buttons(app, "Decline")[0].pressed.emit()
	UIFixture.find_buttons(app, "Pitch")[0].pressed.emit()
	assert_eq(_sent[0], {"type": "ACCEPT_OFFER", "offerId": "offer_1"}, "accept")
	assert_eq(_sent[1], {"type": "DECLINE_OFFER", "offerId": "offer_1"}, "decline")
	assert_eq(_sent[2].type, "REQUEST_FINANCING", "pitch")
	assert_eq(int(_sent[2].amountCents), 2_500_000, "pitch at the investor minimum, in cents")
	app.free()


func test_rankings_news_and_empty_news() -> void:
	var rankings: UIApp = _make(RankingsApp, UIFixture.state())
	var text: String = UIFixture.all_text(rankings)
	assert_true(text.contains("Northwind Labs") and text.contains("Soren Nguyen") and text.contains("100.00%") and text.contains("season_0"), "rankings content")
	rankings.free()
	var view: Dictionary = UIFixture.state()
	view.events = []
	view.news = []
	var news: UIApp = _make(NewsApp, view)
	assert_true(UIFixture.all_text(news).contains("No active event") and UIFixture.all_text(news).contains("Nothing to report yet"), "news empty states")
	news.free()


func test_empty_state_action_navigates() -> void:
	_went.clear()
	var app: UIApp = _make(ProductApp, UIFixture.state_without_company())
	UIFixture.find_buttons(app, "Found a company")[0].pressed.emit()
	assert_eq(_went, ["company"], "empty state leads to the company app")
	app.free()


func test_render_skips_identical_views_and_keeps_drafts() -> void:
	var app: UIApp = _make(CompanyApp, UIFixture.state_without_company())
	var first: Node = app.get_child(app.get_child_count() - 1)
	app.render(UIFixture.state_without_company())
	assert_true(app.get_child(app.get_child_count() - 1) == first, "same view does not rebuild")
	var name_edit: LineEdit = _company_name_edit(app)
	name_edit.text_changed.emit("Acme")
	var changed: Dictionary = UIFixture.state_without_company()
	changed.day = 251
	app.render(changed)
	assert_eq(_company_name_edit(app).text, "Acme", "typed name survives a rebuild")
	app.free()


func _company_name_edit(app: Node) -> LineEdit:
	for edit: Node in app.find_children("*", "LineEdit", true, false):
		if (edit as LineEdit).placeholder_text == "Company name":
			return edit as LineEdit
	return null

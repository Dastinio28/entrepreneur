extends TestCase
## Round 3 UI: limits and prices read from the server's `rules.company/loans/outsourcing/seats`,
## and the seat status line. Each is checked with the fields present and absent.


func _app(script_class: GDScript, view: Dictionary) -> UIApp:
	var app: UIApp = script_class.new()
	app.render(view, true)
	return app


func test_incorporation_fee_comes_from_rules() -> void:
	var v: Dictionary = UISampleData.state_without_company()
	v["rules"] = {"company": {"incorporationFeeCents": 40_000, "minCapitalCents": 150_000}}
	assert_eq(UIViewModel.incorporation_fee(v).cents, 40_000, "fee from the server")
	assert_true(bool(UIViewModel.incorporation_fee(v).known), "fee known")
	assert_eq(UIViewModel.min_contribution(v).cents, 150_000, "minimum contribution")
	var text: String = UIFixture.all_text(_app(CompanyApp, v))
	assert_true(text.contains("€400.00 of it pays the incorporation fee"), "fee shown from rules")
	assert_false(text.contains("€250"), "no hard-coded fee")


func test_without_company_rules_no_fee_is_claimed() -> void:
	var v: Dictionary = UISampleData.state_without_company()
	assert_false(bool(UIViewModel.incorporation_fee(v).known), "fee unknown")
	assert_false(UIFixture.all_text(_app(CompanyApp, v)).contains("incorporation fee"), "no invented fee")


func test_loan_terms_come_from_rules() -> void:
	var v: Dictionary = UISampleData.state_v2()
	v["rules"]["loans"] = {"minPrincipalCents": 200_000, "maxPrincipalCents": 5_000_000, "termMonths": [12, 36], "annualRateBp": 950}
	var lr: Dictionary = UIViewModel.loan_rules(v)
	assert_eq(lr.minCents, 200_000, "min principal")
	assert_eq(lr.terms, [12, 36], "terms")
	var text: String = UIFixture.all_text(_app(FinanceApp, v))
	assert_true(text.contains("€2,000.00 to €50,000.00"), "range shown")
	assert_true(text.contains("12 / 36 months"), "terms shown")
	assert_true(text.contains("9.50% a year") or text.contains("9.5% a year"), "rate shown: %s" % text)
	assert_false(text.contains("6 months of MRR"), "no hard-coded loan text")


func test_loan_card_without_rules_claims_nothing() -> void:
	var v: Dictionary = UISampleData.state()
	var text: String = UIFixture.all_text(_app(FinanceApp, v))
	assert_false(text.contains("a year"), "no invented rate")
	assert_false(text.contains("24 months"), "no invented term")


func test_agency_cap_and_prices_come_from_rules() -> void:
	var v: Dictionary = UISampleData.state_v2()
	v["rules"]["outsourcing"] = {"maxMonthlyCents": 1_500_000, "tiers": [{"upToPoints": 100, "centsPerPoint": 2_500}, {"upToPoints": null, "centsPerPoint": 4_000}]}
	assert_eq(UIViewModel.outsourcing_max(v).cents, 1_500_000, "cap")
	var pricing: String = UIViewModel.outsourcing_pricing_text(v)
	assert_true(pricing.contains("€25.00 per development point up to 100 points"), "first tier: %s" % pricing)
	assert_true(pricing.contains("€40.00 per point above that"), "second tier: %s" % pricing)
	var text: String = UIFixture.all_text(_app(ProductApp, v))
	assert_true(text.contains("Maximum budget €15,000.00 a month"), "cap shown")
	assert_false(text.contains("€3,000 a month, €45 above"), "no hard-coded pricing")


func test_agency_without_rules_shows_no_prices() -> void:
	var v: Dictionary = UISampleData.state()
	assert_false(bool(UIViewModel.outsourcing_max(v).known), "cap unknown")
	assert_eq(UIViewModel.outsourcing_pricing_text(v), "", "no price text")


func test_seat_status_text() -> void:
	var v: Dictionary = UISampleData.state_v2()
	v["day"] = 3
	assert_eq(UIViewModel.seats_text(v), "8 companies · 1 human · 7 AI · registration closes day 14", "line")
	v["day"] = 20
	assert_true(UIViewModel.seats_text(v).ends_with("registration closed"), "closed after the window")
	v["seats"] = {"total": 8, "humans": 2, "ai": 5, "open": 1, "registrationEndsDay": 14}
	assert_true(UIViewModel.seats_text(v).contains("1 open"), "open seat shown")
	assert_eq(UIViewModel.seats_text(UISampleData.state()), "", "absent: nothing shown")


func test_seat_status_is_shown_in_rankings_and_dashboard() -> void:
	var v: Dictionary = UISampleData.state_v2()
	v["day"] = 3
	assert_true(UIFixture.all_text(_app(RankingsApp, v)).contains("8 companies · 1 human · 7 AI"), "rankings banner")
	assert_true(UIFixture.all_text(_app(DashboardApp, v)).contains("8 companies · 1 human · 7 AI"), "dashboard subtitle")
	assert_false(UIFixture.all_text(_app(RankingsApp, UISampleData.state())).contains("Season seats"), "no banner without seats")

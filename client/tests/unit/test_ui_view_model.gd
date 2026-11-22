extends TestCase
## UIViewModel: reading the participant view without inventing data.


func test_company_and_empty_states() -> void:
	assert_true(UIViewModel.has_company(UIFixture.state()), "company present")
	assert_false(UIViewModel.has_company(UIFixture.state_without_company()), "company null")
	assert_false(UIViewModel.has_company({}), "empty state")
	assert_eq(UIViewModel.alerts(UIFixture.state_without_company()).size(), 0, "no alerts without a company")
	assert_eq(UIViewModel.series(UIFixture.state_without_company(), "mrrCents").size(), 0, "no history without a company")


func test_series_and_labels_follow_history() -> void:
	var s: Dictionary = UIFixture.state()
	assert_eq(UIViewModel.series(s, "mrrCents"), [10_000, 20_000, 30_000, 40_000, 50_000, 60_000], "mrr series")
	assert_eq(UIViewModel.series(s, "customers").size(), 6, "customers series")
	assert_eq(UIViewModel.month_labels(s)[2], "Month 3", "labels")


func test_delta_since_last_close() -> void:
	var s: Dictionary = UIFixture.state()
	assert_eq(UIViewModel.delta_since_close(s, 80_000, "mrrCents"), 20_000, "mrr grew since last close")
	s.company.history = []
	assert_true(UIViewModel.delta_since_close(s, 80_000, "mrrCents") == null, "no snapshot, no delta")


func test_rank_lookup() -> void:
	var rank: Dictionary = UIViewModel.my_rank(UIFixture.state())
	assert_eq(int(rank.rank), 2, "my rank")
	assert_eq(int(rank.total), 2, "field size")
	assert_eq(int(rank.score), 287, "score")
	assert_true(UIViewModel.my_rank(UIFixture.state_without_company()).is_empty(), "no rank without rows")


func test_alert_for_offers_and_launchable_product() -> void:
	var alerts: Array[Dictionary] = UIViewModel.alerts(UIFixture.state())
	var titles: PackedStringArray = PackedStringArray()
	for a: Dictionary in alerts:
		titles.append(str(a.title))
	assert_true(titles.has("1 investor offer waiting"), "offer alert")
	assert_true(titles.has("Beacon Mail is ready to launch"), "launch alert")
	assert_false(titles.has("Low runway"), "healthy runway raises no alert")


func test_alerts_for_overdue_payroll_and_low_runway() -> void:
	var s: Dictionary = UIFixture.state()
	s.company.payrollOverdueSinceDay = 230
	s.company.kpis.runwayMonths = 0.6
	var alerts: Array[Dictionary] = UIViewModel.alerts(s)
	assert_eq(str(alerts[0].tone), "bad", "most urgent first")
	assert_eq(str(alerts[0].title), "Payroll overdue", "payroll")
	assert_true(str(alerts[0].text).contains("in 40 days"), "days left before bankruptcy")
	assert_eq(str(alerts[1].title), "Cash is almost gone", "critical runway")
	s.company.kpis.runwayMonths = 2.0
	s.company.payrollOverdueSinceDay = null
	assert_eq(str(UIViewModel.alerts(s)[0].title), "Low runway", "low runway warns")
	s.company.kpis.runwayMonths = 99.0
	for a: Dictionary in UIViewModel.alerts(s):
		assert_false(str(a.title).contains("runway"), "self-funded company has no runway alert")


func test_bankrupt_company_shows_only_the_bankruptcy_alert() -> void:
	var s: Dictionary = UIFixture.state()
	s.company.status = "bankrupt"
	var alerts: Array[Dictionary] = UIViewModel.alerts(s)
	assert_eq(alerts.size(), 1, "one alert")
	assert_eq(str(alerts[0].title), "Company bankrupt", "bankrupt")


func test_text_helpers() -> void:
	assert_eq(UIViewModel.runway_text(99.0), "No cash burn", "self-funded")
	assert_eq(UIViewModel.runway_text(8.5), "8.5 months", "months")
	assert_eq(UIViewModel.day_text({"day": 12, "endDay": 720}), "Day 12 / 720", "day")
	assert_eq(UIViewModel.segment_name(UIFixture.state(), "small_business"), "Small businesses", "named by the view")
	assert_eq(UIViewModel.segment_name({}, "medium_business"), "Medium business", "fallback")
	assert_eq(UIViewModel.onboarding_target("Step 5 of 5 — Hire your first employee in the Team app"), "team", "team step")
	assert_eq(UIViewModel.onboarding_target("Step 2 of 5 — Create your first SaaS product in the Product app"), "product", "product step")

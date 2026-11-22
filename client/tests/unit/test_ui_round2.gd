extends TestCase
## Round 2 UI: server rules in the forms, hiring offers, command wording, the notification centre,
## secondary rankings, the season-end modal and the Seasons app. Each is checked with the server
## fields present and absent: absent means an explicit empty state or the previous behaviour.

var _sent: Array[Dictionary] = []


class FakeApi extends ApiClient:
	var sent: Array[Dictionary] = []

	func send_command(command: Dictionary) -> void:
		sent.append(command)


func _app(script_class: GDScript, view: Dictionary) -> UIApp:
	var app: UIApp = script_class.new()
	app.command_requested.connect(func(c: Dictionary, _ok: String) -> void: _sent.append(c))
	app.render(view, true)
	return app


func _shell(api: FakeApi) -> ComputerUI:
	var shell: ComputerUI = ComputerUI.new()
	shell._ready()
	shell.setup(api)
	return shell


func _feed(api: FakeApi, view: Dictionary) -> void:
	api.state = view
	api.state_updated.emit(view)


# ------------------------------------------------------------------ rules
func test_view_model_reads_rules_and_falls_back_without_them() -> void:
	var v: Dictionary = UISampleData.state_v2()
	assert_true(UIViewModel.has_rules(v), "rules present")
	assert_eq(UIViewModel.rule_int(v, "maxProductsPerCompany", 9), 3, "rule value")
	assert_eq(UIViewModel.salary_range(v, "developer").minCents, 350_000, "salary minimum")
	assert_true(bool(UIViewModel.salary_range(v, "developer").known), "range known")
	assert_eq(UIViewModel.bankruptcy_days(v), 60, "bankruptcy delay")
	assert_eq(UIViewModel.insolvency_days(v), 30, "insolvency delay")
	assert_eq(UIViewModel.offer_resolution_days(v), 3, "offer resolution")
	var old: Dictionary = UISampleData.state()
	assert_false(UIViewModel.has_rules(old), "no rules block")
	assert_false(UIViewModel.has_rule(old, "maxProductsPerCompany"), "limit is not claimed as a fact")
	assert_false(bool(UIViewModel.salary_range(old, "developer").known), "range unknown")
	assert_eq(UIViewModel.insolvency_days(old), -1, "unknown insolvency delay")
	assert_eq(UIViewModel.delay_label("insolvencyGraceDays"), "Insolvency grace", "delay names read well")


func test_product_limits_follow_the_server_rules() -> void:
	var v: Dictionary = UISampleData.state_v2()
	v.rules.maxPriceCents = 50_000
	v.rules.minPriceCents = 500
	v.rules.maxDailyMarketingCents = 120_000
	var app: UIApp = _app(ProductApp, v)
	var maxima: Array = []
	for spin: SpinBox in UIFixture.find_spins(app):
		maxima.append(int(spin.max_value))
	assert_true(maxima.has(500), "price cap from rules (euros)")
	assert_true(maxima.has(1200), "marketing cap from rules")
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("Allowed: €5.00 to €500.00"), "price range shown")
	assert_true(text.contains("Up to €1,200.00 per day"), "marketing cap shown")
	app.free()


func test_product_limit_reached_uses_rules_and_shows_the_reason() -> void:
	var v: Dictionary = UISampleData.state_v2()
	v.rules.maxProductsPerCompany = 2
	var app: UIApp = _app(ProductApp, v)
	assert_false(UIFixture.all_text(app).contains("New SaaS product"), "no creation form at the cap")
	assert_true(UIFixture.all_text(app).contains("maximum of 2 products"), "reason shown")
	app.free()
	var old: UIApp = _app(ProductApp, UISampleData.state())
	assert_true(UIFixture.all_text(old).contains("New SaaS product"), "without rules the form stays available")
	assert_false(UIFixture.all_text(old).contains("Allowed:"), "and no invented range")
	old.free()


func test_finance_lists_the_distress_delays_from_the_rules() -> void:
	var app: UIApp = _app(FinanceApp, UISampleData.state_v2())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("If the company cannot pay") and text.contains("Insolvency grace") and text.contains("30 days"), "delays listed")
	app.free()
	var late: Dictionary = UISampleData.state_v2()
	late.company.payrollOverdueSinceDay = 240
	var countdown: UIApp = _app(FinanceApp, late)
	assert_true(UIFixture.all_text(countdown).contains("(50 left)"), "countdown to bankruptcy")
	countdown.free()
	var old: UIApp = _app(FinanceApp, UISampleData.state())
	assert_false(UIFixture.all_text(old).contains("If the company cannot pay"), "no rules, no timeline")
	old.free()


func test_alerts_use_the_bankruptcy_delay_from_the_rules() -> void:
	var v: Dictionary = UISampleData.state_v2()
	v.rules.bankruptcy.bankruptcyDays = 45
	v.company.payrollOverdueSinceDay = 240
	var alerts: Array[Dictionary] = UIViewModel.alerts(v)
	var overdue: Dictionary = alerts[0]
	assert_true(str(overdue.text).contains("in 35 days"), "45 - 10 days left")


# ------------------------------------------------------------------ hiring offers
func test_team_offer_flow_prefills_the_asking_salary_and_sends_an_offer() -> void:
	_sent.clear()
	var app: UIApp = _app(TeamApp, UISampleData.state_v2())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("Make offer"), "offer button")
	assert_false(UIFixture.find_buttons(app, "Hire").size() > 0, "no instant hire when offers exist")
	assert_true(text.contains("2 competing") and text.contains("None yet"), "competition per candidate")
	assert_true(text.contains("Range €3,000.00 to €8,000.00"), "role range from the rules")
	var button: Button = UIFixture.find_buttons(app, "Make offer")[0]
	var spin: SpinBox = null
	for s: SpinBox in UIFixture.find_spins(app):
		if s.get_parent() == button.get_parent():
			spin = s
	assert_true(spin != null, "salary input beside the button")
	assert_eq(int(spin.value), 7800, "prefilled with the asking salary (Priya, developer: 7,800)")
	assert_eq(int(spin.min_value), 3500, "minimum from the rules")
	assert_eq(int(spin.max_value), 9000, "maximum from the rules")
	spin.value = 8000
	button.pressed.emit()
	assert_eq(_sent.size(), 1, "one command")
	assert_eq(_sent[0], {"type": "MAKE_HIRE_OFFER", "candidateId": "cand_3", "salaryCents": 800_000}, "offer in cents")
	app.free()


func test_offer_salary_is_clamped_into_the_role_range() -> void:
	var v: Dictionary = UISampleData.state_v2()
	v.candidates = [{"id": "c", "name": "Cheap Dev", "role": "developer", "skill": 50, "experienceYears": 1, "askingSalaryCents": 100_000, "competingOffers": 0}]
	var app: UIApp = _app(TeamApp, v)
	var spin: SpinBox = UIFixture.find_spins(app)[UIFixture.find_spins(app).size() - 1]
	assert_eq(int(spin.value), 3500, "an asking salary below the range starts at the minimum")
	app.free()


func test_pending_offers_show_status_resolve_day_and_withdraw() -> void:
	_sent.clear()
	var app: UIApp = _app(TeamApp, UISampleData.state_v2())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("Your hiring offers"), "offers card")
	assert_true(text.contains("Day 252 (in 2 days)"), "resolve day with countdown")
	assert_true(text.contains("Pending") and text.contains("Accepted") and text.contains("Rejected"), "statuses")
	assert_true(text.contains("Offer pending"), "a candidate with my pending offer cannot be offered twice")
	UIFixture.find_buttons(app, "Withdraw")[0].pressed.emit()
	assert_eq(_sent, [{"type": "WITHDRAW_HIRE_OFFER", "offerId": "ho_3"}], "withdraw command")
	app.free()


func test_team_keeps_instant_hiring_while_the_server_field_is_absent() -> void:
	_sent.clear()
	var app: UIApp = _app(TeamApp, UISampleData.state())
	assert_false(UIFixture.all_text(app).contains("Your hiring offers"), "no offers card")
	assert_eq(UIFixture.find_buttons(app, "Make offer").size(), 0, "no offer button")
	UIFixture.find_buttons(app, "Hire")[0].pressed.emit()
	assert_eq(_sent[0].type, "HIRE_CANDIDATE", "old path still works")
	app.free()


func test_competing_offers_unknown_is_not_a_number() -> void:
	var v: Dictionary = UISampleData.state_v2()
	for c: Dictionary in v.candidates:
		c.erase("competingOffers")
	var app: UIApp = _app(TeamApp, v)
	assert_true(UIFixture.all_text(app).contains("Unknown"), "unknown competition is said so")
	app.free()


# ------------------------------------------------------------------ command wording
func test_command_text_names_the_target() -> void:
	var v: Dictionary = UISampleData.state_v2()
	assert_eq(CommandText.success({"ok": true, "type": "LAUNCH_PRODUCT", "targetId": "product_2"}, v), "Product launched: Beacon Mail", "product name")
	assert_eq(CommandText.success({"ok": true, "type": "MAKE_HIRE_OFFER", "targetId": "ho_3"}, v), "Offer sent: Bruno Horvat", "hire offer candidate")
	assert_eq(CommandText.success({"ok": true, "type": "ACCEPT_OFFER", "targetId": "offer_1"}, v), "Investor offer accepted: Business Angel", "investor")
	assert_eq(CommandText.success({"ok": true, "type": "REQUEST_LOAN", "targetId": "loan_9"}, v), "Loan granted", "no name for a loan")
	assert_eq(CommandText.success({"ok": true, "type": "FIRE_EMPLOYEE", "targetId": "gone"}, v), "Employee let go", "unknown target keeps the sentence")


func test_command_text_falls_back_to_message_then_queued_wording() -> void:
	assert_eq(CommandText.success({"ok": true, "type": "NEW_COMMAND", "message": "Did a new thing"}, {}), "Did a new thing", "server message")
	assert_eq(CommandText.success({"ok": true}, {}, "Queued wording"), "Queued wording", "old server: the app's wording")
	assert_eq(CommandText.success({"ok": true}, {}), "Done", "last resort")
	assert_eq(CommandText.failure({"ok": false, "error": {"code": "X", "message": "Price too high"}, "message": "rejected"}), "Price too high", "error.message first")
	assert_eq(CommandText.failure({"ok": false, "message": "Not connected"}), "Not connected", "flat message")
	assert_eq(CommandText.failure({"ok": false}), "The server refused the command.", "default")


func test_shell_toasts_use_type_target_and_error() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	_feed(api, UISampleData.state_v2())
	api.command_finished.emit({"ok": true, "commandId": "c1", "type": "LAUNCH_PRODUCT", "targetId": "product_2", "message": "ok"})
	assert_true(UIFixture.all_text(shell.toast_host()).contains("Product launched: Beacon Mail"), "success toast names the product")
	api.command_finished.emit({"ok": false, "commandId": "c2", "type": "SET_PRODUCT_PRICE", "message": "rejected", "error": {"code": "PRICE_RANGE", "message": "Price must be between €1 and €2,000"}})
	assert_true(UIFixture.all_text(shell.toast_host()).contains("Price must be between"), "error message shown")
	api.free()
	shell.free()


# ------------------------------------------------------------------ notifications
func test_notification_center_dedupes_and_tracks_unread() -> void:
	var center: NotificationCenter = NotificationCenter.new()
	var seen: Array[Dictionary] = center.ingest_snapshot(UISampleData.notifications())
	assert_eq(seen.size(), 0, "the first snapshot only seeds the list")
	assert_eq(center.items.size(), 6, "all kept")
	assert_eq(center.unread_count(), 0, "already-there notifications are read")
	var fresh: Dictionary = {"id": "n_10", "day": 251, "kind": "event", "severity": "info", "title": "T", "body": "B"}
	assert_true(center.push(fresh), "a push is new")
	assert_false(center.push(fresh), "the same id twice is ignored")
	assert_eq(center.ingest_snapshot(UISampleData.notifications() + [fresh]).size(), 0, "the snapshot copy of a pushed id is not re-announced")
	assert_eq(center.unread_count(), 1, "one unread")
	var later: Array[Dictionary] = center.ingest_snapshot([{"id": "n_11", "day": 252, "severity": "warning", "title": "Later"}])
	assert_eq(later.size(), 1, "a snapshot id never seen before is announced")
	assert_eq(center.items[0].id, "n_11", "newest first")
	center.mark_all_read()
	assert_eq(center.unread_count(), 0, "mark all read")


func test_notifications_group_by_day_and_map_severity() -> void:
	var center: NotificationCenter = NotificationCenter.new()
	center.ingest_snapshot(UISampleData.notifications())
	var groups: Array[Dictionary] = center.grouped()
	assert_eq(groups[0].day, 250, "newest day first")
	assert_eq((groups[0].items as Array).size(), 2, "two notifications on day 250")
	assert_eq(groups.size(), 5, "one group per distinct day")
	assert_eq(NotificationCenter.tone_of("critical"), "bad", "critical is red")
	assert_eq(NotificationCenter.tone_of("warning"), "warn", "warning is amber")
	assert_eq(NotificationCenter.tone_of("info"), "info", "info is blue")
	assert_eq(NotificationCenter.tone_of("weird"), "info", "unknown severity is info")


func test_bell_counts_unread_pushes_and_the_panel_lists_them() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	_feed(api, UISampleData.state_v2())
	assert_false(shell._bell_badge.visible, "nothing unread on the first view")
	assert_eq(shell.toast_host().toast_count(), 0, "nothing toasted for what was already there")
	shell._on_notification({"id": "n_10", "day": 251, "kind": "x", "severity": "critical", "title": "Insolvency warning", "body": "Pay your staff."})
	assert_true(shell._bell_badge.visible, "badge shown")
	assert_eq((shell._bell_badge.get_child(0) as Label).text, "1", "unread count")
	assert_true(UIFixture.all_text(shell.toast_host()).contains("Insolvency warning"), "push toasted")
	shell._on_notification({"id": "n_10", "day": 251, "kind": "x", "severity": "critical", "title": "Insolvency warning", "body": ""})
	assert_eq((shell._bell_badge.get_child(0) as Label).text, "1", "a repeated push is deduplicated")
	assert_eq(shell.toast_host().toast_count(), 1, "and not toasted twice")
	shell.toggle_notifications()
	assert_true(shell._notification_panel.visible, "panel opens from the bell")
	var text: String = UIFixture.all_text(shell._notification_panel)
	assert_true(text.contains("DAY 251") and text.contains("DAY 250") and text.contains("Offer accepted") and text.contains("Insolvency warning"), "grouped by day")
	UIFixture.find_buttons(shell._notification_panel, "Mark all read")[0].pressed.emit()
	assert_false(shell._bell_badge.visible, "badge cleared")
	shell.toggle_notifications()
	assert_false(shell._notification_panel.visible, "bell closes the panel")
	api.free()
	shell.free()


func test_snapshot_notifications_arriving_later_are_announced_once() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	_feed(api, UISampleData.state_v2())
	var next: Dictionary = UISampleData.state_v2()
	next.notifications.push_front({"id": "n_12", "day": 251, "kind": "season", "severity": "warning", "title": "Season ends soon", "body": "Five days left."})
	_feed(api, next)
	assert_eq(shell.toast_host().toast_count(), 1, "announced")
	_feed(api, next)
	assert_eq(shell.toast_host().toast_count(), 1, "not again")
	assert_eq(shell.notification_center().unread_count(), 1, "unread")
	api.free()
	shell.free()


func test_empty_notification_centre_says_so() -> void:
	var panel: NotificationPanel = NotificationPanel.new()
	panel.refresh(NotificationCenter.new())
	assert_true(UIFixture.all_text(panel).contains("Nothing to report yet"), "explicit empty state")
	panel.free()


func test_legacy_toasts_remain_when_the_view_has_no_notifications() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	var view: Dictionary = UISampleData.state()
	view.company.offers = []
	_feed(api, view)
	_feed(api, UISampleData.state())
	assert_eq(shell.toast_host().toast_count(), 1, "client-side derivation still announces a new offer")
	api.free()
	shell.free()


# ------------------------------------------------------------------ rankings
func test_rankings_show_server_display_strings_and_muted_na() -> void:
	var app: UIApp = _app(RankingsApp, UISampleData.state_v2())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("+34.2%/yr") and text.contains("22.1% margin") and text.contains("1,680 pts"), "units come from the server")
	var muted: int = 0
	for node: Node in app.find_children("*", "Label", true, false):
		var l: Label = node as Label
		if l.text == "n/a":
			muted += 1
			assert_eq(str(l.theme_type_variation), "NumMuted", "n/a is muted")
	assert_eq(muted, 1, "the null value shows n/a")
	app.free()


func test_rankings_without_display_fall_back_to_numbers() -> void:
	var app: UIApp = _app(RankingsApp, UISampleData.state())
	assert_true(UIFixture.all_text(app).contains("Skyloom"), "old views still render")
	app.free()


# ------------------------------------------------------------------ season end and history
func test_seasons_app_lists_history_and_explains_when_empty() -> void:
	var app: UIApp = _app(SeasonsApp, UISampleData.state_v2())
	var text: String = UIFixture.all_text(app)
	assert_true(text.contains("Season 0") and text.contains("Founders Cup") and text.contains("#3 of 8") and text.contains("Kestrel Works"), "history rows")
	assert_true(text.contains("Seasons played") and text.contains("#3"), "summary")
	assert_false(text.contains("Show result"), "no result banner while the season runs")
	app.free()
	var empty_view: Dictionary = UISampleData.state_v2()
	empty_view.seasonHistory = []
	var empty: UIApp = _app(SeasonsApp, empty_view)
	assert_true(UIFixture.all_text(empty).contains("No finished seasons yet"), "explicit empty state")
	empty.free()
	var absent: UIApp = _app(SeasonsApp, UISampleData.state())
	assert_true(UIFixture.all_text(absent).contains("No finished seasons yet"), "absent field is an empty state too")
	absent.free()


func test_seasons_app_offers_the_result_after_the_season_ends() -> void:
	var went: Array[String] = []
	var app: UIApp = SeasonsApp.new()
	app.navigate.connect(func(t: String) -> void: went.append(t))
	app.render(UISampleData.ended_state(), true)
	UIFixture.find_buttons(app, "Show result")[0].pressed.emit()
	assert_eq(went, ["season_result"], "asks the shell to open the result")
	app.free()


func test_season_end_modal_shows_podium_rank_and_numbers() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	_feed(api, UISampleData.state_v2())
	assert_false(shell._season_panel.visible, "hidden while the season runs")
	_feed(api, UISampleData.ended_state())
	assert_true(shell._season_panel.visible, "opens when the season ends")
	var text: String = UIFixture.all_text(shell._season_panel)
	for expected: String in ["Season complete", "Plumeline", "Skyloom", "Northwind Labs", "You finished #3 of 8", "Score", "MRR", "Valuation", "Season history"]:
		assert_true(text.contains(expected), "modal shows %s" % expected)
	UIFixture.find_buttons(shell._season_panel, "Close")[0].pressed.emit()
	assert_false(shell._season_panel.visible, "close dismisses")
	_feed(api, UISampleData.ended_state())
	assert_false(shell._season_panel.visible, "not reopened by every refresh")
	shell.show_season_result()
	assert_true(shell._season_panel.visible, "can be reopened on demand")
	UIFixture.find_buttons(shell._season_panel, "Season history")[0].pressed.emit()
	assert_eq(shell.current_app_id(), "seasons", "history button opens the Seasons app")
	api.free()
	shell.free()


func test_season_end_without_a_result_block_uses_the_final_ranking() -> void:
	var view: Dictionary = UISampleData.ended_state()
	view.erase("seasonResult")
	assert_eq(SeasonEndPanel.standings(view).size(), 8, "falls back to rankings.overall")
	var panel: SeasonEndPanel = SeasonEndPanel.new()
	panel.show_result(view)
	assert_true(UIFixture.all_text(panel).contains("Plumeline"), "still renders a podium")
	panel.free()
	var none: SeasonEndPanel = SeasonEndPanel.new()
	none.show_result({"status": "ended", "rankings": {"overall": []}})
	assert_true(UIFixture.all_text(none).contains("no final standings"), "nothing to show is stated")
	none.free()


func test_key_zero_opens_the_tenth_app() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	_feed(api, UISampleData.state_v2())
	var event: InputEventKey = InputEventKey.new()
	event.keycode = KEY_0
	event.pressed = true
	shell._unhandled_input(event)
	assert_eq(shell.current_app_id(), "news", "0 opens the tenth app")
	api.free()
	shell.free()

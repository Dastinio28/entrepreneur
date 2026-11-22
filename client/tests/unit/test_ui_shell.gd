extends TestCase
## The Entrepreneur OS shell against a fake API client: navigation, sign-in gate, top bar,
## command plumbing and toasts.


class FakeApi extends ApiClient:
	var sent: Array[Dictionary] = []
	var logins: Array[String] = []

	func send_command(command: Dictionary) -> void:
		sent.append(command)

	func login(player_name_value: String) -> void:
		logins.append(player_name_value)


func _shell(api: FakeApi) -> ComputerUI:
	var shell: ComputerUI = ComputerUI.new()
	shell._ready() # not added to a tree: the runner is still initializing, so build the shell by hand
	shell.setup(api)
	return shell


func _dispose(shell: ComputerUI, api: FakeApi) -> void:
	shell.free()
	api.free()


func test_sign_in_screen_until_the_server_answers() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	assert_true(shell._login.visible, "sign-in screen shown without a state")
	assert_false(shell._dock.visible, "dock hidden before sign-in")
	shell._login._name_edit.text = "Dastan"
	shell._login._button.pressed.emit()
	assert_eq(api.logins, ["Dastan"], "login goes through the api client")
	api.state = UIFixture.state()
	api.state_updated.emit(api.state)
	assert_false(shell._login.visible, "sign-in hidden once the view arrives")
	assert_true(shell._dock.visible, "dock shown")
	_dispose(shell, api)


func test_top_bar_shows_season_day_company_and_cash() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	api.state = UIFixture.state()
	api.state_updated.emit(api.state)
	assert_eq(shell._day_label.text, "Day 250 / 720", "season day")
	assert_eq(shell._company_label.text, "Northwind Labs", "company name")
	assert_eq(shell._cash_value.text, "€9,000.00", "company cash")
	api.state = UIFixture.state_without_company()
	api.state_updated.emit(api.state)
	assert_eq(shell._cash_caption.text, "PERSONAL CASH", "personal cash before founding")
	assert_eq(shell._cash_value.text, "€1,200.00", "personal cash value")
	_dispose(shell, api)


func test_dock_lists_the_nine_apps_and_switches() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	api.state = UIFixture.state()
	api.state_updated.emit(api.state)
	assert_eq(shell.app_ids(), ["dashboard", "company", "product", "team", "market", "finance", "investors", "rankings", "seasons", "news", "social"], "dock order")
	assert_eq(shell.current_app_id(), "dashboard", "starts on the dashboard")
	shell.select_app("team", false)
	assert_eq(shell.current_app_id(), "team", "team selected")
	assert_eq(shell._title.text, "Team", "page title follows")
	assert_true(shell._by_id["team"].visible and not shell._by_id["dashboard"].visible, "only one page visible")
	shell.select_app("nonexistent", false)
	assert_eq(shell.current_app_id(), "team", "unknown app ignored")
	_dispose(shell, api)


func test_app_navigation_requests_switch_the_page() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	api.state = UIFixture.state_without_company()
	api.state_updated.emit(api.state)
	shell.select_app("product", false)
	UIFixture.find_buttons(shell._by_id["product"], "Found a company")[0].pressed.emit()
	assert_eq(shell.current_app_id(), "company", "empty state button opens Company")
	_dispose(shell, api)


func test_commands_reach_the_api_and_results_become_toasts() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	api.state = UIFixture.state()
	api.state_updated.emit(api.state)
	shell.select_app("investors", false)
	UIFixture.find_buttons(shell._by_id["investors"], "Accept")[0].pressed.emit()
	assert_eq(api.sent, [{"type": "ACCEPT_OFFER", "offerId": "offer_1"}], "command forwarded")
	api.command_finished.emit({"ok": true})
	assert_eq(shell.toast_host().toast_count(), 1, "success toast")
	assert_true(UIFixture.all_text(shell.toast_host()).contains("Offer accepted"), "toast names the action")
	api.command_finished.emit({"ok": false, "message": "Not enough personal cash"})
	assert_eq(shell.toast_host().toast_count(), 2, "failure toast")
	assert_true(UIFixture.all_text(shell.toast_host()).contains("Not enough personal cash"), "server message shown verbatim")
	_dispose(shell, api)


func test_new_offer_and_missed_payroll_raise_toasts() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	var view: Dictionary = UIFixture.state()
	view.company.offers = []
	api.state = view
	api.state_updated.emit(view)
	assert_eq(shell.toast_host().toast_count(), 0, "first view raises nothing")
	var next: Dictionary = UIFixture.state()
	api.state = next
	api.state_updated.emit(next)
	assert_eq(shell.toast_host().toast_count(), 1, "a new offer is announced")
	var late: Dictionary = UIFixture.state()
	late.company.payrollOverdueSinceDay = 249
	api.state = late
	api.state_updated.emit(late)
	assert_eq(shell.toast_host().toast_count(), 2, "missed payroll is announced once")
	api.state_updated.emit(late)
	assert_eq(shell.toast_host().toast_count(), 2, "and not repeated")
	_dispose(shell, api)


func test_connection_status_and_offline_banner() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	api.state = UIFixture.state()
	api.state_updated.emit(api.state)
	api.online = true
	api.connection_changed.emit(true, "Connected as Dastan")
	assert_eq(shell._conn_label.text, "Connected", "online pill")
	assert_false(shell._offline_banner.visible, "no banner while online")
	api.online = false
	api.connection_changed.emit(false, "Connection lost")
	assert_eq(shell._conn_label.text, "Offline", "offline pill")
	assert_true(shell._offline_banner.visible, "stale-data banner while offline")
	_dispose(shell, api)


func test_investor_badge_counts_open_offers() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	api.state = UIFixture.state()
	api.state_updated.emit(api.state)
	assert_true(shell._badges["investors"].visible, "badge visible with an open offer")
	var none: Dictionary = UIFixture.state()
	none.company.offers = []
	api.state = none
	api.state_updated.emit(none)
	assert_false(shell._badges["investors"].visible, "badge hidden without offers")
	_dispose(shell, api)


func test_escape_closes_the_computer() -> void:
	var api: FakeApi = FakeApi.new()
	var shell: ComputerUI = _shell(api)
	var fired: Array[bool] = []
	shell.closed.connect(func() -> void: fired.append(true))
	var event: InputEventAction = InputEventAction.new()
	event.action = "ui_cancel"
	event.pressed = true
	shell._unhandled_input(event)
	assert_eq(fired.size(), 1, "closed emitted")
	_dispose(shell, api)

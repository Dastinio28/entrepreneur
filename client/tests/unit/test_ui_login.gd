extends TestCase
## The sign-in card: tabs, form checks, what it asks the ApiClient, the offline section.

var _signs: Array = []
var _regs: Array = []
var _offline: Array = []


class FakeApi extends ApiClient:
	var sign_ins: Array = []
	var registers: Array = []
	var offline: Array = []
	var info_requests: int = 0

	func login_with_password(email: String, password: String) -> void:
		sign_ins.append([email, password])

	func register(email: String, password: String, display_name: String) -> void:
		registers.append([email, password, display_name])

	func login_offline(player_name_value: String) -> void:
		offline.append(player_name_value)

	func refresh_server_info() -> void:
		info_requests += 1


func _panel() -> LoginPanel:
	_signs = []
	_regs = []
	_offline = []
	var panel: LoginPanel = LoginPanel.new()
	panel.sign_in_requested.connect(func(e: String, p: String) -> void: _signs.append([e, p]))
	panel.register_requested.connect(func(e: String, p: String, n: String) -> void: _regs.append([e, p, n]))
	panel.login_requested.connect(func(n: String) -> void: _offline.append(n))
	return panel


func test_starts_on_the_sign_in_tab_without_the_display_name_field() -> void:
	var panel: LoginPanel = _panel()
	assert_eq(panel.mode(), "sign_in", "default tab")
	assert_false(panel._display_field.visible, "no display name when signing in")
	assert_eq(panel._submit_button.text, "Sign in", "button text")
	panel.set_mode("register")
	assert_true(panel._display_field.visible, "display name when creating an account")
	assert_eq(panel._submit_button.text, "Create account", "button text")
	assert_true(panel._register_tab.button_pressed and not panel._sign_in_tab.button_pressed, "tabs are exclusive")
	panel.free()


func test_the_password_field_is_masked() -> void:
	var panel: LoginPanel = _panel()
	assert_true(panel._password_edit.secret, "masked")
	panel.set_mode("register")
	assert_true(panel._password_edit.secret, "still masked on the other tab")
	panel.free()


func test_sign_in_checks_the_form_then_asks_the_client() -> void:
	var panel: LoginPanel = _panel()
	var api: FakeApi = FakeApi.new()
	panel.bind_api(api)
	panel._email_edit.text = "not-an-email"
	panel._password_edit.text = "secret-password"
	panel._submit_button.pressed.emit()
	assert_eq(api.sign_ins.size(), 0, "a bad email never leaves the panel")
	panel._email_edit.text = "ada@example.com"
	panel._submit_button.pressed.emit()
	assert_eq(api.sign_ins, [["ada@example.com", "secret-password"]], "client asked once")
	assert_eq(_signs.size(), 1, "signal emitted for hosts")
	assert_true(panel._submit_button.disabled, "disabled while in flight")
	api.free()
	panel.free()


func test_create_account_needs_ten_character_password_and_a_name() -> void:
	var panel: LoginPanel = _panel()
	var api: FakeApi = FakeApi.new()
	panel.bind_api(api)
	panel.set_mode("register")
	panel._email_edit.text = "ada@example.com"
	panel._display_edit.text = "Ada"
	panel._password_edit.text = "short"
	panel._submit_button.pressed.emit()
	assert_eq(api.registers.size(), 0, "short password refused locally")
	assert_true(panel._status.text.contains("10"), "the rule is named")
	panel._password_edit.text = "long-enough-pw"
	panel._submit_button.pressed.emit()
	assert_eq(api.registers, [["ada@example.com", "long-enough-pw", "Ada"]], "client asked once")
	api.free()
	panel.free()


func test_a_refused_sign_in_shows_the_server_message_and_clears_the_password() -> void:
	var panel: LoginPanel = _panel()
	var api: FakeApi = FakeApi.new()
	panel.bind_api(api)
	panel._email_edit.text = "ada@example.com"
	panel._password_edit.text = "wrong-password"
	panel._submit_button.pressed.emit()
	api.auth_changed.emit(false, "", "Email or password is incorrect")
	assert_eq(panel._status.text, "Email or password is incorrect", "server message shown")
	assert_eq(panel._password_edit.text, "", "password wiped from the field")
	assert_false(panel._submit_button.disabled, "can try again")
	api.free()
	panel.free()


func test_offline_section_follows_the_server_and_keeps_the_old_flow() -> void:
	var panel: LoginPanel = _panel()
	var api: FakeApi = FakeApi.new()
	panel.bind_api(api)
	assert_eq(api.info_requests, 1, "the panel asks the server what it allows")
	assert_true(panel._offline_box.visible, "offline shown by default")
	api.server_info_updated.emit(true, false)
	assert_false(panel._offline_box.visible, "hidden when the server forbids the local login")
	api.server_info_updated.emit(true, true)
	panel._name_edit.text = "Dastan"
	panel._button.pressed.emit()
	assert_eq(_offline, ["Dastan"], "the old login_requested signal still fires")
	api.free()
	panel.free()


func test_offline_while_an_account_session_is_active_leaves_it() -> void:
	var panel: LoginPanel = _panel()
	var api: FakeApi = FakeApi.new()
	api.account_mode = true
	panel.bind_api(api)
	panel._name_edit.text = "Dastan"
	panel._button.pressed.emit()
	assert_eq(api.offline, ["Dastan"], "goes through login_offline")
	assert_eq(_offline.size(), 0, "no duplicate legacy signal")
	api.free()
	panel.free()

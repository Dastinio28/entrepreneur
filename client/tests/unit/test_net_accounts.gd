extends TestCase
## Account sign-in on the client: the session file, the form checks and the ApiClient state machine
## (no socket and no server: frames and close codes are fed in by hand).

const TMP_SESSION: String = "user://test_session.cfg"
const SERVER: String = "http://127.0.0.1:7420"
const NOW_MS: int = 1_700_000_000_000

var _events: Array = []


func _client() -> ApiClient:
	_events = []
	var client: ApiClient = ApiClient.new()
	client.session_path = TMP_SESSION
	client.base_url = SERVER
	SessionStore.clear(TMP_SESSION)
	client.auth_changed.connect(func(signed_in: bool, name: String, error: String) -> void: _events.append([signed_in, name, error]))
	return client


func _filled(text: String, label: String) -> void:
	assert_true(text != "", label)


func test_session_store_round_trip_keeps_token_name_and_expiry_only() -> void:
	SessionStore.clear(TMP_SESSION)
	SessionStore.save(TMP_SESSION, SERVER, "tok-abc", "Ada", NOW_MS + 1000)
	var loaded: Dictionary = SessionStore.load_for(TMP_SESSION, SERVER, NOW_MS)
	assert_eq(loaded["token"], "tok-abc", "token kept")
	assert_eq(loaded["display_name"], "Ada", "name kept")
	var text: String = FileAccess.get_file_as_string(TMP_SESSION)
	assert_false(text.contains("password"), "no password field is ever written")
	SessionStore.clear(TMP_SESSION)
	assert_true(SessionStore.load_for(TMP_SESSION, SERVER, NOW_MS).is_empty(), "cleared")


func test_session_store_ignores_other_servers_and_expired_tokens() -> void:
	SessionStore.save(TMP_SESSION, SERVER, "tok-abc", "Ada", NOW_MS + 1000)
	assert_true(SessionStore.load_for(TMP_SESSION, "http://other.example:7420", NOW_MS).is_empty(), "a token is never offered to another server")
	assert_true(SessionStore.load_for(TMP_SESSION, SERVER, NOW_MS + 2000).is_empty(), "an expired token is dropped")
	SessionStore.clear(TMP_SESSION)


func test_form_checks_match_the_server_rules() -> void:
	_filled(NetProtocol.credentials_problem("nope", "x"), "bad email refused")
	_filled(NetProtocol.credentials_problem("a@b.co", "", "", false), "empty password refused at sign-in")
	assert_eq(NetProtocol.credentials_problem("a@b.co", "anything", "", false), "", "sign-in accepts any non-empty password")
	_filled(NetProtocol.credentials_problem("a@b.co", "123456789", "Ada", true), "9 characters are too short")
	assert_eq(NetProtocol.credentials_problem("a@b.co", "1234567890", "Ada", true), "", "10 characters pass")
	_filled(NetProtocol.credentials_problem("a@b.co", "1234567890", "A", true), "one-letter name refused")


func test_lockout_text_includes_the_wait() -> void:
	assert_eq(NetProtocol.auth_error_text({"message": "Too many wrong passwords", "retryAfterSeconds": 900}), "Too many wrong passwords (about 15 minutes)", "minutes")
	assert_eq(NetProtocol.auth_error_text({"message": "Slow down", "retryAfterSeconds": 30}), "Slow down (30 s)", "seconds")
	assert_eq(NetProtocol.auth_error_text({"message": "Email or password is incorrect"}), "Email or password is incorrect", "no wait, no suffix")


func test_an_account_session_stores_the_token_and_announces_itself_on_welcome() -> void:
	var client: ApiClient = _client()
	client._begin_account_session({"token": "tok-1", "displayName": "Ada", "expiresAt": NOW_MS * 2})
	assert_true(client.account_mode, "account mode on")
	assert_eq(client.token, "tok-1", "token set")
	assert_false(SessionStore.load_for(TMP_SESSION, SERVER, NOW_MS).is_empty(), "token saved to the session file")
	assert_eq(_events.size(), 0, "not signed in until the server welcomes the socket")
	client._on_frame({"type": "welcome", "seq": 1, "payload": {}})
	assert_eq(_events, [[true, "Ada", ""]], "announced once on welcome")
	client._on_frame({"type": "welcome", "seq": 2, "payload": {}})
	assert_eq(_events.size(), 1, "a reconnect does not announce again")
	SessionStore.clear(TMP_SESSION)
	client.free()


func test_a_rejected_token_signs_out_and_forgets_it() -> void:
	var client: ApiClient = _client()
	client._begin_account_session({"token": "tok-1", "displayName": "Ada", "expiresAt": NOW_MS * 2})
	client._on_closed(NetProtocol.CLOSE_NOT_AUTHENTICATED)
	assert_false(client.account_mode, "account mode off")
	assert_eq(client.token, "", "token dropped")
	assert_true(SessionStore.load_for(TMP_SESSION, SERVER, NOW_MS).is_empty(), "session file cleared")
	assert_eq(_events.size(), 1, "one event")
	assert_false(_events[0][0], "signed out")
	_filled(str(_events[0][2]), "with a reason to show")
	client.free()


func test_logout_forgets_everything_and_tells_the_ui() -> void:
	var client: ApiClient = _client()
	client.state = {"day": 3}
	client._begin_account_session({"token": "tok-1", "displayName": "Ada", "expiresAt": NOW_MS * 2})
	client._on_frame({"type": "welcome", "seq": 1, "payload": {}})
	client.logout()
	assert_false(client.account_mode, "account mode off")
	assert_true(client.state.is_empty(), "the view is cleared so the sign-in screen returns")
	assert_eq(client.token, "", "token cleared")
	assert_true(SessionStore.load_for(TMP_SESSION, SERVER, NOW_MS).is_empty(), "session file cleared")
	assert_eq(_events[_events.size() - 1], [false, "", ""], "signed out without an error")
	client.free()


func test_legacy_login_is_ignored_while_an_account_session_is_active() -> void:
	var client: ApiClient = _client()
	client._begin_account_session({"token": "tok-1", "displayName": "Ada", "expiresAt": NOW_MS * 2})
	client.login("LocalFounder")
	assert_true(client.account_mode, "the account session stays")
	assert_eq(client.token, "tok-1", "token untouched")
	client.login_offline("LocalFounder")
	assert_false(client.account_mode, "login_offline leaves the account on purpose")
	SessionStore.clear(TMP_SESSION)
	client.free()

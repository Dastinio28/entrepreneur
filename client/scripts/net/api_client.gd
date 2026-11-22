class_name ApiClient
extends Node
## Talks to the authoritative server (server/src/networking) over WebSocket, protocol v1.
## The client only sends commands and displays the view the server pushes; it never computes
## money, customers or rankings itself.
##
## Two ways in:
## - Account: `register()` / `login_with_password()` (`POST /v1/auth/register|login`) return an opaque
##   session token, kept in `user://session.cfg` (never the password). The next launch resumes it, and
##   `logout()` revokes it. Signals: `auth_changed`.
## - Local/legacy: `login(player_name)` signs in over HTTP (`POST /login`, name + a secret kept on this
##   PC) for single-player on a local server, when the server allows it (`legacy_login_allowed`).
## Either way the token goes into the WebSocket `hello` on `/v1/ws`. The server pushes a full view after
## every simulated day and after each command. If the link drops (or the server restarts) the client
## reconnects with a backoff of 1 s doubling up to 30 s (a local login signs in again first; an account
## session reuses its token); commands that had no result yet are resent with the same command id, which
## the server treats as idempotent.

signal state_updated(state: Dictionary)
signal connection_changed(online: bool, message: String)
## A result carries `ok`, `commandId`, `type`, `targetId` (optional), `message` and `error` (when refused).
signal command_finished(result: Dictionary)
## One new notification (from the push or from a view); never emitted twice for the same id.
signal notification_received(notification: Dictionary)
## An account sign-in / sign-out outcome. `error` is empty on success, otherwise the text to show.
signal auth_changed(signed_in: bool, display_name: String, error: String)
## Answer of `refresh_server_info()`: whether the server answered and allows the local name login.
signal server_info_updated(reachable: bool, legacy_login: bool)
## Shared world (round 4): every founder's position (PresenceProtocol.parse_player entries) and the clock.
signal presence_updated(players: Array, clock: Dictionary)
## The server refused or clamped our position (too fast, out of bounds, taxi ride): snap there.
signal presence_corrected(x: float, z: float, reason: String)
## A chat line (PresenceProtocol.parse_chat), local or private.
signal chat_received(message: Dictionary)
signal emote_received(from_id: String, emote_id: String)

const DEFAULT_PROFILE_PATH: String = "user://profile.cfg"
const DEFAULT_SESSION_PATH: String = "user://session.cfg"
const CLIENT_VERSION: String = "0.1.0"
## A view can be large (rankings, archive): well above the 64 KiB default of WebSocketPeer.
const BUFFER_BYTES: int = 2 * 1024 * 1024

## The running client (set while it is in the tree), so the sign-in panel can find it.
static var current: ApiClient

## Where the player name and secret are kept; tests point it somewhere else.
var profile_path: String = DEFAULT_PROFILE_PATH
## Where the account session token is kept (see SessionStore); tests point it somewhere else.
var session_path: String = DEFAULT_SESSION_PATH
## True while an email-account session is the way in (signed in, reconnecting or resuming).
var account_mode: bool = false
var account_name: String = ""
## Whether the server accepts the local name + secret login (learned from /v1/health).
var legacy_login_allowed: bool = true
var base_url: String = "http://127.0.0.1:7420"
var token: String = ""
## The participant's view of the season, as pushed by the server.
var state: Dictionary = {}
var online: bool = false
## Authoritative game clock from the last frame: tick (game hours) and calendar date.
var server_tick: int = 0
var game_date: Dictionary = {}
## Round-trip time of the last ping in milliseconds (0 until measured).
var latency_ms: int = 0
## Smooth game clock (day, hour, night) driven by the server's `clock` (round 4).
var clock: GameClock = GameClock.new()
## Our participant id and home slot, from `welcome.you` ("" / -1 until known).
var participant_id: String = ""
var home_slot: int = -1

var _socket: WebSocketPeer
var _player_name: String = ""
var _secret: String = ""
var _out_seq: int = 0
var _hello_sent: bool = false
var _backoff: float = NetProtocol.BACKOFF_MIN
var _reconnect_in: float = -1.0
var _stopped: bool = true
var _announced_online: bool = false
var _auth_announced: bool = false
var _ping_in: float = NetProtocol.PING_SECONDS
var _silent_for: float = 0.0
var _pending: Dictionary = {} # commandId -> command Dictionary, waiting for its result
var _seen_notifications: Dictionary = {} # notification id -> true, for dedupe
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	current = self
	_rng.randomize()
	_load_profile()
	var env_url: String = OS.get_environment("ENTREPRENEUR_SERVER")
	if env_url != "":
		base_url = env_url
	resume_session()


func _exit_tree() -> void:
	if current == self:
		current = null


## Name and secret are kept on this PC so the player reconnects to the same company.
func _load_profile() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(profile_path) == OK:
		_player_name = str(cfg.get_value("player", "name", ""))
		_secret = str(cfg.get_value("player", "secret", ""))
		var saved_url: String = NetProtocol.base_url_from_address(str(cfg.get_value("server", "address", "")))
		if saved_url != "":
			base_url = saved_url
	if _secret == "":
		var crypto: Crypto = Crypto.new()
		_secret = crypto.generate_random_bytes(18).hex_encode()


func player_name() -> String:
	return _player_name


## Local single-player sign-in with a founder name (the secret stays on this PC). Ignored while an
## account session is active: the account wins, use `login_offline()` to leave it on purpose.
func login(player_name_value: String) -> void:
	if account_mode and not _stopped:
		return
	_login_legacy(player_name_value)


## "Play offline (local)": leaves any account session (without revoking it) and signs in by name.
func login_offline(player_name_value: String) -> void:
	account_mode = false
	account_name = ""
	token = ""
	_login_legacy(player_name_value)


func _login_legacy(player_name_value: String) -> void:
	account_mode = false
	_player_name = player_name_value.strip_edges()
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(profile_path) # keeps the saved server address
	cfg.set_value("player", "name", _player_name)
	cfg.set_value("player", "secret", _secret)
	cfg.save(profile_path)
	_stopped = false
	_backoff = NetProtocol.BACKOFF_MIN
	_close_socket()
	_sign_in()


## Sends one command; the answer arrives through `command_finished`.
func send_command(command: Dictionary) -> void:
	if not online or _socket == null:
		command_finished.emit(NetProtocol.local_failure("OFFLINE", "Not connected to the server", command))
		return
	var command_id: String = NetProtocol.new_command_id()
	_pending[command_id] = command
	_send_command_frame(command_id, command)


# ------------------------------------------------------------------ shared world (round 4)
## Our position for the other players (~10 Hz, see PresenceSender). False when not connected.
func send_presence(x: float, z: float, yaw_deg: float, anim: String, at: String = "") -> bool:
	return _send_live("presence", PresenceProtocol.presence_payload(x, z, yaw_deg, anim, at))


## Taxi ride from the stand we stand at to `stand_id`; the server answers with a correction.
func travel(stand_id: String) -> bool:
	return _send_live("travel", {"standId": stand_id})


## Proximity chat, or a private message when `to` is a participant id.
func chat(text: String, to: String = "") -> bool:
	if PresenceProtocol.chat_problem(text) != "":
		return false
	return _send_live("chat", PresenceProtocol.chat_payload(text, to))


func emote(emote_id: String) -> bool:
	if not PresenceProtocol.emote_valid(emote_id):
		return false
	return _send_live("emote", {"id": emote_id})


func block(target_participant_id: String, on: bool) -> bool:
	return _send_live("block", {"participantId": target_participant_id, "on": on})


func mute(target_participant_id: String, on: bool) -> bool:
	return _send_live("mute", {"participantId": target_participant_id, "on": on})


func _send_live(type: String, payload: Dictionary) -> bool:
	if not online or _socket == null or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	_send(type, payload)
	return true


## The "Server address" of the sign-in panel ("127.0.0.1:7420"); saved in the profile.
func server_address() -> String:
	return NetProtocol.address_from_base_url(base_url)


## Points the client at another server (a friend hosting a game). Returns false for an address
## that cannot be used. The address is kept in `user://profile.cfg` for the next launch.
func set_server_address(address: String) -> bool:
	var url: String = NetProtocol.base_url_from_address(address)
	if url == "":
		return false
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(profile_path)
	cfg.set_value("server", "address", NetProtocol.address_from_base_url(url))
	cfg.save(profile_path)
	if url != base_url:
		base_url = url
		_close_socket()
		online = false
	return true


static func _now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


# ------------------------------------------------------------------ accounts (HTTP)
func register(email: String, password: String, display_name: String) -> void:
	_account_request("/v1/auth/register", {"email": email.strip_edges(), "password": password, "displayName": display_name.strip_edges()})


func login_with_password(email: String, password: String) -> void:
	_account_request("/v1/auth/login", {"email": email.strip_edges(), "password": password})


## Revokes the session on the server, forgets the stored token and returns to the sign-in screen.
func logout() -> void:
	var old_token: String = token if account_mode else ""
	_stopped = true
	_close_socket()
	_pending_fail_if_stopped()
	account_mode = false
	account_name = ""
	_auth_announced = false
	token = ""
	state = {}
	SessionStore.clear(session_path)
	if old_token != "":
		_http_json("/v1/auth/logout", HTTPClient.METHOD_POST, {}, old_token, func(_code: int, _data: Variant, _reachable: bool) -> void: pass)
	auth_changed.emit(false, "", "")
	_set_online(false, "Signed out")


## Reuses the stored account session (called at start-up). False when there is none for this server.
func resume_session() -> bool:
	var saved: Dictionary = SessionStore.load_for(session_path, base_url, int(Time.get_unix_time_from_system() * 1000.0))
	if saved.is_empty():
		return false
	token = str(saved["token"])
	account_name = str(saved["display_name"])
	_player_name = account_name
	account_mode = true
	_auth_announced = false
	_stopped = false
	_backoff = NetProtocol.BACKOFF_MIN
	_open_socket()
	return true


## Asks the server whether the local name login is allowed (the sign-in panel hides "Play offline" otherwise).
func refresh_server_info() -> void:
	_http_json("/v1/health", HTTPClient.METHOD_GET, {}, "", func(code: int, data: Variant, reachable: bool) -> void:
		if reachable and code == 200 and data is Dictionary:
			var auth: Variant = data.get("auth")
			legacy_login_allowed = not (auth is Dictionary) or bool(auth.get("legacyLogin", true))
		server_info_updated.emit(reachable and code == 200, legacy_login_allowed))


func _account_request(path: String, body: Dictionary) -> void:
	_stopped = true
	_close_socket()
	_http_json(path, HTTPClient.METHOD_POST, body, "", func(code: int, data: Variant, reachable: bool) -> void:
		if not reachable:
			auth_changed.emit(false, "", NetProtocol.AUTH_STATUS_UNREACHABLE)
		elif data is Dictionary and code == 200:
			_begin_account_session(data)
		elif data is Dictionary:
			auth_changed.emit(false, "", NetProtocol.auth_error_text(data))
		else:
			auth_changed.emit(false, "", "Unexpected answer from the server (HTTP %d)" % code))


func _begin_account_session(data: Dictionary) -> void:
	token = str(data.get("token", ""))
	account_name = str(data.get("displayName", ""))
	_player_name = account_name
	account_mode = true
	_auth_announced = false
	SessionStore.save(session_path, base_url, token, account_name, int(data.get("expiresAt", 0)))
	_stopped = false
	_backoff = NetProtocol.BACKOFF_MIN
	_open_socket()


## One JSON request; `done(http_code, parsed_body_or_null, server_reachable)`.
func _http_json(path: String, method: int, body: Dictionary, bearer: String, done: Callable) -> void:
	if not is_inside_tree():
		done.call(0, null, false)
		return
	var req: HTTPRequest = HTTPRequest.new()
	req.timeout = 8.0
	add_child(req)
	_apply_tls(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, raw: PackedByteArray) -> void:
		req.queue_free()
		var reachable: bool = result == HTTPRequest.RESULT_SUCCESS
		var data: Variant = JSON.parse_string(raw.get_string_from_utf8()) if reachable and raw.size() > 0 else null
		done.call(code, data, reachable)
	)
	var headers: PackedStringArray = PackedStringArray(["Content-Type: application/json"])
	if bearer != "":
		headers.append("Authorization: Bearer " + bearer)
	var err: Error = req.request(base_url + path, headers, method, "" if method == HTTPClient.METHOD_GET else JSON.stringify(body))
	if err != OK:
		req.queue_free()
		done.call(0, null, false)


func _apply_tls(req: HTTPRequest) -> void:
	var tls: TLSOptions = OnlineConfig.tls_for(base_url)
	if tls != null:
		req.set_tls_options(tls)


# ------------------------------------------------------------------ sign-in (HTTP, local login)
func _sign_in() -> void:
	if account_mode:
		_open_socket() # the stored token is reused; the server answers 4401 when it is no longer valid
		return
	if _player_name == "" or not is_inside_tree():
		return
	var req: HTTPRequest = HTTPRequest.new()
	req.timeout = 5.0
	add_child(req)
	_apply_tls(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		var data: Variant = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS else null
		if data is Dictionary and code == 200:
			token = str(data.get("token", ""))
			_open_socket()
		elif data is Dictionary:
			# The server answered and refused (name taken, season full): retrying will not help.
			_stopped = true
			_set_online(false, str(data.get("message", "Login refused")))
		else:
			_schedule_reconnect("Server unreachable at %s — check the server address, or start the local server" % server_address())
	)
	req.request(base_url + "/login", PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST,
		JSON.stringify({"name": _player_name, "secret": _secret}))


# ------------------------------------------------------------------ socket
func _open_socket() -> void:
	_close_socket()
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = BUFFER_BYTES
	_socket.outbound_buffer_size = 64 * 1024
	_socket.max_queued_packets = 256
	_out_seq = 0
	_hello_sent = false
	_silent_for = 0.0
	_ping_in = NetProtocol.PING_SECONDS
	var err: Error = _socket.connect_to_url(NetProtocol.ws_url(base_url), OnlineConfig.tls_for(base_url))
	if err != OK:
		_socket = null
		_schedule_reconnect("Cannot open the connection — retrying…")


func _close_socket() -> void:
	if _socket != null:
		_socket.close(1000, "client closing")
		_socket = null


func _process(delta: float) -> void:
	if _reconnect_in >= 0.0:
		_reconnect_in -= delta
		if _reconnect_in < 0.0:
			_reconnect_in = -1.0
			_sign_in()
	if _socket == null:
		return
	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _hello_sent:
				_hello_sent = true
				_send("hello", {"sessionToken": token, "clientVersion": CLIENT_VERSION})
			var received: bool = false
			while _socket.get_available_packet_count() > 0:
				received = true
				var text: String = _socket.get_packet().get_string_from_utf8()
				_on_frame(NetProtocol.decode(text))
				if _socket == null:
					return
			_silent_for = 0.0 if received else _silent_for + delta
			_ping_in -= delta
			if _ping_in <= 0.0:
				_ping_in = NetProtocol.PING_SECONDS
				_send("ping", {"clientTime": int(Time.get_unix_time_from_system() * 1000.0)})
			if _silent_for > NetProtocol.SILENCE_SECONDS:
				_socket.close(4408, "silent")
		WebSocketPeer.STATE_CLOSED:
			var code: int = _socket.get_close_code()
			_socket = null
			_on_closed(code)


func _send(type: String, payload: Dictionary) -> void:
	if _socket == null or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_out_seq += 1
	_socket.send_text(NetProtocol.encode(type, _out_seq, payload))


func _send_command_frame(command_id: String, command: Dictionary) -> void:
	_send("command", NetProtocol.command_payload(command, command_id))


func _on_frame(frame: Dictionary) -> void:
	if frame.is_empty():
		return
	var payload: Dictionary = frame["payload"]
	match str(frame["type"]):
		"welcome":
			_backoff = NetProtocol.BACKOFF_MIN
			var you: Variant = payload.get("you")
			if you is Dictionary:
				participant_id = str(you.get("participantId", ""))
				home_slot = int(you.get("homeSlot", -1)) if you.get("homeSlot") != null else -1
			if account_mode and not _auth_announced:
				_auth_announced = true
				auth_changed.emit(true, account_name, "")
			_set_online(true, "Connected as %s" % _player_name if not _announced_online else "Reconnected")
			_announced_online = true
			for command_id: String in _pending: # resend: the server answers duplicates with the stored result
				_send_command_frame(command_id, _pending[command_id])
		"season_snapshot", "tick_update":
			server_tick = int(payload.get("tick", server_tick))
			var date: Variant = payload.get("gameDate")
			if date is Dictionary:
				game_date = date
			clock.apply(payload.get("clock"), _now_ms(), int(payload.get("serverTimeMs", 0)))
			var view: Variant = payload.get("view")
			if view is Dictionary:
				state = view if str(frame["type"]) == "season_snapshot" else NetProtocol.merge_view(state, view, payload.get("partial"))
				# A snapshot (first connection, reconnect, resync) only records what the player already
				# had; a later update announces whatever the push did not already deliver.
				if str(frame["type"]) == "season_snapshot":
					_seen_notifications.clear() # ids restart with every season
				var announced: Array[Dictionary] = NetProtocol.fresh_notifications(_seen_notifications, state.get("notifications"))
				state_updated.emit(state)
				if str(frame["type"]) == "tick_update":
					for note: Dictionary in announced:
						notification_received.emit(note)
		"notification":
			for note: Dictionary in NetProtocol.fresh_notifications(_seen_notifications, [payload]):
				notification_received.emit(note)
		"command_result":
			var command_id: String = str(payload.get("commandId", ""))
			if _pending.erase(command_id):
				command_finished.emit(NetProtocol.result_from(payload))
		"presence_update":
			clock.apply(payload.get("clock"), _now_ms(), int(payload.get("serverTimeMs", 0)))
			var clock_data: Variant = payload.get("clock")
			presence_updated.emit(PresenceProtocol.parse_players(payload), clock_data if clock_data is Dictionary else {})
		"presence_correction":
			var fix: Dictionary = PresenceProtocol.parse_correction(payload)
			presence_corrected.emit(float(fix["x"]), float(fix["z"]), str(fix["reason"]))
		"chat_message":
			chat_received.emit(PresenceProtocol.parse_chat(payload))
		"emote":
			var emote_id: String = str(payload.get("id", ""))
			if PresenceProtocol.emote_valid(emote_id):
				emote_received.emit(str(payload.get("from", "")), emote_id)
		"pong":
			latency_ms = maxi(0, int(Time.get_unix_time_from_system() * 1000.0) - int(payload.get("clientTime", 0)))
		"season_status":
			_set_online(false, "The season ended — joining the next one…")
		"error":
			_on_server_error(str(payload.get("code", "")), str(payload.get("message", "")))


func _on_server_error(code: String, message: String) -> void:
	if code == "RATE_LIMITED":
		push_warning("Server rate limit: %s" % message)


func _on_closed(code: int) -> void:
	_pending_fail_if_stopped()
	if _stopped:
		_set_online(false, "Disconnected")
		return
	if code == NetProtocol.CLOSE_NOT_AUTHENTICATED and account_mode:
		# The token expired, was revoked, or the season has no free seat for this account.
		_stopped = true
		account_mode = false
		token = ""
		SessionStore.clear(session_path)
		auth_changed.emit(false, "", "Your session has ended — sign in again.")
		_set_online(false, "Signed out")
		return
	if code == NetProtocol.CLOSE_REPLACED:
		_stopped = true
		_set_online(false, "This seat is open in another window")
		return
	if code == NetProtocol.CLOSE_SEASON_ROLLED:
		_backoff = NetProtocol.BACKOFF_MIN
	_schedule_reconnect("Connection lost — retrying…")


func _pending_fail_if_stopped() -> void:
	if not _stopped:
		return
	for command_id: String in _pending:
		command_finished.emit(NetProtocol.local_failure("OFFLINE", "Not connected to the server", _pending[command_id], command_id))
	_pending.clear()


func _schedule_reconnect(message: String) -> void:
	_set_online(false, message)
	_reconnect_in = NetProtocol.with_jitter(_backoff, _rng.randf())
	_backoff = NetProtocol.next_backoff(_backoff)


func _set_online(value: bool, message: String) -> void:
	online = value
	connection_changed.emit(value, message)

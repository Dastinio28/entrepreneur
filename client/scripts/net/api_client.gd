class_name ApiClient
extends Node
## Talks to the authoritative server (server/src/networking) over WebSocket, protocol v1.
## The client only sends commands and displays the view the server pushes; it never computes
## money, customers or rankings itself.
##
## Connection: `login()` signs in over HTTP (`POST /login`) to get a session token, then opens
## `/v1/ws` and sends `hello`. The server pushes a full view after every simulated day and after
## each command. If the link drops (or the server restarts) the client signs in again and reconnects
## with a backoff of 1 s doubling up to 30 s; commands that had no result yet are resent with the
## same command id, which the server treats as idempotent.

signal state_updated(state: Dictionary)
signal connection_changed(online: bool, message: String)
## A result carries `ok`, `commandId`, `type`, `targetId` (optional), `message` and `error` (when refused).
signal command_finished(result: Dictionary)
## One new notification (from the push or from a view); never emitted twice for the same id.
signal notification_received(notification: Dictionary)

const DEFAULT_PROFILE_PATH: String = "user://profile.cfg"
const CLIENT_VERSION: String = "0.1.0"
## A view can be large (rankings, archive): well above the 64 KiB default of WebSocketPeer.
const BUFFER_BYTES: int = 2 * 1024 * 1024

## Where the player name and secret are kept; tests point it somewhere else.
var profile_path: String = DEFAULT_PROFILE_PATH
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

var _socket: WebSocketPeer
var _player_name: String = ""
var _secret: String = ""
var _out_seq: int = 0
var _hello_sent: bool = false
var _backoff: float = NetProtocol.BACKOFF_MIN
var _reconnect_in: float = -1.0
var _stopped: bool = true
var _announced_online: bool = false
var _ping_in: float = NetProtocol.PING_SECONDS
var _silent_for: float = 0.0
var _pending: Dictionary = {} # commandId -> command Dictionary, waiting for its result
var _seen_notifications: Dictionary = {} # notification id -> true, for dedupe
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_load_profile()
	var env_url: String = OS.get_environment("ENTREPRENEUR_SERVER")
	if env_url != "":
		base_url = env_url


## Name and secret are kept on this PC so the player reconnects to the same company.
func _load_profile() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(profile_path) == OK:
		_player_name = str(cfg.get_value("player", "name", ""))
		_secret = str(cfg.get_value("player", "secret", ""))
	if _secret == "":
		var crypto: Crypto = Crypto.new()
		_secret = crypto.generate_random_bytes(18).hex_encode()


func player_name() -> String:
	return _player_name


func login(player_name_value: String) -> void:
	_player_name = player_name_value.strip_edges()
	var cfg: ConfigFile = ConfigFile.new()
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


# ------------------------------------------------------------------ sign-in (HTTP)
func _sign_in() -> void:
	if _player_name == "":
		return
	var req: HTTPRequest = HTTPRequest.new()
	req.timeout = 5.0
	add_child(req)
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
			_schedule_reconnect("Server unreachable at %s — start it with Lancer ENTREPRENEUR.bat" % base_url)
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
	var err: Error = _socket.connect_to_url(NetProtocol.ws_url(base_url))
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
			_set_online(true, "Connected as %s" % _player_name if not _announced_online else "Reconnected")
			_announced_online = true
			for command_id: String in _pending: # resend: the server answers duplicates with the stored result
				_send_command_frame(command_id, _pending[command_id])
		"season_snapshot", "tick_update":
			server_tick = int(payload.get("tick", server_tick))
			var date: Variant = payload.get("gameDate")
			if date is Dictionary:
				game_date = date
			var view: Variant = payload.get("view")
			if view is Dictionary:
				state = view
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

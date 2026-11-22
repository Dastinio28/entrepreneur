class_name ApiClient
extends Node
## Talks to the authoritative server (server/src/networking/game-server.ts) over HTTP/JSON.
## The client only sends commands and displays the state the server returns; it never
## computes money, customers or rankings itself.

signal state_updated(state: Dictionary)
signal connection_changed(online: bool, message: String)
signal command_finished(result: Dictionary)

const PROFILE_PATH: String = "user://profile.cfg"
const POLL_SECONDS: float = 1.0

var base_url: String = "http://127.0.0.1:7420"
var token: String = ""
var state: Dictionary = {}
var online: bool = false

var _poll: HTTPRequest
var _timer: Timer
var _player_name: String = ""
var _secret: String = ""


func _ready() -> void:
	_poll = HTTPRequest.new()
	_poll.timeout = 5.0
	add_child(_poll)
	_poll.request_completed.connect(_on_state)
	_timer = Timer.new()
	_timer.wait_time = POLL_SECONDS
	_timer.timeout.connect(_tick)
	add_child(_timer)
	_load_profile()
	var env_url: String = OS.get_environment("ENTREPRENEUR_SERVER")
	if env_url != "":
		base_url = env_url


## Name and secret are kept on this PC so the player reconnects to the same company.
func _load_profile() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(PROFILE_PATH) == OK:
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
	cfg.save(PROFILE_PATH)
	var req: HTTPRequest = HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		var data: Variant = _parse(result, body)
		if data is Dictionary and code == 200:
			token = str(data.get("token", ""))
			_set_online(true, "Connected as %s" % _player_name)
			_timer.start()
			_tick()
		elif data is Dictionary:
			_set_online(false, str(data.get("message", "Login refused")))
		else:
			_set_online(false, "Server unreachable at %s — start it with Lancer ENTREPRENEUR.bat" % base_url)
	)
	req.request(base_url + "/login", PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST,
		JSON.stringify({"name": _player_name, "secret": _secret}))


func send_command(command: Dictionary) -> void:
	var req: HTTPRequest = HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		var data: Variant = _parse(result, body)
		if code == 401:
			login(_player_name)
		var out: Dictionary = data if data is Dictionary else {"ok": false, "message": "Server unreachable"}
		command_finished.emit(out)
		_tick()
	)
	req.request(base_url + "/command", _auth_headers(), HTTPClient.METHOD_POST, JSON.stringify(command))


func _tick() -> void:
	if token == "" or _poll.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	_poll.request(base_url + "/state", _auth_headers())


func _on_state(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var data: Variant = _parse(result, body)
	if code == 401 and _player_name != "":
		login(_player_name) # token lost (server restart): reconnect transparently
		return
	if data is Dictionary and code == 200:
		state = data
		if not online:
			_set_online(true, "Reconnected")
		state_updated.emit(state)
	else:
		_set_online(false, "Connection lost — retrying…")


func _auth_headers() -> PackedStringArray:
	return PackedStringArray(["Content-Type: application/json", "Authorization: Bearer %s" % token])


func _parse(result: int, body: PackedByteArray) -> Variant:
	if result != HTTPRequest.RESULT_SUCCESS:
		return null
	return JSON.parse_string(body.get_string_from_utf8())


func _set_online(value: bool, message: String) -> void:
	online = value
	connection_changed.emit(value, message)

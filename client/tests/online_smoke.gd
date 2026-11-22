extends SceneTree
## Checks the public "Play online" server with the game's own network stack, without creating an
## account (that would take a company seat): HTTPS health, a refused sign-in, and a WebSocket open.
##   node tools/godot.mjs --headless --path client --script res://tests/online_smoke.gd

var _http: HTTPRequest
var _ws: WebSocketPeer
var _step: String = "health"
var _elapsed: float = 0.0


func _initialize() -> void:
	print("ONLINE address ", OnlineConfig.address())
	_http = HTTPRequest.new()
	root.add_child(_http)
	_http.set_tls_options(OnlineConfig.tls_for(OnlineConfig.address()))
	_http.request_completed.connect(_on_done)


func _on_done(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		_fail("%s: request result %d" % [_step, result])
		return
	if _step == "health":
		print("ONLINE health ", code, " ", body.get_string_from_utf8().left(80))
		_step = "login"
		_http.request(OnlineConfig.address() + "/v1/auth/login", PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, JSON.stringify({"email": "nobody@example.com", "password": "wrong-password-123"}))
	elif _step == "login":
		print("ONLINE refused sign-in ", code)
		_step = "ws"
		_ws = WebSocketPeer.new()
		_ws.connect_to_url(NetProtocol.ws_url(OnlineConfig.address()), OnlineConfig.tls_for(OnlineConfig.address()))


func _process(delta: float) -> bool:
	if _elapsed == 0.0:
		_http.request(OnlineConfig.address() + "/health") # the root joins the tree after _initialize
	_elapsed += delta
	if _elapsed > 40.0:
		_fail("timeout at " + _step)
		return true
	if _ws != null:
		_ws.poll()
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			print("ONLINE_PASS websocket open over wss")
			_ws.close()
			quit()
			return true
		if _ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_fail("websocket closed %d" % _ws.get_close_code())
			return true
	return false


func _fail(why: String) -> void:
	print("ONLINE_FAIL ", why)
	quit(1)

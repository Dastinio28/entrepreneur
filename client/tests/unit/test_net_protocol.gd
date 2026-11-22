extends TestCase
## Network protocol helpers: URL, backoff, integer rule, frame codec, result mapping.


func test_ws_url_from_http_base() -> void:
	assert_eq(NetProtocol.ws_url("http://127.0.0.1:7420"), "ws://127.0.0.1:7420/v1/ws", "http to ws")
	assert_eq(NetProtocol.ws_url("https://play.example.test/"), "wss://play.example.test/v1/ws", "https to wss, slash trimmed")
	assert_eq(NetProtocol.ws_url("  http://localhost:1//"), "ws://localhost:1/v1/ws", "spaces and slashes trimmed")


func test_backoff_doubles_from_one_to_thirty_seconds() -> void:
	var delay: float = NetProtocol.BACKOFF_MIN
	var seen: Array[float] = []
	for i: int in 8:
		seen.append(delay)
		delay = NetProtocol.next_backoff(delay)
	assert_eq(seen, [1.0, 2.0, 4.0, 8.0, 16.0, 30.0, 30.0, 30.0] as Array[float], "1 s doubling up to 30 s")
	assert_eq(NetProtocol.next_backoff(0.0), 2.0, "never below the minimum")


func test_jitter_stays_within_a_quarter_of_the_delay() -> void:
	assert_eq(NetProtocol.with_jitter(4.0, 0.0), 4.0, "no jitter at 0")
	assert_eq(NetProtocol.with_jitter(4.0, 1.0), 5.0, "25 % at 1")
	assert_eq(NetProtocol.with_jitter(100.0, 1.0), 37.5, "delay is capped first")
	assert_eq(NetProtocol.with_jitter(0.1, 0.0), 1.0, "and floored")


func test_whole_floats_become_ints_before_sending() -> void:
	var cleaned: Variant = NetProtocol.normalize({"priceCents": 1900.0, "name": "A", "segments": ["freelancers"], "nested": {"n": 5.0}, "ratio": 0.5})
	assert_eq(typeof(cleaned["priceCents"]), TYPE_INT, "float cents to int")
	assert_eq(typeof(cleaned["nested"]["n"]), TYPE_INT, "nested too")
	assert_eq(typeof(cleaned["ratio"]), TYPE_FLOAT, "a real fraction stays a float")
	var text: String = NetProtocol.encode("command", 3, {"commandId": "c", "type": "T", "payload": {"amountCents": 1000.0}})
	assert_true(text.contains("\"amountCents\":1000"), "serialized without a decimal")
	assert_false(text.contains("1000.0"), "no 1000.0 in the frame")


func test_encode_builds_the_envelope() -> void:
	var data: Variant = JSON.parse_string(NetProtocol.encode("ping", 7, {"clientTime": 5}))
	assert_eq(int(data["v"]), 1, "version")
	assert_eq(data["type"], "ping", "type")
	assert_eq(int(data["seq"]), 7, "seq")
	assert_eq(int(data["payload"]["clientTime"]), 5, "payload")


func test_decode_accepts_valid_frames_and_ignores_garbage() -> void:
	var frame: Dictionary = NetProtocol.decode("{\"v\":1,\"type\":\"pong\",\"seq\":4,\"payload\":{\"clientTime\":9}}")
	assert_eq(frame["type"], "pong", "type")
	assert_eq(frame["seq"], 4, "seq is an int")
	assert_eq(int(frame["payload"]["clientTime"]), 9, "payload kept")
	assert_true(NetProtocol.decode("not json").is_empty(), "garbage ignored")
	assert_true(NetProtocol.decode("[1,2]").is_empty(), "array ignored")
	assert_true(NetProtocol.decode("{\"type\":\"x\"}").is_empty(), "missing payload ignored")


func test_command_payload_splits_type_from_fields() -> void:
	var out: Dictionary = NetProtocol.command_payload({"type": "SET_PRODUCT_PRICE", "productId": "product_3", "priceCents": 2900}, "cmd-1")
	assert_eq(out["commandId"], "cmd-1", "id")
	assert_eq(out["type"], "SET_PRODUCT_PRICE", "type")
	assert_eq(out["payload"], {"productId": "product_3", "priceCents": 2900}, "fields without type")


func test_result_mapping_keeps_the_shape_the_ui_expects() -> void:
	var ok: Dictionary = NetProtocol.result_from({"commandId": "c", "status": "accepted", "ok": true, "code": "OK", "message": "", "id": "company_7", "sequence": 12.0})
	assert_true(ok["ok"], "ok")
	assert_eq(ok["id"], "company_7", "id")
	assert_eq(ok["sequence"], 12, "sequence cast to int")
	var refused: Dictionary = NetProtocol.result_from({"commandId": "c", "status": "rejected", "ok": false, "code": "INSUFFICIENT_FUNDS", "message": "Cannot pay the recruitment fee"})
	assert_false(refused["ok"], "refused")
	assert_eq(refused["message"], "Cannot pay the recruitment fee", "server message shown")
	var bare: Dictionary = NetProtocol.result_from({"ok": false, "code": "RATE_LIMITED"})
	assert_eq(bare["message"], "Refused (RATE_LIMITED)", "fallback message")


func test_command_ids_are_unique_and_well_formed() -> void:
	var a: String = NetProtocol.new_command_id()
	var b: String = NetProtocol.new_command_id()
	assert_true(a != b, "unique")
	assert_true(a.begins_with("cmd-") and a.length() == 28, "cmd- plus 24 hex characters")

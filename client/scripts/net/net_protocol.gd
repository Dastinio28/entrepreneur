class_name NetProtocol
extends RefCounted
## Pure helpers for the server protocol v1 (docs/MULTIPLAYER.md): frame encoding and decoding,
## the WebSocket URL, the reconnection backoff and the integer rule for JSON numbers.
## No node, no socket and no state here, so every function is unit-tested headless.

const VERSION: int = 1
const PATH: String = "/v1/ws"
const BACKOFF_MIN: float = 1.0
const BACKOFF_MAX: float = 30.0
const PING_SECONDS: float = 15.0
## The server closes a connection that is silent for 45 s; give up a little earlier.
const SILENCE_SECONDS: float = 40.0
## Close codes the server uses on purpose (see ws-gateway.ts).
const CLOSE_NOT_AUTHENTICATED: int = 4401
const CLOSE_REPLACED: int = 4409
const CLOSE_SEASON_ROLLED: int = 4410


## `http://host:port` becomes `ws://host:port/v1/ws`; `https` becomes `wss`.
static func ws_url(base_url: String) -> String:
	var base: String = base_url.strip_edges()
	while base.ends_with("/"):
		base = base.substr(0, base.length() - 1)
	if base.begins_with("https://"):
		base = "wss://" + base.substr(8)
	elif base.begins_with("http://"):
		base = "ws://" + base.substr(7)
	return base + PATH


## Doubles the delay up to the maximum: 1, 2, 4, 8, 16, 30, 30...
static func next_backoff(current: float) -> float:
	return clampf(maxf(current, BACKOFF_MIN) * 2.0, BACKOFF_MIN, BACKOFF_MAX)


## The wait before the next attempt: the current delay plus up to 25 % of random jitter.
static func with_jitter(delay: float, unit_random: float) -> float:
	return clampf(delay, BACKOFF_MIN, BACKOFF_MAX) * (1.0 + 0.25 * clampf(unit_random, 0.0, 1.0))


## JSON numbers arrive as floats in Godot and a float that prints as `1000.0` is refused by the
## server's integer schemas, so every whole float is turned back into an int before sending.
static func normalize(value: Variant) -> Variant:
	if value is float:
		var f: float = value
		if is_finite(f) and f == floorf(f) and absf(f) < 9007199254740992.0:
			return int(f)
		return f
	if value is Dictionary:
		var out: Dictionary = {}
		for key: Variant in value:
			out[key] = normalize(value[key])
		return out
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			list.append(normalize(item))
		return list
	return value


## One envelope `{v, type, seq, payload}` as JSON text.
static func encode(type: String, seq: int, payload: Dictionary) -> String:
	return JSON.stringify({"v": VERSION, "type": type, "seq": seq, "payload": normalize(payload)})


## Parses a server frame. Returns `{type, seq, payload}`, or an empty dictionary when the text is
## not a valid envelope (the caller ignores it).
static func decode(text: String) -> Dictionary:
	var parser: JSON = JSON.new()
	if parser.parse(text) != OK: # quiet on garbage: no engine error is logged
		return {}
	var data: Variant = parser.data
	if not (data is Dictionary):
		return {}
	var frame: Dictionary = data
	if not (frame.get("type") is String) or not (frame.get("payload") is Dictionary):
		return {}
	return {"type": str(frame["type"]), "seq": int(frame.get("seq", 0)), "payload": frame["payload"]}


## Splits a UI command `{"type": "SET_PRODUCT_PRICE", "productId": ...}` into the protocol `command`
## payload `{commandId, type, payload}`.
static func command_payload(command: Dictionary, command_id: String) -> Dictionary:
	var rest: Dictionary = command.duplicate()
	rest.erase("type")
	return {"commandId": command_id, "type": str(command.get("type", "")), "payload": rest}


## A `command_result` payload as the UI receives it: every field the server sent is passed through
## unchanged (`ok`, `commandId`, `type`, `targetId`, `message`, `error`, `status`, `code`, `id`,
## `sequence`...), with `ok`, `code`, `message`, `status`, `commandId` and `type` always present, whole
## numbers as ints, and a fallback message for a refusal that came without one.
static func result_from(payload: Dictionary) -> Dictionary:
	var out: Dictionary = normalize(payload.duplicate(true))
	out["ok"] = bool(payload.get("ok", false))
	out["code"] = str(payload.get("code", ""))
	out["message"] = str(payload.get("message", ""))
	out["status"] = str(payload.get("status", ""))
	out["commandId"] = str(payload.get("commandId", ""))
	out["type"] = str(payload.get("type", ""))
	for key: String in ["id", "targetId"]:
		if payload.has(key):
			out[key] = str(payload[key])
	if payload.get("sequence") != null:
		out["sequence"] = int(payload["sequence"])
	if out["ok"] == false and out["message"] == "":
		out["message"] = "Refused (%s)" % out["code"]
	return out


## A locally built refusal (offline, link lost) in the same shape as a server result.
static func local_failure(code: String, message: String, command: Dictionary, command_id: String = "") -> Dictionary:
	return {
		"ok": false,
		"code": code,
		"message": message,
		"status": "rejected",
		"commandId": command_id,
		"type": str(command.get("type", "")),
		"error": {"code": code, "message": message},
	}


## The notifications of `list` (any order) that `seen` does not know yet, oldest first, marking them
## as seen. Both the `notification` push and the lists inside views go through this, so a
## notification is announced once however many times the server repeats it.
static func fresh_notifications(seen: Dictionary, list: Variant) -> Array[Dictionary]:
	var fresh: Array[Dictionary] = []
	if not (list is Array):
		return fresh
	for entry: Variant in list:
		if not (entry is Dictionary):
			continue
		var note: Dictionary = normalize(entry)
		var id: String = str(note.get("id", ""))
		if id == "" or seen.has(id):
			continue
		seen[id] = true
		fresh.push_front(note) # views list newest first, so inserting at the front yields oldest first
	return fresh


## A random command id (32 hex characters), unique per command and stable across resends.
static func new_command_id() -> String:
	var crypto: Crypto = Crypto.new()
	return "cmd-" + crypto.generate_random_bytes(12).hex_encode()


# ------------------------------------------------------------------ accounts
const PASSWORD_MIN: int = 10
const AUTH_STATUS_UNREACHABLE: String = "Server unreachable — start it with Lancer ENTREPRENEUR.bat"


## Client-side check of the sign-in form (the server checks again). Returns an error text, or "".
static func credentials_problem(email: String, password: String, display_name: String = "", registering: bool = false) -> String:
	var mail: String = email.strip_edges()
	var at: int = mail.find("@")
	if at < 1 or mail.find(".", at) < at + 2 or mail.contains(" "):
		return "Enter a valid email address."
	if registering:
		var name: String = display_name.strip_edges()
		if name.length() < 2 or name.length() > 24:
			return "Display name: 2 to 24 characters."
		if password.length() < PASSWORD_MIN:
			return "Password: at least %d characters." % PASSWORD_MIN
	elif password == "":
		return "Enter your password."
	return ""


## The text shown for a refused sign-in: the server's own message, plus the wait for a lockout.
static func auth_error_text(data: Dictionary) -> String:
	var text: String = str(data.get("message", "Sign-in refused"))
	var wait: int = int(data.get("retryAfterSeconds", 0))
	if wait > 0:
		text += " (%s)" % wait_text(wait)
	return text


static func wait_text(seconds: int) -> String:
	if seconds >= 120:
		return "about %d minutes" % int(ceil(seconds / 60.0))
	if seconds >= 60:
		return "about a minute"
	return "%d s" % seconds


# ------------------------------------------------------------------ server address (round 4)
const DEFAULT_PORT: int = 7420
const DEFAULT_ADDRESS: String = "127.0.0.1:7420"


## What the player types in "Server address" ("192.168.1.20", "host:7420", "http://host:7420")
## as a base URL ("http://192.168.1.20:7420"), or "" when it is not a usable address.
static func base_url_from_address(address: String) -> String:
	var text: String = address.strip_edges()
	var scheme: String = "http"
	for prefix: String in ["http://", "https://", "ws://", "wss://"]:
		if text.to_lower().begins_with(prefix):
			scheme = "https" if prefix.begins_with("https") or prefix.begins_with("wss") else "http"
			text = text.substr(prefix.length())
	while text.ends_with("/"):
		text = text.substr(0, text.length() - 1)
	if text == "" or text.contains("/") or text.contains(" ") or text.contains("@"):
		return ""
	var host: String = text
	var port: int = DEFAULT_PORT
	var colon: int = text.rfind(":")
	if colon >= 0:
		host = text.substr(0, colon)
		var port_text: String = text.substr(colon + 1)
		if not port_text.is_valid_int():
			return ""
		port = int(port_text)
	if host == "" or port < 1 or port > 65535:
		return ""
	return "%s://%s:%d" % [scheme, host, port]


## The short form shown in the field: "http://127.0.0.1:7420" becomes "127.0.0.1:7420".
static func address_from_base_url(base_url: String) -> String:
	var text: String = base_url.strip_edges()
	if text.begins_with("http://"):
		text = text.substr(7)
	return text


## A `tick_update` may carry a light view (only `founder`, `social`... changed). A full view has
## `seasonId` (or the frame says `partial: false`) and replaces the state; a light one is merged
## key by key into the previous state.
static func merge_view(previous: Dictionary, incoming: Dictionary, partial_flag: Variant = null) -> Dictionary:
	var partial: bool = bool(partial_flag) if partial_flag is bool else not incoming.has("seasonId")
	if not partial or previous.is_empty():
		return incoming
	var merged: Dictionary = previous.duplicate()
	for key: Variant in incoming:
		merged[key] = incoming[key]
	return merged

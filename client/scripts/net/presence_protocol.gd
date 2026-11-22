class_name PresenceProtocol
extends RefCounted
## Pure helpers for the shared-world messages of protocol v1 (round 4, docs/MULTIPLAYER.md):
## `presence`, `travel`, `chat`, `emote`, `block`, `mute` sent by the client, and
## `presence_update`, `presence_correction`, `chat_message`, `emote` pushed by the server.
## Every incoming payload is normalised here (types, ranges, defaults) so the scene code never
## reads raw JSON; nothing here touches a node or a socket.

const ANIMS: Array[String] = ["idle", "walk", "run", "sit", "sleep"]
const AT_SPOTS: Array[String] = ["", "desk", "bed"]
const EMOTES: Array[String] = ["wave", "thumbs_up", "laugh", "clap", "shrug", "angry"]
## Text shown in the bubble over an avatar for each emote (keys 1 to 6 in the world).
const EMOTE_TEXT: Dictionary = {
	"wave": "waves", "thumbs_up": "thumbs up", "laugh": "laughs",
	"clap": "claps", "shrug": "shrugs", "angry": "is angry",
}
const CHAT_MAX_CHARS: int = 200
const ACTIVITIES: Array[String] = ["sleeping", "working", "gym", "park", "cafe", "socialising", "commuting", "idle", "burnout"]


## The `presence` payload: position rounded to the centimetre, yaw in degrees (-180, 180].
static func presence_payload(x: float, z: float, yaw_deg: float, anim: String, at: String = "") -> Dictionary:
	return {
		"x": round(x * 100.0) / 100.0,
		"z": round(z * 100.0) / 100.0,
		"yaw": round(wrap_yaw(yaw_deg) * 10.0) / 10.0,
		"anim": anim if ANIMS.has(anim) else "idle",
		"at": at if AT_SPOTS.has(at) else "",
	}


static func wrap_yaw(yaw_deg: float) -> float:
	var y: float = fposmod(yaw_deg + 180.0, 360.0) - 180.0
	return 180.0 if is_equal_approx(y, -180.0) else y


## One player entry of a `presence_update`, with every field present and typed.
static func parse_player(entry: Variant) -> Dictionary:
	if not (entry is Dictionary):
		return {}
	var e: Dictionary = entry
	var id: String = str(e.get("id", ""))
	if id == "":
		return {}
	var anim: String = str(e.get("anim", "idle"))
	var activity: String = str(e.get("activity", "idle"))
	var company: Variant = e.get("company")
	return {
		"id": id,
		"name": str(e.get("name", "Founder")),
		"kind": "ai" if str(e.get("kind", "human")) == "ai" else "human",
		"x": _num(e.get("x")),
		"z": _num(e.get("z")),
		"yaw": _num(e.get("yaw")),
		"anim": anim if ANIMS.has(anim) else "idle",
		"district": str(e.get("district", "")),
		"activity": activity if ACTIVITIES.has(activity) else "idle",
		"online": bool(e.get("online", true)),
		"home_slot": int(e.get("homeSlot", -1)) if e.get("homeSlot") != null else -1,
		"company": str(company) if company != null else "",
	}


## Every valid player of a `presence_update` payload.
static func parse_players(payload: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var list: Variant = payload.get("players")
	if not (list is Array):
		return out
	for entry: Variant in list:
		var p: Dictionary = parse_player(entry)
		if not p.is_empty():
			out.append(p)
	return out


## Whether an avatar is drawn in the street: offline founders and sleepers are inside their homes.
static func visible_in_world(player: Dictionary) -> bool:
	return bool(player.get("online", false)) and str(player.get("activity", "")) != "sleeping" and str(player.get("anim", "")) != "sleep"


static func parse_correction(payload: Dictionary) -> Dictionary:
	return {"x": _num(payload.get("x")), "z": _num(payload.get("z")), "reason": str(payload.get("reason", ""))}


## A `chat_message` as the chat box shows it. The server already masked filtered words with `*`;
## the text is only trimmed, cut to the limit and flattened to one line here.
static func parse_chat(payload: Dictionary) -> Dictionary:
	return {
		"id": str(payload.get("id", "")),
		"from": str(payload.get("from", "")),
		"from_name": str(payload.get("fromName", "Founder")),
		"text": clean_chat(str(payload.get("text", ""))),
		"scope": "private" if str(payload.get("scope", "local")) == "private" else "local",
		"sent_at_ms": int(payload.get("sentAtMs", 0)),
	}


## One line, no control characters, at most CHAT_MAX_CHARS characters.
static func clean_chat(text: String) -> String:
	var out: String = ""
	for i: int in range(text.length()):
		var code: int = text.unicode_at(i)
		out += " " if code < 32 or code == 127 else text[i]
	out = out.strip_edges()
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.substr(0, CHAT_MAX_CHARS)


## Why a chat line cannot be sent, or "" when it can.
static func chat_problem(text: String) -> String:
	var clean: String = clean_chat(text)
	if clean == "":
		return "Type a message first."
	if text.strip_edges().length() > CHAT_MAX_CHARS:
		return "Messages are limited to %d characters." % CHAT_MAX_CHARS
	return ""


static func chat_payload(text: String, to: String = "") -> Dictionary:
	var payload: Dictionary = {"text": clean_chat(text)}
	if to != "":
		payload["to"] = to
	return payload


static func emote_valid(emote_id: String) -> bool:
	return EMOTES.has(emote_id)


## The emote bound to a number key (1 to 6), or "".
static func emote_for_key(number: int) -> String:
	return EMOTES[number - 1] if number >= 1 and number <= EMOTES.size() else ""


static func _num(value: Variant) -> float:
	if value is float or value is int:
		var f: float = float(value)
		return f if is_finite(f) else 0.0
	return 0.0

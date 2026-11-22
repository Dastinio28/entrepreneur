class_name ChatLog
extends RefCounted
## The chat box's memory: the last messages (PresenceProtocol.parse_chat entries) with the local
## time they arrived. Messages from muted or blocked founders are dropped here too (the server
## already does not deliver them; this covers a list that changed in flight). Filtered words
## arrive masked with `*` from the server and are shown exactly as received.

const MAX_LINES: int = 50
## A line stays on screen this long while the chat box is closed, then fades.
const SHOW_SECONDS: float = 12.0

var entries: Array[Dictionary] = []


## Adds a message received at `now_s` (seconds). Returns false when it was dropped.
func add(message: Dictionary, now_s: float, hidden_ids: Array[String] = []) -> bool:
	var text: String = str(message.get("text", ""))
	if text == "" or hidden_ids.has(str(message.get("from", ""))):
		return false
	var entry: Dictionary = message.duplicate()
	entry["received_s"] = now_s
	entries.append(entry)
	while entries.size() > MAX_LINES:
		entries.pop_front()
	return true


## Adds a local notice ("Message not sent: ...") in the same list.
func add_notice(text: String, now_s: float) -> void:
	entries.append({"id": "", "from": "", "from_name": "", "text": text, "scope": "notice", "received_s": now_s})
	while entries.size() > MAX_LINES:
		entries.pop_front()


## "Ava: hello", "[Private] Ava: hello", or the notice text.
static func line_text(entry: Dictionary) -> String:
	match str(entry.get("scope", "local")):
		"notice":
			return str(entry.get("text", ""))
		"private":
			return "[Private] %s: %s" % [entry.get("from_name", ""), entry.get("text", "")]
	return "%s: %s" % [entry.get("from_name", ""), entry.get("text", "")]


## The last `count` lines still on screen at `now_s` (all of them while the box is open).
func visible_lines(now_s: float, open: bool, count: int = 8) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in entries:
		if open or now_s - float(entry.get("received_s", 0.0)) <= SHOW_SECONDS:
			out.append(entry)
	return out.slice(maxi(out.size() - count, 0))


## Opacity of a line at `now_s`: 1 while fresh, fading over the last 2 s of SHOW_SECONDS.
static func line_alpha(entry: Dictionary, now_s: float, open: bool) -> float:
	if open:
		return 1.0
	var age: float = now_s - float(entry.get("received_s", 0.0))
	return clampf((SHOW_SECONDS - age) / 2.0, 0.0, 1.0)


## "/w Name text" sends a private message: returns `{to_name, text}`, or {} for a public line.
static func parse_private(line: String) -> Dictionary:
	var text: String = line.strip_edges()
	if not (text.begins_with("/w ") or text.begins_with("/msg ")):
		return {}
	var rest: String = text.substr(text.find(" ") + 1).strip_edges()
	var space: int = rest.find(" ")
	if space <= 0:
		return {"to_name": rest, "text": ""}
	return {"to_name": rest.substr(0, space), "text": rest.substr(space + 1).strip_edges()}

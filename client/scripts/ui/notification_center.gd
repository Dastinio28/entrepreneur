class_name NotificationCenter
extends RefCounted
## The player's notification list: merges the snapshot list (`notifications` in the view) with live
## pushes, deduplicated by id, and tracks which ones are still unread. Notifications that were
## already in the first snapshot count as read: only what arrives while the player is here is new.

const MAX_ITEMS: int = 60
const TONES: Dictionary = {"info": "info", "warning": "warn", "critical": "bad"}

## Newest first.
var items: Array[Dictionary] = []
var _ids: Dictionary = {}
var _unread: Dictionary = {}
var _seeded: bool = false


## Feeds the `notifications` array of a view. Returns the notifications not seen before, and
## only after the first snapshot (that one just seeds the list as read).
func ingest_snapshot(list: Variant) -> Array[Dictionary]:
	var fresh: Array[Dictionary] = []
	if list is Array:
		for entry: Variant in list:
			if entry is Dictionary and _add(entry as Dictionary, _seeded) and _seeded:
				fresh.append(entry as Dictionary)
	_seeded = true
	_sort()
	return fresh


## A live `notification_received`. True when it was new.
func push(notification: Dictionary) -> bool:
	_seeded = true
	var added: bool = _add(notification, true)
	if added:
		_sort()
	return added


func unread_count() -> int:
	return _unread.size()


func is_unread(id: String) -> bool:
	return _unread.has(id)


func mark_all_read() -> void:
	_unread.clear()


## [{day: int, items: Array[Dictionary]}], newest day first, newest first inside a day.
func grouped() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for n: Dictionary in items:
		var day: int = int(n.get("day", 0))
		if out.is_empty() or int(out[out.size() - 1].day) != day:
			out.append({"day": day, "items": [] as Array[Dictionary]})
		(out[out.size() - 1].items as Array[Dictionary]).append(n)
	return out


## Toast / pill tone for a severity: "info", "warn" or "bad".
static func tone_of(severity: Variant) -> String:
	return str(TONES.get(str(severity), "info"))


func _add(n: Dictionary, unread: bool) -> bool:
	var id: String = str(n.get("id", ""))
	if id == "" or _ids.has(id):
		return false
	_ids[id] = true
	items.append(n)
	if unread:
		_unread[id] = true
	return true


func _sort() -> void:
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da: int = int(a.get("day", 0))
		var db: int = int(b.get("day", 0))
		return da > db if da != db else str(a.get("id")) > str(b.get("id")))
	while items.size() > MAX_ITEMS:
		var gone: Dictionary = items.pop_back()
		_unread.erase(str(gone.get("id")))

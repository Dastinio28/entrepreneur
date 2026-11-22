class_name RemoteAvatars
extends Node3D
## Every other founder of the season in the 3D city, kept in sync with `presence_update`:
## creates an avatar the first time a founder is seen, hides those asleep or offline (they are
## inside their homes), removes the ones that left the list, colours name plates by relation tier
## and plays emotes. Our own entry is skipped (the local Player draws us).

signal avatar_added(avatar: RemoteAvatar)
signal avatar_removed(avatar: RemoteAvatar)

var my_id: String = ""
var camera: Camera3D
var avatars: Dictionary = {} # participant id -> RemoteAvatar
## The last parsed entry of each founder, including the hidden ones (for "who is here" lists).
var entries: Dictionary = {}
var _last_seen_ms: Dictionary = {} # participant id -> local ms of the last entry
var _tiers: Dictionary = {} # participant id -> relation tier

## The server may send only changed entries but repeats the full list at least every 2 s: a
## founder absent for longer than this has left.
const STALE_MS: int = 3500


## Applies a (full or partial) `presence_update` list received at local time `now_ms`.
func apply_players(players: Array, now_ms: int) -> void:
	for p: Variant in players:
		if not (p is Dictionary):
			continue
		var entry: Dictionary = p
		var id: String = str(entry.get("id", ""))
		if id == "" or id == my_id:
			continue
		_last_seen_ms[id] = now_ms
		entries[id] = entry
		if not PresenceProtocol.visible_in_world(entry):
			_remove(id)
			continue
		var avatar: RemoteAvatar = avatars.get(id)
		if avatar == null:
			avatar = RemoteAvatar.new(id)
			avatars[id] = avatar
			avatar.set_tier(str(_tiers.get(id, "neutral")))
			avatar.apply_presence(entry, now_ms) # name known before listeners see the avatar
			add_child(avatar)
			avatar_added.emit(avatar)
			continue
		avatar.apply_presence(entry, now_ms)


## Forgets founders not listed for STALE_MS (they left the season or the server dropped them).
func prune(now_ms: int) -> void:
	for id: String in _last_seen_ms.keys():
		if now_ms - int(_last_seen_ms[id]) > STALE_MS:
			_last_seen_ms.erase(id)
			entries.erase(id)
			_remove(id)


## Name-plate colours from the relations of `view.social` (participant id -> tier).
func apply_tiers(tiers: Dictionary) -> void:
	_tiers = tiers.duplicate()
	for id: String in avatars:
		(avatars[id] as RemoteAvatar).set_tier(str(tiers.get(id, "neutral")))


func show_emote(from_id: String, emote_id: String) -> bool:
	var avatar: RemoteAvatar = avatars.get(from_id)
	if avatar == null:
		return false
	avatar.show_emote(emote_id)
	return true


func avatar(id: String) -> RemoteAvatar:
	return avatars.get(id)


## Founders (entries) standing within `radius` metres of (x, z), nearest first, hidden ones excluded.
func founders_near(x: float, z: float, radius: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in avatars:
		var e: Dictionary = entries.get(id, {})
		var d: float = Vector2(float(e.get("x", 0.0)) - x, float(e.get("z", 0.0)) - z).length()
		if d <= radius:
			var copy: Dictionary = e.duplicate()
			copy["distance"] = d
			out.append(copy)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["distance"]) < float(b["distance"]))
	return out


func _process(delta: float) -> void:
	var now_ms: int = Time.get_ticks_msec()
	var cam_pos: Vector3 = camera.global_position if camera != null and camera.is_inside_tree() else Vector3.ZERO
	prune(now_ms)
	for id: String in avatars:
		(avatars[id] as RemoteAvatar).step(now_ms, delta, cam_pos)


func _remove(id: String) -> void:
	var avatar: RemoteAvatar = avatars.get(id)
	if avatar == null:
		return
	avatars.erase(id)
	avatar_removed.emit(avatar)
	if avatar.get_parent() == self:
		remove_child(avatar)
	avatar.queue_free()

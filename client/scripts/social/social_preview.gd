class_name SocialPreview
extends Node
## Developer preview of the round 4 interface without a server (ENTREPRENEUR_FIXTURE): feeds the
## world the fixture view (SocialSampleData), a game clock, a second founder walking up to the
## player through `presence_update` frames, a chat line and an emote, then opens what the value
## asks for: `hud`, `social`, `wheel`, `sleep`, `taxi` or `place:<place id>`. Used for screenshots
## and visual checks; it never runs in a normal game and sends nothing to any server.

const FRAME_SECONDS: float = 0.1

var main: Node3D
var _t: float = 0.0
var _frame_wait: float = 0.0
var _opened: bool = false


static func requested() -> String:
	return OS.get_environment("ENTREPRENEUR_FIXTURE")


func _ready() -> void:
	var api: ApiClient = main.get("api")
	api.set_process(false) # the preview shows fixtures only: no connection attempts
	_set_clock(api)
	api.participant_id = SocialSampleData.ME
	_feed_state(api)
	api.chat_received.emit(PresenceProtocol.parse_chat({"id": "c1", "from": SocialSampleData.FRIEND, "fromName": "Ava Stone", "text": "Coffee at the plaza after the client meeting?", "scope": "local", "sentAtMs": 0}))
	api.chat_received.emit(PresenceProtocol.parse_chat({"id": "c2", "from": SocialSampleData.RIVAL, "fromName": "Soren Nguyen", "text": "Your pricing is a ***** joke.", "scope": "local", "sentAtMs": 0}))


## The fixture time (07:45, or 23:10 for the night): re-applied every frame, so the slow movie
## maker capture does not advance it.
func _set_clock(api: ApiClient) -> void:
	var night: bool = requested() == "sleep"
	api.clock.apply(SocialSampleData.clock(12, 23 if night else 7, 10 if night else 45), ApiClient._now_ms())


func _feed_state(api: ApiClient) -> void:
	var state: Dictionary = SocialSampleData.state()
	state["founder"]["energy"] = 24 if requested() == "sleep" else 72
	api.state = state
	api.state_updated.emit(state)


func _process(delta: float) -> void:
	_t += delta
	_frame_wait -= delta
	var api: ApiClient = main.get("api")
	_set_clock(api)
	if _frame_wait <= 0.0:
		_frame_wait = FRAME_SECONDS
		api.presence_updated.emit(_players(), SocialSampleData.clock())
		if int(_t * 10.0) % 20 == 0:
			_feed_state(api) # keeps the HUD on the fixture if a stray offline message arrived
	if not _opened and _t > 1.6:
		_opened = true
		_open(requested())
	if _t > 1.2 and _t < 1.3:
		api.emote_received.emit(SocialSampleData.FRIEND, "wave")


## Ava walks from a few metres away to stand in front of the player, facing them.
func _players() -> Array:
	var player: Player = main.get("player")
	var p: Vector3 = player.global_position
	var arrive: float = clampf(_t / 1.2, 0.0, 1.0)
	var from: Vector3 = p + Vector3(4.0, 0.0, -3.0)
	var to: Vector3 = p + Vector3(-0.6, 0.0, -1.6)
	var at: Vector3 = from.lerp(to, arrive)
	var facing: float = rad_to_deg(atan2(p.x - at.x, p.z - at.z))
	var ava: Dictionary = SocialSampleData.presence_entry(SocialSampleData.FRIEND, "Ava Stone", at.x, at.z, "Lumen Works", "human", "walk" if arrive < 1.0 else "idle", "socialising")
	ava["yaw"] = facing
	var soren: Dictionary = SocialSampleData.presence_entry(SocialSampleData.RIVAL, "Soren Nguyen", p.x - 6.0, p.z + 8.0, "Plumeline", "ai", "idle", "idle")
	return [PresenceProtocol.parse_player(ava), PresenceProtocol.parse_player(soren)]


func _open(mode: String) -> void:
	var ui: WorldUi = main.get("world_ui")
	var api: ApiClient = main.get("api")
	var player: Player = main.get("player")
	match mode:
		"social":
			player.input_enabled = false
			ui.social_panel.open_panel(api.state)
		"wheel":
			player.input_enabled = false
			ui.wheel.open_for(main.get("avatars").entries.get(SocialSampleData.FRIEND, {}), api.state)
		"sleep":
			main.call("_use_bed")
		"taxi":
			player.input_enabled = false
			ui.taxi_panel.open_stand("taxi_residential", main.get("layout"), true)
		_:
			if mode.begins_with("place:"):
				var place: Dictionary = (main.get("layout") as LayoutView).place(mode.substr(6))
				if not place.is_empty():
					player.input_enabled = false
					ui.place_panel.open_place(place, [PresenceProtocol.parse_player(SocialSampleData.presence_entry(SocialSampleData.FRIEND, "Ava Stone", 0, 0, "Lumen Works"))])

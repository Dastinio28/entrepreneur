extends TestCase
## PresenceProtocol payloads, parsing of presence/chat/emote frames, ApiClient signals and the
## server address of the sign-in panel.

var _players: Array = []
var _fixes: Array[Dictionary] = []
var _chats: Array[Dictionary] = []
var _emotes: Array[String] = []


func test_presence_payload_rounds_and_validates() -> void:
	var p: Dictionary = PresenceProtocol.presence_payload(1.23456, -7.891, 190.0, "dance", "kitchen")
	assert_eq(p["x"], 1.23, "x to the centimetre")
	assert_eq(p["z"], -7.89, "z to the centimetre")
	assert_eq(p["yaw"], -170.0, "yaw wrapped to (-180, 180]")
	assert_eq(p["anim"], "idle", "unknown anim falls back to idle")
	assert_eq(p["at"], "", "unknown spot dropped")
	assert_eq(PresenceProtocol.presence_payload(0, 0, 0, "sleep", "bed")["at"], "bed", "bed kept")


func test_presence_frame_encodes_as_protocol_v1() -> void:
	var text: String = NetProtocol.encode("presence", 4, PresenceProtocol.presence_payload(2.0, 3.0, 90.0, "walk"))
	var parsed: Dictionary = JSON.parse_string(text)
	assert_eq(parsed["type"], "presence", "type")
	assert_true(text.contains("\"x\":2,"), "whole numbers sent as integers: %s" % text)


func test_parse_player_fills_every_field() -> void:
	var p: Dictionary = PresenceProtocol.parse_player({"id": "ai_2", "name": "Soren", "kind": "ai", "x": 3, "z": 4.5, "anim": "fly", "online": true, "homeSlot": 5, "company": "Plumeline"})
	assert_eq(p["kind"], "ai", "kind")
	assert_eq(p["x"], 3.0, "x as float")
	assert_eq(p["anim"], "idle", "unknown anim")
	assert_eq(p["activity"], "idle", "default activity")
	assert_eq(p["home_slot"], 5, "home slot")
	assert_eq(p["company"], "Plumeline", "company")
	assert_true(PresenceProtocol.parse_player({"name": "no id"}).is_empty(), "entry without id dropped")
	assert_true(PresenceProtocol.parse_player("junk").is_empty(), "junk dropped")


func test_sleeping_and_offline_founders_are_not_drawn() -> void:
	assert_true(PresenceProtocol.visible_in_world({"online": true, "activity": "working", "anim": "walk"}), "walking founder")
	assert_false(PresenceProtocol.visible_in_world({"online": false, "activity": "sleeping", "anim": "sleep"}), "offline")
	assert_false(PresenceProtocol.visible_in_world({"online": true, "activity": "sleeping", "anim": "idle"}), "asleep at home")


func test_chat_is_cleaned_and_limited() -> void:
	assert_eq(PresenceProtocol.clean_chat("  hi\nthere\t  you "), "hi there you", "one line, single spaces")
	assert_eq(PresenceProtocol.clean_chat("x".repeat(260)).length(), 200, "cut to 200")
	assert_eq(PresenceProtocol.chat_problem("   "), "Type a message first.", "empty")
	assert_true(PresenceProtocol.chat_problem("y".repeat(201)).contains("200"), "too long")
	assert_eq(PresenceProtocol.chat_problem("hello"), "", "fine")
	assert_eq(PresenceProtocol.chat_payload("hi", "seat2"), {"text": "hi", "to": "seat2"}, "private")
	assert_eq(PresenceProtocol.chat_payload("hi"), {"text": "hi"}, "local")


func test_masked_words_are_displayed_as_received() -> void:
	var m: Dictionary = PresenceProtocol.parse_chat({"id": "c1", "from": "seat2", "fromName": "Ava", "text": "what a **** idea", "scope": "local", "sentAtMs": 5})
	assert_eq(m["text"], "what a **** idea", "server mask kept")
	assert_eq(ChatLog.line_text(m), "Ava: what a **** idea", "chat line")


func test_emote_keys_map_to_the_six_emotes() -> void:
	assert_eq(PresenceProtocol.emote_for_key(1), "wave", "1")
	assert_eq(PresenceProtocol.emote_for_key(6), "angry", "6")
	assert_eq(PresenceProtocol.emote_for_key(7), "", "7 is nothing")


func _client() -> ApiClient:
	_players = []
	_fixes = []
	_chats = []
	_emotes = []
	var client: ApiClient = ApiClient.new()
	client.presence_updated.connect(func(players: Array, _clock: Dictionary) -> void: _players = players)
	client.presence_corrected.connect(func(x: float, z: float, reason: String) -> void: _fixes.append({"x": x, "z": z, "reason": reason}))
	client.chat_received.connect(func(m: Dictionary) -> void: _chats.append(m))
	client.emote_received.connect(func(from_id: String, id: String) -> void: _emotes.append("%s:%s" % [from_id, id]))
	return client


func test_api_client_emits_world_signals() -> void:
	var client: ApiClient = _client()
	client._on_frame({"type": "presence_update", "seq": 1, "payload": SocialSampleData.presence_update([SocialSampleData.presence_entry("seat2", "Ava", 1.0, 2.0)])})
	assert_eq(_players.size(), 1, "one founder")
	assert_eq((_players[0] as Dictionary)["name"], "Ava", "parsed")
	assert_true(client.clock.known, "clock read from presence")
	client._on_frame({"type": "presence_correction", "seq": 2, "payload": {"x": 5, "z": -3, "reason": "too_fast"}})
	assert_eq(_fixes[0], {"x": 5.0, "z": -3.0, "reason": "too_fast"}, "correction")
	client._on_frame({"type": "chat_message", "seq": 3, "payload": {"id": "c", "from": "seat2", "fromName": "Ava", "text": "hi", "scope": "private", "sentAtMs": 1}})
	assert_eq(_chats[0]["scope"], "private", "chat")
	client._on_frame({"type": "emote", "seq": 4, "payload": {"from": "seat2", "id": "wave"}})
	client._on_frame({"type": "emote", "seq": 5, "payload": {"from": "seat2", "id": "moonwalk"}})
	assert_eq(_emotes, ["seat2:wave"], "unknown emote dropped")
	client.free()


func test_sending_offline_is_refused_quietly() -> void:
	var client: ApiClient = _client()
	assert_false(client.send_presence(1, 2, 0, "walk"), "no socket")
	assert_false(client.chat("hello"), "no socket")
	assert_false(client.emote("nope"), "unknown emote")
	assert_false(client.travel("taxi_downtown"), "no socket")
	client.free()


func test_light_tick_merges_into_the_view() -> void:
	var client: ApiClient = _client()
	client._on_frame({"type": "season_snapshot", "seq": 1, "payload": {"tick": 0, "view": {"seasonId": "s1", "day": 3, "company": {"name": "A"}}}})
	client._on_frame({"type": "tick_update", "seq": 2, "payload": {"tick": 1, "view": {"founder": {"energy": 50}}}})
	assert_eq(client.state["company"], {"name": "A"}, "company kept")
	assert_eq(client.state["founder"], {"energy": 50}, "founder added")
	client._on_frame({"type": "tick_update", "seq": 3, "payload": {"tick": 24, "view": {"seasonId": "s1", "day": 4}}})
	assert_false(client.state.has("company"), "a full view replaces")
	client.free()


func test_server_address_parsing() -> void:
	assert_eq(NetProtocol.base_url_from_address("192.168.1.20"), "http://192.168.1.20:7420", "default port")
	assert_eq(NetProtocol.base_url_from_address(" host.example:9000 "), "http://host.example:9000", "port kept")
	assert_eq(NetProtocol.base_url_from_address("http://100.64.1.2:7420/"), "http://100.64.1.2:7420", "scheme and slash")
	assert_eq(NetProtocol.base_url_from_address("https://game.example"), "https://game.example:7420", "https kept")
	assert_eq(NetProtocol.base_url_from_address(""), "", "empty")
	assert_eq(NetProtocol.base_url_from_address("host:abc"), "", "bad port")
	assert_eq(NetProtocol.base_url_from_address("host:70000"), "", "port out of range")
	assert_eq(NetProtocol.base_url_from_address("a b"), "", "spaces")
	assert_eq(NetProtocol.address_from_base_url("http://127.0.0.1:7420"), "127.0.0.1:7420", "short form")


func test_server_address_is_saved_in_the_profile() -> void:
	var path: String = "user://test_profile_address.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var client: ApiClient = ApiClient.new()
	client.profile_path = path
	assert_false(client.set_server_address("not a host"), "refused")
	assert_true(client.set_server_address("10.0.0.7"), "accepted")
	assert_eq(client.base_url, "http://10.0.0.7:7420", "base url")
	assert_eq(client.server_address(), "10.0.0.7:7420", "shown")
	var again: ApiClient = ApiClient.new()
	again.profile_path = path
	again._load_profile()
	assert_eq(again.base_url, "http://10.0.0.7:7420", "read back on the next launch")
	client.free()
	again.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

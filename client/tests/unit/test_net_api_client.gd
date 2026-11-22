extends TestCase
## ApiClient frame handling without a socket: notification signal, dedupe and result pass-through.

var _notes: Array[Dictionary] = []
var _results: Array[Dictionary] = []
var _updates: int = 0


func _client() -> ApiClient:
	_notes = []
	_results = []
	_updates = 0
	var client: ApiClient = ApiClient.new()
	client.notification_received.connect(func(n: Dictionary) -> void: _notes.append(n))
	client.command_finished.connect(func(r: Dictionary) -> void: _results.append(r))
	client.state_updated.connect(func(_s: Dictionary) -> void: _updates += 1)
	return client


func _note(id: String, title: String) -> Dictionary:
	return {"id": id, "day": 3, "kind": "event", "severity": "info", "title": title, "body": "b"}


func _frame(type: String, payload: Dictionary) -> Dictionary:
	return {"type": type, "seq": 1, "payload": payload}


func test_a_snapshot_marks_notifications_as_seen_without_announcing_them() -> void:
	var client: ApiClient = _client()
	client._on_frame(_frame("season_snapshot", {"tick": 0, "view": {"notifications": [_note("notif_2", "Old")]}}))
	assert_eq(_notes.size(), 0, "nothing announced from a snapshot")
	assert_eq(_updates, 1, "state still updated")
	client._on_frame(_frame("tick_update", {"tick": 24, "view": {"notifications": [_note("notif_2", "Old")]}}))
	assert_eq(_notes.size(), 0, "a known notification is not announced later")
	client.free()


func test_a_push_is_announced_once_even_when_the_next_view_lists_it() -> void:
	var client: ApiClient = _client()
	client._on_frame(_frame("season_snapshot", {"tick": 0, "view": {"notifications": []}}))
	client._on_frame(_frame("notification", _note("notif_5", "Offer accepted")))
	assert_eq(_notes.size(), 1, "announced by the push")
	assert_eq(_notes[0]["title"], "Offer accepted", "content passed through")
	client._on_frame(_frame("tick_update", {"tick": 24, "view": {"notifications": [_note("notif_5", "Offer accepted")]}}))
	assert_eq(_notes.size(), 1, "the view repeating it does not announce it again")
	client._on_frame(_frame("notification", _note("notif_5", "Offer accepted")))
	assert_eq(_notes.size(), 1, "a repeated push is dropped")
	client.free()


func test_a_notification_that_only_arrives_in_a_view_is_still_announced() -> void:
	var client: ApiClient = _client()
	client._on_frame(_frame("season_snapshot", {"tick": 0, "view": {"notifications": []}}))
	client._on_frame(_frame("tick_update", {"tick": 24, "view": {"notifications": [_note("notif_8", "B"), _note("notif_6", "A")]}}))
	assert_eq(_notes.map(func(n: Dictionary) -> String: return n["id"]), ["notif_6", "notif_8"], "oldest first")
	client.free()


func test_a_new_snapshot_resets_the_seen_ids_for_the_next_season() -> void:
	var client: ApiClient = _client()
	client._on_frame(_frame("season_snapshot", {"tick": 0, "view": {"notifications": []}}))
	client._on_frame(_frame("notification", _note("notif_1", "Season one")))
	client._on_frame(_frame("season_snapshot", {"tick": 0, "view": {"notifications": []}}))
	client._on_frame(_frame("notification", _note("notif_1", "Season two")))
	assert_eq(_notes.size(), 2, "ids restart with each season, so the set is cleared")
	client.free()


func test_command_result_reaches_the_ui_with_type_target_and_message() -> void:
	var client: ApiClient = _client()
	client._pending["cmd-1"] = {"type": "CREATE_PRODUCT"}
	client._on_frame(_frame("command_result", {"commandId": "cmd-1", "type": "CREATE_PRODUCT", "ok": true, "status": "accepted", "code": "OK", "message": "Product created.", "targetId": "product_4", "id": "product_4"}))
	assert_eq(_results.size(), 1, "one result")
	assert_eq(_results[0]["type"], "CREATE_PRODUCT", "type")
	assert_eq(_results[0]["targetId"], "product_4", "targetId")
	assert_eq(_results[0]["message"], "Product created.", "message")
	client.send_command({"type": "LAUNCH_PRODUCT", "productId": "x"})
	assert_eq(_results.size(), 2, "offline refusal reported")
	assert_eq(_results[1]["type"], "LAUNCH_PRODUCT", "offline result carries the type")
	assert_eq(_results[1]["error"]["code"], "OFFLINE", "and an error object")
	client.free()

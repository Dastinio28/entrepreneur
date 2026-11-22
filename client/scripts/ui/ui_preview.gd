extends Control
## Developer preview of the desk computer without the 3D world. Used for UI screenshots and manual
## checks against a local server.
## Env: ENTREPRENEUR_NAME (founder to log in as), ENTREPRENEUR_SERVER (server URL),
## PREVIEW_APP (app id to show), PREVIEW_OFFLINE=1 (show the sign-in screen without logging in),
## PREVIEW_SETTINGS=1 (open the pause menu on top),
## PREVIEW_PRESS (text of a button to press 1.5 s after the view loads, to check commands end to end),
## PREVIEW_FIXTURE (`running`, `ended` or `social` (running plus founder needs and relations): show a sample season instead of a server's view),
## PREVIEW_NOTIFICATIONS=1 (push a live notification and open the notification centre),
## PREVIEW_DAY (override the fixture's current day, e.g. 6 to see the seat registration window open).

var api: ApiClient
var computer: ComputerUI


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	api = ApiClient.new()
	add_child(api)
	computer = ComputerUI.new()
	add_child(computer)
	computer.setup(api)
	computer.closed.connect(func() -> void: get_tree().quit())
	computer.open()
	var app: String = OS.get_environment("PREVIEW_APP")
	if app != "":
		computer.select_app(app, false)
	var fixture: String = OS.get_environment("PREVIEW_FIXTURE")
	if fixture != "":
		_load_fixture(fixture)
	var founder: String = OS.get_environment("ENTREPRENEUR_NAME")
	if fixture == "" and founder != "" and OS.get_environment("PREVIEW_OFFLINE") != "1":
		api.login(founder)
		api.state_updated.connect(func(_s: Dictionary) -> void:
			if app != "" and computer.current_app_id() != app:
				computer.select_app(app, false), CONNECT_ONE_SHOT)

	if OS.get_environment("PREVIEW_SETTINGS") == "1":
		var menu: SettingsMenu = SettingsMenu.new()
		add_child(menu)
		menu.setup(GameSettings.load_from())
		menu.show()
	var press: String = OS.get_environment("PREVIEW_PRESS")
	if press != "":
		get_tree().create_timer(1.5).timeout.connect(func() -> void: _press(press))


func _press(text: String) -> void:
	for node: Node in computer.find_children("*", "Button", true, false):
		var b: Button = node as Button
		if b.text == text and b.is_visible_in_tree() and not b.disabled:
			b.pressed.emit()
			return
	push_warning("Preview: no enabled button labelled %s" % text)


## Feeds a sample season through the same signal a server view arrives on.
func _load_fixture(kind: String) -> void:
	api.state = UISampleData.ended_state() if kind == "ended" else UISampleData.state_v2()
	if kind == "social": # sample founder needs and relations, for the health rings and the relationships card
		var rich: Dictionary = SocialSampleData.state()
		api.state["founder"] = rich["founder"]
		api.state["social"] = rich["social"]
	if OS.get_environment("PREVIEW_DAY") != "":
		api.state["day"] = int(OS.get_environment("PREVIEW_DAY"))
	api.online = true
	api.state_updated.emit(api.state)
	api.connection_changed.emit(true, "Sample data")
	if OS.get_environment("PREVIEW_NOTIFICATIONS") == "1":
		computer._on_notification({"id": "n_10", "day": 250, "kind": "event", "severity": "warning", "title": "Competitor launched a cheaper plan",
			"body": "Plumeline cut its freelancer price by 15%."})
		computer.toggle_notifications()

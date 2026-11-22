extends Control
## Developer preview of the desk computer without the 3D world. Used for UI screenshots and manual
## checks against a local server.
## Env: ENTREPRENEUR_NAME (founder to log in as), ENTREPRENEUR_SERVER (server URL),
## PREVIEW_APP (app id to show), PREVIEW_OFFLINE=1 (show the sign-in screen without logging in).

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
	var founder: String = OS.get_environment("ENTREPRENEUR_NAME")
	if founder != "" and OS.get_environment("PREVIEW_OFFLINE") != "1":
		api.login(founder)
		api.state_updated.connect(func(_s: Dictionary) -> void:
			if app != "" and computer.current_app_id() != app:
				computer.select_app(app, false), CONNECT_ONE_SHOT)

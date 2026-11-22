class_name SocialPanel
extends WorldModal
## Tab in the city: the Social app (relations, requests, partnerships, hostile actions with their
## counter buttons, the news feed) over the street, without walking back to the computer.

var api: ApiClient
var commands: WorldCommands
var app: SocialApp


func _init() -> void:
	super(Vector2(1120, 800))
	set_header("users", "Social", "Friends, rivals, partnerships and the city's news")
	app = SocialApp.new()
	app.command_requested.connect(func(command: Dictionary, ok_text: String) -> void:
		if commands != null:
			commands.send(command, ok_text))
	body.add_child(app)


func setup(client: ApiClient, sender: WorldCommands) -> void:
	api = client
	commands = sender
	api.state_updated.connect(func(_s: Dictionary) -> void:
		if visible:
			app.render(api.state))


func open_panel(state: Dictionary) -> void:
	app.render(state, true)
	open_modal()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).physical_keycode == KEY_TAB:
		get_viewport().set_input_as_handled()
		close_modal()
		return
	super(event)

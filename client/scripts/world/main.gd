extends Node3D
## World scene: builds the office and street, spawns the founder, and opens the desk computer
## when the player presses E within reach of it.

const INTERACT_DISTANCE: float = 1.6

var player: Player
var api: ApiClient
var computer_ui: ComputerUI
var settings_menu: SettingsMenu
var settings: GameSettings
var _builder: WorldBuilder
var _prompt: Label
var _hud: Label


func _ready() -> void:
	_builder = WorldBuilder.new(self)
	_builder.build()
	settings = GameSettings.load_from()
	settings.apply()
	player = Player.new()
	player.mouse_sensitivity = settings.mouse_sensitivity
	player.position = Vector3(0.5, 0.05, 1.2)
	add_child(player)
	api = ApiClient.new()
	add_child(api)
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_prompt = Label.new()
	_prompt.text = "E — Use computer"
	_prompt.add_theme_font_size_override("font_size", 22)
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.position.y -= 120
	_prompt.hide()
	layer.add_child(_prompt)
	_hud = Label.new()
	_hud.add_theme_font_size_override("font_size", 16)
	_hud.position = Vector2(24, 18)
	_hud.text = "WASD move · Shift run · click to look · E use · Esc menu"
	layer.add_child(_hud)
	computer_ui = ComputerUI.new()
	computer_ui.hide()
	layer.add_child(computer_ui)
	computer_ui.setup(api)
	computer_ui.closed.connect(_close_computer)
	settings_menu = SettingsMenu.new()
	settings_menu.hide()
	layer.add_child(settings_menu)
	settings_menu.setup(settings)
	settings_menu.resumed.connect(_close_settings)
	api.state_updated.connect(_on_state)
	if OS.get_environment("ENTREPRENEUR_NAME") != "":
		api.login(OS.get_environment("ENTREPRENEUR_NAME"))
	elif api.player_name() != "":
		api.login(api.player_name())
	if OS.get_environment("ENTREPRENEUR_OPEN_COMPUTER") == "1": # used for automated screenshots
		_open_computer()
	if OS.get_environment("ENTREPRENEUR_OPEN_SETTINGS") == "1": # used for automated screenshots
		player.input_enabled = false
		settings_menu.open()


## True when the player stands close enough to the desk computer to use it.
static func can_use_computer(player_pos: Vector3, computer_pos: Vector3) -> bool:
	var flat: Vector3 = Vector3(player_pos.x - computer_pos.x, 0.0, player_pos.z - computer_pos.z)
	return flat.length() <= INTERACT_DISTANCE


func _process(_delta: float) -> void:
	var near: bool = can_use_computer(player.global_position, _builder.computer_position)
	_prompt.visible = near and not computer_ui.visible


func _unhandled_input(event: InputEvent) -> void:
	if computer_ui.visible or settings_menu.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		if can_use_computer(player.global_position, _builder.computer_position):
			_open_computer()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		player.input_enabled = false
		settings_menu.open()


func _close_settings() -> void:
	player.mouse_sensitivity = settings.mouse_sensitivity
	player.input_enabled = true


func _open_computer() -> void:
	player.input_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	computer_ui.open()


func _close_computer() -> void:
	computer_ui.hide()
	player.input_enabled = true


func _on_state(state: Dictionary) -> void:
	var company: Variant = state.get("company")
	var cash: String = MoneyFormat.format_cents(int(company.get("balance", {}).get("cashCents", 0))) if company is Dictionary else "no company"
	_hud.text = "Day %d · %s · WASD move · Shift run · click to look · E use computer · Esc menu" % [int(state.get("day", 0)), cash]
	# The screen glows green while the company makes money, amber otherwise.
	if company is Dictionary:
		var profit: int = int(company.get("monthToDate", {}).get("operatingProfitCents", 0))
		_builder.screen_material.emission = Color("#3CCB7F") if profit >= 0 else Color("#E8A33D")

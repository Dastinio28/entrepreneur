extends Node3D
## World scene: builds the office and street, spawns the founder, and opens the desk computer
## when the player presses E within reach of it. The founder sits at the desk while the
## computer UI is open.

const INTERACT_DISTANCE: float = 2.3
const SPAWN_POSITION: Vector3 = Vector3(0.2, 0.05, 0.6)

var player: Player
var api: ApiClient
var computer_ui: ComputerUI
var settings_menu: SettingsMenu
var settings: GameSettings
var _builder: WorldBuilder
var _interaction: InteractionSystem
var _computer: Interactable
var _prompt: InteractionPrompt
var _hud: WorldHud
var _session_busy: bool = false


func _ready() -> void:
	_builder = WorldBuilder.new(self)
	_builder.build()
	settings = GameSettings.load_from()
	settings.apply()
	player = Player.new()
	player.mouse_sensitivity = settings.mouse_sensitivity
	player.appearance = settings.appearance
	player.position = SPAWN_POSITION
	var spawn_override: PackedStringArray = OS.get_environment("ENTREPRENEUR_SPAWN").split(",", false) # "x,z" for screenshots
	if spawn_override.size() == 2:
		player.position = Vector3(float(spawn_override[0]), 0.05, float(spawn_override[1]))
	add_child(player)
	api = ApiClient.new()
	add_child(api)
	_setup_interaction()
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_hud = WorldHud.new()
	layer.add_child(_hud)
	_prompt = InteractionPrompt.new()
	layer.add_child(_prompt)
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
	settings_menu.appearance_changed.connect(player.apply_appearance)
	api.state_updated.connect(_on_state)
	api.connection_changed.connect(_on_connection)
	if OS.get_environment("ENTREPRENEUR_NAME") != "":
		api.login(OS.get_environment("ENTREPRENEUR_NAME"))
	elif api.player_name() != "":
		api.login(api.player_name())
	if OS.get_environment("ENTREPRENEUR_SEATED") == "1": # screenshots: founder already at the desk
		player.snap_to_seat(_builder.seat_position, _builder.seat_yaw_deg, _builder.computer_position)
	if ShotRig.requested() != "" and ShotRig.SHOTS.has(ShotRig.requested()):
		layer.visible = false
		player.input_enabled = false
		ShotRig.apply(self, ShotRig.requested())
	if PerfProbe.requested() != "":
		var probe: PerfProbe = PerfProbe.new()
		probe.player = player
		add_child(probe)
		player.input_enabled = false
	if OS.get_environment("ENTREPRENEUR_WALKCHECK") == "1": # developer check of collisions and the route to the street
		var check: WalkCheck = WalkCheck.new()
		check.player = player
		add_child(check)
	if OS.get_environment("ENTREPRENEUR_SESSIONCHECK") == "1": # developer check of sitting down and standing up
		var session: SessionCheck = SessionCheck.new()
		session.main = self
		add_child(session)
	if OS.get_environment("ENTREPRENEUR_OPEN_COMPUTER") == "1": # used for automated screenshots
		_open_computer(true)
	if OS.get_environment("ENTREPRENEUR_OPEN_SETTINGS") == "1": # used for automated screenshots
		player.input_enabled = false
		settings_menu.open()


func _setup_interaction() -> void:
	_interaction = InteractionSystem.new()
	add_child(_interaction)
	_computer = Interactable.new()
	_computer.name = "DeskComputer"
	add_child(_computer)
	_computer.setup("Use computer", _builder.computer_position, INTERACT_DISTANCE, _builder.computer_meshes)
	_computer.activated.connect(_open_computer)
	_interaction.register(_computer)
	_interaction.focus_changed.connect(_on_focus_changed)


## True when the player stands close enough to the desk computer to use it.
static func can_use_computer(player_pos: Vector3, computer_pos: Vector3) -> bool:
	return Interactable.flat_distance(player_pos, computer_pos) <= INTERACT_DISTANCE


func _process(_delta: float) -> void:
	var interactive: bool = player.input_enabled and not computer_ui.visible and not settings_menu.visible
	_interaction.enabled = interactive
	_interaction.update(player.global_position)
	if _interaction.focus != null:
		_prompt.track(player.camera, _interaction.focus.global_position + Vector3(0.0, 0.55, 0.0))


func _on_focus_changed(target: Interactable) -> void:
	if target == null:
		_prompt.hide_prompt()
	else:
		_prompt.show_for(target)


func _unhandled_input(event: InputEvent) -> void:
	if computer_ui.visible or settings_menu.visible or _session_busy:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		_interaction.try_activate()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		player.input_enabled = false
		settings_menu.open()


func _close_settings() -> void:
	player.mouse_sensitivity = settings.mouse_sensitivity
	player.input_enabled = true


## Sits the founder at the desk, then shows the computer UI. `instant` skips the animation.
func _open_computer(instant: bool = false) -> void:
	if _session_busy or player.is_seated:
		return
	_session_busy = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_ui_sound("open")
	_interaction.clear_focus()
	_prompt.hide_prompt()
	if instant:
		player.snap_to_seat(_builder.seat_position, _builder.seat_yaw_deg, _builder.computer_position)
	else:
		await player.sit_down(_builder.seat_position, _builder.seat_yaw_deg, _builder.computer_position)
	computer_ui.open()
	_session_busy = false


func _close_computer() -> void:
	if _session_busy:
		return
	_session_busy = true
	_ui_sound("close")
	computer_ui.hide()
	await player.stand_up(_builder.seat_position, _builder.seat_yaw_deg)
	_session_busy = false


## Plays an interface sound through the AudioManager autoload when it is running.
func _ui_sound(sound_name: String) -> void:
	var manager: Node = get_node_or_null("/root/AudioManager")
	if manager != null:
		manager.play_ui(sound_name)


func _on_connection(online: bool, _message: String) -> void:
	if not online:
		_hud.show_offline()


func _on_state(state: Dictionary) -> void:
	_hud.show_state(state)
	# The screens glow green while the company makes money, amber otherwise.
	var company: Variant = state.get("company")
	if company is Dictionary and _builder.screen_material != null:
		var profit: int = int(company.get("monthToDate", {}).get("operatingProfitCents", 0))
		_builder.screen_material.emission = Color("#3CCB7F") if profit >= 0 else Color("#E8A33D")

extends Node3D
## World scene (round 4): builds the city (CityLink: the world track's CityBuilder, or the round 3
## office as a fallback), spawns the founder at their home, and wires everything the founder can
## use with E: the home computer, the bed, every place of the layout, the taxi stands and the
## other founders. The server clock drives the HUD clock and the day/night cycle; positions go to
## the server ~10 times a second and the other founders come back as avatars.

const INTERACT_DISTANCE: float = 2.3
const SPAWN_POSITION: Vector3 = Vector3(0.2, 0.05, 0.6)
const BED_REACH: float = 2.4
const TAXI_REACH: float = 5.0
const DISTRICT_CHECK_SECONDS: float = 0.5

var player: Player
var api: ApiClient
var computer_ui: ComputerUI
var settings_menu: SettingsMenu
var settings: GameSettings
var layout: LayoutView
var city: CityLink
var world_ui: WorldUi
var avatars: RemoteAvatars
var presence: PresenceDriver
var sleep: SleepFlow
var home: Dictionary = {}
var _builder: WorldBuilder
var _interaction: InteractionSystem
var _computer: Interactable
var _bed: Interactable
var _prompt: InteractionPrompt
var _hud: WorldHud
var _session_busy: bool = false
var _coworking: bool = false
var _district: String = ""
var _district_wait: float = 0.0
var _home_slot: int = 0


func _ready() -> void:
	layout = LayoutView.load_default()
	_builder = WorldBuilder.new(self)
	_builder.build_city()
	city = CityLink.new(layout)
	city.attach(self, _builder, WorldQuality.settings(""))
	settings = GameSettings.load_from()
	settings.apply()
	api = ApiClient.new()
	add_child(api)
	_home_slot = int(OS.get_environment("ENTREPRENEUR_HOME_SLOT")) if OS.get_environment("ENTREPRENEUR_HOME_SLOT").is_valid_int() else maxi(api.home_slot, 0)
	home = city.home(_home_slot)
	player = Player.new()
	player.mouse_sensitivity = settings.mouse_sensitivity
	player.appearance = settings.appearance
	player.position = home.get("spawn", SPAWN_POSITION)
	var spawn_override: PackedStringArray = OS.get_environment("ENTREPRENEUR_SPAWN").split(",", false) # "x,z" for screenshots
	if spawn_override.size() == 2:
		player.position = Vector3(float(spawn_override[0]), 0.05, float(spawn_override[1]))
	add_child(player)
	avatars = RemoteAvatars.new()
	avatars.name = "RemoteAvatars"
	avatars.camera = player.camera
	add_child(avatars)
	_build_ui()
	presence = PresenceDriver.new()
	add_child(presence)
	presence.setup(api, player, world_ui.sleep_overlay)
	sleep = SleepFlow.new()
	add_child(sleep)
	sleep.setup(api, player, world_ui.sleep_overlay, presence)
	_setup_interaction()
	_connect_api()
	if OS.get_environment("ENTREPRENEUR_NAME") != "":
		api.login(OS.get_environment("ENTREPRENEUR_NAME"))
	elif api.player_name() != "":
		api.login(api.player_name())
	_dev_hooks()


func _build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "Interface"
	add_child(layer)
	world_ui = WorldUi.new(api, layout)
	layer.add_child(world_ui)
	_hud = world_ui.hud
	_prompt = InteractionPrompt.new()
	layer.add_child(_prompt)
	computer_ui = ComputerUI.new()
	computer_ui.hide()
	computer_ui.world_gates = true
	layer.add_child(computer_ui)
	computer_ui.setup(api)
	computer_ui.closed.connect(_close_computer)
	settings_menu = SettingsMenu.new()
	settings_menu.hide()
	layer.add_child(settings_menu)
	settings_menu.setup(settings)
	settings_menu.resumed.connect(_close_settings)
	settings_menu.appearance_changed.connect(player.apply_appearance)
	for modal: Control in [world_ui.place_panel, world_ui.taxi_panel, world_ui.social_panel]:
		(modal as WorldModal).closed.connect(_resume_walking)
	world_ui.wheel.closed.connect(_resume_walking)
	world_ui.chat.closed.connect(_resume_walking)
	world_ui.chat.opened.connect(func() -> void: player.input_enabled = false)
	world_ui.taxi_panel.travel_requested.connect(_take_taxi)
	world_ui.place_panel.work_toggled.connect(_set_coworking)


func _connect_api() -> void:
	api.state_updated.connect(_on_state)
	api.connection_changed.connect(_on_connection)
	api.presence_updated.connect(_on_presence)
	api.emote_received.connect(func(from_id: String, emote_id: String) -> void: avatars.show_emote(from_id, emote_id))
	presence.taxi_finished.connect(func(ok: bool) -> void:
		if not ok:
			world_ui.toasts.show_toast("No taxi came: the server did not answer.", "bad"))
	sleep.woke_up.connect(_resume_walking)


func _dev_hooks() -> void:
	if OS.get_environment("ENTREPRENEUR_SEATED") == "1": # screenshots: founder already at the desk
		player.snap_to_seat(home["seat_position"], home["seat_yaw_deg"], home["computer_position"])
	if ShotRig.requested() != "" and ShotRig.SHOTS.has(ShotRig.requested()):
		(get_node("Interface") as CanvasLayer).visible = false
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
	if SocialPreview.requested() != "": # developer preview of the round 4 UI from fixtures
		var preview: SocialPreview = SocialPreview.new()
		preview.main = self
		add_child(preview)


# ------------------------------------------------------------------ interactables
func _setup_interaction() -> void:
	_interaction = InteractionSystem.new()
	add_child(_interaction)
	_interaction.focus_changed.connect(_on_focus_changed)
	_computer = Interactable.new()
	_computer.name = "DeskComputer"
	add_child(_computer)
	_interaction.register(_computer)
	_computer.activated.connect(_open_computer)
	_bed = Interactable.new()
	_bed.name = "Bed"
	add_child(_bed)
	_interaction.register(_bed)
	_bed.activated.connect(_use_bed)
	_place_home()
	for p: Variant in layout.places():
		var place: Dictionary = p
		var spot: Interactable = _add_spot("Place_%s" % place.get("id", ""), str(place.get("label", "Place")), city.place_anchor(place), maxf(float(place.get("radius", 3)), 3.0))
		spot.activated.connect(func() -> void: _open_place(place))
	for s: Variant in layout.taxi_stands():
		var stand: Dictionary = s
		var taxi: Interactable = _add_spot("Taxi_%s" % stand.get("id", ""), "Take a taxi", city.stand_anchor(stand), TAXI_REACH)
		taxi.activated.connect(func() -> void: _open_taxi(str(stand.get("id", ""))))
	avatars.avatar_added.connect(_on_avatar_added)
	avatars.avatar_removed.connect(_on_avatar_removed)


## (Re)places the computer and bed interactables at the current home.
func _place_home() -> void:
	var meshes: Array[MeshInstance3D] = []
	meshes.assign(home.get("computer_meshes", []))
	_computer.setup("Use computer", home.get("computer_position", Vector3.ZERO), INTERACT_DISTANCE, meshes)
	var bed_meshes: Array[MeshInstance3D] = []
	bed_meshes.assign(home.get("bed_meshes", []))
	_bed.setup("Sleep", home.get("bed_position", Vector3.ZERO), BED_REACH, bed_meshes)
	sleep.bed_position = home.get("bed_position", Vector3.ZERO)
	sleep.bed_yaw_deg = float(home.get("bed_yaw_deg", 0.0))


func _add_spot(node_name: String, text: String, at: Vector3, reach: float) -> Interactable:
	var spot: Interactable = Interactable.new()
	spot.name = node_name.validate_node_name()
	add_child(spot)
	var none: Array[MeshInstance3D] = []
	spot.setup(text, at + Vector3(0.0, 1.0, 0.0), reach, none)
	_interaction.register(spot)
	return spot


func _on_avatar_added(avatar: RemoteAvatar) -> void:
	var talk: Interactable = Interactable.new()
	talk.name = "Talk"
	avatar.add_child(talk)
	var none: Array[MeshInstance3D] = []
	talk.setup("Talk to %s" % avatar.display_name, Vector3(0.0, 1.0, 0.0), layout.movement("interactRadius", 3.0), none)
	talk.activated.connect(func() -> void: _open_wheel(avatar.participant_id))
	_interaction.register(talk)


func _on_avatar_removed(avatar: RemoteAvatar) -> void:
	for child: Node in avatar.get_children():
		if child is Interactable:
			if _interaction.focus == child:
				_interaction.clear_focus()
			_interaction.interactables.erase(child)


## True when the player stands close enough to the desk computer to use it.
static func can_use_computer(player_pos: Vector3, computer_pos: Vector3) -> bool:
	return Interactable.flat_distance(player_pos, computer_pos) <= INTERACT_DISTANCE


# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	var blocked: bool = computer_ui.visible or settings_menu.visible or world_ui.blocks_world_input() or presence.in_taxi()
	var interactive: bool = (player.input_enabled or _coworking) and not blocked
	_interaction.enabled = interactive
	_interaction.update(player.global_position)
	if _interaction.focus != null:
		if _interaction.focus == _bed:
			_bed.prompt_text = sleep.prompt_text()
		_prompt.track(player.camera, _interaction.focus.global_position + Vector3(0.0, 0.55, 0.0))
	if api.clock.known:
		var now: int = ApiClient._now_ms()
		var hour: float = api.clock.hour_of_day(now)
		_hud.set_clock(api.clock.label_at(now), GameClock.is_night_hour(hour), hour)
		city.set_game_hours(hour)
	_district_wait -= delta
	if _district_wait <= 0.0:
		_district_wait = DISTRICT_CHECK_SECONDS
		_update_district()
	if world_ui.minimap.visible:
		world_ui.minimap.update_positions(player.global_position, player.facing_yaw_deg(), _minimap_founders())


func _update_district() -> void:
	var id: String = city.district_at(player.global_position)
	if id == _district:
		return
	_district = id
	if id != "":
		var d: Dictionary = layout.district(id)
		_hud.show_district(str(d.get("name", "")), str(d.get("description", "")))


func _minimap_founders() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in avatars.avatars:
		var e: Dictionary = avatars.entries.get(id, {})
		out.append({"x": e.get("x", 0.0), "z": e.get("z", 0.0), "tier": RelationTiers.tier_of(SocialViewModel.relation_with(api.state, id))})
	return out


func _on_focus_changed(target: Interactable) -> void:
	if target == null:
		_prompt.hide_prompt()
	else:
		if target == _bed:
			_bed.prompt_text = sleep.prompt_text()
		_prompt.show_for(target)


# ------------------------------------------------------------------ input
func _unhandled_input(event: InputEvent) -> void:
	if computer_ui.visible or settings_menu.visible or _session_busy or world_ui.blocks_world_input():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _coworking:
			_set_coworking(false)
			return
		player.input_enabled = false
		settings_menu.open()
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key: Key = (event as InputEventKey).physical_keycode
	if key == KEY_E:
		if _coworking and (_interaction.focus == null or not str(_interaction.focus.name).begins_with("Place_coworking")):
			_set_coworking(false)
		else:
			_interaction.try_activate()
	elif sleep.asleep or presence.in_taxi() or _coworking:
		return
	elif key == KEY_TAB:
		get_viewport().set_input_as_handled()
		_pause_walking()
		world_ui.social_panel.open_panel(api.state)
	elif key == KEY_ENTER or key == KEY_KP_ENTER:
		get_viewport().set_input_as_handled()
		world_ui.chat.open_input()
	elif key == KEY_M:
		world_ui.minimap.visible = not world_ui.minimap.visible
	elif key >= KEY_1 and key <= KEY_6:
		var emote_id: String = PresenceProtocol.emote_for_key(key - KEY_0)
		api.emote(emote_id)
		player.play_emote(emote_id)


func _pause_walking() -> void:
	player.input_enabled = false
	_interaction.clear_focus()
	_prompt.hide_prompt()


func _resume_walking() -> void:
	if not player.is_seated and not computer_ui.visible and not settings_menu.visible and not world_ui.blocks_world_input():
		player.input_enabled = true


func _close_settings() -> void:
	player.mouse_sensitivity = settings.mouse_sensitivity
	player.input_enabled = true


# ------------------------------------------------------------------ places, taxis, founders, bed
func _open_place(place: Dictionary) -> void:
	if str(place.get("kind", "")) == "coworking" and _coworking:
		_set_coworking(false)
		return
	_pause_walking()
	var at: Vector3 = city.place_anchor(place)
	world_ui.place_panel.working_here = _coworking
	world_ui.place_panel.open_place(place, avatars.founders_near(at.x, at.z, float(place.get("radius", 4)) + 4.0))


func _open_taxi(stand_id: String) -> void:
	_pause_walking()
	world_ui.taxi_panel.open_stand(stand_id, layout, api.online)


func _take_taxi(stand_id: String) -> void:
	if not presence.request_taxi(stand_id):
		world_ui.toasts.show_toast("Not connected: taxis need the server.", "bad")
		_resume_walking()


func _open_wheel(participant_id: String) -> void:
	var entry: Dictionary = avatars.entries.get(participant_id, {})
	if entry.is_empty():
		return
	_pause_walking()
	world_ui.wheel.open_for(entry, api.state)


func _use_bed() -> void:
	_pause_walking()
	var refusal: String = await sleep.try_sleep()
	if refusal != "":
		world_ui.toasts.show_toast(refusal, "warn")
		_resume_walking()


## Co-working "Work here": the founder sits where they stand and the server counts work time.
func _set_coworking(on: bool) -> void:
	if on == _coworking or _session_busy:
		return
	_session_busy = true
	_coworking = on
	var spot: Vector3 = player.global_position
	var yaw: float = player.facing_yaw_deg()
	if on:
		var ahead: Vector3 = spot + Vector3(sin(deg_to_rad(yaw)), 0.9, cos(deg_to_rad(yaw))) * 1.0
		await player.sit_down(spot, yaw, ahead)
		world_ui.toasts.show_toast("Working at the co-working space. Press E or Esc to stop.", "info")
	else:
		await player.stand_up(spot, yaw)
	_session_busy = false


# ------------------------------------------------------------------ computer
## Sits the founder at the desk, then shows the computer UI. `instant` skips the animation.
func _open_computer(instant: bool = false) -> void:
	if _session_busy or player.is_seated:
		return
	_session_busy = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_ui_sound("open")
	_interaction.clear_focus()
	_prompt.hide_prompt()
	presence.spot = "desk"
	if instant:
		player.snap_to_seat(home["seat_position"], home["seat_yaw_deg"], home["computer_position"])
	else:
		await player.sit_down(home["seat_position"], home["seat_yaw_deg"], home["computer_position"])
	computer_ui.open()
	_session_busy = false


func _close_computer() -> void:
	if _session_busy:
		return
	_session_busy = true
	_ui_sound("close")
	computer_ui.hide()
	await player.stand_up(home["seat_position"], home["seat_yaw_deg"])
	presence.spot = ""
	_session_busy = false


## Plays an interface sound through the AudioManager autoload when it is running.
func _ui_sound(sound_name: String) -> void:
	var manager: Node = get_node_or_null("/root/AudioManager")
	if manager != null:
		manager.play_ui(sound_name)


# ------------------------------------------------------------------ server
func _on_connection(online: bool, _message: String) -> void:
	if not online:
		_hud.show_offline()
	elif api.home_slot >= 0 and api.home_slot != _home_slot and city.has_city():
		_move_home(api.home_slot)


## The server assigned another home slot than the one built at start: build it and go there.
func _move_home(slot: int) -> void:
	_home_slot = slot
	home = city.home(slot)
	_place_home()
	if not player.is_seated and OS.get_environment("ENTREPRENEUR_SPAWN") == "": # a screenshot spawn wins
		player.teleport(home.get("spawn", player.global_position))


func _on_presence(players: Array, _clock: Dictionary) -> void:
	avatars.my_id = api.participant_id if api.participant_id != "" else SocialViewModel.my_id(api.state)
	avatars.apply_players(players, Time.get_ticks_msec())
	if OS.get_environment("ENTREPRENEUR_PRESENCE_LOG") == "1": # developer check of the shared world
		print("PRESENCE ", players.map(func(p: Variant) -> String: return "%s(%s,%s)" % [p.get("name", "?"), p.get("kind", "?"), p.get("district", "?")]))


func _on_state(state: Dictionary) -> void:
	world_ui.show_state(state)
	var tiers: Dictionary = {}
	for r: Dictionary in SocialViewModel.relations(state):
		tiers[str(r.get("participantId", ""))] = str(r["tier"])
	avatars.apply_tiers(tiers)
	# The screens glow green while the company makes money, amber otherwise.
	var company: Variant = state.get("company")
	var screen: Variant = home.get("screen_material")
	if company is Dictionary and screen is StandardMaterial3D:
		var profit: int = int(company.get("monthToDate", {}).get("operatingProfitCents", 0))
		(screen as StandardMaterial3D).emission = Color("#3CCB7F") if profit >= 0 else Color("#E8A33D")

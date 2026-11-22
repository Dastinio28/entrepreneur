class_name BootScreen
extends Control
## The welcome page shown at launch: animated city backdrop, wordmark, three feature cards and one
## clear call to action, "Create account", with "Sign in" and "Play offline as guest" next to it.
##
## A "Where to play" selector chooses the server: this PC (default), hosting for friends on the LAN,
## or joining a friend's address. The page keeps its own ApiClient, registers or signs in, and opens
## the world once the server accepts the player (the world's ApiClient resumes the saved session).
## The `/root/LocalServer` autoload (written by the integrator) is reached duck-typed and skipped
## when absent: `ensure_running(lan)`, `stop()`, `running`, `lan_address`, `status_changed(state, message)`.
## Env ENTREPRENEUR_NAME (developer paths) skips this page and goes straight to the world.

const WORLD_SCENE: String = "res://scenes/world/main.tscn"
const FONT_BOLD: String = "res://assets/fonts/Inter-Bold.ttf"
const POLL_SECONDS: float = 3.0
const FORM_REGISTER: String = "register"
const FORM_SIGN_IN: String = "sign_in"
const GUEST_NAME_MIN: int = 2
const GUEST_NAME_MAX: int = 24
const CARD_WIDTH: float = 520.0

var api: ApiClient
var settings: GameSettings = GameSettings.new()
var settings_path: String = GameSettings.PATH
var mode: String = WelcomeMode.LOCAL
var form_mode: String = FORM_REGISTER

var _busy: bool = false
var _guest_pending: bool = false
var _entering: bool = false
var _info_received: bool = false
var _server_reachable: bool = false
var _legacy_login: bool = true
var _local_state: String = ""
var _local_message: String = ""

var _mode_buttons: Dictionary = {} # mode -> Button
var _mode_detail: Label
var _host_box: HBoxContainer
var _lan_label: Label
var _copy_button: Button
var _join_box: VBoxContainer
var _join_edit: LineEdit
var _pill: ServerStatusPill
var _form_title: Label
var _form_sub: Label
var _name_field: Control
var _name_edit: LineEdit
var _email_edit: LineEdit
var _password_edit: LineEdit
var _confirm_field: Control
var _confirm_edit: LineEdit
var _meter: PasswordStrength.Meter
var _error: Label
var _cta: Button
var _switch_label: Label
var _switch_button: Button
var _guest_toggle: Button
var _guest_row: HBoxContainer
var _guest_edit: LineEdit
var _hero: Control
var _card: Control


func _ready() -> void:
	theme = UITheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if OS.get_environment("ENTREPRENEUR_NAME") != "":
		_enter_world.call_deferred()
		return
	settings = GameSettings.load_from(settings_path)
	mode = WelcomeMode.normalize(settings.play_mode)
	_build()
	_start_network()
	_play_intro()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		get_tree().quit()


## Returns the version line shown under the hero, e.g. "Version 0.0.1".
static func version_line() -> String:
	var version: String = str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	return "Version %s" % version


## First problem in the sign-up / sign-in form, or "". `form` is FORM_REGISTER or FORM_SIGN_IN.
static func form_problem(form: String, email: String, password: String, confirm: String, display_name: String) -> String:
	var registering: bool = form == FORM_REGISTER
	var problem: String = NetProtocol.credentials_problem(email, password, display_name, registering)
	if problem == "" and registering and password != confirm:
		return "The two passwords do not match."
	return problem


static func guest_name_problem(guest_name: String) -> String:
	var n: String = guest_name.strip_edges()
	if n.length() < GUEST_NAME_MIN or n.length() > GUEST_NAME_MAX:
		return "Pick a founder name of %d to %d characters." % [GUEST_NAME_MIN, GUEST_NAME_MAX]
	return ""


# ------------------------------------------------------------------ build
func _build() -> void:
	add_child(WelcomeBackdrop.new())
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	add_child(margin)
	var split: HBoxContainer = HBoxContainer.new()
	split.add_theme_constant_override("separation", 56)
	margin.add_child(split)
	_hero = _build_hero()
	_hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero.size_flags_stretch_ratio = 1.2
	split.add_child(_hero)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.x = CARD_WIDTH + 24
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(scroll)
	var center: CenterContainer = CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	_card = _build_card()
	center.add_child(_card)
	_refresh_form()
	_refresh_mode_ui()


func _glass(radius: int, alpha: float, margin: int = 20) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(0.075, 0.095, 0.15, alpha)
	box.border_color = Color(1, 1, 1, 0.09)
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.content_margin_left = margin
	box.content_margin_right = margin
	box.content_margin_top = margin
	box.content_margin_bottom = margin
	box.shadow_color = Color(0, 0, 0, 0.35)
	box.shadow_size = 18
	box.anti_aliasing = true
	return box


func _build_hero() -> Control:
	var col: VBoxContainer = UIKit.vbox(UITheme.S24)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	var brand: HBoxContainer = UIKit.hbox(UITheme.S16)
	brand.add_child(UIKit.icon_chip("building-skyscraper", "info", 60))
	var word: Label = Label.new()
	word.text = "ENTREPRENEUR"
	word.add_theme_font_override("font", load(FONT_BOLD) as Font)
	word.add_theme_font_size_override("font_size", 46)
	word.add_theme_color_override("font_color", UITheme.TEXT)
	brand.add_child(word)
	col.add_child(brand)
	var tagline: Label = Label.new()
	tagline.text = "Found a company. Outgrow your rivals. Live in the city you shape."
	tagline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tagline.custom_minimum_size.x = 420
	tagline.add_theme_font_override("font", load(FONT_BOLD) as Font)
	tagline.add_theme_font_size_override("font_size", 30)
	tagline.add_theme_color_override("font_color", Color("#C9D6FF"))
	col.add_child(tagline)
	col.add_child(UIKit.label("A multiplayer business simulation: one shared city, one season, every founder for themselves.", "Muted", true))
	var cards: HBoxContainer = UIKit.hbox(UITheme.S16)
	cards.add_child(_feature("briefcase", "Build your company", "Ship a product, hire a team, raise money and watch your numbers grow.", "info"))
	cards.add_child(_feature("home", "Live in the city", "Walk to work, sleep, eat and bump into other founders in a living 3D city.", "good"))
	cards.add_child(_feature("users", "Meet rivals & friends", "Partner up, lend cash, poach talent or start a price war.", "warn"))
	col.add_child(cards)
	col.add_child(UIKit.label("%s   ·   Esc to quit" % version_line(), "Faint"))
	return col


func _feature(icon_name: String, title: String, text: String, tone: String) -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _glass(16, 0.55, 18))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col: VBoxContainer = UIKit.vbox(UITheme.S12)
	col.add_child(UIKit.icon_chip(icon_name, tone, 44))
	col.add_child(UIKit.label(title, "Heading", true))
	var body: Label = UIKit.label(text, "Muted", true)
	body.custom_minimum_size.x = 150
	col.add_child(body)
	card.add_child(col)
	return card


func _build_card() -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _glass(20, 0.86, 28))
	card.custom_minimum_size.x = CARD_WIDTH
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var col: VBoxContainer = UIKit.vbox(UITheme.S12)
	card.add_child(col)
	_form_title = UIKit.label("Create your account", "Title")
	col.add_child(_form_title)
	_form_sub = UIKit.label("", "Muted", true)
	col.add_child(_form_sub)
	col.add_child(_build_mode_section())
	var form: VBoxContainer = UIKit.vbox(UITheme.S12)
	_name_edit = _edit("Founder name", "", 24, "user")
	_email_edit = _edit("you@example.com", "", 254, "mail")
	_name_field = _field("Display name", _name_edit)
	var row_one: HBoxContainer = UIKit.hbox(UITheme.S12)
	row_one.add_child(_name_field)
	row_one.add_child(_field("Email", _email_edit))
	form.add_child(row_one)
	_password_edit = _edit("Password", "", 128, "lock")
	_password_edit.secret = true
	_confirm_edit = _edit("Repeat password", "", 128, "lock")
	_confirm_edit.secret = true
	_confirm_field = _field("Confirm password", _confirm_edit)
	var row_two: HBoxContainer = UIKit.hbox(UITheme.S12)
	row_two.add_child(_field("Password", _password_edit))
	row_two.add_child(_confirm_field)
	form.add_child(row_two)
	_meter = PasswordStrength.Meter.new()
	form.add_child(_meter)
	_password_edit.text_changed.connect(func(t: String) -> void: _meter.update_for(t))
	col.add_child(form)
	_error = UIKit.label("", "Muted", true)
	_error.add_theme_color_override("font_color", UITheme.LOSS)
	_error.visible = false
	col.add_child(_error)
	_cta = UIKit.button("Create account", "PrimaryButton", "user-plus", _submit)
	_cta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cta.custom_minimum_size.y = 48
	col.add_child(_cta)
	var switch_row: HBoxContainer = UIKit.hbox(UITheme.S4)
	switch_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_switch_label = UIKit.label("", "Muted")
	switch_row.add_child(_switch_label)
	_switch_button = UIKit.button("", "GhostButton", "", _toggle_form)
	switch_row.add_child(_switch_button)
	col.add_child(switch_row)
	_guest_toggle = UIKit.button("Play offline as guest", "GhostButton", "", _toggle_guest)
	_guest_toggle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(_guest_toggle)
	_guest_row = UIKit.hbox(UITheme.S8)
	_guest_row.visible = false
	_guest_edit = _edit("Founder name", "", GUEST_NAME_MAX, "")
	_guest_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guest_row.add_child(_guest_edit)
	_guest_row.add_child(UIKit.button("Play", "", "", _guest_play))
	col.add_child(_guest_row)
	for edit: LineEdit in [_name_edit, _email_edit, _password_edit, _confirm_edit]:
		edit.text_submitted.connect(func(_t: String) -> void: _submit())
	_guest_edit.text_submitted.connect(func(_t: String) -> void: _guest_play())
	return card


func _build_mode_section() -> Control:
	var box: VBoxContainer = UIKit.vbox(UITheme.S8)
	var head: HBoxContainer = UIKit.hbox(UITheme.S8)
	var caption: Label = UIKit.label("WHERE TO PLAY", "Caption")
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(caption)
	_pill = ServerStatusPill.new()
	head.add_child(_pill)
	box.add_child(head)
	var group: ButtonGroup = ButtonGroup.new()
	var row: HBoxContainer = UIKit.hbox(UITheme.S8)
	for m: String in WelcomeMode.available_modes():
		var b: Button = UIKit.chip(WelcomeMode.title(m), m == mode)
		b.icon = UIIcons.get_icon(WelcomeMode.icon(m))
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 38
		b.pressed.connect(func() -> void: set_mode(m))
		_mode_buttons[m] = b
		row.add_child(b)
	box.add_child(row)
	_mode_detail = UIKit.label("", "Faint", true)
	box.add_child(_mode_detail)
	_host_box = UIKit.hbox(UITheme.S12)
	_lan_label = Label.new()
	_lan_label.add_theme_font_override("font", load(FONT_BOLD) as Font)
	_lan_label.add_theme_font_size_override("font_size", 26)
	_lan_label.add_theme_color_override("font_color", UITheme.ACCENT_HOVER)
	_lan_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host_box.add_child(_lan_label)
	_copy_button = UIKit.button("Copy", "", "copy", _copy_lan_address)
	_host_box.add_child(_copy_button)
	box.add_child(_host_box)
	_join_box = UIKit.vbox(UITheme.S4)
	_join_edit = _edit("192.168.1.20:7420", settings.join_address, 120, "wifi")
	_join_edit.text_submitted.connect(func(_t: String) -> void: _join_address_changed())
	_join_edit.focus_exited.connect(_join_address_changed)
	_join_box.add_child(_join_edit)
	box.add_child(_join_box)
	return box


func _edit(placeholder: String, text: String, max_length: int, _icon_name: String) -> LineEdit:
	var e: LineEdit = UIKit.line_edit(placeholder, text, max_length)
	e.custom_minimum_size = Vector2(0, 44)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return e


func _field(caption: String, edit: LineEdit) -> VBoxContainer:
	var box: VBoxContainer = UIKit.vbox(UITheme.S4)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(UIKit.label(caption, "Caption"))
	box.add_child(edit)
	return box


func _play_intro() -> void:
	if not is_inside_tree():
		return
	_hero.modulate.a = 0.0
	_card.modulate.a = 0.0
	var tween: Tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_hero, "modulate:a", 1.0, 0.6)
	tween.tween_property(_card, "modulate:a", 1.0, 0.6).set_delay(0.2)


# ------------------------------------------------------------------ network
func _local_server() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("LocalServer") if tree != null else null


func _start_network() -> void:
	var ls: Node = _local_server()
	if ls != null and ls.has_signal("status_changed"):
		ls.connect("status_changed", _on_local_status)
		if bool(ls.get("running")):
			_local_state = "ready"
	api = ApiClient.new()
	api.auth_changed.connect(_on_auth)
	api.server_info_updated.connect(_on_server_info)
	api.connection_changed.connect(_on_connection)
	_apply_mode(false)
	add_child(api) # its _ready resumes a saved account session for the chosen server
	api.refresh_server_info()
	var timer: Timer = Timer.new()
	timer.wait_time = POLL_SECONDS
	timer.autostart = true
	timer.timeout.connect(func() -> void:
		api.refresh_server_info()
		_refresh_mode_ui())
	add_child(timer)


## Picks where to play: starts or stops the local server, points the client at it and remembers the choice.
func set_mode(new_mode: String) -> void:
	new_mode = WelcomeMode.normalize(new_mode)
	if new_mode == mode and _mode_buttons.is_empty() == false and (_mode_buttons[mode] as Button).button_pressed:
		return
	mode = new_mode
	_info_received = false
	_server_reachable = false
	_error.visible = false
	save_mode()
	_apply_mode(true)


func save_mode() -> void:
	settings.play_mode = mode
	if _join_edit != null:
		settings.join_address = _join_edit.text.strip_edges()
	settings.save_to(settings_path)


func _apply_mode(resume: bool) -> void:
	var ls: Node = _local_server()
	if ls != null:
		if WelcomeMode.needs_local_server(mode):
			if _local_state != "ready" and _local_state != "external":
				_local_state = "starting"
			ls.call("ensure_running", WelcomeMode.wants_lan(mode))
		elif bool(ls.get("running")):
			ls.call("stop")
			_local_state = ""
	_point_client_at_server()
	if resume and api != null and is_inside_tree():
		api.refresh_server_info()
		api.resume_session()
	_refresh_mode_ui()


func _point_client_at_server() -> void:
	if api == null:
		return
	var address: String = WelcomeMode.address_for(mode, _join_edit.text if _join_edit != null else settings.join_address)
	if WelcomeMode.is_valid_address(address):
		api.set_server_address(address)


func _join_address_changed() -> void:
	if mode != WelcomeMode.JOIN:
		return
	save_mode()
	_info_received = false
	_point_client_at_server()
	if api != null and is_inside_tree():
		api.refresh_server_info()
		api.resume_session()
	_refresh_mode_ui()


func _on_local_status(state: String, message: String) -> void:
	_local_state = state
	_local_message = message
	_refresh_mode_ui()


func _on_server_info(reachable: bool, legacy_login: bool) -> void:
	_info_received = true
	_server_reachable = reachable
	_legacy_login = legacy_login
	_refresh_mode_ui()


func _on_auth(signed_in: bool, _display_name: String, error: String) -> void:
	if signed_in:
		_enter_world()
		return
	if _busy:
		_busy = false
		_show_error(error if error != "" else "Sign-in failed.")
		_refresh_form()


func _on_connection(online: bool, message: String) -> void:
	if not _guest_pending:
		return
	if online:
		_enter_world()
	elif _busy:
		_busy = false
		_show_error(message)
		_refresh_form()


func _enter_world() -> void:
	if _entering:
		return
	_entering = true
	if is_inside_tree():
		get_tree().change_scene_to_file(WORLD_SCENE)


# ------------------------------------------------------------------ actions
func _submit() -> void:
	if _busy or api == null:
		return
	var problem: String = form_problem(form_mode, _email_edit.text, _password_edit.text, _confirm_edit.text, _name_edit.text)
	if problem == "":
		problem = _address_problem()
	if problem != "":
		_show_error(problem)
		return
	_error.visible = false
	_busy = true
	_guest_pending = false
	_refresh_form()
	if form_mode == FORM_REGISTER:
		api.register(_email_edit.text, _password_edit.text, _name_edit.text)
	else:
		api.login_with_password(_email_edit.text, _password_edit.text)


func _guest_play() -> void:
	if _busy or api == null:
		return
	var problem: String = guest_name_problem(_guest_edit.text)
	if problem == "":
		problem = _address_problem()
	if problem != "":
		_show_error(problem)
		return
	_error.visible = false
	_busy = true
	_guest_pending = true
	api.login_offline(_guest_edit.text)
	_refresh_form()


func _address_problem() -> String:
	if mode == WelcomeMode.JOIN and not WelcomeMode.is_valid_address(_join_edit.text):
		return "Type your friend's address first, for example 192.168.1.20:7420."
	return ""


func _toggle_form() -> void:
	form_mode = FORM_SIGN_IN if form_mode == FORM_REGISTER else FORM_REGISTER
	_error.visible = false
	_refresh_form()


func _toggle_guest() -> void:
	_guest_row.visible = not _guest_row.visible
	if _guest_row.visible:
		_guest_edit.grab_focus()


func _copy_lan_address() -> void:
	var address: String = _lan_address()
	if address == "":
		return
	DisplayServer.clipboard_set(address)
	_copy_button.text = "Copied"
	if is_inside_tree():
		get_tree().create_timer(1.6).timeout.connect(func() -> void:
			if is_instance_valid(_copy_button):
				_copy_button.text = "Copy")


func _lan_address() -> String:
	var ls: Node = _local_server()
	return str(ls.get("lan_address")) if ls != null and ls.get("lan_address") != null else ""


func _show_error(text: String) -> void:
	_error.text = text
	_error.visible = text != ""


# ------------------------------------------------------------------ refresh
func _refresh_form() -> void:
	var registering: bool = form_mode == FORM_REGISTER
	_form_title.text = "Create your account" if registering else "Welcome back"
	_form_sub.text = "One account keeps your company and season history, on any PC." if registering else "Sign in to pick up your company where you left it."
	_name_field.visible = registering
	_confirm_field.visible = registering
	_meter.visible = registering
	_cta.text = ("Creating..." if _busy else "Create account") if registering else ("Signing in..." if _busy else "Sign in")
	_cta.icon = UIIcons.get_icon("user-plus" if registering else "wifi")
	_cta.disabled = _busy
	_switch_label.text = "Already have an account?" if registering else "New here?"
	_switch_button.text = "Sign in" if registering else "Create account"
	_guest_toggle.visible = _legacy_login
	if not _legacy_login:
		_guest_row.visible = false


func _refresh_mode_ui() -> void:
	if _mode_detail == null:
		return
	for m: String in _mode_buttons:
		(_mode_buttons[m] as Button).set_pressed_no_signal(m == mode)
	_mode_detail.text = WelcomeMode.detail(mode) if mode != WelcomeMode.HOST else "Friends join with the address below. Keep this window open while you play."
	_host_box.visible = mode == WelcomeMode.HOST
	_join_box.visible = mode == WelcomeMode.JOIN
	_mode_detail.visible = mode != WelcomeMode.JOIN or true
	var lan: String = _lan_address()
	_lan_label.text = lan if lan != "" else "Looking for your network address..."
	_copy_button.disabled = lan == ""
	var status: Array = pill_status(mode, _local_state, _local_message, _info_received, _server_reachable, _join_edit.text if _join_edit != null else "")
	_pill.set_status(int(status[0]) as ServerStatusPill.Kind, str(status[1]))
	_guest_toggle.visible = _legacy_login


## `[ServerStatusPill.Kind, text]` for the pill. `local_state` is "" when there is no LocalServer news.
static func pill_status(play_mode: String, local_state: String, local_message: String, info_received: bool, reachable: bool, join_address: String) -> Array:
	if play_mode == WelcomeMode.ONLINE:
		if not info_received:
			return [ServerStatusPill.Kind.CHECKING, "Connecting to the online city..."]
		return [ServerStatusPill.Kind.READY, "Online city reachable"] if reachable else [ServerStatusPill.Kind.FAILED, "The online city is offline right now"]
	if play_mode == WelcomeMode.JOIN:
		var target: String = join_address.strip_edges()
		if not WelcomeMode.is_valid_address(target):
			return [ServerStatusPill.Kind.CHECKING, "Waiting for an address"]
		if not info_received:
			return [ServerStatusPill.Kind.CHECKING, "Connecting to %s..." % target]
		return [ServerStatusPill.Kind.READY, "Connected to %s" % target] if reachable else [ServerStatusPill.Kind.FAILED, "Cannot reach %s" % target]
	match local_state:
		"starting":
			return [ServerStatusPill.Kind.CHECKING, "Starting your city..."]
		"failed":
			return [ServerStatusPill.Kind.FAILED, local_message if local_message != "" else "The server could not start"]
	if reachable:
		return [ServerStatusPill.Kind.READY, "Server ready" if local_state != "external" else "Server ready (already running)"]
	if local_state == "ready":
		return [ServerStatusPill.Kind.CHECKING, "Waiting for the server..."]
	if not info_received:
		return [ServerStatusPill.Kind.CHECKING, "Checking the server..."]
	return [ServerStatusPill.Kind.FAILED, "No server running yet"]

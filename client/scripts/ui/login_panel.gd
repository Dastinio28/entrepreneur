class_name LoginPanel
extends CenterContainer
## Sign-in card shown in place of the apps until the server accepts the player.
##
## Two tabs, "Sign in" and "Create account" (email + password; the password goes to the server once and
## is never stored), and, while the server allows the local login, a "Play offline (local)" section
## for single-player on this PC. The panel talks to the ApiClient itself (found through
## `ApiClient.current`, or given with `bind_api`), and also emits signals so a host can listen.

## Local single-player: sign in with a founder name (the host forwards it to `ApiClient.login`).
signal login_requested(player_name: String)
signal sign_in_requested(email: String, password: String)
signal register_requested(email: String, password: String, display_name: String)

var _api: ApiClient
var _mode: String = "sign_in" # sign_in | register
var _sign_in_tab: Button
var _register_tab: Button
var _email_edit: LineEdit
var _password_edit: LineEdit
var _display_edit: LineEdit
var _display_field: VBoxContainer
var _password_hint: Label
var _submit_button: Button
var _name_edit: LineEdit
var _button: Button
var _offline_box: VBoxContainer
var _status: Label
var _busy: bool = false
var _server_edit: LineEdit


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = 640
	var card: UIKit.Card = UIKit.card()
	card.custom_minimum_size.x = 460
	card.body.add_theme_constant_override("separation", UITheme.S16)
	card.body.add_child(UIKit.icon_chip("power", "info", 48))
	card.body.add_child(UIKit.label("Welcome to ENTREPRENEUR", "Title"))
	card.body.add_child(UIKit.label("Your account keeps your company and your season history, on any PC.", "Muted", true))

	# Shown on every tab: playing with friends means typing the host's address here.
	_server_edit = UIKit.line_edit(NetProtocol.DEFAULT_ADDRESS, NetProtocol.DEFAULT_ADDRESS, 120)
	_server_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_edit.text_submitted.connect(func(_t: String) -> void: apply_server_address())
	var server_field: VBoxContainer = UIKit.field("Server address", _server_edit, "Your own PC: 127.0.0.1:7420. A friend's game: the address their \"Host a game\" window shows.")
	server_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.body.add_child(server_field)

	var tabs: HBoxContainer = UIKit.hbox(UITheme.S8)
	_sign_in_tab = UIKit.chip("Sign in", true)
	_register_tab = UIKit.chip("Create account", false)
	_sign_in_tab.pressed.connect(func() -> void: set_mode("sign_in"))
	_register_tab.pressed.connect(func() -> void: set_mode("register"))
	tabs.add_child(_sign_in_tab)
	tabs.add_child(_register_tab)
	card.body.add_child(tabs)

	_email_edit = UIKit.line_edit("you@example.com", "", 254)
	_email_edit.text_submitted.connect(func(_t: String) -> void: _submit())
	card.body.add_child(UIKit.field("Email", _email_edit))
	_display_edit = UIKit.line_edit("Founder name", "", 24)
	_display_edit.text_submitted.connect(func(_t: String) -> void: _submit())
	_display_field = UIKit.field("Display name", _display_edit, "Shown to the other players in the rankings.")
	card.body.add_child(_display_field)
	_password_edit = UIKit.line_edit("Password", "", 128)
	_password_edit.secret = true
	_password_edit.text_submitted.connect(func(_t: String) -> void: _submit())
	var password_field: VBoxContainer = UIKit.field("Password", _password_edit)
	_password_hint = UIKit.label("At least %d characters." % NetProtocol.PASSWORD_MIN, "Faint", true)
	_password_hint.custom_minimum_size.x = 320
	password_field.add_child(_password_hint)
	card.body.add_child(password_field)
	_submit_button = UIKit.button("Sign in", "PrimaryButton", "wifi", _submit)
	card.body.add_child(_submit_button)
	for field_box: Control in [password_field, _display_field, _email_edit.get_parent()]:
		field_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for edit: LineEdit in [_email_edit, _display_edit, _password_edit]:
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_status = UIKit.label("", "Muted", true)
	card.body.add_child(_status)

	_offline_box = UIKit.vbox(UITheme.S8)
	_offline_box.add_child(HSeparator.new())
	_offline_box.add_child(UIKit.label("Play offline (local)", "Heading"))
	_offline_box.add_child(UIKit.label("Single-player on this PC with the local server. No account, nothing leaves this computer.", "Muted", true))
	_name_edit = UIKit.line_edit("Founder name")
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_submitted.connect(func(_t: String) -> void: _submit_offline())
	var name_field: VBoxContainer = UIKit.field("Founder name", _name_edit)
	name_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_offline_box.add_child(name_field)
	_button = UIKit.button("Play offline", "", "wifi", _submit_offline)
	_offline_box.add_child(_button)
	card.body.add_child(_offline_box)
	add_child(card)
	set_mode("sign_in")


func _enter_tree() -> void:
	if _api == null and ApiClient.current != null:
		bind_api(ApiClient.current)


## Listens to an ApiClient: shows account sign-in errors and hides the offline section when the
## server does not allow the local login.
func bind_api(api: ApiClient) -> void:
	if _api == api:
		return
	if _api != null:
		_api.auth_changed.disconnect(_on_auth_changed)
		_api.server_info_updated.disconnect(_on_server_info)
	_api = api
	if _api == null:
		return
	_api.auth_changed.connect(_on_auth_changed)
	_api.server_info_updated.connect(_on_server_info)
	_offline_box.visible = _api.legacy_login_allowed
	_server_edit.text = _api.server_address()
	_api.refresh_server_info()


func mode() -> String:
	return _mode


func set_mode(value: String) -> void:
	_mode = "register" if value == "register" else "sign_in"
	var registering: bool = _mode == "register"
	_sign_in_tab.button_pressed = not registering
	_register_tab.button_pressed = registering
	_display_field.visible = registering
	_password_hint.visible = registering
	_submit_button.text = "Create account" if registering else "Sign in"
	_password_edit.placeholder_text = "At least %d characters" % NetProtocol.PASSWORD_MIN if registering else "Password"
	_password_edit.secret = true
	set_status("", "muted")


## Pre-fills the offline founder name (kept from an earlier local session on this PC).
func set_player_name(value: String) -> void:
	if _name_edit.text == "":
		_name_edit.text = value


## Shows the connection outcome; `busy` disables the buttons while a sign-in is in flight.
func set_status(text: String, tone: String = "muted", busy: bool = false) -> void:
	_busy = busy
	_status.text = text
	_status.add_theme_color_override("font_color", UITheme.tone_color(tone))
	_button.disabled = busy
	_submit_button.disabled = busy


func server_address_text() -> String:
	return _server_edit.text.strip_edges()


## Points the client at the typed server (saved in the profile). False (with a message) when the
## address cannot be used; true without a client too (tests and previews).
func apply_server_address() -> bool:
	var text: String = server_address_text()
	if NetProtocol.base_url_from_address(text) == "":
		set_status("Enter a server address such as 192.168.1.20:7420.", "warn")
		return false
	if _api != null and _api.server_address() != NetProtocol.address_from_base_url(NetProtocol.base_url_from_address(text)):
		_api.set_server_address(text)
		_api.refresh_server_info()
	return true


func _submit() -> void:
	if _busy:
		return
	if not apply_server_address():
		return
	var registering: bool = _mode == "register"
	var email: String = _email_edit.text.strip_edges()
	var password: String = _password_edit.text
	var problem: String = NetProtocol.credentials_problem(email, password, _display_edit.text, registering)
	if problem != "":
		set_status(problem, "warn")
		return
	set_status("Creating your account..." if registering else "Signing in...", "muted", true)
	if registering:
		register_requested.emit(email, password, _display_edit.text.strip_edges())
		if _api != null:
			_api.register(email, password, _display_edit.text.strip_edges())
	else:
		sign_in_requested.emit(email, password)
		if _api != null:
			_api.login_with_password(email, password)


func _submit_offline() -> void:
	if not apply_server_address():
		return
	var value: String = _name_edit.text.strip_edges()
	if value.length() < 2:
		set_status("Enter at least 2 characters.", "warn")
		return
	set_status("Connecting...", "muted", true)
	if _api != null and _api.account_mode:
		_api.login_offline(value) # leaves the account session on purpose
		return
	login_requested.emit(value)


func _on_auth_changed(signed_in: bool, _display_name: String, error: String) -> void:
	_password_edit.text = "" # the password is never kept, not even in the field
	if signed_in:
		set_status("Signed in.", "good", true)
	elif error != "":
		set_status(error, "warn")
	else:
		set_status("Signed out.", "muted")


func _on_server_info(_reachable: bool, legacy_login: bool) -> void:
	_offline_box.visible = legacy_login

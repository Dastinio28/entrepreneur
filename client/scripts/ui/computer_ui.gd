class_name ComputerUI
extends Control
## Entrepreneur OS: the desk computer's shell. A top bar (company, season day, cash, connection),
## an app dock, the active app, and toast notifications. Every number comes from the server view
## (`ApiClient.state`); every button sends a command and shows the server's answer.

signal closed

const DOCK_WIDTH: float = 104.0
const TOPBAR_HEIGHT: float = 64.0

var api: ApiClient
var _apps: Array[UIApp] = []
var _by_id: Dictionary = {}
var _dock_buttons: Dictionary = {}
var _badges: Dictionary = {}
var _current: UIApp
var _ok_texts: Array[String] = []
var _seen_offers: Dictionary = {}
var _seen_state: bool = false
var _overdue_warned: bool = false
var _built: bool = false

var _company_label: Label
var _day_label: Label
var _day_bar: ProgressBar
var _cash_caption: Label
var _cash_value: Label
var _conn_pill: PanelContainer
var _conn_label: Label
var _conn_dot: ColorRect
var _dock: PanelContainer
var _title: Label
var _subtitle: Label
var _offline_banner: PanelContainer
var _scroll: ScrollContainer
var _pages: VBoxContainer
var _login: LoginPanel
var _toasts: ToastHost
var _main: VBoxContainer


func setup(client: ApiClient) -> void:
	api = client
	api.state_updated.connect(_on_state)
	api.connection_changed.connect(_on_connection)
	api.command_finished.connect(_on_command)
	if _built:
		_login.set_player_name(api.player_name())
		_update_connection(api.online, "Offline" if not api.online else "Connected")


func _ready() -> void:
	theme = UITheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg: ColorRect = ColorRect.new()
	bg.color = UITheme.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root: VBoxContainer = UIKit.vbox(0)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	root.add_child(_build_topbar())
	var body: HBoxContainer = UIKit.hbox(0)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	_build_apps()
	body.add_child(_build_dock())
	body.add_child(_build_main())
	_toasts = ToastHost.new()
	add_child(_toasts)
	_built = true
	if api != null:
		_login.set_player_name(api.player_name())
	select_app("dashboard", false)
	_sync_signed_in()


func _build_apps() -> void:
	_apps = [DashboardApp.new(), CompanyApp.new(), ProductApp.new(), TeamApp.new(), MarketApp.new(),
		FinanceApp.new(), InvestorsApp.new(), RankingsApp.new(), NewsApp.new()]
	for app: UIApp in _apps:
		_by_id[app.app_id] = app
		app.visible = false
		app.command_requested.connect(_send_command)
		app.navigate.connect(func(target: String) -> void: select_app(target))


# ------------------------------------------------------------------ layout
func _build_topbar() -> Control:
	var bar: PanelContainer = PanelContainer.new()
	bar.theme_type_variation = "Topbar"
	bar.custom_minimum_size.y = TOPBAR_HEIGHT
	var row: HBoxContainer = UIKit.hbox(UITheme.S24)
	row.add_theme_constant_override("separation", UITheme.S24)
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", UITheme.S24)
	margin.add_theme_constant_override("margin_right", UITheme.S24)
	margin.add_child(row)
	bar.add_child(margin)
	var brand: HBoxContainer = UIKit.hbox(UITheme.S12)
	brand.add_child(UIKit.icon_chip("briefcase", "info", 34))
	var brand_text: VBoxContainer = UIKit.vbox(0)
	brand_text.alignment = BoxContainer.ALIGNMENT_CENTER
	brand_text.add_child(UIKit.label("ENTREPRENEUR OS", "Wordmark"))
	_company_label = UIKit.label("No company yet", "Caption")
	brand_text.add_child(_company_label)
	brand.add_child(brand_text)
	row.add_child(brand)
	row.add_child(UIKit.spacer())
	row.add_child(_topbar_day())
	row.add_child(_topbar_cash())
	row.add_child(_topbar_connection())
	var close: Button = UIKit.button("Esc", "GhostButton", "x", func() -> void: closed.emit())
	close.tooltip_text = "Leave the computer"
	row.add_child(close)
	for child: Node in row.get_children():
		if child is Control:
			(child as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return bar


func _topbar_day() -> Control:
	var box: VBoxContainer = UIKit.vbox(4)
	box.custom_minimum_size.x = 150
	box.add_child(UIKit.label("SEASON", "Caption"))
	_day_label = UIKit.label("Day 0 / 720", "TopbarValue")
	box.add_child(_day_label)
	_day_bar = UIKit.bar(0, 720, "", -1.0, 4)
	box.add_child(_day_bar)
	return box


func _topbar_cash() -> Control:
	var box: VBoxContainer = UIKit.vbox(0)
	box.custom_minimum_size.x = 150
	_cash_caption = UIKit.label("CASH", "Caption")
	box.add_child(_cash_caption)
	_cash_value = UIKit.label("-", "TopbarValue")
	box.add_child(_cash_value)
	return box


func _topbar_connection() -> Control:
	_conn_pill = UIKit.pill("Offline", "bad")
	_conn_label = _conn_pill.get_child(0) as Label
	_conn_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return _conn_pill


func _build_dock() -> Control:
	_dock = PanelContainer.new()
	_dock.theme_type_variation = "Dock"
	_dock.custom_minimum_size.x = DOCK_WIDTH
	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, UITheme.S8)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, UITheme.S12)
	_dock.add_child(margin)
	var col: VBoxContainer = UIKit.vbox(UITheme.S4)
	margin.add_child(col)
	var group: ButtonGroup = ButtonGroup.new()
	for i: int in range(_apps.size()):
		var app: UIApp = _apps[i]
		var b: Button = Button.new()
		b.theme_type_variation = "DockButton"
		b.text = app.app_title
		b.icon = UIIcons.get_icon(app.app_icon)
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.expand_icon = false
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 68)
		b.tooltip_text = "%s (%d)" % [app.app_subtitle, i + 1]
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.pressed.connect(func() -> void: select_app(app.app_id))
		col.add_child(b)
		_dock_buttons[app.app_id] = b
		_badges[app.app_id] = _make_badge(b)
	return _dock


func _make_badge(host: Button) -> PanelContainer:
	var badge: PanelContainer = UIKit.pill("0", "bad")
	badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	badge.custom_minimum_size.x = 22
	badge.offset_top = 4
	badge.offset_right = -12
	badge.hide()
	host.add_child(badge)
	return badge


func _build_main() -> Control:
	_main = UIKit.vbox(0)
	_main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.add_child(_main)
	var header: VBoxContainer = UIKit.vbox(2)
	_title = UIKit.label("Dashboard", "Title")
	_subtitle = UIKit.label("", "Muted")
	header.add_child(_title)
	header.add_child(_subtitle)
	_main.add_child(header)
	_offline_banner = PanelContainer.new()
	_offline_banner.theme_type_variation = "BannerWarn"
	_offline_banner.add_child(UIKit.label("Connection lost. Showing the last data received; reconnecting...", "Subheading"))
	_offline_banner.hide()
	_main.add_child(_offline_banner)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var inner: MarginContainer = MarginContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("margin_top", UITheme.S16)
	inner.add_theme_constant_override("margin_bottom", UITheme.S24)
	inner.add_theme_constant_override("margin_right", UITheme.S12)
	_pages = UIKit.vbox(0)
	_pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for app: UIApp in _apps:
		_pages.add_child(app)
	_login = LoginPanel.new()
	_login.login_requested.connect(func(n: String) -> void: if api != null: api.login(n))
	_pages.add_child(_login)
	inner.add_child(_pages)
	_scroll.add_child(inner)
	_main.add_child(_scroll)
	return margin


# ------------------------------------------------------------------ navigation
func current_app_id() -> String:
	return _current.app_id if _current != null else ""


func app_ids() -> Array[String]:
	var ids: Array[String] = []
	for app: UIApp in _apps:
		ids.append(app.app_id)
	return ids


func toast_host() -> ToastHost:
	return _toasts


## Shows an app. `animate` fades the page in (150-250 ms ease-out).
func select_app(app_id: String, animate: bool = true) -> void:
	if not _by_id.has(app_id) or not _built:
		return
	var app: UIApp = _by_id[app_id]
	var changed: bool = app != _current
	if _current != null:
		_current.visible = false
	_current = app
	app.visible = true
	_title.text = app.app_title
	_subtitle.text = app.app_subtitle
	(_dock_buttons[app_id] as Button).button_pressed = true
	if changed:
		_scroll.scroll_vertical = 0
		app.animate_in = true
	_render(true)
	if animate and changed and is_inside_tree():
		UIKit.fade_in(_pages, UITheme.MOTION_BASE)


func _sync_signed_in() -> void:
	var signed_in: bool = api != null and not api.state.is_empty()
	_dock.visible = signed_in
	_login.visible = not signed_in
	_title.get_parent().visible = signed_in
	if _current != null:
		_current.visible = signed_in
	if not signed_in and api != null:
		_login.set_status(_last_message, "muted" if api.online else "warn")


var _last_message: String = ""


func _render(force: bool) -> void:
	if _current == null or api == null:
		return
	_sync_signed_in()
	if api.state.is_empty():
		return
	if not force and _is_editing():
		return # never rebuild under the player's fingers
	var keep: int = _scroll.scroll_vertical
	_current.render(api.state, force)
	_update_badges(api.state)
	if not force:
		_restore_scroll.call_deferred(keep)


func _restore_scroll(value: int) -> void:
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = value


func _is_editing() -> bool:
	var focus: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return focus is LineEdit and _scroll.is_ancestor_of(focus)


func _update_badges(state: Dictionary) -> void:
	var offers: int = UIViewModel.pending_offers(state)
	var badge: PanelContainer = _badges["investors"]
	badge.visible = offers > 0
	if offers > 0:
		(badge.get_child(0) as Label).text = str(offers)


# ------------------------------------------------------------------ server events
func open() -> void:
	show()
	_render(true)
	UIKit.fade_in(self, UITheme.MOTION_BASE)


func _on_state(state: Dictionary) -> void:
	_update_topbar(state)
	_notify_changes(state)
	if visible:
		_render(false)


func _on_connection(online: bool, message: String) -> void:
	_last_message = message
	_update_connection(online, message)
	if visible:
		_sync_signed_in()


func _update_connection(online: bool, message: String) -> void:
	if _conn_label == null:
		return
	_last_message = message
	var tone: String = "good" if online else "bad"
	_conn_label.text = "Connected" if online else "Offline"
	_conn_label.add_theme_color_override("font_color", UITheme.tone_color(tone))
	_conn_pill.theme_type_variation = "PillGood" if online else "PillBad"
	_conn_pill.tooltip_text = message
	_conn_pill.mouse_filter = Control.MOUSE_FILTER_PASS
	_offline_banner.visible = not online and api != null and not api.state.is_empty()


func _update_topbar(state: Dictionary) -> void:
	var day: int = int(state.get("day", 0))
	var end_day: int = maxi(int(state.get("endDay", 720)), 1)
	_day_label.text = UIViewModel.day_text(state)
	_day_bar.max_value = end_day
	_day_bar.value = clampi(day, 0, end_day)
	var company: Dictionary = UIViewModel.company(state)
	if company.is_empty():
		_company_label.text = "No company yet"
		_cash_caption.text = "PERSONAL CASH"
		_cash_value.text = UIKit.money(state.get("me", {}).get("personalCashCents", 0))
		_cash_value.remove_theme_color_override("font_color")
		return
	_company_label.text = str(company.get("name", ""))
	_cash_caption.text = "COMPANY CASH"
	var cash: int = int(company.get("balance", {}).get("cashCents", 0))
	_cash_value.text = UIKit.money(cash)
	_cash_value.add_theme_color_override("font_color", UITheme.LOSS if cash < 0 else UITheme.TEXT)


## Toasts for things the player did not trigger: new investor offers, missed payroll.
func _notify_changes(state: Dictionary) -> void:
	var company: Dictionary = UIViewModel.company(state)
	var fresh: Array[String] = []
	for o: Variant in company.get("offers", []):
		var id: String = str((o as Dictionary).get("id"))
		if _seen_state and not _seen_offers.has(id):
			fresh.append("New investor offer from %s" % (o as Dictionary).get("investorName", "an investor"))
		_seen_offers[id] = true
	for message: String in fresh:
		_toasts.show_toast(message, "info")
	var overdue: bool = company.get("payrollOverdueSinceDay") != null
	if overdue and not _overdue_warned and _seen_state:
		_toasts.show_toast("Payroll could not be paid. Add cash before the company goes bankrupt.", "bad")
	_overdue_warned = overdue
	_seen_state = true


func _send_command(command: Dictionary, ok_text: String) -> void:
	if api == null:
		return
	_ok_texts.append(ok_text)
	api.send_command(command)


func _on_command(result: Dictionary) -> void:
	var ok_text: String = _ok_texts.pop_front() if not _ok_texts.is_empty() else "Done"
	if bool(result.get("ok", false)):
		_toasts.show_toast(ok_text, "good")
	else:
		_toasts.show_toast(str(result.get("message", "The server refused the command.")), "bad")
	_render(true)


# ------------------------------------------------------------------ input
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		_handled()
		closed.emit()
	elif event is InputEventKey and event.pressed and not event.echo and not _is_editing():
		var index: int = (event as InputEventKey).keycode - KEY_1
		if index >= 0 and index < _apps.size() and _dock.visible:
			_handled()
			select_app(_apps[index].app_id)


func _handled() -> void:
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.set_input_as_handled()

class_name WorldModal
extends Control
## Base of the panels opened in the city (places, taxi, social panel, interaction wheel forms):
## a dimmed backdrop, a centred card with an icon, a title, a subtitle and a close button, and a
## scrolling `body`. Esc (or the close button) closes it and emits `closed`.

signal closed

var body: VBoxContainer
var card: PanelContainer
var _icon_holder: HBoxContainer
var _title: Label
var _subtitle: Label
var _scroll: ScrollContainer
var _dim: ColorRect


func _init(max_size: Vector2 = Vector2(1080, 760)) -> void:
	theme = UITheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_dim = UIKit.blur_backdrop(Color(0.03, 0.04, 0.06, 0.55))
	add_child(_dim)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	card = PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(max_size.x, 0)
	center.add_child(card)
	var col: VBoxContainer = UIKit.vbox(UITheme.S16)
	card.add_child(col)
	var header: HBoxContainer = UIKit.hbox(UITheme.S12)
	_icon_holder = UIKit.hbox(0)
	header.add_child(_icon_holder)
	var titles: VBoxContainer = UIKit.vbox(2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = UIKit.label("", "Title")
	titles.add_child(_title)
	_subtitle = UIKit.label("", "Muted", true)
	titles.add_child(_subtitle)
	header.add_child(titles)
	var close: Button = UIKit.button("Esc", "GhostButton", "x", close_modal)
	close.tooltip_text = "Close"
	header.add_child(close)
	col.add_child(header)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(0, max_size.y - 120)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_scroll)
	var inner: MarginContainer = MarginContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("margin_right", UITheme.S12)
	_scroll.add_child(inner)
	body = UIKit.vbox(UITheme.S16)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_child(body)


## Height of the scrolling area (smaller panels such as the taxi list).
func set_body_height(height: float) -> void:
	_scroll.custom_minimum_size.y = height


func set_header(icon_name: String, title: String, subtitle: String, tone: String = "info") -> void:
	for child: Node in _icon_holder.get_children():
		_icon_holder.remove_child(child)
		child.queue_free()
	if icon_name != "":
		_icon_holder.add_child(UIKit.icon_chip(icon_name, tone, 48))
	_title.text = title
	_subtitle.text = subtitle


func title_text() -> String:
	return _title.text


func clear_body() -> void:
	for child: Node in body.get_children():
		body.remove_child(child)
		if is_inside_tree():
			child.queue_free()
		else:
			child.free()


func open_modal() -> void:
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if is_inside_tree():
		UIKit.pop_in(card, UITheme.MOTION_BASE)
		_dim.modulate.a = 0.0
		create_tween().tween_property(_dim, "modulate:a", 1.0, UITheme.MOTION_BASE)


func close_modal() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_modal()

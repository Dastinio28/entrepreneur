class_name NotificationPanel
extends Control
## Dropdown notification centre under the top bar bell: notifications grouped by day, coloured by
## severity, unread ones marked. A transparent backdrop closes it when the player clicks elsewhere.

signal read_all_requested
signal dismissed

const WIDTH: float = 440.0
const MAX_HEIGHT: float = 560.0

var _panel: PanelContainer
var _list: VBoxContainer


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_panel = PanelContainer.new()
	_panel.theme_type_variation = "Card"
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.offset_right = -UITheme.S24
	_panel.offset_left = -UITheme.S24 - WIDTH
	_panel.offset_top = 72.0
	_panel.custom_minimum_size = Vector2(WIDTH, 0)
	add_child(_panel)
	hide()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		dismissed.emit()


func panel_node() -> PanelContainer:
	return _panel


## Rebuilds the list from the centre's current state.
func refresh(center: NotificationCenter) -> void:
	for child: Node in _panel.get_children():
		_panel.remove_child(child)
		child.queue_free()
	var col: VBoxContainer = UIKit.vbox(UITheme.S12)
	_panel.add_child(col)
	var head: HBoxContainer = UIKit.hbox(UITheme.S12)
	var title: Label = UIKit.label("Notifications", "Heading")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var unread: int = center.unread_count()
	if unread > 0:
		head.add_child(UIKit.button("Mark all read", "GhostButton", "check", func() -> void: read_all_requested.emit()))
	col.add_child(head)
	if center.items.is_empty():
		col.add_child(UIKit.label("Nothing to report yet. Offers, payroll warnings, investor interest and season milestones appear here.", "Muted", true))
		return
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = minf(MAX_HEIGHT, 120.0 + 78.0 * center.items.size())
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var inner: VBoxContainer = UIKit.vbox(UITheme.S8)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inner)
	col.add_child(scroll)
	for group: Dictionary in center.grouped():
		inner.add_child(UIKit.label("DAY %d" % int(group.day), "Caption"))
		for n: Dictionary in group.items:
			inner.add_child(_row(n, center.is_unread(str(n.get("id")))))


func _row(n: Dictionary, unread: bool) -> Control:
	var tone: String = NotificationCenter.tone_of(n.get("severity", "info"))
	var box: PanelContainer = PanelContainer.new()
	box.theme_type_variation = {"info": "BannerInfo", "warn": "BannerWarn", "bad": "BannerBad"}.get(tone, "BannerInfo")
	var row: HBoxContainer = UIKit.hbox(UITheme.S12)
	var icons: Dictionary = {"info": "info-circle", "warn": "alert-triangle", "bad": "circle-x"}
	var icon: TextureRect = UIIcons.rect(icons.get(tone, "info-circle"), 20, UITheme.tone_color(tone))
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(icon)
	var texts: VBoxContainer = UIKit.vbox(2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(UIKit.label(str(n.get("title", "")), "Subheading", true))
	var body: String = str(n.get("body", ""))
	if body != "":
		texts.add_child(UIKit.label(body, "Muted", true))
	row.add_child(texts)
	if unread:
		var dot: ColorRect = ColorRect.new()
		dot.color = UITheme.ACCENT
		dot.custom_minimum_size = Vector2(8, 8)
		dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(dot)
	box.add_child(row)
	return box

class_name ChatBox
extends Control
## Proximity chat in the city (round 4 §3.7): the last lines bottom-left (they fade after a few
## seconds), Enter opens the input, Enter sends, Esc closes. "/w Name message" sends a private
## message to a friend or acquaintance. Lines from muted or blocked founders are dropped.

signal opened
signal closed

const WIDTH: float = 520.0

var api: ApiClient
var chat_log: ChatLog = ChatLog.new()
## Participant ids whose lines are not shown (from view.social blocked + muted).
var hidden_ids: Array[String] = []
## Name -> participant id for private messages (from view.social relations).
var contacts: Dictionary = {}
var is_open: bool = false
var _lines: VBoxContainer
var _edit: LineEdit
var _clock_s: float = 0.0


func _init() -> void:
	theme = UITheme.load_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_bottom", 96)
	add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_END
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(column)
	_lines = VBoxContainer.new()
	_lines.custom_minimum_size.x = WIDTH
	_lines.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lines.add_theme_constant_override("separation", 2)
	column.add_child(_lines)
	_edit = UIKit.line_edit("Say something to founders nearby  ·  /w Name for a private message", "", PresenceProtocol.CHAT_MAX_CHARS)
	_edit.custom_minimum_size.x = WIDTH
	_edit.visible = false
	_edit.text_submitted.connect(_submit)
	column.add_child(_edit)


func setup(client: ApiClient) -> void:
	api = client
	api.chat_received.connect(receive)


func receive(message: Dictionary) -> void:
	if chat_log.add(message, _clock_s, hidden_ids):
		_refresh()


func notice(text: String) -> void:
	chat_log.add_notice(text, _clock_s)
	_refresh()


func open_input() -> void:
	is_open = true
	_edit.visible = true
	_edit.text = ""
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _edit.is_inside_tree():
		_edit.grab_focus()
	_refresh()
	opened.emit()


func close_input() -> void:
	if not is_open:
		return
	is_open = false
	_edit.visible = false
	_edit.release_focus()
	_refresh()
	closed.emit()


## Sends a line typed in the box. Returns the error text, or "" when it went out.
func send_line(text: String) -> String:
	var private: Dictionary = ChatLog.parse_private(text)
	var to: String = ""
	var body: String = text
	if not private.is_empty():
		to = str(contacts.get(str(private["to_name"]).to_lower(), ""))
		body = str(private["text"])
		if to == "":
			return "No friend or acquaintance called %s." % private["to_name"]
	var problem: String = PresenceProtocol.chat_problem(body)
	if problem != "":
		return problem
	if api == null or not api.chat(body, to):
		return "Not connected: the message was not sent."
	return ""


## Contacts for "/w": first names and full names (lower case) of friends and acquaintances.
static func contacts_from(state: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for r: Dictionary in SocialViewModel.relations(state):
		var tier: String = str(r["tier"])
		if tier == "acquaintance" or RelationTiers.is_friendly(tier):
			var full: String = str(r.get("name", "")).to_lower()
			out[full] = str(r.get("participantId", ""))
			out[full.get_slice(" ", 0)] = str(r.get("participantId", ""))
	return out


func line_count() -> int:
	return _lines.get_child_count()


func _submit(text: String) -> void:
	if text.strip_edges() != "":
		var error: String = send_line(text)
		if error != "":
			notice(error)
	close_input()


func _process(delta: float) -> void:
	_clock_s += delta
	if not chat_log.entries.is_empty():
		_refresh()


func _refresh() -> void:
	var shown: Array[Dictionary] = chat_log.visible_lines(_clock_s, is_open)
	while _lines.get_child_count() < shown.size():
		var l: Label = UIKit.label("", "", true)
		l.add_theme_font_size_override("font_size", 16)
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 1)
		_lines.add_child(l)
	while _lines.get_child_count() > shown.size():
		var last: Node = _lines.get_child(_lines.get_child_count() - 1)
		_lines.remove_child(last)
		last.queue_free()
	for i: int in range(shown.size()):
		var l: Label = _lines.get_child(i)
		var entry: Dictionary = shown[i]
		l.text = ChatLog.line_text(entry)
		var scope: String = str(entry.get("scope", ""))
		l.add_theme_color_override("font_color", Color("#C9B6FF") if scope == "private" else (Color("#FFB547") if scope == "notice" else Color("#E8EDF2")))
		l.modulate.a = ChatLog.line_alpha(entry, _clock_s, is_open)


func _unhandled_input(event: InputEvent) -> void:
	if is_open and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_input()

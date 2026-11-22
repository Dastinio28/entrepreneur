class_name UIApp
extends VBoxContainer
## Base class of every desktop app. The shell feeds it the live server view through `render()`;
## the app rebuilds only when that view changed, keeps unsent form input in `_draft`, and asks the
## shell to send commands (`command_requested`) or to open another app (`navigate`).

signal command_requested(command: Dictionary, ok_text: String)
signal navigate(app_id: String)

var app_id: String = ""
var app_title: String = ""
var app_subtitle: String = ""
var app_icon: String = ""
var state: Dictionary = {}
var _draft: Dictionary = {}
var _last_hash: int = 0
var _has_rendered: bool = false
## True until the first rebuild after the app is shown: charts animate in once, not on every live refresh.
var animate_in: bool = true


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", UITheme.S16)


## Feeds a new server view. Rebuilds when it differs from the last one (or when `force`).
func render(view: Dictionary, force: bool = false) -> void:
	var h: int = view.hash()
	if not force and _has_rendered and h == _last_hash:
		return
	_last_hash = h
	_has_rendered = true
	state = view
	_rebuild()
	animate_in = false


func _rebuild() -> void:
	for child: Node in get_children():
		remove_child(child)
		if is_inside_tree():
			child.queue_free() # never free a button while its own signal is still running
		else:
			child.free()
	if state.is_empty():
		add_child(UIKit.empty_state("plug", "Waiting for the server", "The season data appears here as soon as the connection is up."))
		return
	_build()


## Override: add this app's content as children of `self`.
func _build() -> void:
	pass


func send(command: Dictionary, ok_text: String = "Done") -> void:
	command_requested.emit(command, ok_text)


func go(target: String) -> void:
	navigate.emit(target)


## Standard "no company yet" state shared by the company-dependent apps.
func require_company() -> bool:
	if UIViewModel.has_company(state):
		return true
	add_child(UIKit.empty_state("building-skyscraper", "No company yet", "Found your company first: it unlocks products, hiring, finance and the market.", "Found a company", func() -> void: go("company")))
	return false


# ------------------------------------------------------------------ form drafts
func draft_edit(key: String, placeholder: String, default_text: String = "", max_length: int = 40) -> LineEdit:
	var e: LineEdit = UIKit.line_edit(placeholder, str(_draft.get(key, default_text)), max_length)
	e.text_changed.connect(func(t: String) -> void: _draft[key] = t)
	return e


func draft_spin(key: String, min_value: int, max_value: int, default_value: int, step: int = 1) -> SpinBox:
	var sp: SpinBox = UIKit.euro_spin(min_value, max_value, int(_draft.get(key, default_value)), step)
	sp.value_changed.connect(func(v: float) -> void: _draft[key] = int(v))
	return sp


func draft_chip(key: String, text: String, default_pressed: bool) -> Button:
	var b: Button = UIKit.chip(text, bool(_draft.get(key, default_pressed)))
	b.toggled.connect(func(on: bool) -> void: _draft[key] = on)
	return b


func clear_draft(prefix: String) -> void:
	for key: Variant in _draft.keys():
		if str(key).begins_with(prefix):
			_draft.erase(key)


## Tone for a ratio-like score where higher is better.
static func tone_for_ratio(value: float, good_from: float, warn_from: float) -> String:
	if value >= good_from:
		return "good"
	if value >= warn_from:
		return "warn"
	return "bad"

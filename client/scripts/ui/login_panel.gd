class_name LoginPanel
extends CenterContainer
## Sign-in card shown in place of the apps until the server accepts the founder name.

signal login_requested(player_name: String)

var _name_edit: LineEdit
var _status: Label
var _button: Button


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = 560
	var card: UIKit.Card = UIKit.card()
	card.custom_minimum_size.x = 460
	card.body.add_theme_constant_override("separation", UITheme.S16)
	card.body.add_child(UIKit.icon_chip("power", "info", 48))
	card.body.add_child(UIKit.label("Sign in to the season", "Title"))
	card.body.add_child(UIKit.label("Your founder name reserves a seat in the current season. This PC reconnects you to the same company.", "Muted", true))
	_name_edit = UIKit.line_edit("Founder name")
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_submitted.connect(func(_t: String) -> void: _submit())
	card.body.add_child(UIKit.field("Founder name", _name_edit))
	_button = UIKit.button("Connect", "PrimaryButton", "wifi", _submit)
	card.body.add_child(_button)
	_status = UIKit.label("", "Muted", true)
	card.body.add_child(_status)
	add_child(card)


func set_player_name(value: String) -> void:
	if _name_edit.text == "":
		_name_edit.text = value


## Shows the connection outcome; `busy` disables the button while a login is in flight.
func set_status(text: String, tone: String = "muted", busy: bool = false) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", UITheme.tone_color(tone))
	_button.disabled = busy


func _submit() -> void:
	var value: String = _name_edit.text.strip_edges()
	if value.length() < 2:
		set_status("Enter at least 2 characters.", "warn")
		return
	set_status("Connecting...", "muted", true)
	login_requested.emit(value)

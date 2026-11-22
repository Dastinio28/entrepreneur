class_name PasswordStrength
extends RefCounted
## Password strength meter for the sign-up form: a 0..4 score, a label and a colour, plus a
## four-segment bar. The server still enforces its own rules (`NetProtocol.PASSWORD_MIN`).

const LABELS: Array[String] = ["", "Weak", "Fair", "Good", "Strong"]
const COMMON: Array[String] = ["password", "12345678", "qwertyuiop", "azertyuiop", "1234567890", "iloveyou", "letmein"]
const CLASS_PATTERNS: Array[String] = ["[a-z]", "[A-Z]", "[0-9]", "[^A-Za-z0-9]"]


## 0 empty, 1 weak (too short or common), 2 fair, 3 good (12+ characters or mixed), 4 strong.
static func score(password: String) -> int:
	if password == "":
		return 0
	if password.length() < NetProtocol.PASSWORD_MIN or COMMON.has(password.to_lower()):
		return 1
	var classes: int = 0
	for pattern: String in CLASS_PATTERNS:
		var rx: RegEx = RegEx.create_from_string(pattern)
		if rx.search(password) != null:
			classes += 1
	var points: int = 2
	if password.length() >= 12:
		points += 1
	if classes >= 3:
		points += 1
	return mini(points, 4)


static func label_for(level: int) -> String:
	return LABELS[clampi(level, 0, 4)]


static func color_for(level: int) -> Color:
	match clampi(level, 0, 4):
		1: return RingGauge.RED
		2: return RingGauge.AMBER
		3: return Color("#8BDC6B")
		4: return RingGauge.GOOD
	return Color(1, 1, 1, 0.10)


## Four coloured segments and the label, refreshed with `update_for(password)`.
class Meter extends HBoxContainer:
	var level: int = 0
	var _segments: Array[PanelContainer] = []
	var _text: Label

	func _init() -> void:
		add_theme_constant_override("separation", 6)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bars: HBoxContainer = HBoxContainer.new()
		bars.add_theme_constant_override("separation", 4)
		bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for i: int in range(4):
			var seg: PanelContainer = PanelContainer.new()
			seg.custom_minimum_size = Vector2(0, 5)
			seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bars.add_child(seg)
			_segments.append(seg)
		add_child(bars)
		_text = Label.new()
		_text.custom_minimum_size.x = 52
		_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_text.add_theme_font_size_override("font_size", 12)
		add_child(_text)
		update_for("")

	func update_for(password: String) -> void:
		level = PasswordStrength.score(password)
		for i: int in range(_segments.size()):
			var box: StyleBoxFlat = StyleBoxFlat.new()
			box.bg_color = PasswordStrength.color_for(level) if i < level else Color(1, 1, 1, 0.10)
			box.set_corner_radius_all(3)
			_segments[i].add_theme_stylebox_override("panel", box)
		_text.text = PasswordStrength.label_for(level)
		_text.add_theme_color_override("font_color", PasswordStrength.color_for(level))

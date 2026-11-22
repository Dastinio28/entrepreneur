class_name BootScreen
extends Control
## Phase 0 boot screen: wordmark, subtitle, version line and a working quit hint.
## Presentation only. It shows no data and offers no fake actions.

const COLOR_TEXT: Color = Color("#E8EDF2")
const COLOR_MUTED: Color = Color("#9AA4B2")
const COLOR_ACCENT: Color = Color("#4C8DFF")

const WORLD_SCENE: String = "res://scenes/world/main.tscn"
const FADE_IN_SECONDS: float = 0.4
const WORDMARK_SIZE: int = 72
const WORDMARK_SPACING: int = 18
const SUBTITLE_SIZE: int = 24
const SMALL_SIZE: int = 16

@onready var _content: Control = %Content
@onready var _wordmark: Label = %Wordmark
@onready var _subtitle: Label = %Subtitle
@onready var _version_label: Label = %VersionLabel
@onready var _hint: Label = %Hint


func _ready() -> void:
	_style_label(_wordmark, WORDMARK_SIZE, COLOR_TEXT, WORDMARK_SPACING)
	_style_label(_subtitle, SUBTITLE_SIZE, COLOR_ACCENT, 0)
	_style_label(_version_label, SMALL_SIZE, COLOR_MUTED, 0)
	_style_label(_hint, SMALL_SIZE, COLOR_MUTED, 0)
	_version_label.text = version_line()
	_content.modulate.a = 0.0
	var tween: Tween = create_tween()
	tween.tween_property(_content, "modulate:a", 1.0, FADE_IN_SECONDS).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		get_tree().quit()
	elif event.is_action_pressed("ui_accept") or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		get_tree().change_scene_to_file(WORLD_SCENE)


## Returns the version line shown under the subtitle, e.g. "Version 0.0.1".
static func version_line() -> String:
	var version: String = str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	return "Version %s" % version


func _style_label(label: Label, font_size: int, color: Color, letter_spacing: int) -> void:
	var base: SystemFont = SystemFont.new()
	base.font_names = PackedStringArray(["Inter", "Segoe UI", "Helvetica Neue", "Arial", "sans-serif"])
	var variation: FontVariation = FontVariation.new()
	variation.base_font = base
	variation.spacing_glyph = letter_spacing
	label.add_theme_font_override("font", variation)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)

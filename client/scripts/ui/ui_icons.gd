class_name UIIcons
extends RefCounted
## Tabler outline icons (MIT) shipped as white SVGs; tint them through theme icon colours or modulate.

const DIR: String = "res://assets/ui/icons/"

static var _cache: Dictionary = {}


## The icon texture for a Tabler icon name such as "layout-dashboard", or null when unknown.
static func get_icon(icon_name: String) -> Texture2D:
	if icon_name == "":
		return null
	if not _cache.has(icon_name):
		var path: String = "%s%s.svg" % [DIR, icon_name]
		_cache[icon_name] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _cache[icon_name]


## A TextureRect showing a tinted icon at a fixed pixel size.
static func rect(icon_name: String, size_px: int = 20, color: Color = Color.WHITE) -> TextureRect:
	var r: TextureRect = TextureRect.new()
	r.texture = get_icon(icon_name)
	r.custom_minimum_size = Vector2(size_px, size_px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.modulate = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

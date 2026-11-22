class_name WelcomeBackdrop
extends Control
## Animated welcome background drawn in code: a night-sky gradient, slow drifting glows, two layers
## of city skyline with softly flickering windows and a few moving light streaks.

const SKY_TOP: Color = Color("#080C18")
const SKY_BOTTOM: Color = Color("#1A2B55")

var _time: float = 0.0
var _glows: Array[Dictionary] = []
var _far: Array[Dictionary] = []
var _near: Array[Dictionary] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261122
	var tints: Array[Color] = [Color("#4C8DFF"), Color("#7C5CFF"), Color("#3DDC97"), Color("#FF8A5C")]
	for i: int in range(6):
		_glows.append({"x": rng.randf(), "y": rng.randf_range(0.1, 0.7), "r": rng.randf_range(0.16, 0.30), "speed": rng.randf_range(0.05, 0.12), "phase": rng.randf() * TAU, "color": tints[i % tints.size()]})
	_far = _skyline(rng, 34, 0.10, 0.27)
	_near = _skyline(rng, 22, 0.06, 0.20)


static func _skyline(rng: RandomNumberGenerator, count: int, min_h: float, max_h: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var x: float = -0.02
	for i: int in range(count):
		var w: float = rng.randf_range(0.025, 0.06)
		out.append({"x": x, "w": w, "h": rng.randf_range(min_h, max_h), "seed": rng.randi()})
		x += w * rng.randf_range(0.8, 1.05)
	return out


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var colors: PackedColorArray = PackedColorArray([SKY_TOP, SKY_TOP, SKY_BOTTOM, SKY_BOTTOM])
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]), colors)
	for g: Dictionary in _glows:
		var c: Color = g["color"]
		var pos: Vector2 = Vector2((float(g["x"]) + 0.06 * sin(_time * float(g["speed"]) + float(g["phase"]))) * size.x, (float(g["y"]) + 0.05 * cos(_time * float(g["speed"]) * 1.3 + float(g["phase"]))) * size.y)
		var radius: float = float(g["r"]) * size.x
		for layer: int in range(16):
			var f: float = 1.0 - layer / 16.0
			draw_circle(pos, radius * f, Color(c.r, c.g, c.b, 0.0065))
	_draw_layer(_far, Color("#0E1630"), Color("#FFD98A"), 0.35, 0.8)
	_draw_layer(_near, Color("#0A1022"), Color("#FFE6A8"), 0.5, 1.0)
	_draw_streaks()


func _draw_layer(buildings: Array[Dictionary], body: Color, window: Color, lit: float, speed: float) -> void:
	for b: Dictionary in buildings:
		var w: float = float(b["w"]) * size.x
		var h: float = float(b["h"]) * size.y
		var x: float = float(b["x"]) * size.x
		var rect: Rect2 = Rect2(x, size.y - h, w, h)
		draw_rect(rect, body)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = int(b["seed"])
		var cols: int = maxi(2, int(w / 12.0))
		var rows: int = maxi(3, int(h / 16.0))
		for r: int in range(rows):
			for c: int in range(cols):
				var on: float = rng.randf()
				var phase: float = rng.randf() * TAU
				if on > lit:
					continue
				var twinkle: float = 0.55 + 0.45 * sin(_time * speed * 0.7 + phase)
				var wx: float = x + 5.0 + c * ((w - 10.0) / cols)
				var wy: float = size.y - h + 8.0 + r * ((h - 14.0) / rows)
				draw_rect(Rect2(wx, wy, 4.0, 6.0), Color(window.r, window.g, window.b, 0.18 + 0.4 * twinkle))


func _draw_streaks() -> void:
	for i: int in range(4):
		var t: float = fmod(_time * (0.05 + 0.02 * i) + i * 0.27, 1.0)
		var y: float = size.y * (0.86 + 0.02 * i)
		var x: float = t * size.x
		draw_line(Vector2(x - 70.0, y), Vector2(x, y), Color(1.0, 0.85, 0.55, 0.0), 2.0)
		draw_line(Vector2(x - 24.0, y), Vector2(x, y), Color(1.0, 0.85, 0.55, 0.55), 2.0, true)

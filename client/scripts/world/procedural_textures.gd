class_name ProceduralTextures
extends RefCounted
## Textures generated in code (our own work, no third-party licence): used where the CC0 kits
## have flat colours only, such as the wooden floor.

## Seamless oak plank floor covering 2 m x 2 m: 11 planks of about 18 cm, random end joints,
## per-board tone and fine grain. Deterministic for a given seed.
static func oak_planks(base: Color, seed_value: int = 7, size: int = 1024) -> ImageTexture:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var image: Image = Image.create(size, size, true, Image.FORMAT_RGB8)
	image.fill(base.darkened(0.45))
	var planks: int = 11
	var plank_h: float = float(size) / planks
	for row: int in range(planks):
		var y0: int = int(round(row * plank_h))
		var y1: int = int(round((row + 1) * plank_h))
		var seam: int = rng.randi_range(int(size * 0.15), int(size * 0.85))
		_board(image, rng, base, 0, seam, y0, y1)
		_board(image, rng, base, seam, size, y0, y1)
		# Dark joint between boards in the same row.
		image.fill_rect(Rect2i(seam - 1, y0, 2, y1 - y0), base.darkened(0.5))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _board(image: Image, rng: RandomNumberGenerator, base: Color, x0: int, x1: int, y0: int, y1: int) -> void:
	var tone: float = rng.randf_range(-0.07, 0.07)
	var board: Color = base.lightened(tone) if tone > 0.0 else base.darkened(-tone)
	# Leave a 2 px dark gap along the lower edge of every board.
	image.fill_rect(Rect2i(x0, y0, x1 - x0, y1 - y0 - 2), board)
	# Grain: thin streaks along the board.
	for i: int in range(26):
		var gy: int = rng.randi_range(y0 + 2, y1 - 4)
		var gx: int = rng.randi_range(x0, max(x0, x1 - 60))
		var length: int = rng.randi_range(40, 360)
		var streak: Color = board.darkened(rng.randf_range(0.03, 0.12)) if rng.randf() < 0.65 else board.lightened(rng.randf_range(0.02, 0.07))
		image.fill_rect(Rect2i(gx, gy, mini(length, x1 - gx), 1), streak)


## Monitor image for the desk screens: a dark dashboard with grid, bars and a rising line.
## It is a bright-on-black pattern used as an emission map, so the live state can tint it
## (green while the company is profitable, amber otherwise). Decoration only: no numbers.
static func dashboard_panel(width: int = 512, height: int = 288) -> ImageTexture:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var image: Image = Image.create(width, height, true, Image.FORMAT_RGB8)
	image.fill(Color(0.03, 0.03, 0.03))
	var pad: int = 28
	# Header strip and sidebar blocks.
	image.fill_rect(Rect2i(0, 0, width, 18), Color(0.16, 0.16, 0.16))
	image.fill_rect(Rect2i(0, 18, 46, height - 18), Color(0.09, 0.09, 0.09))
	for i: int in range(5):
		image.fill_rect(Rect2i(12, 38 + i * 30, 22, 14), Color(0.28, 0.28, 0.28))
	# Grid.
	for gy: int in range(5):
		image.fill_rect(Rect2i(pad + 40, 40 + gy * 38, width - pad - 60, 1), Color(0.12, 0.12, 0.12))
	# Bars along the bottom half.
	var bars: int = 18
	var bar_w: int = int((width - pad - 80) / float(bars))
	for i: int in range(bars):
		var h: int = int(20 + rng.randf() * 60 + i * 2.0)
		image.fill_rect(Rect2i(pad + 46 + i * bar_w, height - 28 - h, bar_w - 4, h), Color(0.42, 0.42, 0.42))
	# Rising line chart in the top half.
	var previous: Vector2i = Vector2i(pad + 46, 150)
	for i: int in range(1, 40):
		var x: int = pad + 46 + i * int((width - pad - 90) / 39.0)
		var y: int = int(150 - i * 2.6 - sin(i * 0.7) * 10.0 - rng.randf() * 8.0)
		_segment(image, previous, Vector2i(x, y), Color.WHITE)
		previous = Vector2i(x, y)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _segment(image: Image, a: Vector2i, b: Vector2i, color: Color) -> void:
	var steps: int = maxi(absi(b.x - a.x), absi(b.y - a.y))
	for i: int in range(steps + 1):
		var t: float = float(i) / maxf(1.0, float(steps))
		var p: Vector2i = Vector2i(roundi(lerpf(a.x, b.x, t)), roundi(lerpf(a.y, b.y, t)))
		image.fill_rect(Rect2i(p.x, p.y, 3, 3), color)


## Abstract geometric print for framed wall art (flat colour fields, circles and bars in the
## game palette). Deterministic per seed; `size` is the width, height is 3/4 of it.
static func art_print(seed_value: int, size: int = 256) -> ImageTexture:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var width: int = size
	var height: int = size * 3 / 4
	var palettes: Array = [
		[Color("#F2EBDD"), Color("#4C8DFF"), Color("#E8A33D"), Color("#2A2E35"), Color("#C46A49")],
		[Color("#E9E4DC"), Color("#3F4B5F"), Color("#C46A49"), Color("#7CC6FE"), Color("#8EE3B0")],
		[Color("#2A2E35"), Color("#F2EBDD"), Color("#E8A33D"), Color("#4C8DFF"), Color("#C46A49")],
	]
	var palette: Array = palettes[seed_value % palettes.size()]
	var image: Image = Image.create(width, height, true, Image.FORMAT_RGB8)
	image.fill(palette[0])
	for i: int in range(5):
		var color: Color = palette[1 + rng.randi() % 4]
		var w: int = rng.randi_range(width / 6, width / 2)
		var h: int = rng.randi_range(height / 6, height / 2)
		image.fill_rect(Rect2i(rng.randi_range(0, width - w), rng.randi_range(0, height - h), w, h), color)
	var cx: int = rng.randi_range(width / 4, width * 3 / 4)
	var cy: int = rng.randi_range(height / 4, height * 3 / 4)
	var radius: int = rng.randi_range(height / 8, height / 4)
	var disc: Color = palette[1 + rng.randi() % 4]
	for y: int in range(maxi(0, cy - radius), mini(height, cy + radius)):
		for x: int in range(maxi(0, cx - radius), mini(width, cx + radius)):
			if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= radius * radius:
				image.set_pixel(x, y, disc)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

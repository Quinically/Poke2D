extends RefCounted
## Procedural grass clumps share pixels between the ground and depth passes.

const SIZE := Vector2i(17, 19)
const LEAF_COLORS := [
	Color("224e36"), Color("2d6440"), Color("39774a"), Color("4e894b"), Color("619958"),
]
const VARIANTS := 14

var _images: Array[Image] = []
var _textures: Array[Texture2D] = []
var _patches: Dictionary[Vector2i, Array] = {}


func bake(chunk: Image, at: Vector2i, tile: Vector2i, neighbors: int, seed: int) -> void:
	if _images.is_empty():
		_build_clusters()
	var random := RandomNumberGenerator.new()
	random.seed = seed
	var clumps: Array[Dictionary] = []
	var north := (neighbors & 1) != 0
	var east := (neighbors & 2) != 0
	var south := (neighbors & 4) != 0
	var west := (neighbors & 8) != 0
	_paint_understory(chunk, at, neighbors, tile * 32)
	for row: int in range(4):
		for column: int in range(3):
			var x := clampi(column * 7 + random.randi_range(-2, 3), 0 if west else 1,
				15 if east else 14)
			var y := clampi(row * 5 + random.randi_range(-2, 2), 0 if north else 2, 13)
			if row == 3 and (south or column == 1):
				y = 13
			var variant := random.randi_range(0, VARIANTS - 1)
			var rect := Rect2(Vector2(tile * 32 + Vector2i(x, y)), Vector2(SIZE))
			clumps.append({"y": rect.end.y - 1.0, "tex": _textures[variant],
				"rect": rect, "grass": true, "occluder": false, "depth_priority": 3})
	clumps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["y"]) < float(b["y"]))
	for clump: Dictionary in clumps:
		var index := _textures.find(clump["tex"])
		var rect: Rect2 = clump["rect"]
		var local := Vector2i(rect.position) - tile * 32
		chunk.blend_rect(_images[index], Rect2i(Vector2i.ZERO, SIZE), at + local)
	_patches[tile] = clumps


func append_foreground(drawables: Array[Dictionary], feet: Vector2, rustle_until: int, tick: int) -> void:
	var tile := Vector2i(floori(feet.x / 32.0), floori(feet.y / 32.0))
	var near_feet := Rect2(feet - Vector2(14, 12), Vector2(28, 23))
	var remaining := rustle_until - tick
	for y: int in range(tile.y - 1, tile.y + 2):
		for x: int in range(tile.x - 1, tile.x + 2):
			var spot := Vector2i(x, y)
			if not _patches.has(spot):
				continue
			for clump: Dictionary in _patches[spot]:
				var depth: float = clump["y"]
				var rect: Rect2 = clump["rect"]
				if depth < feet.y or depth > near_feet.end.y or not near_feet.intersects(rect):
					continue
				var existing := drawables.find(clump)
				if remaining > 0 and absf(rect.get_center().x - feet.x) < 14.0:
					var moving := clump.duplicate()
					var sway := roundf(sin(float(tick) * 0.035 + rect.position.x)
						* minf(float(remaining) / 115.0, 1.0))
					moving["rustle_x"] = sway
					if existing < 0:
						drawables.append(moving)
					else:
						drawables[existing] = moving
				elif existing < 0:
					drawables.append(clump)


func draw_rustle(canvas: Node2D, rect: Rect2, sway: float) -> void:
	if sway == 0.0:
		return
	var tip := rect.position + Vector2(7.0 + sway * 2.0, -1.0)
	canvas.draw_line(tip, tip + Vector2(sway, 3.0), Color("82a65c"), 1.0)
	canvas.draw_rect(Rect2(tip + Vector2(-sway * 3.0, 4.0), Vector2(2, 1)), Color("619958"))


func _paint_understory(chunk: Image, at: Vector2i, neighbors: int, origin: Vector2i) -> void:
	var green := Color("2c5e3d")
	for y: int in range(32):
		for x: int in range(32):
			var edge := 12
			if (neighbors & 1) == 0:
				edge = mini(edge, y)
			if (neighbors & 2) == 0:
				edge = mini(edge, 31 - x)
			if (neighbors & 4) == 0:
				edge = mini(edge, 31 - y)
			if (neighbors & 8) == 0:
				edge = mini(edge, x)
			if (neighbors & 16) == 0:
				edge = mini(edge, 31 - x + y)
			if (neighbors & 32) == 0:
				edge = mini(edge, 62 - x - y)
			if (neighbors & 64) == 0:
				edge = mini(edge, x + 31 - y)
			if (neighbors & 128) == 0:
				edge = mini(edge, x + y)
			var world_x := x + origin.x
			var world_y := y + origin.y
			var blade_x := world_x + floori(world_y / 4.0)
			var blade_y := floori(world_y / 3.0)
			var grain := posmod(blade_x * 13 + blade_y * 9 + blade_x * blade_y * 7, 13)
			var ripple := sin(world_x * 0.42) + sin(world_y * 0.31)
			var strength := smoothstep(0.0, 9.0 + ripple * 2.0, float(edge))
			if strength > 0.0:
				var base := chunk.get_pixel(at.x + x, at.y + y)
				var shade := green.lightened(grain * 0.012)
				chunk.set_pixel(at.x + x, at.y + y, base.lerp(shade, strength * 0.96))


func _build_clusters() -> void:
	for variant: int in range(VARIANTS):
		var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 8753 + variant * 37
		image.fill_rect(Rect2i(2, 16, 13, 2), Color("234e37"))
		image.fill_rect(Rect2i(4, 18, 9, 1), Color("234e37bf"))
		for leaf: int in range(10):
			var root := 4 + leaf + rng.randi_range(-2, 1)
			var reach := (leaf - 4) + rng.randi_range(-3, 3)
			var height := rng.randi_range(8, 15)
			var color: Color = LEAF_COLORS[rng.randi_range(1, LEAF_COLORS.size() - 1)]
			for offset: int in range(height):
				var progress := float(offset) / float(height - 1)
				var tip := clampi(root + roundi(float(reach) * progress * progress), 1, SIZE.x - 2)
				var row := SIZE.y - 2 - offset
				var green := color.lerp(LEAF_COLORS[0], 0.62 * (1.0 - progress))
				image.set_pixel(tip, row, green)
				if offset < height - 2:
					image.set_pixel(tip - 1, row, green.darkened(0.16))
				if offset < height - 4:
					image.set_pixel(tip + 1, row, green.lightened(0.09))
		_images.append(image)
		_textures.append(ImageTexture.create_from_image(image))

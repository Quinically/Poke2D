extends RefCounted
## Procedural grass tufts share pixels between the ground and depth passes.
## Bright tips over dark roots keep each row readable, so a patch looks like
## standing grass instead of a trimmed hedge.

const SIZE := Vector2i(17, 19)
const ROOT := Color("1d5638")
const OUTLINE := Color("1f5f3a")
const SHADE := Color("3a8a48")
const BODY := Color("58ab4e")
const LIGHT := Color("8fd062")
const VARIANTS := 6
# Root x, tip x, height and base width of each leaf, drawn back to front.
const LEAVES := [
	[8, 8, 18, 5], [5, 2, 15, 5], [11, 14, 15, 5], [3, 1, 15, 4], [13, 15, 15, 4],
	[6, 5, 12, 4], [10, 11, 12, 4], [8, 8, 9, 4],
]
# The front row stays rooted on the tile edge, in front of anyone standing there.
const ROWS := [-3, 13]
# Same order as the overworld's tall-grass mask bits.
const NEIGHBORS := [
	Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0),
	Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1),
]

var _images: Array[Image] = []
var _textures: Array[Texture2D] = []
var _patches: Dictionary[Vector2i, Array] = {}


func bake(chunk: Image, at: Vector2i, tile: Vector2i, tallgrass_mask: Callable) -> void:
	if _images.is_empty():
		_build_clusters()
	var neighbors: int = tallgrass_mask.call(tile.x, tile.y)
	_paint_understory(chunk, at, neighbors, tile * 32)
	# Compose with the surrounding tiles' tufts so blades cross tile borders
	# without a seam, whichever ground chunk each tile was baked into.
	var clumps: Array = _clumps_for(tile, tallgrass_mask).duplicate()
	for index: int in NEIGHBORS.size():
		if (neighbors & (1 << index)) != 0:
			clumps.append_array(_clumps_for(tile + NEIGHBORS[index], tallgrass_mask))
	clumps.sort_custom(_is_farther)
	var patch := chunk.get_region(Rect2i(at, Vector2i(32, 32)))
	for clump: Dictionary in clumps:
		var rect: Rect2 = clump["rect"]
		patch.blend_rect(_images[clump["variant"]], Rect2i(Vector2i.ZERO, SIZE), Vector2i(rect.position) - tile * 32)
	chunk.blit_rect(patch, Rect2i(0, 0, 32, 32), at)


func _clumps_for(tile: Vector2i, tallgrass_mask: Callable) -> Array:
	if _patches.has(tile):
		return _patches[tile]
	var neighbors: int = tallgrass_mask.call(tile.x, tile.y)
	var random := RandomNumberGenerator.new()
	random.seed = hash(tile)
	var clumps: Array[Dictionary] = []
	for row: int in ROWS.size():
		# Alternate rows sit half a tuft across, so blades fill the gaps behind.
		var stagger := -8 if row % 2 == 0 else 0
		for column: int in range(3 if row % 2 == 0 else 2):
			var x := stagger + column * 16 + random.randi_range(-1, 1)
			var y: int = ROWS[row] + (random.randi_range(-1, 1) if row == 0 else 0)
			x = clampi(x, -8 if (neighbors & 8) != 0 else 0, 23 if (neighbors & 2) != 0 else 15)
			y = clampi(y, -9 if (neighbors & 1) != 0 else 0, 13)
			var variant := random.randi_range(0, VARIANTS - 1)
			var rect := Rect2(Vector2(tile * 32 + Vector2i(x, y)), Vector2(SIZE))
			clumps.append({"y": rect.end.y - 1.0, "tex": _textures[variant], "variant": variant,
				"rect": rect, "grass": true, "occluder": false, "depth_priority": 3})
	clumps.sort_custom(_is_farther)
	_patches[tile] = clumps
	return clumps


static func _is_farther(a: Dictionary, b: Dictionary) -> bool:
	return float(a["y"]) < float(b["y"])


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
	canvas.draw_line(tip, tip + Vector2(sway, 3.0), Color("d6f29a"), 1.0)
	canvas.draw_rect(Rect2(tip + Vector2(-sway * 3.0, 4.0), Vector2(2, 1)), Color("86c85e"))


func _paint_understory(chunk: Image, at: Vector2i, neighbors: int, origin: Vector2i) -> void:
	for y: int in range(32):
		for x: int in range(32):
			var edge := 12
			if (neighbors & 1) == 0:
				edge = mini(edge, y - 4)
			if (neighbors & 2) == 0:
				edge = mini(edge, 31 - x)
			if (neighbors & 4) == 0:
				edge = mini(edge, 31 - y)
			if (neighbors & 8) == 0:
				edge = mini(edge, x)
			if (neighbors & 16) == 0:
				edge = mini(edge, 27 - x + y)
			if (neighbors & 32) == 0:
				edge = mini(edge, 62 - x - y)
			if (neighbors & 64) == 0:
				edge = mini(edge, x + 31 - y)
			if (neighbors & 128) == 0:
				edge = mini(edge, x + y - 4)
			var world := origin + Vector2i(x, y)
			# Ragged two-tone shade under the blades, with no soft halo.
			var ragged := posmod(world.x * 7 + world.y * 13 + (world.x / 3) * 5, 4)
			if edge > 1 + ragged:
				var deep := posmod(world.x + (world.y / 2) * 3, 5) < 2
				chunk.set_pixel(at.x + x, at.y + y, ROOT if deep else OUTLINE)


func _build_clusters() -> void:
	for variant: int in range(VARIANTS):
		var image := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 8753 + variant * 37
		# A solid base hides an actor's feet between the leaves.
		image.fill_rect(Rect2i(2, 9, 13, 4), ROOT)
		image.fill_rect(Rect2i(0, 11, 17, 7), ROOT)
		image.fill_rect(Rect2i(5, 18, 7, 1), Color(ROOT, 0.7))
		for leaf: Array in LEAVES:
			_paint_leaf(image, int(leaf[0]), int(leaf[1]) + rng.randi_range(-1, 1),
				int(leaf[2]) + rng.randi_range(-2, 0), int(leaf[3]))
		_images.append(image)
		_textures.append(ImageTexture.create_from_image(image))


func _paint_leaf(image: Image, root: int, tip: int, height: int, base_width: int) -> void:
	for offset: int in range(height):
		var progress := float(offset) / float(height - 1)
		var center := root + roundi(float(tip - root) * progress * progress)
		var width := maxi(1, roundi(lerpf(base_width, 0.6, progress * progress)))
		var left := center - floori(width / 2.0)
		var y := SIZE.y - 2 - offset
		# Lit from the upper left, with a dark rim between leaves.
		for x: int in range(left - 1, left + width + 1):
			if x < 0 or x >= SIZE.x:
				continue
			var color := OUTLINE
			if x >= left and x < left + width:
				color = LIGHT if x == left and progress > 0.3 else BODY if x < left + width - 1 or width == 1 else SHADE
				if progress < 0.22:
					color = SHADE
				elif progress > 0.8:
					color = LIGHT
			image.set_pixel(x, y, color)

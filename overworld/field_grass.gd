extends RefCounted
## Small hand-shaped sedge clusters share pixels between the ground and depth pass.

const SIZE := 16
const LEAF_COLORS := [
	Color("397b41"), Color("559750"), Color("73ae5b"), Color("93c36b"),
]
const VARIANTS := 9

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
	var covered := int(north) + int(east) + int(south) + int(west)
	_paint_understory(chunk, at, neighbors, tile * 32)
	for index: int in range(6 + (1 if covered >= 3 else 0)):
		var west_side := index % 2 == 0
		var x0 := random.randi_range(0 if west else 2, 8) if west_side else random.randi_range(8, 16 if east else 14)
		var band := int(index / 2)
		var y0 := clampi(band * 5 + random.randi_range(-5, 6), 0 if north else 2, 16 if south else 15)
		var variant := random.randi_range(0, VARIANTS - 1)
		var local := Vector2i(x0, y0)
		var rect := Rect2(Vector2(tile * 32 + local), Vector2(SIZE, SIZE))
		clumps.append({"y": rect.end.y - 1.0, "tex": _textures[variant],
			"rect": rect, "grass": true, "occluder": false, "depth_priority": 3})
	clumps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["y"]) < float(b["y"]))
	for clump: Dictionary in clumps:
		var index := _textures.find(clump["tex"])
		var rect: Rect2 = clump["rect"]
		var local := Vector2i(rect.position) - tile * 32
		chunk.blend_rect(_images[index], Rect2i(0, 0, SIZE, SIZE), at + local)
	_patches[tile] = clumps


func append_foreground(drawables: Array[Dictionary], feet: Vector2, rustle_until: int, tick: int) -> void:
	var tile := Vector2i(floori(feet.x / 32.0), floori(feet.y / 32.0))
	var near_feet := Rect2(feet - Vector2(10, 11), Vector2(20, 18))
	for y: int in range(tile.y - 1, tile.y + 2):
		for x: int in range(tile.x - 1, tile.x + 2):
			var spot := Vector2i(x, y)
			if not _patches.has(spot):
				continue
			for clump: Dictionary in _patches[spot]:
				var depth: float = clump["y"]
				var rect: Rect2 = clump["rect"]
				if depth < feet.y - 1.0 or depth > near_feet.end.y or not near_feet.intersects(rect):
					continue
				if drawables.has(clump):
					continue
				var remaining := rustle_until - tick
				if remaining > 0 and absf(rect.get_center().x - feet.x) < 14.0:
					var moving := clump.duplicate()
					var sway := roundf(sin(float(tick) * 0.047 + rect.position.x) * minf(float(remaining) / 115.0, 2.0))
					moving["rustle_x"] = sway
					drawables.append(moving)
				else:
					drawables.append(clump)


func draw_rustle(canvas: Node2D, rect: Rect2, sway: float) -> void:
	if sway == 0.0:
		return
	var tip := rect.position + Vector2(7.0 + sway * 2.0, -1.0)
	canvas.draw_line(tip, tip + Vector2(sway, 3.0), Color("b6d282"), 1.0)
	canvas.draw_rect(Rect2(tip + Vector2(-sway * 3.0, 4.0), Vector2(2, 1)), Color("73a84e"))


func _paint_understory(chunk: Image, at: Vector2i, neighbors: int, origin: Vector2i) -> void:
	var green := Color("3f813d")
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
			var grain := posmod(world_x * 13 + world_y * 9 + world_x * world_y * 7, 9)
			var strength := smoothstep(0.0, 12.0, float(edge)) * (0.78 + grain * 0.025)
			if strength > 0.0:
				var base := chunk.get_pixel(at.x + x, at.y + y)
				chunk.set_pixel(at.x + x, at.y + y, base.lerp(green, strength * 0.24))


func _build_clusters() -> void:
	for variant: int in range(VARIANTS):
		var image := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 8753 + variant * 37
		image.fill_rect(Rect2i(3, 14, 10, 1), Color("5a934259"))
		image.fill_rect(Rect2i(5, 15, 6, 1), Color("447f3a53"))
		for leaf: int in range(6):
			var root := 7 + rng.randi_range(-4, 4)
			var reach := (leaf - 2) * 2 + rng.randi_range(-2, 2)
			var height := rng.randi_range(5, 12) + (1 if leaf == 3 else 0)
			var color: Color = LEAF_COLORS[rng.randi_range(0, LEAF_COLORS.size() - 1)]
			var tip := 0
			for offset: int in range(height):
				var progress := float(offset) / float(height - 1)
				tip = clampi(root + roundi(float(reach) * progress * progress), 1, SIZE - 2)
				var row := SIZE - 2 - offset
				var green := color.lerp(LEAF_COLORS[0], 0.46 * (1.0 - progress))
				image.set_pixel(tip, row, green)
				if offset < height - 3:
					image.set_pixel(tip - 1, row, green.darkened(0.16))
				if offset > 1 and offset < height - 4:
					image.set_pixel(tip + 1, row, green.lightened(0.13))
			if leaf == 3 and variant % 4 == 0:
				image.set_pixel(tip, SIZE - 2 - height, Color("dae39a"))
		_images.append(image)
		_textures.append(ImageTexture.create_from_image(image))

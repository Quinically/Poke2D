extends Control
## The menu landscape is painted once at half resolution. Only the lake glints move.

const ART_SIZE := Vector2i(640, 360)
const HORIZON := 201
const TRAINER_PATH := "res://assets/overworld/player_up_0.png"
const SKY := [
	Color("#edb3a8"), Color("#f4c3ae"), Color("#ffd3b5"),
	Color("#ffdfbc"), Color("#ffc3a1"), Color("#f0a28d"),
]
const SKY_ROWS := [0, 49, 102, 142, 181, 203]
const GRASS := [Color("#394947"), Color("#50594a"), Color("#69704f")]
const NEEDLES := [Color("#293539"), Color("#3b4946")]

static var _backdrop: ImageTexture

var _image: Image
var _random := RandomNumberGenerator.new()
var _glints: Array[Vector4] = []
var _time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if _backdrop == null:
		_backdrop = _paint()
	_random.seed = 512
	for i in range(28):
		var y := _random.randi_range(213, 251)
		var x := _random.randi_range(72, 565)
		if i < 14:
			x = _random.randi_range(168, 240)
		_glints.append(Vector4(x, y, _random.randi_range(2, 9), _random.randf() * TAU))


func _process(delta: float) -> void:
	_time = fmod(_time + delta, TAU * 2.0)
	queue_redraw()


func _draw() -> void:
	if _backdrop == null:
		return
	draw_texture_rect(_backdrop, Rect2(Vector2.ZERO, size), false)
	var scale_to_control := size / Vector2(ART_SIZE)
	for glint in _glints:
		var strength := sin(_time * 1.5 + glint.w)
		if strength > 0.45:
			var tint := Color(1.0, 0.87, 0.68, (strength - 0.45) * 0.62)
			var position_on_lake := Vector2(glint.x + roundf(sin(_time + glint.w)), glint.y)
			draw_rect(Rect2(position_on_lake * scale_to_control,
				Vector2(glint.z, 1) * scale_to_control), tint)


func _paint() -> ImageTexture:
	_random.seed = 49072
	_image = Image.create_empty(ART_SIZE.x, ART_SIZE.y, false, Image.FORMAT_RGBA8)
	_paint_sky()
	_paint_mountains()
	_paint_lake()
	_paint_shore()
	_paint_foreground()
	var result := ImageTexture.create_from_image(_image)
	_image = null
	return result


func _paint_sky() -> void:
	for band in range(SKY.size() - 1):
		var top: int = SKY_ROWS[band]
		var bottom: int = SKY_ROWS[band + 1]
		for y in range(top, bottom):
			var amount := floorf(float(y - top) * 13.0 / float(bottom - top)) / 13.0
			_bar(0, y, ART_SIZE.x, SKY[band].lerp(SKY[band + 1], amount))
	# Long, thin cloud banks keep the area behind the title calm.
	_shape("#fbd1b5", [0, 111, 27, 111, 44, 108, 69, 108, 73, 106, 112, 106,
		130, 110, 156, 110, 170, 113, 219, 115, 166, 118, 80, 117, 61, 120, 0, 120])
	_shape("#ffe2bf", [228, 130, 269, 130, 279, 127, 311, 127, 327, 124,
		370, 124, 378, 127, 419, 127, 443, 131, 505, 131, 487, 135, 299, 135])
	_shape("#f4b49b", [0, 146, 40, 145, 58, 142, 94, 142, 120, 146,
		146, 146, 174, 150, 143, 152, 57, 150, 20, 153, 0, 153])
	_shape("#fbc3a1", [241, 162, 281, 159, 312, 159, 318, 156, 396, 157,
		427, 153, 499, 154, 526, 150, 599, 150, 640, 145, 640, 156, 552, 162,
		433, 162, 403, 167, 288, 166])
	for y in range(-20, 21):
		var half := floori(sqrt(float(421 - y * y)))
		_bar(202 - half, 164 + y, half * 2 + 1, Color("#fff2c8"))
	_bar(185, 176, 41, Color("#ffe7b9"))
	_bar(175, 180, 48, Color("#ffd4aa"))
	_bar(185, 183, 62, Color("#ffd4aa"))
	_bar(147, 189, 117, Color("#ffd3ac"))


func _paint_mountains() -> void:
	_shape("#c89091", [0, 155, 28, 151, 52, 132, 68, 124, 84, 133, 99, 132,
		130, 147, 160, 170, 187, 182, 217, 190, 246, 181, 270, 165,
		299, 163, 327, 146, 354, 142, 386, 117, 407, 122, 423, 115, 453, 131,
		475, 136, 513, 161, 541, 156, 592, 142, 640, 152, 640, 202, 0, 202])
	_shape("#e0a095", [68, 124, 84, 133, 99, 132, 130, 147, 160, 170, 187, 182,
		154, 176, 129, 161, 115, 160, 101, 150, 87, 147, 78, 136, 70, 135])
	_shape("#e0a095", [327, 146, 354, 142, 386, 117, 396, 120, 379, 134,
		372, 147, 349, 151, 330, 164, 294, 173, 278, 183, 246, 185, 264, 174, 299, 163])
	_shape("#aa7d8a", [0, 164, 20, 157, 36, 159, 68, 148, 85, 153, 102, 162,
		116, 162, 153, 182, 188, 192, 215, 197, 262, 192, 291, 185, 318, 171,
		349, 167, 374, 154, 401, 148, 419, 152, 463, 168, 492, 165, 532, 177,
		559, 176, 612, 155, 640, 162, 640, 203, 0, 203])
	_shape("#bd8790", [68, 148, 88, 155, 102, 162, 116, 162, 153, 182, 171, 187,
		149, 185, 126, 173, 112, 174, 94, 163, 82, 163])
	_shape("#bd8790", [291, 185, 318, 171, 349, 167, 374, 154, 401, 148, 380, 158,
		363, 171, 334, 174, 312, 186, 279, 194, 250, 196])
	_shape("#886b7b", [0, 173, 23, 171, 47, 163, 61, 164, 78, 172, 108, 177,
		147, 191, 175, 195, 202, 200, 266, 198, 295, 194, 321, 186, 350, 188,
		385, 175, 405, 176, 426, 166, 455, 163, 493, 175, 516, 175, 557, 186,
		605, 174, 640, 177, 640, 203, 0, 203])
	for x in range(0, ART_SIZE.x, 2):
		var y := 198 + roundi(sin(x * 0.024) * 2.0)
		var height := _random.randi_range(2, 9)
		_image.fill_rect(Rect2i(x, y - height, 2, height + 5), Color("#786773"))
		if height > 5:
			_bar(x, y - height - 1, 1, Color("#786773"))


func _paint_lake() -> void:
	var distant_land := _image.duplicate() as Image
	var deep := Color("#746d80")
	for y in range(HORIZON, 310):
		var depth := y - HORIZON
		var shift := roundi(sin(depth * 0.61) * (2.0 + depth * 0.13))
		var source_y := HORIZON - 2 - roundi(depth * 1.18)
		for x in range(ART_SIZE.x):
			var reflected := distant_land.get_pixel(clampi(x + shift, 0, 639), source_y)
			var tint := reflected.lerp(deep, 0.35 + depth * 0.003)
			_image.set_pixel(x, y, tint)
	for i in range(550):
		var y := _random.randi_range(203, 299)
		var x := _random.randi_range(0, 635)
		var width := _random.randi_range(2, 9 + roundi((y - HORIZON) * 0.34))
		var base := _image.get_pixel(x, y)
		var color := Color("#edb8a9") if i % 3 == 0 else Color("#5e6076")
		_bar(x, y, width, base.lerp(color, _random.randf_range(0.12, 0.40)))
	for y in range(208, 268, 2):
		var radius := _random.randi_range(7, 19 + (y - 208) / 2)
		var center := 202 + _random.randi_range(-16, 16)
		var tone := Color("#e7b2a0").lerp(Color("#ffdcab"), _random.randf())
		_bar(center - radius, y, radius * 2, tone)
		if y % 6 == 0:
			_bar(center + radius + 3, y, _random.randi_range(4, 15), tone)


func _paint_shore() -> void:
	_shape("#645665", [0, 203, 39, 199, 65, 201, 92, 205, 128, 206, 144, 209,
		101, 210, 67, 208, 31, 208, 0, 212])
	_shape("#685b68", [281, 206, 302, 203, 330, 202, 362, 196, 403, 196, 437, 191,
		485, 192, 521, 188, 571, 190, 640, 182, 640, 206, 589, 210, 543, 208,
		474, 211, 426, 207, 380, 211, 342, 209, 315, 211, 281, 209])
	_bar(315, 210, 43, Color("#c6938e"))
	_bar(376, 212, 54, Color("#b28587"))
	for i in range(43):
		var x := _random.randi_range(278, 629)
		var y := 205 - roundi((x - 278) * 0.023) + _random.randi_range(-2, 0)
		_pine(x, y, _random.randi_range(5, 14), Color("#625462"), Color("#78636d"))
	_cottage(292, 205, 11)
	_cottage(308, 206, 15)
	_cottage(323, 204, 10)
	_cottage(341, 204, 12)
	_cottage(354, 202, 8)


func _cottage(x: int, y: int, width: int) -> void:
	var middle := x + floori(width * 0.45)
	_shape("#d29683", [x, y - 7, middle, y - 12, x + width, y - 7,
		x + width, y, x, y])
	_shape("#744f5c", [x - 2, y - 7, middle, y - 13, x + width + 2, y - 7,
		x + width - 1, y - 6, middle, y - 10, x, y - 6])
	_image.fill_rect(Rect2i(x + 2, y - 5, 2, 2), Color("#ffdb9c"))
	_image.fill_rect(Rect2i(x + width - 4, y - 4, 2, 4), Color("#875e64"))


func _paint_foreground() -> void:
	_shape("#7c7158", [0, 242, 27, 244, 41, 248, 63, 249, 81, 257, 102, 261,
		121, 259, 143, 263, 156, 271, 174, 273, 194, 282, 215, 287, 251, 300,
		282, 299, 316, 288, 350, 285, 396, 289, 437, 280, 478, 275,
		513, 265, 552, 264, 592, 249, 640, 244, 640, 360, 0, 360])
	_shape("#4a5548", [0, 245, 38, 248, 61, 253, 78, 260, 103, 264, 118, 263,
		140, 266, 155, 275, 174, 277, 193, 286, 212, 291, 249, 304,
		284, 303, 318, 292, 354, 289, 395, 293, 437, 284, 480, 279,
		515, 270, 553, 268, 594, 254, 640, 249, 640, 360, 0, 360])
	_shape("#5e624b", [12, 255, 51, 255, 78, 263, 112, 265, 140, 269, 148, 275,
		138, 276, 173, 281, 184, 290, 170, 297, 149, 296, 124, 315, 105, 321,
		83, 316, 98, 307, 99, 300, 117, 288, 104, 284, 80, 285, 64, 274, 30, 271])
	_shape("#394a45", [0, 276, 33, 280, 57, 292, 61, 306, 80, 313, 110, 321,
		152, 311, 199, 303, 225, 306, 261, 313, 303, 306, 337, 306, 360, 311,
		427, 305, 491, 296, 551, 281, 588, 274, 640, 272, 640, 360, 0, 360])
	_shape("#2a3939", [0, 302, 38, 309, 69, 325, 115, 332, 168, 322, 208, 317,
		256, 324, 313, 324, 368, 325, 391, 320, 449, 319, 497, 310, 532, 302,
		583, 292, 640, 288, 640, 360, 0, 360])
	for i in range(460):
		var x := _random.randi_range(2, 637)
		var y := _random.randi_range(246, 338)
		var ground := _image.get_pixel(x, y)
		if ground.g > ground.r and ground.g > ground.b or ground == GRASS[2]:
			var shade: Color = GRASS[_random.randi_range(0, 2)]
			var color := ground.lerp(shade, 0.52)
			_bar(x - 1, y, _random.randi_range(2, 5), color)
			if y < 315:
				_bar(x, y - 2, 1, color)
				_bar(x + 2, y - 1, 1, color)
	_pine(38, 289, 71, Color("#384845"), Color("#55604b"))
	_pine(56, 272, 43, Color("#46554a"), Color("#666b50"))
	_pine(613, 288, 91, Color("#374846"), Color("#56614e"))
	_pine(8, 321, 136, NEEDLES[0], NEEDLES[1])
	_pine(629, 331, 144, NEEDLES[0], NEEDLES[1])
	_pine(-10, 344, 128, Color("#242e34"), Color("#354241"))
	_pine(653, 341, 103, Color("#242e34"), Color("#354241"))
	_shape("#404843", [123, 291, 129, 289, 144, 290, 149, 293, 146, 295, 126, 295])
	if ResourceLoader.exists(TRAINER_PATH, "Texture2D"):
		var trainer := load(TRAINER_PATH) as Texture2D
		var sprite := trainer.get_image()
		if sprite.is_compressed():
			sprite.decompress()
		sprite.convert(Image.FORMAT_RGBA8)
		var bounds := sprite.get_used_rect()
		_image.blend_rect(sprite, bounds, Vector2i(137 - (bounds.size.x >> 1),
			293 - bounds.size.y))
	for i in range(34):
		var x := _random.randi_range(68, 211)
		var y := _random.randi_range(285, 325)
		if x < 119 or x > 155 or y >= 296:
			var straw := Color("#8a8159")
			_bar(x, y, 1, straw)
			_bar(x, y + 1, 1, Color("#54604b"))
			if i % 3 == 0:
				_bar(x - 1, y, 3, Color("#b39869"))


func _pine(x: int, y: int, height: int, shade: Color, lit: Color) -> void:
	var trunk := maxi(1, roundi(height * 0.045))
	_image.fill_rect(Rect2i(x - (trunk >> 1), y - height + 3, trunk, height - 1), shade)
	for row in range(height - 3):
		var spread := float(row) / float(height)
		var tier := fmod(spread * 4.8, 1.0)
		var width := height * spread * (0.13 + tier * 0.15)
		var left := maxi(1, roundi(width + sin(row * 1.9) * spread * 2.6))
		var right := maxi(0, roundi(width * 0.84 + cos(row * 2.1) * spread * 3.5))
		_bar(x - left, y - height + row, left + right + 1, shade)
		if row % 7 < 3 and left > 2:
			_bar(x - left + 1, y - height + row, maxi(1, left >> 1), lit)


func _shape(hex: String, vertices: Array[int]) -> void:
	var min_y := ART_SIZE.y
	var max_y := 0
	var count := vertices.size() >> 1
	var color := Color(hex)
	for i in range(count):
		min_y = mini(min_y, vertices[2 * i + 1])
		max_y = maxi(max_y, vertices[2 * i + 1])
	for y in range(maxi(0, min_y), mini(ART_SIZE.y, max_y)):
		var edges: Array[int] = []
		for i in range(count):
			var a := i * 2
			var b := ((i + 1) % count) * 2
			var ay := vertices[a + 1]
			var by := vertices[b + 1]
			if mini(ay, by) <= y and y < maxi(ay, by):
				edges.append(roundi(lerpf(vertices[a], vertices[b], float(y - ay) / (by - ay))))
		edges.sort()
		for i in range(0, edges.size(), 2):
			_bar(edges[i], y, edges[i + 1] - edges[i], color)


func _bar(x: int, y: int, width: int, color: Color) -> void:
	if y < 0 or y >= ART_SIZE.y:
		return
	var first := clampi(x, 0, ART_SIZE.x)
	var last := clampi(x + width, 0, ART_SIZE.x)
	if first < last:
		_image.fill_rect(Rect2i(first, y, last - first, 1), color)

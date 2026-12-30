extends RefCounted
## Architectural details in local sprite coordinates. Draw with each building
## so its eaves and fixtures sort together behind the nearest trees.

const INK := Color("303345")
const WOOD := Color("74484a")
const TRIM := Color("bd7851")
const LIGHT := Color("f2c07b")
const CREAM := Color("fff3c9")
const GLASS := Color("5097ac")
const GLAZE := Color("a5e9d8")

static func _box(c: CanvasItem, x: int, y: int, w: int, h: int, color: Color) -> void:
	c.draw_rect(Rect2(x, y, w, h), color)


static func _awning(c: CanvasItem) -> void:
	# A striped canvas, scalloped lower edge and a suspended market sign.
	_box(c, 17, 87, 190, 6, INK)
	for i in 13:
		var x := 21 + 14 * i
		var blue := i % 2 == 0
		_box(c, x, 89, 14, 20, Color("2589b2") if blue else Color("f0cd99"))
		_box(c, x, 90, 14, 12, Color("58c6d5") if blue else CREAM)
		_box(c, x, 91, 14, 2, Color("97e4db") if blue else Color.WHITE)
		_box(c, x, 108, 14, 3, INK)
		_box(c, x + 2, 109, 10, 4, INK)
		_box(c, x + 2, 106, 10, 5, Color("246a97") if blue else LIGHT)
	_box(c, 82, 37, 60, 44, INK)
	_box(c, 85, 39, 54, 39, LIGHT)
	_box(c, 87, 41, 50, 35, Color("294e7a"))
	_box(c, 104, 47, 16, 11, CREAM)
	_box(c, 107, 50, 10, 7, Color("294e7a"))
	_box(c, 98, 55, 28, 5, CREAM)
	_box(c, 100, 60, 24, 10, LIGHT)
	for x in [104, 111, 118]:
		_box(c, x, 61, 2, 6, WOOD)


static func _gable(c: CanvasItem, center: int, bottom: int, radius: int, roof: Color) -> void:
	# Stepped rake boards and a warm four-pane attic light.
	for row in range(0, radius, 4):
		var y := bottom - radius + row
		_box(c, center - row - 7, y, row * 2 + 14, 7, INK)
		_box(c, center - row - 4, y, row * 2 + 8, 5, roof)
		if row >= 8:
			_box(c, center - row + 4, y, row * 2 - 8, 5, TRIM if row % 8 else WOOD)
			_box(c, center - row, y, 4, 5, LIGHT)
			_box(c, center + row - 4, y, 4, 5, LIGHT)
	_box(c, center - 13, bottom - 20, 26, 24, INK)
	for dx in [-10, 1]:
		for dy in [-17, -8]:
			_box(c, center + dx, bottom + dy, 9, 7, CREAM if dy == -17 else LIGHT)
	_box(c, center - radius, bottom + 3, 2 * radius, 4, INK)
	_box(c, center - radius + 2, bottom + 2, 2 * radius - 4, 2, LIGHT)


static func _lab(c: CanvasItem) -> void:
	# Greenhouse skylight with copper mullions and a sprout medallion.
	_box(c, 19, 25, 186, 62, INK)
	_box(c, 21, 27, 182, 57, Color("286364"))
	for i in 8:
		var x := 24 + i * 22
		_box(c, x, 30, 20, 50, GLASS)
		_box(c, x, 30, 20, 21, Color("70bfbd"))
		for j in 5:
			_box(c, x + 16 - j * 4, 32 + j * 4, 4, 8, GLAZE)
		_box(c, x, 53, 20, 3, Color("286364"))
		_box(c, x, 76, 20, 4, Color("396e81"))
	_box(c, 18, 24, 188, 4, LIGHT)
	_box(c, 17, 82, 190, 3, TRIM)
	for i in 3:
		var color: Color = [INK, LIGHT, Color("264f4a")][i]
		_box(c, 87 + 3*i, 32 + 3*i, 50 - 6*i, 36 - 6*i, color)
		_box(c, 94 + 3*i, 25 + 3*i, 36 - 6*i, 50 - 6*i, color)
	_box(c, 110, 48, 4, 14, CREAM)
	for j in 3:
		_box(c, 99 + j * 3, 43 + j * 3, 7, 5, Color("95db68"))
		_box(c, 118 - j * 3, 39 + j * 3, 8, 6, Color("b7ee75"))
	_box(c, 103, 60, 18, 3, CREAM)
	for x in [30, 188]:
		_box(c, x, 103, 6, 47, WOOD)
		_box(c, x, 104, 2, 45, LIGHT)


static func draw(c: CanvasItem, kind: String, origin: Vector2) -> void:
	c.draw_set_transform(origin)
	match kind:
		"home":
			_gable(c, 56, 70, 40, Color("a14843"))
		"mart":
			_awning(c)
		"lab":
			_lab(c)
		"station":
			_gable(c, 84, 78, 80, Color("2d6967"))
			for x in [24, 144]:
				_box(c, x, 88, 7, 44, WOOD)
				_box(c, x + 1, 89, 2, 41, TRIM)
				_box(c, x - 3, 90, 13, 18, INK)
				_box(c, x - 1, 93, 9, 11, LIGHT)
				_box(c, x + 1, 94, 5, 8, CREAM)
	c.draw_set_transform(Vector2.ZERO)

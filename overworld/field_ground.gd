extends Node2D
## Ground chunks retain the terrain draw calls when actors and the camera move.

const Frontier := preload("res://overworld/frontier.gd")
const FieldGrass := preload("res://overworld/field_grass.gd")
const TILE := 32
const CHUNK := 8

var _tiles: Array
var _columns: int
var _water: Array[Sprite2D] = []
var _water_frame := -1
var _overlay_area := Rect2()
var _overlay_frame := -1
var _summit_clear := false


func build(tiles: Array, columns: int, textures: Dictionary, grass: FieldGrass,
		hash_tile: Callable, tallgrass_mask: Callable) -> void:
	_tiles = tiles
	_columns = columns
	z_index = -1
	var images: Dictionary[String, Image] = {}
	for key: String in ["grass", "grass2", "flower", "path", "water0", "water1"]:
		var texture: Texture2D = textures[key]
		var image := texture.get_image()
		image.convert(Image.FORMAT_RGBA8)
		images[key] = image
	var sand: Image = images["path"].duplicate()
	sand.adjust_bcs(1.02, 0.79, 0.58)
	images["sand"] = sand
	var tile_rect := Rect2i(0, 0, TILE, TILE)
	for cy: int in range(0, tiles.size(), CHUNK):
		for cx: int in range(0, columns, CHUNK):
			var shape := Vector2i(mini(CHUNK, columns - cx), mini(CHUNK, tiles.size() - cy)) * TILE
			var ground := Image.create_empty(shape.x, shape.y, false, Image.FORMAT_RGBA8)
			var water: Image
			for y: int in range(cy, mini(cy + CHUNK, tiles.size())):
				for x: int in range(cx, mini(cx + CHUNK, columns)):
					var offset := Vector2i(x - cx, y - cy) * TILE
					var hash_value: int = hash_tile.call(x, y)
					var ch: String = tiles[y][x]
					var base := "grass" if hash_value < 52428 else "grass2"
					match ch:
						"g", "p":
							base = "grass" if hash_value % 5 != 0 else "grass2"
						"w":
							base = "water0"
							if water == null:
								water = Image.create_empty(shape.x, shape.y, false, Image.FORMAT_RGBA8)
							water.blit_rect(images["water1"], tile_rect, offset)
						"d":
							base = "grass2"
						",":
							base = "flower"
						".":
							if int(hash_tile.call(x + 131, y + 197)) < 2622:
								base = "flower"
					ground.blit_rect(images[base], tile_rect, offset)
					if ch == "p":
						ground.blend_rect(images["path"], tile_rect, offset)
					elif ch == "s":
						ground.blend_rect(images["sand"], tile_rect, offset)
					elif ch == "g":
						grass.bake(ground, offset, Vector2i(x, y), tallgrass_mask.call(x, y), hash_value)
			var origin := Vector2(cx, cy) * TILE
			_add_chunk(ground, origin, -2)
			if water:
				_water.append(_add_chunk(water, origin, -1))


func refresh(view: Rect2, tick: int) -> void:
	var frame := int(tick / 600.0) % 2
	if frame != _water_frame:
		_water_frame = frame
		for sprite: Sprite2D in _water:
			sprite.visible = frame == 1
	var overlay_frame := int(tick / 100.0)
	var clear := Frontier.SUMMIT_LEADER in GameState.defeated_trainers
	var camera_moved := not _overlay_area.encloses(view)
	var frontier_visible := _overlay_area.end.y >= Frontier.START_ROW * TILE
	if camera_moved or (frontier_visible and (overlay_frame != _overlay_frame or clear != _summit_clear)):
		if camera_moved:
			_overlay_area = view.grow(96.0)
		_overlay_frame = overlay_frame
		_summit_clear = clear
		queue_redraw()


func _draw() -> void:
	var columns := range(maxi(0, floori(_overlay_area.position.x / TILE)), mini(_columns, ceili(_overlay_area.end.x / TILE)))
	var rows := range(maxi(0, floori(_overlay_area.position.y / TILE)), mini(_tiles.size(), ceili(_overlay_area.end.y / TILE)))
	Frontier.draw_ground(self, _tiles, columns, rows, TILE)

	for step_tile: Vector2i in [Vector2i(8, 8), Vector2i(3, 26), Vector2i(32, 27)]:
		var rect := Rect2(Vector2(step_tile * TILE) + Vector2(6, 12), Vector2(20, 8))
		draw_rect(rect, Color(0.83, 0.83, 0.81))
		draw_rect(rect, Color(0.42, 0.42, 0.46), false, 1.0)

	var foam := Color(1.0, 1.0, 1.0, 0.5)
	for y: int in rows:
		for x: int in columns:
			if _tiles[y][x] != "w":
				continue
			var pos := Vector2(x, y) * TILE
			if _tiles[y - 1][x] != "w":
				draw_rect(Rect2(pos, Vector2(TILE, 3)), foam)
			if _tiles[y + 1][x] != "w":
				draw_rect(Rect2(pos + Vector2(0, TILE - 3), Vector2(TILE, 3)), foam)
			if _tiles[y][x - 1] != "w":
				draw_rect(Rect2(pos, Vector2(3, TILE)), foam)
			if _tiles[y][x + 1] != "w":
				draw_rect(Rect2(pos + Vector2(TILE - 3, 0), Vector2(3, TILE)), foam)


func _add_chunk(image: Image, origin: Vector2, depth: int) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = ImageTexture.create_from_image(image)
	sprite.centered = false
	sprite.position = origin
	sprite.z_index = depth
	add_child(sprite)
	return sprite

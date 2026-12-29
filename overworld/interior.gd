extends Node2D
## Professor's lab interior (entered through the house door at tile (8,7)
## in the overworld). Same free pixel movement as the overworld (analog
## direction, axis-separated collision, identical walk/run speeds); stepping
## on the door mat (bottom centre) exits back to the town doorstep.

const TILE := 32
const COLS := 15
const ROWS := 11
const ORIGIN := Vector2(400, 150)  # room is centred in the 1280x720 viewport
const SPAWN := Vector2i(7, 9)
const DOOR_TILE := Vector2i(7, 10)
const ASSISTANT_TILE := Vector2i(9, 4)
const WALK_SPEED := 100.0  # mirrors overworld free movement
const RUN_SPEED := 175.0

var tex: Dictionary = {}
var player_tile := SPAWN
var player_pos := Vector2.ZERO
var facing_dir := Vector2i(0, -1)
var moving := false
var walk_frame := 0
var anim_acc := 0.0
var prev_interact := false
var dialogue_open := false
var dialogue_lines: Array = []
var dialogue_index := 0
var dialogue_panel: PanelContainer
var dialogue_label: Label
var exiting := false

const BLOCKED_RECTS := [Rect2i(2, 2, 4, 1), Rect2i(11, 1, 3, 1), Rect2i(11, 5, 2, 1)]
const INTERACTABLES := {
	Vector2i(5, 2): ["PC: No signal yet. (Storage comes later.)"],
	Vector2i(3, 2): ["Research notes: mostly about tall grass. Again."],
	Vector2i(12, 1): ["Books on Pokémon ecology. One is upside down."],
	Vector2i(1, 3): ["A potted plant. It thrives on neglect."],
}


func _ready() -> void:
	for name in ["wood_floor", "player_down_0", "player_down_1", "player_up_0", "player_up_1",
			"player_side_0", "player_side_1", "player_left_0", "player_left_1",
			"npc_down_0", "npc_down_1"]:
		tex[name] = load("res://assets/overworld/%s.png" % name)
	player_pos = _tile_to_feet(player_tile)
	_build_dialogue_ui()
	print("[interior] lab interior, spawn=%s" % str(player_tile))
	if OS.get_cmdline_user_args().has("--interior-test"):
		call_deferred("_interior_test")


func _tile_to_feet(t: Vector2i) -> Vector2:
	return ORIGIN + Vector2(t.x * TILE + TILE * 0.5, t.y * TILE + 30.0)


func _is_walkable(t: Vector2i) -> bool:
	if t.x < 0 or t.y < 0 or t.x >= COLS or t.y >= ROWS:
		return false
	if t == ASSISTANT_TILE or t == Vector2i(1, 3):
		return false
	for r in BLOCKED_RECTS:
		if r.has_point(t):
			return false
	if t.x == 0 or t.x == COLS - 1 or t.y == 0:
		return false
	if t.y == ROWS - 1 and t.x != DOOR_TILE.x:
		return false
	return true


func _build_dialogue_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	dialogue_panel = PanelContainer.new()
	dialogue_panel.position = Vector2(16, 562)
	dialogue_panel.size = Vector2(1248, 144)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.98, 0.97, 0.94, 0.97)
	s.border_color = Color(0.10, 0.09, 0.14)
	s.set_border_width_all(4)
	s.set_corner_radius_all(10)
	s.set_content_margin_all(12)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 6
	s.shadow_offset = Vector2(3, 3)
	dialogue_panel.add_theme_stylebox_override("panel", s)
	dialogue_panel.visible = false
	layer.add_child(dialogue_panel)
	dialogue_label = Label.new()
	dialogue_label.add_theme_font_size_override("font_size", 24)
	dialogue_label.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dialogue_panel.add_child(dialogue_label)


func _show_dialogue(lines: Array) -> void:
	dialogue_lines = lines
	dialogue_index = 0
	dialogue_open = true
	dialogue_panel.visible = true
	dialogue_label.text = String(lines[0])
	print("[interior] dialogue: %s" % String(lines[0]))


func _advance_dialogue() -> void:
	dialogue_index += 1
	if dialogue_index >= dialogue_lines.size():
		dialogue_open = false
		dialogue_panel.visible = false
	else:
		dialogue_label.text = String(dialogue_lines[dialogue_index])


func _interact_pressed() -> bool:
	var now := Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_SPACE) \
		or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_Z)
	var pressed := now and not prev_interact
	prev_interact = now
	return pressed


func _physics_process(delta: float) -> void:
	if exiting:
		return
	if dialogue_open:
		if _interact_pressed():
			_advance_dialogue()
		return
	var interact_now := _interact_pressed()
	if interact_now:
		_interact()
		return

	# Free pixel movement: analog direction (diagonals allowed),
	# axis-separated collision so you slide along walls/objects.
	var wish := Vector2.ZERO
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		wish.y += 1.0
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		wish.y -= 1.0
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		wish.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		wish.x += 1.0
	moving = false
	if wish.length() > 0.0:
		_free_step(wish.normalized(), delta)


func _free_step(wish: Vector2, delta: float) -> void:
	if absf(wish.x) > absf(wish.y):
		facing_dir = Vector2i(1 if wish.x > 0.0 else -1, 0)
	elif absf(wish.y) > 0.001:
		facing_dir = Vector2i(0, 1 if wish.y > 0.0 else -1)
	var speed := RUN_SPEED if Input.is_key_pressed(KEY_SHIFT) else WALK_SPEED
	var step := wish * speed * delta
	var before := player_pos
	var try_x := player_pos + Vector2(step.x, 0.0)
	if not _collides(try_x):
		player_pos.x = try_x.x
	var try_y := player_pos + Vector2(0.0, step.y)
	if not _collides(try_y):
		player_pos.y = try_y.y
	if (player_pos - before).length() > 0.01:
		moving = true
	player_tile = _tile_of_pos(player_pos)
	if player_tile == DOOR_TILE and not exiting:
		exiting = true
		print("[interior] exiting to town")
		_exit_after_delay()


func _exit_after_delay() -> void:
	await get_tree().create_timer(0.25).timeout
	get_tree().change_scene_to_file("res://overworld/overworld.tscn")


func _tile_of_pos(pos: Vector2) -> Vector2i:
	var tx := clampi(int(floor((pos.x - ORIGIN.x) / TILE)), 0, COLS - 1)
	var ty := clampi(int(floor((pos.y - ORIGIN.y - 6.0) / TILE)), 0, ROWS - 1)
	return Vector2i(tx, ty)


func _feet_rect(pos: Vector2) -> Rect2:
	return Rect2(pos.x - 9, pos.y - 10, 18, 10)


func _collides(pos: Vector2) -> bool:
	var r := _feet_rect(pos)
	if r.position.x < ORIGIN.x or r.position.y < ORIGIN.y \
			or r.position.x + r.size.x > ORIGIN.x + COLS * TILE \
			or r.position.y + r.size.y > ORIGIN.y + ROWS * TILE:
		return true
	var x0 := clampi(int(floor((r.position.x - ORIGIN.x) / TILE)), 0, COLS - 1)
	var x1 := clampi(int(floor((r.position.x + r.size.x - 0.01 - ORIGIN.x) / TILE)), 0, COLS - 1)
	var y0 := clampi(int(floor((r.position.y - ORIGIN.y) / TILE)), 0, ROWS - 1)
	var y1 := clampi(int(floor((r.position.y + r.size.y - 0.01 - ORIGIN.y) / TILE)), 0, ROWS - 1)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			if not _is_walkable(Vector2i(tx, ty)):
				return true
	return false


func _interact() -> void:
	var target := player_tile + facing_dir
	if target == ASSISTANT_TILE:
		_show_dialogue([
			"Professor's out front most mornings.",
			"Mind the tall grass east of town — for research. Obviously.",
		])
	elif INTERACTABLES.has(target):
		_show_dialogue(INTERACTABLES[target])


func _process(delta: float) -> void:
	queue_redraw()
	if moving:
		anim_acc += delta
		if anim_acc >= 0.09:
			anim_acc = 0.0
			walk_frame = 1 - walk_frame


func _draw() -> void:
	# floor
	for y in range(ROWS):
		for x in range(COLS):
			draw_texture_rect(tex["wood_floor"], Rect2(ORIGIN.x + x * TILE, ORIGIN.y + y * TILE, TILE, TILE), false)
	# rug (centre)
	var rug := Rect2(ORIGIN.x + 5 * TILE, ORIGIN.y + 5 * TILE, 5 * TILE, 3 * TILE)
	draw_rect(rug, Color(0.62, 0.24, 0.24))
	draw_rect(rug.grow(-4), Color(0.72, 0.32, 0.28))
	draw_rect(rug.grow(-10), Color(0.62, 0.24, 0.24))
	# walls: top + sides cream with trim; bottom wall with door gap
	var wall := Color(0.94, 0.89, 0.76)
	var trim := Color(0.55, 0.42, 0.28)
	draw_rect(Rect2(ORIGIN.x, ORIGIN.y, COLS * TILE, TILE), wall)
	draw_rect(Rect2(ORIGIN.x, ORIGIN.y + TILE - 5, COLS * TILE, 5), trim)
	draw_rect(Rect2(ORIGIN.x, ORIGIN.y, TILE, ROWS * TILE), wall)
	draw_rect(Rect2(ORIGIN.x + TILE - 5, ORIGIN.y, 5, ROWS * TILE), trim)
	draw_rect(Rect2(ORIGIN.x + (COLS - 1) * TILE, ORIGIN.y, TILE, ROWS * TILE), wall)
	draw_rect(Rect2(ORIGIN.x + (COLS - 1) * TILE, ORIGIN.y, 5, ROWS * TILE), trim)
	var bottom_y := ORIGIN.y + (ROWS - 1) * TILE
	draw_rect(Rect2(ORIGIN.x, bottom_y, DOOR_TILE.x * TILE, TILE), wall)
	draw_rect(Rect2(ORIGIN.x + (DOOR_TILE.x + 1) * TILE, bottom_y, (COLS - DOOR_TILE.x - 1) * TILE, TILE), wall)
	# door (open, in the gap) + mat
	var door_rect := Rect2(ORIGIN.x + DOOR_TILE.x * TILE, bottom_y, TILE, TILE)
	draw_rect(door_rect, Color(0.53, 0.36, 0.22))
	draw_rect(door_rect.grow(-4), Color(0.62, 0.44, 0.28))
	draw_rect(Rect2(ORIGIN.x + DOOR_TILE.x * TILE + 4, ORIGIN.y + SPAWN.y * TILE + 22, 24, 8), Color(0.45, 0.30, 0.20))

	var drawables: Array = []
	# desk with PC + papers (tiles 2..5,2)
	drawables.append({"y": ORIGIN.y + 3 * TILE, "kind": "desk"})
	# bookshelf (tiles 11..13,1)
	drawables.append({"y": ORIGIN.y + 2 * TILE, "kind": "shelf"})
	# plant (1,3)
	drawables.append({"y": ORIGIN.y + 4 * TILE, "kind": "plant"})
	# sofa (11..12,5)
	drawables.append({"y": ORIGIN.y + 6 * TILE, "kind": "sofa"})
	# assistant NPC
	var npc_feet := _tile_to_feet(ASSISTANT_TILE)
	var npc_frame := int(Time.get_ticks_msec() / 700) % 2
	drawables.append({"y": npc_feet.y, "tex": tex["npc_down_%d" % npc_frame],
		"rect": Rect2(npc_feet.x - 16, npc_feet.y - 48, 32, 48)})
	# player
	var facing_name := "down"
	if facing_dir == Vector2i(0, -1):
		facing_name = "up"
	elif facing_dir == Vector2i(1, 0):
		facing_name = "side"
	elif facing_dir == Vector2i(-1, 0):
		facing_name = "left"
	drawables.append({"y": player_pos.y, "tex": tex["player_%s_%d" % [facing_name, walk_frame if moving else 0]],
		"rect": Rect2(player_pos.x - 16, player_pos.y - 48, 32, 48)})

	drawables.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["y"]) < float(b["y"]))
	for d in drawables:
		match String(d.get("kind", "")):
			"desk":
				_draw_desk()
			"shelf":
				_draw_shelf()
			"plant":
				_draw_plant()
			"sofa":
				_draw_sofa()
			_:
				draw_texture_rect(d["tex"], d["rect"], false)


func _draw_desk() -> void:
	var base := ORIGIN + Vector2(2 * TILE, 2 * TILE)
	draw_rect(Rect2(base.x, base.y + 6, 4 * TILE, 30), Color(0.59, 0.41, 0.26))  # front face
	draw_rect(Rect2(base.x - 2, base.y, 4 * TILE + 4, 10), Color(0.70, 0.52, 0.34))  # top
	draw_rect(Rect2(base.x + 36, base.y - 8, 26, 18), Color(0.20, 0.20, 0.24))  # PC monitor
	draw_rect(Rect2(base.x + 39, base.y - 5, 20, 12), Color(0.55, 0.80, 0.95))  # screen
	draw_rect(Rect2(base.x + 44, base.y + 10, 18, 6), Color(0.85, 0.85, 0.88))  # keyboard
	draw_rect(Rect2(base.x + 8, base.y + 2, 18, 12), Color(0.95, 0.94, 0.90))  # papers
	draw_rect(Rect2(base.x + 12, base.y + 4, 12, 2), Color(0.55, 0.55, 0.60))
	draw_rect(Rect2(base.x + 12, base.y + 8, 10, 2), Color(0.55, 0.55, 0.60))


func _draw_shelf() -> void:
	var base := ORIGIN + Vector2(11 * TILE, 1 * TILE)
	draw_rect(Rect2(base.x, base.y, 3 * TILE, TILE + 14), Color(0.45, 0.32, 0.20))
	var cols := [Color(0.85, 0.35, 0.30), Color(0.30, 0.55, 0.85), Color(0.35, 0.70, 0.40),
		Color(0.90, 0.75, 0.35), Color(0.65, 0.45, 0.80), Color(0.90, 0.60, 0.30)]
	var idx := 0
	for shelf_row in range(2):
		var sy := base.y + 4 + shelf_row * 20
		draw_rect(Rect2(base.x + 4, sy + 15, 3 * TILE - 8, 3), Color(0.35, 0.24, 0.15))
		for i in range(11):
			var bx := base.x + 6 + i * 8
			var bh := 13 + (i * 7 + shelf_row * 3) % 4
			draw_rect(Rect2(bx, sy + 15 - bh, 6, bh), cols[idx % cols.size()])
			idx += 1


func _draw_plant() -> void:
	var base := ORIGIN + Vector2(1 * TILE, 3 * TILE)
	draw_colored_polygon(PackedVector2Array([
		base + Vector2(6, 18), base + Vector2(26, 18), base + Vector2(22, 31), base + Vector2(10, 31)]),
		Color(0.78, 0.42, 0.24))
	draw_circle(base + Vector2(16, 12), 11, Color(0.30, 0.55, 0.30))
	draw_circle(base + Vector2(10, 8), 7, Color(0.38, 0.66, 0.38))
	draw_circle(base + Vector2(22, 8), 7, Color(0.34, 0.60, 0.34))


func _draw_sofa() -> void:
	var base := ORIGIN + Vector2(11 * TILE, 5 * TILE)
	draw_rect(Rect2(base.x, base.y + 8, 2 * TILE, 24), Color(0.55, 0.30, 0.28))
	draw_rect(Rect2(base.x, base.y + 2, 2 * TILE, 12), Color(0.63, 0.36, 0.32))
	draw_rect(Rect2(base.x + 2, base.y + 12, 28, 16), Color(0.63, 0.36, 0.32))
	draw_rect(Rect2(base.x + 34, base.y + 12, 28, 16), Color(0.63, 0.36, 0.32))
	draw_rect(Rect2(base.x - 4, base.y + 8, 8, 24), Color(0.48, 0.26, 0.24))
	draw_rect(Rect2(base.x + 2 * TILE - 4, base.y + 8, 8, 24), Color(0.48, 0.26, 0.24))


func _interior_test() -> void:
	await get_tree().create_timer(0.3).timeout
	var ok := true
	# Drive the real free-movement step: up 3 tiles, left 2 tiles.
	for d in [Vector2(0, -1), Vector2(0, -1), Vector2(0, -1), Vector2(-1, 0), Vector2(-1, 0)]:
		var start: Vector2i = player_tile
		var steps := 0
		while player_tile == start and steps < 600:
			_free_step(d, 1.0 / 60.0)
			steps += 1
		if player_tile == start:
			ok = false
	if player_tile != Vector2i(5, 6):
		ok = false
		print("[interior] INTERIORTEST FAIL tile=%s expected (5,6)" % str(player_tile))
	print("[interior] INTERIORTEST %s (final tile=%s)" % ["PASS" if ok else "FAIL", str(player_tile)])
	get_tree().quit()

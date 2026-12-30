extends Node2D
## Professor's lab and Aurea Gym (entered through the house door at tile (8,7)
## in the overworld). Same free pixel movement as the overworld (analog
## direction, axis-separated collision, identical walk/run speeds); stepping
## on the door mat (bottom centre) exits back to the town doorstep.

const TILE := 32
const COLS := 15
const ROWS := 11
const ORIGIN := Vector2(400, 150)  # room is centred in the 1280x720 viewport
const SPAWN := Vector2i(7, 9)
const DOOR_TILE := Vector2i(7, 10)
const FERN_TILE := Vector2i(9, 4)
const LAB_DOORSTEP := Vector2i(8, 8)
const FERN_NAME := "Leader Fern"
const GYM_TEAM := [
	{"name": "Zigzagoon", "species": "Zigzagoon", "ability": "Pickup", "moves": ["Tackle", "Tail Whip"], "nature": "Serious", "evs": {}, "level": 8},
	{"name": "Seedot", "species": "Seedot", "ability": "Early Bird", "moves": ["Tackle", "Absorb"], "nature": "Serious", "evs": {}, "level": 9},
]
const WALK_SPEED := 100.0  # mirrors overworld free movement
const RUN_SPEED := 175.0
const GYM_GREEN := Color(0.16, 0.32, 0.24)
const GYM_GOLD := Color(0.89, 0.73, 0.39)
const GYM_PARCHMENT := Color(1.0, 0.96, 0.84)
const BLOCKED_RECTS := [Rect2i(2, 2, 4, 1), Rect2i(11, 1, 3, 1), Rect2i(11, 5, 2, 1)]
const INTERACTABLES := {
	Vector2i(2, 2): ["Research notes: mostly about tall grass. Again."],
	Vector2i(12, 1): ["Books on Pokémon ecology. One is upside down."],
	Vector2i(1, 3): ["A potted plant. It thrives on neglect."],
}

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
var dialogue_actions: HBoxContainer
var challenge_button: Button
var dialogue_finished := Callable()
var exiting := false
var terminal_open := false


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
	if t == FERN_TILE or t == Vector2i(1, 3):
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
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	dialogue_panel.add_child(content)
	dialogue_label = Label.new()
	dialogue_label.add_theme_font_size_override("font_size", 24)
	dialogue_label.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dialogue_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(dialogue_label)
	dialogue_actions = HBoxContainer.new()
	dialogue_actions.alignment = BoxContainer.ALIGNMENT_END
	dialogue_actions.add_theme_constant_override("separation", 12)
	content.add_child(dialogue_actions)
	challenge_button = _add_dialogue_action("Challenge", _start_gym_battle)
	_add_dialogue_action("Not now", _close_challenge)
	dialogue_actions.hide()


func _add_dialogue_action(caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(178, 44)
	button.add_theme_font_size_override("font_size", 21)
	var fill := StyleBoxFlat.new()
	fill.bg_color = GYM_GREEN
	fill.set_corner_radius_all(6)
	button.add_theme_stylebox_override("normal", fill)
	var hover := fill.duplicate() as StyleBoxFlat
	hover.bg_color = GYM_GREEN.lightened(0.15)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	var focus := fill.duplicate() as StyleBoxFlat
	focus.draw_center = false
	focus.border_color = GYM_GOLD
	focus.set_border_width_all(3)
	button.add_theme_stylebox_override("focus", focus)
	button.pressed.connect(action)
	dialogue_actions.add_child(button)
	return button


func _show_dialogue(lines: Array, on_finished := Callable()) -> void:
	dialogue_lines = lines
	dialogue_finished = on_finished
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
		var on_finished := dialogue_finished
		dialogue_finished = Callable()
		if on_finished.is_valid():
			on_finished.call()
	else:
		dialogue_label.text = String(dialogue_lines[dialogue_index])


func _interact_pressed() -> bool:
	var now := Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_SPACE) \
		or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_Z)
	var pressed := now and not prev_interact
	prev_interact = now
	return pressed


func _physics_process(delta: float) -> void:
	if exiting or terminal_open:
		return
	if dialogue_actions.visible:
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


func _unhandled_key_input(event: InputEvent) -> void:
	if not dialogue_actions.visible or not event.is_pressed() or event.is_echo():
		return
	var key := event as InputEventKey
	var viewport := get_viewport()
	match key.keycode:
		KEY_ESCAPE:
			viewport.set_input_as_handled()
			_close_challenge()
		KEY_E, KEY_Z:
			viewport.set_input_as_handled()
			var selected := viewport.gui_get_focus_owner() as Button
			if selected and selected.get_parent() == dialogue_actions:
				selected.pressed.emit()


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
	GameState.return_tile = LAB_DOORSTEP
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
	if target in [Vector2i(3, 2), Vector2i(4, 2), Vector2i(5, 2)]:
		_open_terminal()
	elif target == FERN_TILE:
		_talk_to_fern()
	elif INTERACTABLES.has(target):
		_show_dialogue(INTERACTABLES[target])


func _open_terminal() -> void:
	terminal_open = true
	var party := GameState.party.duplicate(true)
	var storage := GameState.storage.duplicate(true)
	var potions := GameState.potions
	var panel := preload("res://overworld/party_panel.gd").new()
	add_child(panel)
	panel.tree_exited.connect(func() -> void:
		terminal_open = false
		if party != GameState.party or storage != GameState.storage or potions != GameState.potions:
			GameState.return_tile = LAB_DOORSTEP
			GameState.autosave()
	)


func _gym_open() -> bool:
	return GameState.quest_stage == 3 and GameState.defeated_trainers.has("lia_route1")


func _talk_to_fern() -> void:
	if GameState.quest_stage != 3:
		_show_dialogue(["I'm Fern, the lab assistant and Aurea's Gym Leader. Finish Professor Hawthorne's catching assignment to get started."])
		return
	if not _gym_open():
		_show_dialogue(["The Gym challenge opens when you beat Picnicker Lia. Look for her on Route 1, south of town."])
		return
	if not GameState.has_usable_party():
		_show_dialogue(["Bring a Pokémon that can battle. You can rest at home or use the lab PC to change your party."])
		return
	if not GameState.dynamax_unlocked:
		GameState.dynamax_unlocked = true
		GameState.return_tile = LAB_DOORSTEP
		GameState.autosave()
		_show_dialogue([
			"You earned a shot at the Grove Badge. Take this Dynamax Band for the challenge!",
			"Use the Dynamax toggle in battle to power up one Pokémon for up to three turns. You get one use per battle.",
		], _offer_challenge)
		return
	_offer_challenge()


func _offer_challenge() -> void:
	dialogue_open = true
	dialogue_label.text = (
		"Leader Fern: You earned the Grove Badge. Ready for a rematch for ₽300?"
		if GameState.has_first_badge else
		"Leader Fern: Battle my two Pokémon for the Grove Badge and ₽900?"
	)
	dialogue_actions.show()
	dialogue_panel.show()
	challenge_button.grab_focus()


func _close_challenge() -> void:
	dialogue_open = false
	dialogue_actions.hide()
	dialogue_panel.hide()
	_interact_pressed()


func _start_gym_battle() -> void:
	_close_challenge()
	if not _gym_open() or not GameState.has_usable_party():
		_talk_to_fern()
		return
	GameState.return_tile = LAB_DOORSTEP
	GameState.pending_trainer = {
		"id": "aurea_gym",
		"name": FERN_NAME,
		"team": GYM_TEAM.duplicate(true),
		"reward": 300 if GameState.has_first_badge else 900,
		"gym": true,
	}
	exiting = true
	get_tree().change_scene_to_file("res://battle/battle.tscn")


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
	_draw_gym_mat()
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
	_draw_gym_sign()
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
	var npc_feet := _tile_to_feet(FERN_TILE)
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


func _draw_gym_mat() -> void:
	var mat := Rect2(ORIGIN + Vector2(5, 5) * TILE, Vector2(5, 3) * TILE)
	draw_rect(mat, GYM_GREEN.darkened(0.3))
	draw_rect(mat.grow(-3), GYM_GREEN)
	draw_rect(mat.grow(-7), GYM_GOLD, false, 1.0)
	var center := mat.get_center()
	var court_line := GYM_GOLD.darkened(0.32)
	draw_line(Vector2(mat.position.x + 7, center.y), Vector2(center.x - 17, center.y), court_line)
	draw_line(Vector2(center.x + 17, center.y), Vector2(mat.end.x - 7, center.y), court_line)
	draw_circle(center, 16.0, court_line, false, 1.0, true)
	_draw_grove_emblem(center, 1.0)


func _draw_gym_sign() -> void:
	var sign := Rect2(ORIGIN + Vector2(116, 3), Vector2(248, 22))
	draw_rect(sign, GYM_GREEN.darkened(0.3))
	draw_rect(sign.grow(-1), GYM_GREEN)
	draw_rect(sign.grow(-2), GYM_GOLD, false, 1.0)
	_draw_grove_emblem(sign.position + Vector2(14, 10), 0.65)
	var font := ThemeDB.fallback_font
	draw_string(font, sign.position + Vector2(26, 15), "AUREA GYM", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, GYM_PARCHMENT)
	var status := "Challenge available" if _gym_open() else "Challenge locked"
	if GameState.has_first_badge:
		status = "Grove Badge earned"
	draw_string(font, sign.position + Vector2(111, 15), status, HORIZONTAL_ALIGNMENT_RIGHT, 127, 11, GYM_GOLD)


func _draw_grove_emblem(center: Vector2, emblem_scale: float) -> void:
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(-8, 3) * emblem_scale,
		center + Vector2(-4, -5) * emblem_scale,
		center + Vector2(9, -8) * emblem_scale,
		center + Vector2(6, 4) * emblem_scale,
		center + Vector2(-2, 7) * emblem_scale,
	]), GYM_GOLD)
	draw_line(center + Vector2(-9, 10) * emblem_scale, center + Vector2(4, -3) * emblem_scale, GYM_GREEN.darkened(0.3), 1.2)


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

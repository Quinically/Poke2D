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
const MenuNav := preload("res://state/menu_navigation.gd")
const WalkingPose := preload("res://overworld/walking_pose.gd")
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
var _walk_phase := 0.0
var _running := false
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
var wait_for_movement_release := false


func _ready() -> void:
	tex["wood_floor"] = preload("res://assets/overworld/wood_floor.png")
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
	MenuNav.style_button(button, GYM_GOLD)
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
		or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER) or Input.is_key_pressed(KEY_Z)
	var pressed := now and not prev_interact
	prev_interact = now
	return pressed


func _physics_process(delta: float) -> void:
	moving = false
	var interact_now := _interact_pressed()
	if exiting or terminal_open:
		return
	if dialogue_actions.visible:
		return
	if dialogue_open:
		if interact_now:
			_advance_dialogue()
		return
	if interact_now:
		_interact()
		return
	if wait_for_movement_release:
		wait_for_movement_release = MenuNav.movement_pressed()
		if wait_for_movement_release:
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
	if wish.length_squared() > 0.0:
		_free_step(wish.normalized(), delta)


func _input(event: InputEvent) -> void:
	if not terminal_open and MenuNav.handle_key(event, dialogue_actions, _close_challenge):
		_interact_pressed()


func _free_step(wish: Vector2, delta: float) -> void:
	if absf(wish.x) > absf(wish.y):
		facing_dir = Vector2i(1 if wish.x > 0.0 else -1, 0)
	elif absf(wish.y) > 0.001:
		facing_dir = Vector2i(0, 1 if wish.y > 0.0 else -1)
	_running = Input.is_key_pressed(KEY_SHIFT)
	var speed := RUN_SPEED if _running else WALK_SPEED
	var step := wish * speed * delta
	var before := player_pos
	var try_x := player_pos + Vector2(step.x, 0.0)
	if not _collides(try_x):
		player_pos.x = try_x.x
	var try_y := player_pos + Vector2(0.0, step.y)
	if not _collides(try_y):
		player_pos.y = try_y.y
	var distance := player_pos.distance_to(before)
	if distance > 0.01:
		moving = true
		_walk_phase = fposmod(_walk_phase + distance / (54.0 if _running else 48.0), 1.0)
	player_tile = _tile_of_pos(player_pos)
	if player_tile == DOOR_TILE and not exiting:
		exiting = true
		print("[interior] exiting to town")
		_exit_after_delay()


func _exit_after_delay() -> void:
	await get_tree().create_timer(0.25).timeout
	# Timers fire after scene changes have been flushed for the current frame.
	await get_tree().process_frame
	GameState.return_tile = LAB_DOORSTEP
	var result := get_tree().change_scene_to_file("res://overworld/overworld.tscn")
	if result != OK:
		exiting = false
		push_error("Could not return to Aurea: %s" % error_string(result))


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
		_interact_pressed()
		wait_for_movement_release = MenuNav.movement_pressed()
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
	MenuNav.focus_first(dialogue_actions, challenge_button)


func _close_challenge() -> void:
	dialogue_open = false
	dialogue_actions.hide()
	dialogue_panel.hide()
	_interact_pressed()
	wait_for_movement_release = MenuNav.movement_pressed()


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


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	# Surround: deep green-grey backdrop so the room reads as a lit stage.
	var view := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, view), Color("243631"))
	draw_rect(Rect2(0, view.y - 90, view.x, 90), Color("1e2d2b"))
	draw_rect(Rect2(ORIGIN + Vector2(12, 14), Vector2(COLS * TILE, ROWS * TILE)), Color(0, 0, 0, 0.38))
	# floor: supplied wood tiles, then hand-laid plank detail over them
	for y in range(ROWS):
		for x in range(COLS):
			draw_texture_rect(tex["wood_floor"], Rect2(ORIGIN.x + x * TILE, ORIGIN.y + y * TILE, TILE, TILE), false)
	_draw_floor_detail()
	_draw_gym_mat()
	_draw_sunlight()
	# clip sunlight to the room (backdrop redrawn outside its bounds)
	var backdrop := Color("243631")
	draw_rect(Rect2(0, 0, ORIGIN.x, view.y), backdrop)
	draw_rect(Rect2(ORIGIN.x + COLS * TILE, 0, view.x, view.y), backdrop)
	draw_rect(Rect2(0, 0, view.x, ORIGIN.y), backdrop)
	draw_rect(Rect2(0, ORIGIN.y + ROWS * TILE, view.x, view.y), backdrop)
	# walls: cream plaster + deep teal timber; bottom wall has the door gap
	_draw_walls()
	_draw_gym_sign()
	_draw_door()
	_draw_wall_decor()

	var drawables: Array = []
	# workbench with PC (tiles 2..5,2)
	drawables.append({"y": ORIGIN.y + 3 * TILE, "kind": "desk"})
	# bookcase (tiles 11..13,1)
	drawables.append({"y": ORIGIN.y + 2 * TILE, "kind": "shelf"})
	# large potted plant (1,3)
	drawables.append({"y": ORIGIN.y + 4 * TILE, "kind": "plant"})
	# sofa (11..12,5)
	drawables.append({"y": ORIGIN.y + 6 * TILE, "kind": "sofa"})
	var npc_feet := _tile_to_feet(FERN_TILE)
	var fern_frame := int(Time.get_ticks_msec() / 700) % 2
	drawables.append({"y": npc_feet.y, "kind": "fern", "pos": npc_feet, "frame": fern_frame})
	var player_pose := WalkingPose.texture(facing_dir, _walk_phase, moving, _running)
	drawables.append({"y": player_pos.y, "tex": player_pose,
		"rect": WalkingPose.rect(player_pos, player_pose)})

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
			"fern":
				_draw_fern(d["pos"], int(d["frame"]))
			_:
				draw_texture_rect(d["tex"], d["rect"], false)
	_draw_lighting()


# ---------------------------------------------------------------- drawing helpers
func _pixel_polygon(points: PackedVector2Array, color: Color, grid: int = 1) -> void:
	var top := points[0].y
	var bottom := top
	for point in points:
		top = minf(top, point.y)
		bottom = maxf(bottom, point.y)
	var crossings: Array[float] = []
	for y in range(floori(top / grid) * grid, ceili(bottom), grid):
		crossings.clear()
		var mid := y + grid * 0.5
		var previous := points[points.size() - 1]
		for point in points:
			if (point.y > mid) != (previous.y > mid):
				crossings.append(lerpf(previous.x, point.x, (mid - previous.y) / (point.y - previous.y)))
			previous = point
		crossings.sort()
		for i in range(0, crossings.size() - 1, 2):
			var left := snappedf(crossings[i], grid)
			var right := snappedf(crossings[i + 1], grid)
			if right > left:
				draw_rect(Rect2(left, y, right - left, grid), color)


func _pixel_line(start: Vector2, finish: Vector2, color: Color, width: float) -> void:
	var delta := (finish - start).abs()
	var thickness := maxf(1.0, roundf(width))
	if delta.x == 0.0 or delta.y == 0.0:
		var from := start.min(finish).round() - Vector2.ONE * floorf(thickness * 0.5)
		draw_rect(Rect2(from, delta.round() + Vector2.ONE * thickness), color)
		return
	var direction := (finish - start).normalized()
	var normal := Vector2(-direction.y, direction.x) * maxf(0.65, thickness * 0.5)
	var cap := direction * 0.5
	_pixel_polygon(PackedVector2Array([start - cap + normal, finish + cap + normal,
		finish + cap - normal, start - cap - normal]), color)


func _pixel_polyline(points: PackedVector2Array, color: Color, width: float) -> void:
	for i in range(1, points.size()):
		_pixel_line(points[i - 1], points[i], color, width)


func _ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var grid := 2 if minf(radii.x, radii.y) >= 7.0 else 1
	for y in range(floori((center.y - radii.y) / grid) * grid, ceili(center.y + radii.y), grid):
		var dy := (y + grid * 0.5 - center.y) / radii.y
		var width := radii.x * sqrt(maxf(0.0, 1.0 - dy * dy))
		var left := snappedf(center.x - width, grid)
		var right := snappedf(center.x + width, grid)
		if right > left:
			draw_rect(Rect2(left, y, right - left, grid), col)


func _leaf(center: Vector2, length: float, width: float, angle_deg: float, col: Color) -> void:
	var ang := deg_to_rad(angle_deg)
	var dir := Vector2(cos(ang), sin(ang))
	var perp := Vector2(-dir.y, dir.x)
	var pts := PackedVector2Array()
	for i in range(7):
		var t := float(i) / 6.0
		pts.append(center + dir * ((t - 0.5) * length) + perp * (sin(t * PI) * width * 0.5))
	for i in range(5, 0, -1):
		var t := float(i) / 6.0
		pts.append(center + dir * ((t - 0.5) * length) - perp * (sin(t * PI) * width * 0.5))
	_pixel_polygon(pts, col)
	_pixel_line(center - dir * length * 0.36, center + dir * length * 0.36, col.darkened(0.35), 1.0)


func _soft_shadow(center: Vector2, radii: Vector2) -> void:
	_ellipse(center, radii, Color(0.05, 0.05, 0.04, 0.20))
	_ellipse(center - Vector2(0, 1), radii * 0.78, Color(0.05, 0.05, 0.04, 0.16))


func _draw_floor_detail() -> void:
	var seam := Color(0.30, 0.20, 0.12, 0.35)
	var grain := Color(0.35, 0.23, 0.13, 0.16)
	for y in range(ROWS):
		for x in range(COLS):
			var t := ORIGIN + Vector2(x * TILE, y * TILE)
			var v := (x * 37 + y * 91) % 5
			if v == 0:
				draw_rect(Rect2(t, Vector2(TILE, TILE)), Color(1.0, 0.88, 0.66, 0.05))
			elif v == 3:
				draw_rect(Rect2(t, Vector2(TILE, TILE)), Color(0.25, 0.16, 0.09, 0.05))
			# grain strokes, deterministic per tile
			var g1 := float((x * 53 + y * 29) % 18) + 4.0
			var g2 := float((x * 17 + y * 71) % 16) + 6.0
			_pixel_line(t + Vector2(g1, 9), t + Vector2(g1 + 11, 9), grain, 1.0)
			_pixel_line(t + Vector2(g2, 21), t + Vector2(g2 + 8, 21), grain, 1.0)
			if (x * 7 + y * 13) % 11 == 0:
				var kp := t + Vector2(8.0 + float((x * 31 + y * 7) % 16), 14.0)
				_ellipse(kp, Vector2(3.2, 2.0), Color(0.38, 0.25, 0.14, 0.35))
				_ellipse(kp, Vector2(1.4, 0.9), Color(0.28, 0.18, 0.10, 0.4))
	for y in range(ROWS + 1):
		_pixel_line(ORIGIN + Vector2(0, y * TILE), ORIGIN + Vector2(COLS * TILE, y * TILE), seam, 1.0)
	for y in range(ROWS):
		var off := (y % 2) * TILE
		for k in range(4):
			var jx := ORIGIN.x + off + k * 2 * TILE
			if jx > ORIGIN.x and jx < ORIGIN.x + COLS * TILE:
				_pixel_line(Vector2(jx, ORIGIN.y + y * TILE), Vector2(jx, ORIGIN.y + (y + 1) * TILE), seam, 1.0)


func _draw_sunlight() -> void:
	var sun := Color(1.0, 0.93, 0.72, 0.08)
	var sun_core := Color(1.0, 0.95, 0.78, 0.06)
	for wx in [1.0, 12.0]:
		var x0: float = ORIGIN.x + wx * TILE + 6.0
		var x1: float = ORIGIN.x + (wx + 2.0) * TILE - 6.0
		var y0 := ORIGIN.y + TILE
		var shift := Vector2(85, 165)
		_pixel_polygon(PackedVector2Array([
			Vector2(x0, y0), Vector2(x1, y0),
			Vector2(x1, y0) + shift, Vector2(x0, y0) + shift]), sun, 4)
		var cx0: float = (x0 + x1) * 0.5 - 11.0
		var cx1: float = (x0 + x1) * 0.5 + 11.0
		_pixel_polygon(PackedVector2Array([
			Vector2(cx0, y0), Vector2(cx1, y0),
			Vector2(cx1, y0) + shift * 0.82, Vector2(cx0, y0) + shift * 0.82]), sun_core, 4)
	# dust motes drifting in the shafts
	var mote := Color(1.0, 0.96, 0.82, 0.55)
	for i in range(14):
		var mx := ORIGIN.x + 60.0 + float((i * 67) % 330)
		var my := ORIGIN.y + 44.0 + float((i * 41) % 150)
		draw_rect(Rect2(mx, my, 2, 2), mote)


func _draw_walls() -> void:
	var plaster := Color("dec998")
	var plaster_shade := Color("b39266")
	var teal := Color("2b5648")
	var teal_dark := Color(0.07, 0.22, 0.21)
	var wood_trim := Color(0.42, 0.29, 0.17)
	var room := Rect2(ORIGIN, Vector2(COLS * TILE, ROWS * TILE))
	# top wall band
	draw_rect(Rect2(ORIGIN, Vector2(COLS * TILE, TILE)), plaster)
	draw_rect(Rect2(ORIGIN, Vector2(COLS * TILE, 3)), plaster.lightened(0.22))
	draw_rect(Rect2(ORIGIN + Vector2(0, TILE - 9), Vector2(COLS * TILE, 4)), teal)
	draw_rect(Rect2(ORIGIN + Vector2(0, TILE - 5), Vector2(COLS * TILE, 2)), wood_trim)
	# greenhouse windows flanking the sign
	_draw_window(Rect2(ORIGIN + Vector2(TILE + 4, 3), Vector2(2 * TILE - 8, TILE - 7)))
	_draw_window(Rect2(ORIGIN + Vector2(12 * TILE + 4, 3), Vector2(2 * TILE - 8, TILE - 7)))
	# timber posts
	for x in range(COLS + 1):
		draw_rect(Rect2(ORIGIN.x + x * TILE - 2, ORIGIN.y, 4, TILE), teal_dark)
	# side walls: plaster with teal panel insets and wood skirting
	for side_x in [ORIGIN.x, ORIGIN.x + (COLS - 1) * TILE]:
		draw_rect(Rect2(side_x, ORIGIN.y, TILE, ROWS * TILE), plaster)
		draw_rect(Rect2(side_x, ORIGIN.y, TILE, ROWS * TILE), plaster_shade.darkened(0.4), false, 1.0)
		for y in range(1, ROWS):
			var py := ORIGIN.y + y * TILE
			_pixel_line(Vector2(side_x, py), Vector2(side_x + TILE, py), Color(0.45, 0.38, 0.27, 0.5), 1.0)
			if y % 2 == 0:
				_draw_wall_inset(Vector2(side_x + 5, py + 5), Vector2(TILE - 10, TILE - 10), teal, plaster)
		var inner: float = side_x + TILE - 5 if side_x == ORIGIN.x else side_x
		draw_rect(Rect2(inner, ORIGIN.y, 5, ROWS * TILE), teal)
		draw_rect(Rect2(side_x, ORIGIN.y + ROWS * TILE - 6, TILE, 6), wood_trim)
	# bottom wall with door gap
	var bottom_y := ORIGIN.y + (ROWS - 1) * TILE
	for seg in [Rect2(ORIGIN.x, bottom_y, DOOR_TILE.x * TILE, TILE),
			Rect2(ORIGIN.x + (DOOR_TILE.x + 1) * TILE, bottom_y, (COLS - DOOR_TILE.x - 1) * TILE, TILE)]:
		draw_rect(seg, plaster)
		draw_rect(Rect2(seg.position.x, seg.position.y, seg.size.x, 5), teal)
		var tx: float = seg.position.x
		while tx < seg.position.x + seg.size.x - 8.0:
			_draw_wall_inset(Vector2(tx + 5, seg.position.y + 9), Vector2(22, TILE - 15), teal, plaster)
			tx += TILE
	draw_rect(room, Color(0.16, 0.12, 0.08), false, 3.0)


func _draw_wall_inset(at: Vector2, extent: Vector2, frame: Color, plaster: Color) -> void:
	draw_rect(Rect2(at + Vector2(2, 2), extent), plaster.darkened(0.24))
	draw_rect(Rect2(at, extent), frame)
	draw_rect(Rect2(at + Vector2(2, 2), extent - Vector2(4, 4)), plaster.darkened(0.08))
	draw_rect(Rect2(at + Vector2(3, 3), Vector2(extent.x - 6, 2)), plaster.lightened(0.24))


func _draw_window(r: Rect2) -> void:
	var frame := Color(0.08, 0.24, 0.22)
	var wood := Color(0.45, 0.31, 0.19)
	draw_rect(r, frame)
	var inner: Rect2 = r.grow(-3)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x, inner.size.y * 0.55)), Color(0.88, 0.94, 0.89))
	draw_rect(Rect2(Vector2(inner.position.x, inner.position.y + inner.size.y * 0.55), Vector2(inner.size.x, inner.size.y * 0.45)), Color(0.95, 0.92, 0.76))
	# distant greenhouse foliage silhouettes
	_ellipse(inner.position + Vector2(inner.size.x * 0.25, inner.size.y * 0.99), Vector2(inner.size.x * 0.34, 6), Color(0.42, 0.58, 0.42))
	_ellipse(inner.position + Vector2(inner.size.x * 0.78, inner.size.y * 0.99), Vector2(inner.size.x * 0.30, 5), Color(0.35, 0.52, 0.38))
	_leaf(inner.position + Vector2(inner.size.x * 0.5, inner.size.y * 0.8), 13, 6, -75, Color(0.30, 0.50, 0.34))
	# pane shine + mullions
	_pixel_polygon(PackedVector2Array([
		inner.position + Vector2(4, inner.size.y), inner.position + Vector2(inner.size.x * 0.45, 0),
		inner.position + Vector2(inner.size.x * 0.62, 0), inner.position + Vector2(inner.size.x * 0.22, inner.size.y)]),
		Color(1, 1, 1, 0.16))
	draw_rect(Rect2(r.position.x + r.size.x * 0.5 - 1.5, r.position.y, 3, r.size.y), frame)
	draw_rect(Rect2(r.position.x, r.position.y + r.size.y * 0.52 - 1.5, r.size.x, 3), frame)
	# sill with a tiny potted herb
	draw_rect(Rect2(r.position.x - 2, r.end.y, r.size.x + 4, 4), wood)
	var pot_c := Vector2(r.get_center().x, r.end.y)
	_pixel_polygon(PackedVector2Array([
		pot_c + Vector2(-6, -7), pot_c + Vector2(6, -7), pot_c + Vector2(4, 0), pot_c + Vector2(-4, 0)]),
		Color(0.66, 0.36, 0.24))
	_leaf(pot_c + Vector2(-3, -10), 8, 4, -105, Color(0.32, 0.55, 0.34))
	_leaf(pot_c + Vector2(3, -10), 8, 4, -65, Color(0.38, 0.60, 0.36))


func _draw_door() -> void:
	var bottom_y := ORIGIN.y + (ROWS - 1) * TILE
	var dx := ORIGIN.x + DOOR_TILE.x * TILE
	var teal_dark := Color(0.07, 0.22, 0.21)
	var wood := Color(0.52, 0.36, 0.22)
	var wood_dark := Color(0.40, 0.27, 0.16)
	# warm light spilling in from outside
	_pixel_polygon(PackedVector2Array([
		Vector2(dx + 2, bottom_y + TILE), Vector2(dx + TILE - 2, bottom_y + TILE),
		Vector2(dx + TILE + 14, bottom_y - 26), Vector2(dx - 14, bottom_y - 26)]),
		Color(1.0, 0.92, 0.70, 0.13))
	# frame
	draw_rect(Rect2(dx - 3, bottom_y, 5, TILE), teal_dark)
	draw_rect(Rect2(dx + TILE - 2, bottom_y, 5, TILE), teal_dark)
	draw_rect(Rect2(dx - 3, bottom_y, TILE + 6, 5), teal_dark)
	# open door slab, swung inward along the east jamb
	var slab := Rect2(dx + TILE - 10, bottom_y - 24, 9, TILE + 24)
	draw_rect(slab, wood)
	draw_rect(slab.grow(-2), wood_dark, false, 1.0)
	draw_rect(Rect2(slab.position + Vector2(3, 6), Vector2(3, 10)), wood_dark)
	draw_rect(Rect2(slab.position + Vector2(3, 20), Vector2(3, 10)), wood_dark)
	_ellipse(slab.position + Vector2(2, 17), Vector2(2, 2), Color(0.85, 0.68, 0.35))
	# coir welcome mat just inside (tile row 9)
	var mat := Rect2(dx + 3, ORIGIN.y + SPAWN.y * TILE + 20, TILE - 6, 11)
	draw_rect(mat, Color(0.72, 0.58, 0.38))
	draw_rect(mat, Color(0.10, 0.30, 0.28), false, 2.0)
	for i in range(4):
		_pixel_line(mat.position + Vector2(4 + i * 6, 2), mat.position + Vector2(4 + i * 6, 9), Color(0.55, 0.42, 0.26), 1.0)
	_leaf(mat.get_center(), 9, 4, -40, Color(0.16, 0.38, 0.28))


func _draw_wall_decor() -> void:
	var teal_dark := Color(0.07, 0.22, 0.21)
	# botanical chart on the left wall
	var chart := Rect2(ORIGIN + Vector2(4, 4 * TILE + 3), Vector2(TILE - 8, 60))
	draw_rect(chart, Color(0.40, 0.28, 0.17))
	draw_rect(chart.grow(-2), Color(0.95, 0.90, 0.76))
	var stem_base := chart.position + Vector2(chart.size.x * 0.5, chart.size.y - 10)
	_pixel_line(stem_base, stem_base + Vector2(2, -34), Color(0.25, 0.45, 0.28), 1.5)
	_leaf(stem_base + Vector2(-4, -12), 11, 5, -150, Color(0.32, 0.55, 0.34))
	_leaf(stem_base + Vector2(6, -22), 11, 5, -30, Color(0.38, 0.60, 0.36))
	_leaf(stem_base + Vector2(1, -36), 10, 5, -85, Color(0.28, 0.50, 0.32))
	draw_rect(Rect2(chart.position + Vector2(4, 4), Vector2(chart.size.x - 8, 3)), Color(0.16, 0.38, 0.28))
	draw_rect(Rect2(chart.position + Vector2(6, chart.size.y - 6), Vector2(chart.size.x - 12, 2)), Color(0.55, 0.50, 0.38))
	# wall clock on the right wall
	var clock_c := ORIGIN + Vector2((COLS - 1) * TILE + 16, 3 * TILE + 16)
	_ellipse(clock_c, Vector2(13, 13), teal_dark)
	_ellipse(clock_c, Vector2(10.5, 10.5), Color(0.95, 0.91, 0.78))
	for i in range(4):
		var a := TAU * float(i) / 4.0
		_ellipse(clock_c + Vector2(cos(a), sin(a)) * 8.0, Vector2(1.2, 1.2), teal_dark)
	_pixel_line(clock_c, clock_c + Vector2(-4, -5), teal_dark, 2.0)
	_pixel_line(clock_c, clock_c + Vector2(5, -3), Color(0.62, 0.30, 0.20), 2.0)
	_ellipse(clock_c, Vector2(1.6, 1.6), Color(0.85, 0.68, 0.35))
	# hanging plants from the top beam, in the two corners
	_draw_hanging_plant(ORIGIN.x + 17, ORIGIN.y + 2)
	_draw_hanging_plant(ORIGIN.x + COLS * TILE - 17, ORIGIN.y + 2)
	# planter boxes hugging the side walls, south stretch
	_draw_wall_planter(ORIGIN.x + 2, ORIGIN.y + 7 * TILE, 1.0)
	_draw_wall_planter(ORIGIN.x + (COLS - 1) * TILE + 2, ORIGIN.y + 7 * TILE, -1.0)


func _draw_hanging_plant(x: float, top_y: float) -> void:
	var pot_y := top_y + 13.0
	_pixel_line(Vector2(x, top_y), Vector2(x - 5, pot_y), Color(0.30, 0.22, 0.14), 1.5)
	_pixel_line(Vector2(x, top_y), Vector2(x + 5, pot_y), Color(0.30, 0.22, 0.14), 1.5)
	_pixel_polygon(PackedVector2Array([
		Vector2(x - 9, pot_y), Vector2(x + 9, pot_y), Vector2(x + 6, pot_y + 9), Vector2(x - 6, pot_y + 9)]),
		Color(0.66, 0.36, 0.24))
	draw_rect(Rect2(x - 10, pot_y - 2, 20, 4), Color(0.58, 0.31, 0.20))
	# trailing stems with leaves
	for s in [-6.0, 0.0, 6.0]:
		var tip := Vector2(x + s * 1.7, pot_y + 17.0 + absf(s))
		_pixel_line(Vector2(x + s, pot_y), tip, Color(0.25, 0.45, 0.28), 1.2)
		_leaf(tip, 8, 4, 115 if s < 0.0 else (65 if s > 0.0 else 90), Color(0.32, 0.55, 0.34))
	_leaf(Vector2(x, pot_y - 4), 11, 6, -80, Color(0.38, 0.60, 0.36))


func _draw_wall_planter(x: float, y: float, inward: float) -> void:
	var wood := Color(0.44, 0.30, 0.18)
	var soil := Color(0.30, 0.21, 0.13)
	draw_rect(Rect2(x, y + 8, TILE - 4, 52), wood)
	draw_rect(Rect2(x, y + 60, TILE - 4, 4), wood.darkened(0.25))
	draw_rect(Rect2(x + 3, y + 4, TILE - 10, 6), soil)
	var cx := x + (TILE - 4) * 0.5
	for i in range(5):
		var ly := y + 6.0 + float(i) * 11.0
		_leaf(Vector2(cx + inward * 6.0, ly), 15, 7, 170 if inward > 0.0 else 10, Color(0.30, 0.52, 0.33))
		_leaf(Vector2(cx, ly + 4), 11, 6, -55 - float(i % 3) * 22.0, Color(0.38, 0.60, 0.36))


func _draw_lighting() -> void:
	# warm pool around the bench lamp
	var lamp := ORIGIN + Vector2(2 * TILE + 14, 2 * TILE - 4)
	_ellipse(lamp, Vector2(34, 24), Color(1.0, 0.88, 0.62, 0.07))
	_ellipse(lamp, Vector2(20, 14), Color(1.0, 0.90, 0.66, 0.08))
	# gentle vignette inside the room + shade under the top wall
	draw_rect(Rect2(ORIGIN, Vector2(COLS * TILE, 9)), Color(0.10, 0.16, 0.13, 0.12))
	draw_rect(Rect2(ORIGIN, Vector2(COLS * TILE, 4)), Color(0.10, 0.16, 0.13, 0.10))
	draw_rect(Rect2(ORIGIN + Vector2(0, ROWS * TILE - 8), Vector2(COLS * TILE, 8)), Color(0.10, 0.16, 0.13, 0.10))
	draw_rect(Rect2(ORIGIN, Vector2(8, ROWS * TILE)), Color(0.10, 0.16, 0.13, 0.08))
	draw_rect(Rect2(ORIGIN + Vector2(COLS * TILE - 8, 0), Vector2(8, ROWS * TILE)), Color(0.10, 0.16, 0.13, 0.08))


func _draw_gym_mat() -> void:
	var mat := Rect2(ORIGIN + Vector2(5, 5) * TILE, Vector2(5, 3) * TILE)
	var field := Color(0.13, 0.34, 0.28)
	var cream := Color(0.93, 0.87, 0.68)
	var gold := Color(0.82, 0.66, 0.35)
	draw_rect(mat.grow(2), Color(0.07, 0.20, 0.18))
	draw_rect(mat, field)
	draw_rect(Rect2(mat.position + Vector2(0, mat.size.y - 5), Vector2(mat.size.x, 5)), field.darkened(0.24))
	# woven texture
	for wy in range(int(mat.position.y) + 6, int(mat.end.y) - 4, 8):
		for wx in range(int(mat.position.x) + 6, int(mat.end.x) - 4, 8):
			if ((wx / 8) + (wy / 8)) % 2 == 0:
				draw_rect(Rect2(wx, wy, 2, 2), Color(1, 1, 1, 0.05))
	draw_rect(mat.grow(-4), cream, false, 2.0)
	draw_rect(mat.grow(-8), gold, false, 1.0)
	# corner leaf motifs
	for c in [mat.position + Vector2(15, 15), mat.position + Vector2(mat.size.x - 15, 15),
			mat.position + Vector2(15, mat.size.y - 15), mat.position + Vector2(mat.size.x - 15, mat.size.y - 15)]:
		_leaf(c, 11, 6, -45, gold.darkened(0.1))
	var center := mat.get_center()
	# Keep the woven court markings inside the inner border.
	for offset in [-64, -38, 30, 56]:
		draw_rect(Rect2(center + Vector2(offset, -1), Vector2(12, 2)), gold.darkened(0.22))
	for offset in [-38, 28]:
		draw_rect(Rect2(center + Vector2(-1, offset), Vector2(2, 10)), gold.darkened(0.22))
	_ellipse(center + Vector2(0, 2), Vector2(25, 25), field.darkened(0.30))
	_ellipse(center, Vector2(24, 24), cream)
	_ellipse(center, Vector2(22, 22), gold)
	_ellipse(center, Vector2(20, 20), field)
	_draw_grove_emblem(center, 1.35)
	# fringe along the south edge
	for fx in range(int(mat.position.x) + 4, int(mat.end.x) - 3, 7):
		_pixel_line(Vector2(fx, mat.end.y + 1), Vector2(fx, mat.end.y + 6), cream.darkened(0.15), 1.5)


func _draw_gym_sign() -> void:
	var sign := Rect2(ORIGIN + Vector2(116, 3), Vector2(248, 22))
	# hanging chains
	_pixel_line(sign.position + Vector2(18, 0), sign.position + Vector2(14, -3), Color(0.25, 0.20, 0.14), 1.5)
	_pixel_line(sign.position + Vector2(sign.size.x - 18, 0), sign.position + Vector2(sign.size.x - 14, -3), Color(0.25, 0.20, 0.14), 1.5)
	draw_rect(sign.grow(1), Color(0.30, 0.20, 0.12))
	draw_rect(sign, GYM_GREEN.darkened(0.35))
	draw_rect(sign.grow(-2), GYM_GREEN)
	draw_rect(sign.grow(-4), GYM_GOLD, false, 1.0)
	_draw_grove_emblem(sign.position + Vector2(15, 11), 0.7)
	var font := ThemeDB.fallback_font
	draw_string(font, sign.position + Vector2(27, 15), "AUREA GYM", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, GYM_PARCHMENT)
	var status := "Challenge available" if _gym_open() else "Challenge locked"
	if GameState.has_first_badge:
		status = "Grove Badge earned"
	draw_string(font, sign.position + Vector2(112, 15), status, HORIZONTAL_ALIGNMENT_RIGHT, 126, 11, GYM_GOLD)


func _draw_grove_emblem(center: Vector2, emblem_scale: float) -> void:
	# golden grove leaf with a dark stem
	_leaf(center + Vector2(1, -2) * emblem_scale, 15 * emblem_scale, 8 * emblem_scale, -48, GYM_GOLD)
	_pixel_line(center + Vector2(-7, 8) * emblem_scale, center + Vector2(-1, 2) * emblem_scale, Color(0.30, 0.20, 0.12), 1.4 * emblem_scale)
	_leaf(center + Vector2(-4, 3) * emblem_scale, 8 * emblem_scale, 4 * emblem_scale, -115, GYM_GOLD.darkened(0.18))


func _draw_desk() -> void:
	var base := ORIGIN + Vector2(2 * TILE, 2 * TILE)
	var wood := Color(0.50, 0.34, 0.20)
	var wood_dark := Color(0.38, 0.25, 0.15)
	var wood_top := Color(0.66, 0.48, 0.30)
	var teal := Color(0.12, 0.34, 0.31)
	var brass := Color(0.82, 0.66, 0.35)
	_soft_shadow(base + Vector2(2 * TILE, 34), Vector2(2 * TILE + 6, 7))
	# cabinet body with teal door fronts
	draw_rect(Rect2(base.x - 1, base.y + 8, 4 * TILE + 2, 28), wood_dark.darkened(0.24))
	draw_rect(Rect2(base.x, base.y + 8, 4 * TILE, 25), wood)
	draw_rect(Rect2(base.x, base.y + 8, 4 * TILE, 5), wood_dark)
	for i in range(3):
		var dx := base.x + 6 + i * 42
		draw_rect(Rect2(dx, base.y + 15, 34, 18), teal)
		draw_rect(Rect2(dx, base.y + 15, 34, 18), teal.darkened(0.35), false, 1.0)
		draw_rect(Rect2(dx + 2, base.y + 17, 30, 2), teal.lightened(0.16))
		_ellipse(Vector2(dx + 17, base.y + 24), Vector2(2.2, 2.2), brass)
	# bench top with a lighter worked edge
	draw_rect(Rect2(base.x - 3, base.y + 2, 4 * TILE + 6, 9), wood_top)
	draw_rect(Rect2(base.x - 3, base.y + 2, 4 * TILE + 6, 2), wood_top.lightened(0.12))
	_pixel_line(Vector2(base.x - 3, base.y + 11), Vector2(base.x + 4 * TILE + 3, base.y + 11), wood_dark, 1.5)
	# desk lamp, left end, casting the warm pool
	var lamp_base := base + Vector2(12, 4)
	_ellipse(lamp_base + Vector2(0, 3), Vector2(7, 2.5), wood_dark)
	_pixel_line(lamp_base, lamp_base + Vector2(5, -11), Color(0.16, 0.16, 0.18), 2.0)
	_pixel_polygon(PackedVector2Array([
		lamp_base + Vector2(-1, -16), lamp_base + Vector2(10, -13),
		lamp_base + Vector2(8, -7), lamp_base + Vector2(0, -9)]), Color(0.85, 0.66, 0.32))
	_ellipse(lamp_base + Vector2(5, -8), Vector2(3, 2), Color(1.0, 0.93, 0.70))
	# PC terminal: cream monitor, teal dashboard screen
	var pc := base + Vector2(38, -14)
	draw_rect(Rect2(pc.x - 2, pc.y - 2, 32, 24), Color(0.88, 0.85, 0.78))
	draw_rect(Rect2(pc.x - 2, pc.y - 2, 32, 24), Color(0.35, 0.32, 0.28), false, 1.5)
	draw_rect(Rect2(pc.x + 1, pc.y + 1, 26, 17), Color(0.82, 0.91, 0.86))
	draw_rect(Rect2(pc.x + 1, pc.y + 1, 26, 5), teal)
	draw_rect(Rect2(pc.x + 3, pc.y + 3, 9, 2), Color(0.93, 0.87, 0.68))
	_leaf(pc + Vector2(21, 12), 8, 4, -50, Color(0.20, 0.45, 0.32))
	_pixel_polyline(PackedVector2Array([pc + Vector2(4, 15), pc + Vector2(9, 11), pc + Vector2(13, 13), pc + Vector2(18, 8)]), Color(0.14, 0.34, 0.36), 1.5)
	draw_rect(Rect2(pc.x + 12, pc.y + 18, 8, 4), Color(0.55, 0.52, 0.48))
	# keyboard with key rows
	draw_rect(Rect2(pc.x - 1, pc.y + 22, 30, 8), Color(0.88, 0.85, 0.78))
	draw_rect(Rect2(pc.x - 1, pc.y + 22, 30, 8), Color(0.45, 0.42, 0.38), false, 1.0)
	for r in range(2):
		for k in range(7):
			draw_rect(Rect2(pc.x + 2 + k * 4, pc.y + 24 + r * 3, 3, 2), teal.darkened(0.1))
	# research papers + open notebook, centre-left
	var paper := base + Vector2(24, 4)
	draw_rect(Rect2(paper.x, paper.y, 17, 6), Color(0.95, 0.92, 0.84))
	_pixel_line(paper + Vector2(2, 2), paper + Vector2(13, 2), Color(0.45, 0.48, 0.52), 1.0)
	_pixel_line(paper + Vector2(2, 4), paper + Vector2(10, 4), Color(0.45, 0.48, 0.52), 1.0)
	var book := base + Vector2(70, 3)
	draw_rect(Rect2(book.x, book.y, 20, 7), Color(0.62, 0.30, 0.20))
	draw_rect(Rect2(book.x + 2, book.y + 1, 16, 5), Color(0.94, 0.90, 0.80))
	_pixel_line(book + Vector2(10, 1), book + Vector2(10, 6), Color(0.55, 0.50, 0.42), 1.0)
	# mug with a curl of steam
	var mug := base + Vector2(92, -2)
	draw_rect(Rect2(mug.x, mug.y, 8, 9), Color(0.62, 0.36, 0.24))
	draw_arc(mug + Vector2(10, 3.5), 3.0, -1.2, 1.2, 8, Color(0.62, 0.36, 0.24), 1.5)
	_pixel_polyline(PackedVector2Array([mug + Vector2(3, -2), mug + Vector2(5, -5), mug + Vector2(3, -8)]), Color(0.9, 0.9, 0.88, 0.7), 1.2)
	# seedling tray, right end of the bench
	var tray := base + Vector2(98, 1)
	draw_rect(Rect2(tray.x, tray.y + 4, 26, 6), Color(0.32, 0.24, 0.16))
	draw_rect(Rect2(tray.x + 1, tray.y + 3, 24, 3), Color(0.30, 0.21, 0.13))
	for i in range(3):
		var sx := tray.x + 6 + i * 8
		_pixel_line(Vector2(sx, tray.y + 3), Vector2(sx, tray.y - 3), Color(0.25, 0.45, 0.28), 1.2)
		_leaf(Vector2(sx - 2, tray.y - 4), 6, 3, -140, Color(0.38, 0.60, 0.36))
		_leaf(Vector2(sx + 2, tray.y - 4), 6, 3, -40, Color(0.44, 0.64, 0.38))


func _draw_shelf() -> void:
	var base := ORIGIN + Vector2(11 * TILE, 1 * TILE)
	var wood := Color(0.42, 0.28, 0.16)
	var wood_dark := Color(0.32, 0.20, 0.11)
	_soft_shadow(base + Vector2(48, 44), Vector2(52, 6))
	draw_rect(Rect2(base.x - 2, base.y - 4, 3 * TILE + 4, 46), wood_dark)
	draw_rect(Rect2(base.x + 2, base.y, 3 * TILE - 4, 40), Color(0.20, 0.16, 0.12))
	draw_rect(Rect2(base.x - 4, base.y - 7, 3 * TILE + 8, 5), wood)
	draw_rect(Rect2(base.x - 2, base.y - 7, 3 * TILE + 4, 2), wood.lightened(0.27))
	# trailing plant over the left cornice
	var tp := base + Vector2(8, -6)
	_pixel_polygon(PackedVector2Array([tp + Vector2(-6, 0), tp + Vector2(6, 0), tp + Vector2(4, 6), tp + Vector2(-4, 6)]), Color(0.66, 0.36, 0.24))
	_leaf(tp + Vector2(0, -4), 10, 6, -85, Color(0.32, 0.55, 0.34))
	_leaf(tp + Vector2(-4, 8), 8, 4, 130, Color(0.38, 0.60, 0.36))
	var book_cols := [Color(0.45, 0.22, 0.18), Color(0.16, 0.38, 0.36), Color(0.78, 0.68, 0.48),
		Color(0.35, 0.48, 0.34), Color(0.62, 0.42, 0.22), Color(0.30, 0.34, 0.48),
		Color(0.55, 0.36, 0.28), Color(0.70, 0.58, 0.34)]
	for shelf_row in range(2):
		var sy := base.y + 3 + shelf_row * 20
		var shelf_top := sy + 16
		# books on the left two-thirds
		var bx := base.x + 6
		var idx := shelf_row * 3
		while bx < base.x + 58:
			var bh := 12.0 + float((int(bx) + idx * 7) % 4)
			var bw := 5.0 + float((idx * 5) % 3)
			draw_rect(Rect2(bx, shelf_top - bh, bw, bh), book_cols[idx % book_cols.size()])
			draw_rect(Rect2(bx + 1, shelf_top - bh + 2, bw - 2, 1.5), Color(0.93, 0.88, 0.72, 0.8))
			bx += bw + 2.0
			idx += 1
		if shelf_row == 0:
			# specimen jar with a leaf, upper right
			var jar := Vector2(base.x + 72, shelf_top - 15)
			draw_rect(Rect2(jar.x, jar.y, 13, 15), Color(0.75, 0.85, 0.80, 0.75))
			draw_rect(Rect2(jar.x, jar.y, 13, 3), Color(0.42, 0.30, 0.18))
			_leaf(jar + Vector2(6, 9), 10, 5, -80, Color(0.28, 0.52, 0.34))
			_pixel_line(jar + Vector2(3, 3), jar + Vector2(6, 12), Color(1, 1, 1, 0.5), 1.5)
		else:
			# stacked field guides, lower right
			draw_rect(Rect2(base.x + 64, shelf_top - 5, 22, 5), book_cols[1])
			draw_rect(Rect2(base.x + 66, shelf_top - 10, 18, 5), book_cols[4])
			draw_rect(Rect2(base.x + 68, shelf_top - 15, 14, 5), Color(0.78, 0.68, 0.48))
		draw_rect(Rect2(base.x + 3, shelf_top, 3 * TILE - 6, 3), wood)
		draw_rect(Rect2(base.x + 3, shelf_top, 3 * TILE - 6, 1), wood.lightened(0.27))


func _draw_plant() -> void:
	var base := ORIGIN + Vector2(1 * TILE, 3 * TILE)
	var pot := Color("bb704c")
	_soft_shadow(base + Vector2(16, 30), Vector2(15, 4))
	# stems
	for s in [[16.0, -8.0], [9.0, -2.0], [23.0, -3.0], [12.0, 3.0], [20.0, 2.0]]:
		_pixel_line(base + Vector2(16, 18), base + Vector2(s[0], s[1]), Color(0.24, 0.42, 0.26), 1.5)
	# leaves: layered pointed ovals, deep to bright greens
	_leaf(base + Vector2(16, -9), 17, 10, -82, Color(0.24, 0.46, 0.30))
	_leaf(base + Vector2(7, -4), 15, 9, -138, Color(0.30, 0.53, 0.33))
	_leaf(base + Vector2(25, -5), 15, 9, -32, Color(0.27, 0.49, 0.31))
	_leaf(base + Vector2(11, 2), 12, 7, -160, Color(0.36, 0.58, 0.36))
	_leaf(base + Vector2(21, 1), 12, 7, -8, Color(0.33, 0.55, 0.34))
	_leaf(base + Vector2(16, -3), 11, 6, -70, Color(0.42, 0.62, 0.38))
	# two cream buds
	_ellipse(base + Vector2(12, -7), Vector2(2.4, 3.2), Color(0.94, 0.88, 0.70))
	_ellipse(base + Vector2(22, -2), Vector2(2.0, 2.8), Color(0.90, 0.82, 0.62))
	# terracotta pot with rim and soil
	_pixel_polygon(PackedVector2Array([
		base + Vector2(5, 17), base + Vector2(27, 17), base + Vector2(23, 31), base + Vector2(9, 31)]), pot)
	draw_rect(Rect2(base.x + 4, base.y + 14, 24, 5), pot.darkened(0.18))
	draw_rect(Rect2(base.x + 6, base.y + 16, 20, 2), Color(0.28, 0.20, 0.13))
	draw_rect(Rect2(base + Vector2(9, 20), Vector2(3, 7)), pot.lightened(0.22))
	draw_rect(Rect2(base + Vector2(10, 28), Vector2(13, 2)), pot.darkened(0.28))


func _draw_sofa() -> void:
	var base := ORIGIN + Vector2(11 * TILE, 5 * TILE)
	var fabric := Color("326853")
	var fabric_dark := Color("203e35")
	var cream := Color(0.93, 0.87, 0.68)
	_soft_shadow(base + Vector2(32, 32), Vector2(38, 6))
	draw_rect(Rect2(base + Vector2(-2, 2), Vector2(68, 31)), fabric_dark.darkened(0.35))
	# backrest with two cushions and throw pillows
	draw_rect(Rect2(base.x, base.y + 1, 2 * TILE, 13), fabric_dark)
	draw_rect(Rect2(base.x + 3, base.y + 3, 27, 15), fabric)
	draw_rect(Rect2(base.x + 34, base.y + 3, 27, 15), fabric)
	draw_rect(Rect2(base.x + 3, base.y + 3, 27, 4), fabric.lightened(0.12))
	draw_rect(Rect2(base.x + 34, base.y + 3, 27, 4), fabric.lightened(0.12))
	# seat
	draw_rect(Rect2(base.x, base.y + 12, 2 * TILE, 20), fabric)
	draw_rect(Rect2(base.x + 2, base.y + 14, 28, 15), fabric.lightened(0.08))
	draw_rect(Rect2(base.x + 34, base.y + 14, 28, 15), fabric.lightened(0.08))
	_pixel_line(Vector2(base.x + 32, base.y + 14), Vector2(base.x + 32, base.y + 29), fabric_dark, 2.0)
	# cream + ochre cushions
	_pixel_polygon(PackedVector2Array([
		base + Vector2(8, 10), base + Vector2(20, 8), base + Vector2(21, 19), base + Vector2(9, 20)]), cream)
	_pixel_polygon(PackedVector2Array([
		base + Vector2(44, 9), base + Vector2(55, 11), base + Vector2(54, 20), base + Vector2(43, 18)]), Color(0.78, 0.62, 0.34))
	# arms, folded throw over the right arm, wooden feet
	draw_rect(Rect2(base.x - 4, base.y + 7, 9, 24), fabric_dark)
	draw_rect(Rect2(base.x + 2 * TILE - 5, base.y + 7, 9, 24), fabric_dark)
	draw_rect(Rect2(base.x + 2 * TILE - 9, base.y + 9, 12, 15), cream)
	_pixel_line(Vector2(base.x + 2 * TILE - 9, base.y + 19), Vector2(base.x + 2 * TILE + 3, base.y + 19), Color(0.16, 0.38, 0.36), 2.0)
	draw_rect(Rect2(base.x + 1, base.y + 31, 5, 4), Color(0.38, 0.25, 0.15))
	draw_rect(Rect2(base.x + 2 * TILE - 6, base.y + 31, 5, 4), Color(0.38, 0.25, 0.15))


# ---------------------------------------------------------------- Leader Fern
# Original character drawn in code at the player's 32x48 proportions:
# auburn top-knot with a gold leaf pin, side braid, deep-teal botanist
# jacket over a cream blouse, canvas apron, clipboard in hand.
func _fp(o: Vector2, x: float, y: float) -> Vector2:
	return o + Vector2(x, y)


func _fr(o: Vector2, x: float, y: float, w: float, h: float, col: Color) -> void:
	draw_rect(Rect2(o + Vector2(x, y).round(), Vector2(w, h).round()), col)


func _draw_fern(feet: Vector2, frame: int) -> void:
	var o := feet.round() - Vector2(16, 48)
	var skin := Color(0.96, 0.79, 0.62)
	var skin_shade := Color(0.88, 0.68, 0.52)
	var hair := Color(0.36, 0.19, 0.11)
	var hair_light := Color(0.52, 0.30, 0.17)
	var hair_dark := Color(0.27, 0.14, 0.08)
	var jacket := Color(0.10, 0.33, 0.30)
	var jacket_dark := Color(0.07, 0.25, 0.23)
	var cream := Color(0.94, 0.89, 0.74)
	var apron := Color(0.62, 0.55, 0.38)
	var trousers := Color(0.23, 0.28, 0.30)
	var boot := Color(0.36, 0.23, 0.14)
	_ellipse(_fp(o, 16, 45), Vector2(11, 3), Color(0.05, 0.05, 0.04, 0.22))
	# boots and cropped trousers
	_fr(o, 10, 35, 5, 8, trousers)
	_fr(o, 17, 35, 5, 8, trousers)
	_fr(o, 13, 36, 2, 7, trousers.darkened(0.25))
	_fr(o, 20, 36, 2, 7, trousers.darkened(0.25))
	_fr(o, 8, 42, 7, 4, boot)
	_fr(o, 17, 42, 7, 4, boot)
	_fr(o, 8, 45, 8, 2, boot.darkened(0.35))
	_fr(o, 17, 45, 8, 2, boot.darkened(0.35))
	_fr(o, 9, 42, 5, 1.5, boot.lightened(0.25))
	_fr(o, 18, 42, 5, 1.5, boot.lightened(0.25))
	# apron skirt over the trousers
	_pixel_polygon(PackedVector2Array([
		_fp(o, 10, 27), _fp(o, 22, 27), _fp(o, 24, 37), _fp(o, 8, 37)]), apron)
	_pixel_polygon(PackedVector2Array([
		_fp(o, 13, 28), _fp(o, 19, 28), _fp(o, 20, 37), _fp(o, 12, 37)]), cream.darkened(0.06))
	draw_rect(Rect2(_fp(o, 14, 33), Vector2(5, 3)), apron.darkened(0.12), false, 1.0)
	_pixel_line(_fp(o, 10, 27), _fp(o, 22, 27), Color(0.36, 0.23, 0.14), 2.0)
	# jacket torso: shoulders, shaded right side, hem band
	_pixel_polygon(PackedVector2Array([
		_fp(o, 9, 19), _fp(o, 23, 19), _fp(o, 25, 30), _fp(o, 7, 30)]), jacket)
	_pixel_polygon(PackedVector2Array([
		_fp(o, 20, 19), _fp(o, 23, 19), _fp(o, 25, 30), _fp(o, 21, 30)]), jacket_dark)
	_pixel_polygon(PackedVector2Array([
		_fp(o, 9, 19), _fp(o, 12, 19), _fp(o, 12, 30), _fp(o, 7, 30)]), jacket.lightened(0.08))
	_fr(o, 7, 28, 18, 3, jacket_dark)
	# cream blouse V with lapel edges
	_pixel_polygon(PackedVector2Array([_fp(o, 13, 19), _fp(o, 19, 19), _fp(o, 16, 27)]), cream)
	_pixel_line(_fp(o, 13, 19), _fp(o, 16, 27), jacket_dark, 1.4)
	_pixel_line(_fp(o, 19, 19), _fp(o, 16, 27), jacket_dark, 1.4)
	# gold leaf brooch on the left lapel
	_leaf(_fp(o, 12.5, 23), 4.5, 2.5, -35, Color(0.85, 0.68, 0.35))
	# left arm bent, hand on hip
	_pixel_polygon(PackedVector2Array([
		_fp(o, 9, 19), _fp(o, 5, 22), _fp(o, 5, 28), _fp(o, 9, 30), _fp(o, 12, 25)]), jacket)
	_ellipse(_fp(o, 10, 29.5), Vector2(2.4, 2.0), skin)
	# clipboard, held down at her right side (drawn before the gripping hand)
	var clip := Rect2(_fp(o, 21, 28), Vector2(10, 15))
	draw_rect(clip, Color(0.48, 0.34, 0.20))
	draw_rect(clip.grow(-1.5), Color(0.94, 0.90, 0.78))
	_fr(o, 24, 27, 4, 3, Color(0.16, 0.42, 0.38))
	for i in range(3):
		_pixel_line(_fp(o, 23.5, 33 + i * 3), _fp(o, 29, 33 + i * 3), Color(0.45, 0.50, 0.52), 1.2)
	_leaf(_fp(o, 26, 40.5), 5, 3, -45, Color(0.25, 0.50, 0.34))
	# right arm reaching to the clipboard
	_pixel_polygon(PackedVector2Array([
		_fp(o, 23, 19), _fp(o, 27, 22), _fp(o, 26, 29), _fp(o, 22, 29)]), jacket_dark)
	_ellipse(_fp(o, 23.5, 30), Vector2(2.4, 2.0), skin)
	# neck
	_fr(o, 14, 16, 4, 4, skin)
	_fr(o, 14, 16, 4, 2, skin_shade)
	# hair mass behind head and shoulders, wavy hem
	_pixel_polygon(PackedVector2Array([
		_fp(o, 7, 8), _fp(o, 8, 3), _fp(o, 16, 2), _fp(o, 24, 3), _fp(o, 25, 8),
		_fp(o, 24, 16), _fp(o, 25, 22), _fp(o, 22, 24), _fp(o, 21, 20),
		_fp(o, 11, 20), _fp(o, 10, 24), _fp(o, 7, 22), _fp(o, 8, 16)]), hair)
	_pixel_polygon(PackedVector2Array([
		_fp(o, 20, 3), _fp(o, 24, 3), _fp(o, 25, 8), _fp(o, 24, 16), _fp(o, 25, 22), _fp(o, 22, 24), _fp(o, 21, 10)]), hair_dark)
	# ears, then face
	_ellipse(_fp(o, 8.5, 13), Vector2(2, 2.6), skin)
	_ellipse(_fp(o, 23.5, 13), Vector2(2, 2.6), skin)
	_ellipse(_fp(o, 16, 13), Vector2(7.2, 7.6), skin)
	_ellipse(_fp(o, 20.5, 14), Vector2(3.4, 6.0), Color(skin_shade, 0.45))
	# brows: calm, arched, confident
	_pixel_line(_fp(o, 10.5, 11.5), _fp(o, 14, 10.6), hair_dark, 1.6)
	_pixel_line(_fp(o, 18, 10.6), _fp(o, 21.5, 11.5), hair_dark, 1.6)
	# eyes (frame 1 = blink)
	if frame == 0:
		for ex in [12.5, 19.5]:
			_ellipse(_fp(o, ex, 14), Vector2(1.9, 2.5), Color(0.98, 0.97, 0.94))
			_ellipse(_fp(o, ex, 14.2), Vector2(1.4, 1.9), Color(0.13, 0.40, 0.36))
			_ellipse(_fp(o, ex, 14.4), Vector2(0.8, 1.1), Color(0.10, 0.09, 0.12))
			_ellipse(_fp(o, ex + 0.6, 13.2), Vector2(0.55, 0.55), Color(1, 1, 1))
	else:
		_pixel_polyline(PackedVector2Array([_fp(o, 10.6, 13.6), _fp(o, 12.5, 14.8), _fp(o, 14.4, 13.6)]), Color(0.16, 0.11, 0.10), 1.4)
		_pixel_polyline(PackedVector2Array([_fp(o, 17.6, 13.6), _fp(o, 19.5, 14.8), _fp(o, 21.4, 13.6)]), Color(0.16, 0.11, 0.10), 1.4)
	# nose, gentle asymmetric smile, blush
	_pixel_polyline(PackedVector2Array([_fp(o, 16.2, 15.4), _fp(o, 15.8, 16.8)]), skin_shade.darkened(0.15), 1.0)
	_pixel_polyline(PackedVector2Array([_fp(o, 14.6, 18.7), _fp(o, 16, 19.5), _fp(o, 17.6, 18.9)]), Color(0.66, 0.38, 0.32), 1.2)
	_ellipse(_fp(o, 10.2, 17), Vector2(2.0, 1.1), Color(0.90, 0.55, 0.45, 0.5))
	_ellipse(_fp(o, 21.8, 17), Vector2(2.0, 1.1), Color(0.90, 0.55, 0.45, 0.5))
	# fringe: scalloped sweep across the forehead
	_ellipse(_fp(o, 16, 7.2), Vector2(7.6, 3.6), hair)
	for fx in [10.0, 13.5, 17.0, 20.5, 23.0]:
		_ellipse(_fp(o, fx, 8.6), Vector2(2.2, 2.0), hair)
	_pixel_polygon(PackedVector2Array([
		_fp(o, 9, 6), _fp(o, 18, 4.6), _fp(o, 22, 8), _fp(o, 15, 9.4), _fp(o, 10, 9)]), hair_light)
	# left side lock falling to the shoulder
	_pixel_polygon(PackedVector2Array([
		_fp(o, 6.8, 8), _fp(o, 10, 8), _fp(o, 10.4, 23), _fp(o, 8.4, 24.6), _fp(o, 6.4, 19)]), hair)
	_pixel_line(_fp(o, 8.2, 10), _fp(o, 8.6, 21), hair_light, 1.2)
	# top-knot bun with teal scrunchie and gold leaf pin (sways on blink frame)
	_ellipse(_fp(o, 15, 3.2), Vector2(5.2, 4.0), hair_dark)
	_ellipse(_fp(o, 15, 3.2), Vector2(4.4, 3.3), hair)
	_ellipse(_fp(o, 13.6, 2.0), Vector2(2.0, 1.3), hair_light)
	_ellipse(_fp(o, 15, 6.0), Vector2(3.8, 1.1), Color(0.16, 0.42, 0.38))
	var pin_pos := _fp(o, 21, 4) if frame == 0 else _fp(o, 22, 3)
	var pin_ang := -35.0 if frame == 0 else -58.0
	_leaf(pin_pos, 6, 3, pin_ang, Color(0.85, 0.68, 0.35))
	_ellipse(pin_pos, Vector2(1.1, 1.1), Color(0.62, 0.30, 0.20))
	# side braid over her right shoulder, cream tie at the end
	for i in range(6):
		var bp := _fp(o, 21.5 + float(i % 2) * 0.7, 16.5 + float(i) * 2.1)
		var bc := hair_light if i % 2 == 0 else hair
		_ellipse(bp, Vector2(2.3, 1.7), bc)
	_ellipse(_fp(o, 22, 29.4), Vector2(2.1, 1.2), cream)
	_pixel_polygon(PackedVector2Array([_fp(o, 21, 30), _fp(o, 23.4, 30), _fp(o, 22.2, 32.4)]), hair_dark)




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

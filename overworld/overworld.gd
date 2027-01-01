extends Node2D
## Free movement, field interactions and encounters in Aurea Town and Route 1.

const Architecture := preload("res://overworld/architecture.gd")
const TILE := 32
const COLS := 48
const Frontier := preload("res://overworld/frontier.gd")
const ROWS := Frontier.ROWS
const WALK_TIME := 0.16
const RUN_TIME := 0.09
const SPAWN := Vector2i(8, 13)
const HOUSE_RECT := Rect2i(6, 3, 7, 5)  # lab footprint tiles (6..12, 3..7), matches drawn sprite px (193,94,224,168)
const LAB_DOOR := Vector2i(8, 7)
const SIGN_TILE := Vector2i(9, 12)
const NPC_TILE := Vector2i(10, 12)  # Professor Hawthorne
const SHOP_RECT := Rect2i(30, 22, 7, 5)  # tiles (30..36, 22..26), matches sprite px (961,702,224,168)
const SHOP_DOOR := Vector2i(32, 26)
const HOME_RECT := Rect2i(2, 22, 6, 4)  # small house sprite footprint
const HOME_DOOR := Vector2i(3, 25)
const EXIT_SIGN := Vector2i(9, 29)  # south gate to Route 1
const TRAINER_TILE := Vector2i(9, 35)  # Picnicker Lia, east of the Route 1 path
const BERRY_BUSHES := [Vector2i(25, 8), Vector2i(36, 13)]  # existing town bushes
const BERRY_REGROW_BATTLES := 3
const PLAYER_OUTLINE_WIDTH := 2
const PLAYER_OUTLINE_INNER := Color("fff1bb")
const PLAYER_OUTLINE_OUTER := Color("202d2b")
const MenuNav := preload("res://state/menu_navigation.gd")
const WalkingPose := preload("res://overworld/walking_pose.gd")
const FieldCompanion := preload("res://overworld/field_companion.gd")
const FieldGrass := preload("res://overworld/field_grass.gd")
const FieldGround := preload("res://overworld/field_ground.gd")
const ItemCatalog := preload("res://state/item_catalog.gd")
const ItemPanel := preload("res://overworld/item_panel.gd")

var tiles: Array = []  # Array of PackedStringArray, tiles[y][x]
var interactables: Dictionary = {}
var tex: Dictionary = {}

var player_tile := SPAWN
var player_pos := Vector2.ZERO  # feet pixel position
var facing_dir := Vector2i(0, 1)
var moving := false
var is_moving_free := false
var encounter_pending := false
var _walk_phase := 0.0
var _running := false
var _last_player_pos := Vector2.ZERO
var _companion := FieldCompanion.new()
var _field_grass := FieldGrass.new()
var _field_ground: FieldGround
var grass_time := 0.0  # seconds spent in tall grass (encounters need >= 2.5)
var grass_out_time := 0.0  # seconds since leaving grass; >0.5 resets grass_time
var grass_rustle_until := 0
var grace_steps := 4

var hud_layer: CanvasLayer
var money_label: Label
var hint: Label
var shop_panel: ItemPanel
var shop_open := false
var starter_panel: PanelContainer
var starter_open := false
var pause_panel: PanelContainer
var pause_body: Label
var pause_party_button: Button
var pause_bag_button: Button
var pause_open := false
var offer_open := false
var rest_open := false
var prev_escape := false
var wait_for_movement_release := false
var minimap_rect: TextureRect
var dialogue_open := false
var dialogue_callback: Callable
var speaker_label: Label
var portrait_rect: TextureRect
var blip_player: AudioStreamPlayer
var blip_streams: Dictionary = {}
var typing := false
var type_acc := 0.0
var type_chars := 0
var current_speaker := ""
const SPEAKER_NAMES := {"professor": "Professor Hawthorne", "you": "You", "sign": "Sign", "home": "Home", "lia": "Picnicker Lia"}
const TYPE_SPEED := 60.0  # characters per second
var dialogue_lines: Array = []
var dialogue_index := 0
var dialogue_panel: PanelContainer
var dialogue_label: Label
var camera: Camera2D
var walk_test_running := false
var prev_interact := false
var log_file: FileAccess
var _sprite_masks: Dictionary[Texture2D, BitMap] = {}
var _player_outlines: Dictionary[Texture2D, Texture2D] = {}


func _ready() -> void:
	_load_textures()
	_build_map()
	_field_ground = FieldGround.new()
	_field_ground.name = "Ground"
	add_child(_field_ground)
	_field_ground.build(tiles, COLS, tex, _field_grass, _tile_hash, _tallgrass_mask)
	player_tile = GameState.return_tile if _is_walkable(GameState.return_tile) else SPAWN
	if GameState.respawn_if_party_fainted():
		player_tile = GameState.return_tile
	player_pos = _tile_to_feet(player_tile)
	_last_player_pos = player_pos
	_companion.reset(player_pos)

	camera = $Camera2D
	camera.position = player_pos
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = COLS * TILE
	camera.limit_bottom = ROWS * TILE
	camera.reset_smoothing()
	camera.force_update_scroll()

	_build_dialogue_ui()
	_latch_menu_input()
	_open_log()
	_olog("overworld start, spawn=%s" % str(player_tile))
	if not GameState.cup.is_empty():
		# Prizes and streaks reach the save before the result is shown.
		_autosave("Summit Cup")
		Frontier.SummitCup.open(self)

	if OS.get_cmdline_user_args().has("--walk-test"):
		walk_test_running = true
		call_deferred("_walk_test")
	if OS.get_cmdline_user_args().has("--free-test"):
		walk_test_running = true
		call_deferred("_free_test")
	if OS.get_cmdline_user_args().has("--story-test"):
		walk_test_running = true
		call_deferred("_story_test")
	if OS.get_cmdline_user_args().has("--screenshot"):
		call_deferred("_take_screenshot")


func _open_log() -> void:
	DirAccess.make_dir_recursive_absolute("user://logs")
	log_file = FileAccess.open("user://logs/overworld.log", FileAccess.READ_WRITE)
	if log_file == null:
		log_file = FileAccess.open("user://logs/overworld.log", FileAccess.WRITE)
		if log_file != null:
			log_file.close()
			log_file = FileAccess.open("user://logs/overworld.log", FileAccess.READ_WRITE)
	if log_file != null:
		log_file.seek_end()


func _olog(msg: String) -> void:
	print("[overworld] ", msg)
	if log_file != null:
		log_file.seek_end()
		log_file.store_line("%s %s" % [Time.get_datetime_string_from_system(), msg])
		log_file.flush()


func _load_textures() -> void:
	for name in ["grass", "grass2", "flower", "path", "water0", "water1",
			"tree", "tree2", "tree3", "bush", "rock", "fence", "sign", "house", "shop_big", "house_big",
			"prof_down_0", "prof_down_1", "npc_down_0", "npc_down_1"]:
		tex[name] = load("res://assets/overworld/%s.png" % name)


# --------------------------------------------------------------------------
# Map construction
# --------------------------------------------------------------------------

func _set_tile(x: int, y: int, ch: String) -> void:
	tiles[y][x] = ch


func _set_rect(x: int, y: int, w: int, h: int, ch: String) -> void:
	for yy in range(y, y + h):
		for xx in range(x, x + w):
			tiles[yy][xx] = ch


func _build_map() -> void:
	tiles.clear()
	for y in range(ROWS):
		var row := PackedStringArray()
		row.resize(COLS)
		for x in range(COLS):
			row[x] = "."
		tiles.append(row)

	# Border forest (the south path gap at x=8 is carved below).
	for x in range(COLS):
		_set_tile(x, 0, "T")
		_set_tile(x, Frontier.START_ROW - 1, "T")
	for y in range(ROWS):
		_set_tile(0, y, "T")
		_set_tile(COLS - 1, y, "T")

	_set_rect(15, 6, 9, 7, "g")            # tall grass patch (notched edges below)
	for notch in [Vector2i(15, 6), Vector2i(23, 6), Vector2i(15, 12), Vector2i(23, 12),
			Vector2i(19, 6), Vector2i(15, 9), Vector2i(23, 10)]:
		_set_tile(notch.x, notch.y, ".")
	for tuft in [Vector2i(14, 8), Vector2i(24, 10), Vector2i(18, 13), Vector2i(21, 5)]:
		_set_tile(tuft.x, tuft.y, "g")
	_set_rect(38, 5, 7, 7, "w")            # pond
	for corner in [Vector2i(38, 5), Vector2i(44, 5), Vector2i(38, 11), Vector2i(44, 11)]:
		_set_tile(corner.x, corner.y, ".")
	for yy in range(4, 13):                # sandy shore ring around the pond
		for xx in range(37, 46):
			if tiles[yy][xx] == ".":
				_set_tile(xx, yy, "s")
	_set_rect(8, 8, 1, Frontier.START_ROW - 8, "p")  # house -> south exit -> Route 1
	_set_rect(3, 20, 42, 1, "p")           # horizontal path
	# tonal grass patches (darker grass texture clusters)
	_set_rect(18, 15, 3, 2, "d")
	_set_rect(24, 28, 4, 2, "d")
	_set_rect(12, 22, 3, 2, "d")

	for f in [Vector2i(5, 12), Vector2i(11, 17), Vector2i(17, 19), Vector2i(21, 21),
			Vector2i(29, 6), Vector2i(35, 18), Vector2i(43, 14), Vector2i(7, 26),
			Vector2i(18, 17), Vector2i(19, 17), Vector2i(18, 18), Vector2i(24, 29), Vector2i(25, 29)]:
		_set_tile(f.x, f.y, ",")
	# scatter trees kept >=3 tiles from the border forest (canopies overlap
	# the border row otherwise and merge into a ribbon)
	for t in [Vector2i(3, 3), Vector2i(15, 3), Vector2i(21, 4), Vector2i(26, 4), Vector2i(33, 3),
			Vector2i(45, 3), Vector2i(4, 10), Vector2i(13, 14), Vector2i(25, 13), Vector2i(34, 14),
			Vector2i(44, 16), Vector2i(5, 24), Vector2i(14, 26), Vector2i(22, 24), Vector2i(28, 25),
			Vector2i(40, 26), Vector2i(45, 28), Vector2i(18, 29), Vector2i(4, 17)]:
		_set_tile(t.x, t.y, "T")
	for b in [Vector2i(12, 5), Vector2i(25, 8), Vector2i(36, 13), Vector2i(17, 18),
			Vector2i(24, 22), Vector2i(42, 19), Vector2i(29, 17), Vector2i(32, 17), Vector2i(34, 17)]:
		_set_tile(b.x, b.y, "B")
	for r in [Vector2i(20, 15), Vector2i(27, 23), Vector2i(36, 28), Vector2i(12, 28), Vector2i(44, 24),
			Vector2i(36, 6), Vector2i(37, 12), Vector2i(28, 24)]:
		_set_tile(r.x, r.y, "r")
	for x in range(28, 36):                # fence row with a gap at x=31
		if x != 31:
			_set_tile(x, 16, "F")
	_set_rect(HOME_DOOR.x, 27, SHOP_DOOR.x - HOME_DOOR.x + 1, 1, "p")
	_set_tile(HOME_DOOR.x, HOME_DOOR.y + 1, "p")
	for x in range(3, 14):                # Route 1 gate fence (gap at x=8)
		if x != 8:
			_set_tile(x, 29, "F")
	# Route 1 (south of the gate): deeper grass patches either side of the path
	_set_rect(3, 33, 5, 5, "g")
	_set_rect(10, 34, 10, 5, "g")
	for t in [Vector2i(4, 31), Vector2i(13, 33), Vector2i(20, 36), Vector2i(23, 34),
			Vector2i(11, 33), Vector2i(17, 30), Vector2i(24, 37), Vector2i(12, 31)]:
		_set_tile(t.x, t.y, "T")
	for r in [Vector2i(11, 37), Vector2i(19, 32)]:
		_set_tile(r.x, r.y, "r")
	for b in [Vector2i(6, 32), Vector2i(21, 37)]:
		_set_tile(b.x, b.y, "B")
	# Low railings frame the bridge entrance without hiding it under canopies.
	_set_tile(7, Frontier.START_ROW - 1, "F")
	_set_tile(9, Frontier.START_ROW - 1, "F")
	Frontier.build(tiles, COLS)

	interactables = {
		SIGN_TILE: {"lines": [
			{"speaker": "sign", "text": "Welcome to Aurea Town."},
			{"speaker": "sign", "text": "Population: one player, one neighbor, and a lot of tall grass."}]},
		Vector2i(8, 7): {"lines": ["Locked."]},
		EXIT_SIGN: {"lines": [
			{"speaker": "sign", "text": "Route 1 ahead. The grass gets deeper — and so do the Pokémon."}]},
	}


func _char_at(t: Vector2i) -> String:
	if t.x < 0 or t.y < 0 or t.x >= COLS or t.y >= ROWS:
		return "T"
	return tiles[t.y][t.x]


func _is_walkable(t: Vector2i) -> bool:
	if t.x < 0 or t.y < 0 or t.x >= COLS or t.y >= ROWS:
		return false
	var on_building := HOUSE_RECT.has_point(t) or SHOP_RECT.has_point(t) or HOME_RECT.has_point(t)
	if (on_building and t != LAB_DOOR and t != SHOP_DOOR and t != HOME_DOOR) \
			or t == SIGN_TILE or t == NPC_TILE or t == EXIT_SIGN or t == TRAINER_TILE:
		return false
	return not Frontier.blocks(t) and _char_at(t) in [".", ",", "p", "g", "s", "d", "b", "c", "t", "a"]


func _tile_to_feet(t: Vector2i) -> Vector2:
	return Vector2(t.x * TILE + TILE * 0.5, t.y * TILE + 30.0)


# --------------------------------------------------------------------------
# Dialogue UI (screen-space via CanvasLayer)
# --------------------------------------------------------------------------

func _panel_style(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = Color(0.16, 0.15, 0.22)
	s.set_border_width_all(3)
	s.set_corner_radius_all(10)
	s.set_content_margin_all(12)
	return s


func _build_dialogue_ui() -> void:
	hud_layer = CanvasLayer.new()
	add_child(hud_layer)
	var layer := hud_layer
	dialogue_panel = PanelContainer.new()
	dialogue_panel.position = Vector2(16, 552)
	dialogue_panel.size = Vector2(1248, 168)
	dialogue_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.97, 0.94, 0.97)))
	dialogue_panel.visible = false
	layer.add_child(dialogue_panel)
	var dvbox := VBoxContainer.new()
	dvbox.add_theme_constant_override("separation", 4)
	dialogue_panel.add_child(dvbox)
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 10)
	portrait_rect = TextureRect.new()
	portrait_rect.custom_minimum_size = Vector2(40, 40)
	portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait_rect.visible = false
	header_row.add_child(portrait_rect)
	speaker_label = Label.new()
	speaker_label.add_theme_font_size_override("font_size", 22)
	speaker_label.add_theme_color_override("font_color", Color(0.35, 0.30, 0.55))
	speaker_label.visible = false
	header_row.add_child(speaker_label)
	dvbox.add_child(header_row)
	dialogue_label = Label.new()
	dialogue_label.add_theme_font_size_override("font_size", 24)
	dialogue_label.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	dialogue_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dvbox.add_child(dialogue_label)

	blip_player = AudioStreamPlayer.new()
	layer.add_child(blip_player)
	for voice in ["professor", "you", "sign", "home"]:
		var blip_path := "res://assets/audio/blip_%s.wav" % voice
		if ResourceLoader.exists(blip_path):
			blip_streams[voice] = load(blip_path)
	if blip_streams.has("you"):
		blip_streams["lia"] = blip_streams["you"]

	# Money HUD (top-right, always visible)
	var money_panel := PanelContainer.new()
	money_panel.position = Vector2(1040, 16)
	money_panel.size = Vector2(224, 48)
	money_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.97, 0.94, 0.92)))
	layer.add_child(money_panel)
	money_label = Label.new()
	money_label.add_theme_font_size_override("font_size", 24)
	money_label.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	money_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	money_panel.add_child(money_label)
	_refresh_money()

	_build_shop_ui(layer)
	_build_starter_ui(layer)

	# Use separate town and frontier views so paths stay readable.
	var minimap_panel := PanelContainer.new()
	minimap_panel.position = Vector2(16, 16)
	minimap_panel.size = Vector2(160, 140)
	minimap_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.97, 0.94, 0.92)))
	layer.add_child(minimap_panel)
	minimap_rect = TextureRect.new()
	minimap_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	minimap_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	minimap_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	minimap_rect.custom_minimum_size = Vector2(144, 120)
	minimap_panel.add_child(minimap_rect)
	_update_minimap()

	_build_pause_ui(layer)
	hint = Label.new()
	hint.position = Vector2(18, 656)
	hint.add_theme_stylebox_override("normal", _panel_style(Color("16343aeb")))
	hint.add_theme_font_size_override("font_size", 18)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hint)


func _update_minimap() -> void:
	var view_top := Frontier.START_ROW if player_tile.y >= Frontier.START_ROW else 0
	var view_end := ROWS if view_top > 0 else Frontier.START_ROW
	var img := Image.create(COLS, view_end - view_top, false, Image.FORMAT_RGB8)
	var colors := {
		".": Color(0.46, 0.78, 0.49), ",": Color(0.59, 0.82, 0.55), "p": Color(0.87, 0.78, 0.59),
		"g": Color(0.18, 0.39, 0.19), "w": Color(0.23, 0.46, 0.77), "T": Color(0.13, 0.31, 0.14),
		"B": Color(0.23, 0.49, 0.23), "r": Color(0.59, 0.59, 0.62), "F": Color(0.55, 0.38, 0.24),
		"d": Color(0.36, 0.62, 0.40), "s": Color(0.70, 0.67, 0.51),
	}
	for y in range(view_top, view_end):
		for x in range(COLS):
			var tile := Vector2i(x, y)
			var ch := _char_at(tile)
			img.set_pixel(x, y - view_top, Frontier.minimap_color(tile, ch, colors.get(ch, Color(0.46, 0.78, 0.49))))
	for rect in [HOUSE_RECT, SHOP_RECT, HOME_RECT]:
		for yy in range(rect.position.y, rect.position.y + rect.size.y):
			for xx in range(rect.position.x, rect.position.x + rect.size.x):
				if xx >= 0 and yy >= view_top and xx < COLS and yy < view_end:
					img.set_pixel(xx, yy - view_top, Color(0.85, 0.55, 0.42))
	img.set_pixel(player_tile.x, player_tile.y - view_top, Color(1.0, 0.95, 0.45))
	minimap_rect.texture = ImageTexture.create_from_image(img)


func _menu_button(text: String, color := Color("f5efda")) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 20)
	for mode in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		var tint := color
		if mode == "hover":
			tint = color.lerp(Color("ffcc69"), 0.45)
		elif mode in ["pressed", "hover_pressed"]:
			tint = Color("fdb954")
		elif mode == "disabled":
			tint = Color("e5e9de")
		var style := _panel_style(tint)
		style.set_content_margin_all(5)
		style.set_border_width_all(2)
		style.border_color = Color("8c9f94") if mode == "disabled" else Color("21423c")
		button.add_theme_stylebox_override(mode, style)
		var key: String = "font_color" if mode == "normal" else "font_" + mode + "_color"
		button.add_theme_color_override(key, Color("657268") if mode == "disabled" else Color("173735"))
	button.add_theme_color_override("font_focus_color", Color("173735"))
	MenuNav.style_button(button)
	return button


func _build_pause_ui(layer: CanvasLayer) -> void:
	pause_panel = PanelContainer.new()
	pause_panel.position = Vector2(352, 40)
	pause_panel.size = Vector2(576, 640)
	pause_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.97, 0.94, 0.98)))
	pause_panel.visible = false
	layer.add_child(pause_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pause_panel.add_child(vbox)
	var title := Label.new()
	title.text = "Menu   /   " + GameState.profile_name
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	vbox.add_child(title)
	pause_body = Label.new()
	pause_body.add_theme_font_size_override("font_size", 20)
	pause_body.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	pause_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pause_body.custom_minimum_size = Vector2(0, 245)
	pause_body.text = _pause_text()
	vbox.add_child(pause_body)
	GameAudio.settings_changed.connect(func() -> void:
		if pause_open:
			pause_body.text = _pause_text()
	)
	for spec in [["Resume", "_close_pause"], ["Party & PC", "_show_party_summary"], ["Bag", "_show_bag_summary"], ["Field Journal", "_show_journal"], ["Save", "_do_save"], ["Font · " + GameFont.selected, "_cycle_font"], ["Save & Switch Player", "_save_and_switch"]]:
		var b := _menu_button(String(spec[0]), Color("d2eee3") if spec[0] == "Save" else Color.WHITE)
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 20)
		if spec[1] == "_cycle_font":
			b.pressed.connect(_cycle_font.bind(b))
		else:
			b.pressed.connect(Callable(self, String(spec[1])))
		vbox.add_child(b)
		if spec[1] == "_show_party_summary":
			pause_party_button = b
		elif spec[1] == "_show_bag_summary":
			pause_bag_button = b


func _cycle_font(button: Button) -> void:
	GameFont.cycle()
	button.text = "Font · " + GameFont.selected


func _escape_pressed() -> bool:
	var now := Input.is_key_pressed(KEY_ESCAPE)
	var pressed := now and not prev_escape
	prev_escape = now
	return pressed


func _open_pause() -> void:
	_confirm()
	pause_open = true
	pause_panel.visible = true
	pause_body.text = _pause_text()
	MenuNav.focus_first(pause_panel)


func _close_pause() -> void:
	_confirm()
	pause_open = false
	pause_panel.visible = false
	_latch_menu_input()


func _confirm() -> void:
	GameAudio.play_effect("confirm")


func _autosave(reason: String) -> void:
	GameState.return_tile = player_tile
	var ok := GameState.autosave()
	_olog("autosave (%s): %s tile=%s" % [reason, "ok" if ok else "skipped/failed", str(player_tile)])


func _pause_text() -> String:
	var badge := "Grove" if GameState.has_first_badge else "0/2"
	if Frontier.SUMMIT_LEADER in GameState.defeated_trainers:
		badge = "Grove + Tide"
	var band := "Ready" if GameState.dynamax_unlocked else "Locked"
	var music := "On" if GameAudio.music_enabled else "Off"
	var sound := "Muted" if GameAudio.muted else "On"
	return "\n".join([
		_objective(),
		"",
		"Badges: %s   ·   Dynamax Band: %s" % [badge, band],
		"F7 Music: %s   ·   F8 Sound: %s" % [music, sound],
		"",
		"WASD / arrows  ·  Shift to run",
		"E to interact  ·  Esc for menu",
	])


func _objective() -> String:
	if GameState.party.is_empty():
		return "Talk to Professor Hawthorne beside the town sign to choose your first partner."
	if GameState.quest_stage == 2:
		if GameState.total_caught > GameState.quest_baseline_caught:
			return "Report your catch to Professor Hawthorne beside the town sign."
		return "Catch a wild Pokémon in the tall grass east of the lab, then report to Professor Hawthorne."
	if GameState.quest_stage < 3:
		return "Catch a wild Pokémon in the tall grass east of the lab, then report to Professor Hawthorne."
	if GameState.has_first_badge:
		return Frontier.objective()
	if GameState.defeated_trainers.has("lia_route1"):
		return "Enter the lab and challenge Gym Leader Fern for the Grove Badge."
	return "Head south to Route 1 and challenge Picnicker Lia. Train in the grass first if you need more moves."


func _berry_key(tile: Vector2i) -> String:
	return "%d,%d" % [tile.x, tile.y]


func _berry_last_harvest(tile: Vector2i) -> int:
	return int(GameState.harvests.get(_berry_key(tile), -1))


func _berry_ready(tile: Vector2i) -> bool:
	if not BERRY_BUSHES.has(tile):
		return false
	var last := _berry_last_harvest(tile)
	return last < 0 or GameState.battles_completed - last >= BERRY_REGROW_BATTLES


func _gather_berries(tile: Vector2i) -> void:
	if not _berry_ready(tile):
		var remaining := BERRY_REGROW_BATTLES - (GameState.battles_completed - _berry_last_harvest(tile))
		_show_dialogue(["The berries need a little longer. Finish %d more battle%s to pick them again." % [remaining, "s" if remaining != 1 else ""]])
		return
	if not GameState.add_item("berry"):
		_show_dialogue(["Your bag is full."])
		return
	GameState.harvests[_berry_key(tile)] = GameState.battles_completed
	_confirm()
	_autosave("berry harvest")
	_olog("harvested a berry at %s (battles=%d)" % [str(tile), GameState.battles_completed])
	_show_dialogue(["You put a Ripe Berry in your Bag. The Mart buys them for ₽%d. This bush will regrow after %d completed battles." % [
		ItemCatalog.sale_price("berry"), BERRY_REGROW_BATTLES,
	]])


func _show_party_summary() -> void:
	_confirm()
	if GameState.party.is_empty():
		pause_body.text = _pause_text()
		return
	pause_panel.hide()
	var panel := preload("res://overworld/party_panel.gd").new()
	hud_layer.add_child(panel)
	panel.tree_exited.connect(func() -> void:
		if not is_inside_tree():
			return
		_latch_menu_input()
		pause_panel.show()
		MenuNav.focus_first(pause_panel, pause_party_button)
		_autosave("closing Party & PC")
	)


func _show_journal() -> void:
	_confirm()
	var source := get_viewport().gui_get_focus_owner() as BaseButton
	pause_panel.hide()
	var journal := preload("res://overworld/field_journal.gd").new()
	add_child(journal)
	journal.prize_claimed.connect(_autosave.bind("claiming journal prize"))
	journal.tree_exited.connect(func() -> void:
		if not is_inside_tree():
			return
		_latch_menu_input()
		pause_panel.show()
		MenuNav.focus_first(pause_panel, source)
		_autosave("closing journal")
	)


func _show_bag_summary() -> void:
	_confirm()
	pause_panel.hide()
	shop_panel.open_bag()

func _do_save() -> void:
	GameState.return_tile = player_tile
	_confirm()
	pause_body.text = "Saved for %s!" % GameState.profile_name if GameState.save_game() else "Save failed."
	_olog("saved game (money=%d, party=%d)" % [GameState.money, GameState.party.size()])


func _save_and_switch() -> void:
	GameState.return_tile = player_tile
	if not GameState.save_game():
		pause_body.text = "Could not save. You are still playing as %s." % GameState.profile_name
		return
	_confirm()
	if get_tree().change_scene_to_file("res://overworld/start_menu.tscn") != OK:
		pause_body.text = "Game saved, but the start menu could not open."


func _refresh_money() -> void:
	if money_label != null:
		money_label.text = "₽ %d" % GameState.money


func _build_shop_ui(layer: CanvasLayer) -> void:
	shop_panel = ItemPanel.new()
	shop_panel.hide()
	shop_panel.closed.connect(_close_item_panel)
	shop_panel.changed.connect(_item_panel_changed)
	layer.add_child(shop_panel)


func _open_shop() -> void:
	_confirm()
	shop_open = true
	shop_panel.open_shop()
	_olog("shop opened (money=%d)" % GameState.money)


func _close_item_panel() -> void:
	_confirm()
	shop_panel.hide()
	_latch_menu_input()
	if shop_open:
		shop_open = false
	else:
		pause_panel.show()
		MenuNav.focus_first(pause_panel, pause_bag_button)


func _item_panel_changed(reason: String) -> void:
	_confirm()
	_refresh_money()
	_autosave(reason)

func _build_starter_ui(layer: CanvasLayer) -> void:
	starter_panel = PanelContainer.new()
	starter_panel.position = Vector2(200, 164)
	starter_panel.size = Vector2(880, 392)
	starter_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.97, 0.94, 0.98)))
	starter_panel.visible = false
	layer.add_child(starter_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	starter_panel.add_child(vbox)
	var title := Label.new()
	title.text = "Choose your partner"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 29)
	title.add_theme_color_override("font_color", Color("173735"))
	vbox.add_child(title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)
	var note := Label.new()
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 19)
	note.add_theme_color_override("font_color", Color("39615a"))
	var colors := {"Fire": Color("ffd6be"), "Grass": Color("cdedc2"), "Water": Color("bfebfa")}
	for species in ["Scorbunny", "Grookey", "Sobble"]:
		var d: Dictionary = GameState.STARTERS[species]
		var card := _menu_button(species + "   ·   Lv. 5", colors[d.type])
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.y = 245
		card.icon = load("res://assets/sprites/front/%s.png" % species.to_lower())
		card.expand_icon = true
		card.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		card.tooltip_text = "%s type  ·  %s\n%s" % [d.type, d.ability, ", ".join(d.moves)]
		card.focus_entered.connect(func() -> void: note.text = card.tooltip_text.replace("\n", "  ·  "))
		card.pressed.connect(_choose_starter.bind(species))
		row.add_child(card)
		var tag := TextureRect.new()
		tag.position = Vector2(12, 12)
		tag.size = Vector2(64, 28)
		tag.texture = load("res://assets/types/%s.png" % String(d.type).to_lower())
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(tag)
	vbox.add_child(note)


func _show_dialogue(lines: Array, callback: Callable = Callable()) -> void:
	dialogue_lines = lines
	dialogue_index = 0
	dialogue_open = true
	dialogue_callback = callback
	current_speaker = ""
	_set_speaker("")
	dialogue_panel.visible = true
	_apply_line()


func _apply_line() -> void:
	var line: Variant = dialogue_lines[dialogue_index]
	var text := ""
	if line is Dictionary:
		if line.has("speaker"):
			_set_speaker(String(line["speaker"]))
		text = String(line.get("text", ""))
	else:
		text = String(line)
	dialogue_label.text = text
	dialogue_label.visible_characters = 0
	type_acc = 0.0
	type_chars = 0
	typing = true
	_olog("dialogue[%s]: %s" % [current_speaker, text])


func _set_speaker(key: String) -> void:
	current_speaker = key
	var trainer: Dictionary = Frontier.TRAINERS.get(key, {})
	var display := String(SPEAKER_NAMES.get(key, trainer.get("name", "")))
	speaker_label.text = display
	speaker_label.visible = display != ""
	var portrait: Texture2D = null
	match key:
		"professor":
			portrait = tex.get("prof_down_0")
		"lia":
			portrait = tex.get("npc_down_0")
		"you":
			portrait = WalkingPose.texture(Vector2i.DOWN, 0.0, false, false)
		"sign":
			portrait = tex.get("sign")
		"home":
			portrait = tex.get("house")
		_:
			if not trainer.is_empty():
				portrait = Frontier.Portraits.texture(key)
	if portrait != null:
		portrait_rect.texture = portrait
		portrait_rect.visible = true
	else:
		portrait_rect.visible = false


func _play_blip() -> void:
	var voice := "you" if Frontier.TRAINERS.has(current_speaker) else current_speaker
	if DisplayServer.get_name() != "headless" and blip_streams.has(voice):
		blip_player.stream = blip_streams[voice]
		blip_player.pitch_scale = randf_range(0.96, 1.05)
		blip_player.play()


func _advance_dialogue() -> void:
	dialogue_index += 1
	if dialogue_index >= dialogue_lines.size():
		dialogue_open = false
		typing = false
		dialogue_panel.visible = false
		var cb := dialogue_callback
		dialogue_callback = Callable()
		if cb.is_valid():
			cb.call()
	else:
		_apply_line()


func _interact_pressed() -> bool:
	var now := Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_SPACE) \
		or Input.is_key_pressed(KEY_ENTER) or Input.is_key_pressed(KEY_KP_ENTER) or Input.is_key_pressed(KEY_Z)
	var pressed := now and not prev_interact
	prev_interact = now
	return pressed


func _interact() -> void:
	var target := player_tile + facing_dir
	if target == NPC_TILE:
		_talk_professor()
	elif target == TRAINER_TILE:
		_talk_trainer()
	elif target == SHOP_DOOR:
		_open_shop()
	elif target == LAB_DOOR:  # lab front door -> interior
		_enter_lab()
	elif target == HOME_DOOR:
		_rest_at_home()
	elif BERRY_BUSHES.has(target):
		_gather_berries(target)
	elif Frontier.interact(self, target):
		return
	elif interactables.has(target):
		_confirm()
		_show_dialogue(interactables[target]["lines"])


func _rest_at_home(location: String = GameState.HEALING_HOME) -> void:
	if rest_open:
		return
	if GameState.party.is_empty():
		_show_dialogue(["A warm bed awaits. Meet Professor Hawthorne to choose your partner first."])
		return
	rest_open = true
	var sequence := preload("res://overworld/rest_sequence.gd").new()
	add_child(sequence)
	await sequence.play()
	sequence.queue_free()
	GameState.rest_at_healing_location(location)
	_autosave("rest")
	rest_open = false
	_latch_menu_input()


func _talk_professor() -> void:
	_confirm()
	match GameState.quest_stage:
		0:
			_show_dialogue([
				{"speaker": "professor", "text": "Oh! There you are. I was wondering when you'd visit Aurea Town."},
				{"speaker": "professor", "text": "I'm Professor Hawthorne. I study wild Pokémon."},
				{"speaker": "you", "text": "Um. Okay…?"},
				{"speaker": "professor", "text": "I'd like to entrust you with a partner — but manual labor first. Choose one:"},
			], Callable(self, "_open_starter_choice"))
		2:
			if GameState.total_caught > GameState.quest_baseline_caught:
				GameState.quest_stage = 3
				GameState.money += 2000
				GameState.ball_counts["poke"] = int(GameState.ball_counts["poke"]) + 5
				_refresh_money()
				_autosave("quest complete")
				_olog("quest complete: +₽2000, +5 Poké Balls")
				_show_dialogue([
					{"speaker": "professor", "text": "A Pokémon caught, just as asked. Splendid work!"},
					{"speaker": "you", "text": "Here you go, Professor."},
					{"speaker": "professor", "text": "Here's ₽2000 for the road, and 5 more Poké Balls. You'll need them."},
					{"speaker": "professor", "text": "The Mart east of the square sells more. Route 1 lies south through the gate."},
				])
			elif GameState.ball_counts.values().all(func(count): return int(count) == 0):
				GameState.ball_counts["poke"] = 5
				_autosave("ball refill")
				_show_dialogue([{"speaker": "professor", "text": "Out of Poké Balls? Here are five more. Try weakening your target first."}])
			else:
				_show_dialogue([
					{"speaker": "professor", "text": "The tall grass east of the path is full of wild Pokémon."},
					{"speaker": "professor", "text": "Weaken one, then throw a Poké Ball — BAG menu, bottom right of the battle box."},
					{"speaker": "professor", "text": "Bring me back word once you've caught one."},
				])
		_:
			_show_dialogue([
				{"speaker": "professor", "text": "Route 1 heads south through the gate. The grass gets deeper — so do the Pokémon."},
				{"speaker": "professor", "text": "Money: ₽%d. Don't spend it all in one place." % GameState.money},
			])


func _talk_trainer() -> void:
	_confirm()
	if GameState.quest_stage < 3:
		_show_dialogue([{"speaker": "lia", "text": "Hi! I'd love to battle, but finish the professor's catch errand and report back to him in town first."}])
		return
	if not GameState.has_usable_party():
		_show_dialogue([{"speaker": "lia", "text": "Bring a partner first! Ask the professor by the sign in town."}])
		return
	var greeting := "Up for a rematch? I've been training!" if GameState.defeated_trainers.has("lia_route1") else "Hi! Ready for a quick battle? My Pokémon hate losing."
	_show_dialogue([{"speaker": "lia", "text": greeting}], _offer_lia_battle)


func _offer_lia_battle() -> void:
	var rematch := GameState.defeated_trainers.has("lia_route1")
	_offer_battle({
		"name": "Picnicker Lia",
		"id": "lia_route1",
		"reward": 200 if rematch else 300,
		"team": [
			{"name": "Rookidee", "species": "Rookidee", "ability": "Keen Eye", "moves": ["Peck", "Leer"], "nature": "Jolly", "evs": {}, "level": 8 if rematch else 4},
			{"name": "Yamper", "species": "Yamper", "ability": "Ball Fetch", "moves": ["Tackle", "Nuzzle"], "nature": "Adamant", "evs": {}, "level": 8 if rematch else 5},
		],
	})


## `options` also carries `accepted` and `declined` callables for prompts where
## each answer has its own outcome.
func _offer_battle(data: Dictionary, wild := false, options := {}) -> void:
	if offer_open:
		return
	offer_open = true
	var prompt := preload("res://overworld/battle_offer.gd").new()
	add_child(prompt)
	prompt.present(self, data, wild, options)
	var accepted: bool = await prompt.decided
	var cancelled: bool = prompt.cancelled
	prompt.queue_free()
	offer_open = false
	_latch_menu_input()
	if not accepted:
		encounter_pending = false
		grace_steps = 4
		if options.has("declined") and not cancelled:
			options["declined"].call()
		return
	if options.has("accepted"):
		options["accepted"].call()
	if options.get("no_battle", false):
		return
	if wild:
		GameState.pending_wild = data
	else:
		GameState.pending_trainer = data
	GameState.return_tile = player_tile
	encounter_pending = true
	get_tree().change_scene_to_file.call_deferred("res://battle/battle.tscn")


func _enter_lab() -> void:
	_confirm()
	GameState.return_tile = Vector2i(8, 8)
	_olog("entered lab house")
	get_tree().change_scene_to_file("res://overworld/interior.tscn")


func _open_starter_choice() -> void:
	starter_open = true
	starter_panel.visible = true
	MenuNav.focus_first(starter_panel)
	_olog("starter choice opened")


func _close_starter_choice() -> void:
	starter_open = false
	starter_panel.hide()
	_latch_menu_input()


func _choose_starter(species: String) -> void:
	GameState.add_starter(species)
	GameState.quest_stage = 2
	GameState.quest_baseline_caught = GameState.total_caught
	_confirm()
	_autosave("starter chosen")
	_close_starter_choice()
	_olog("chose starter %s (quest stage 2: catch one for the Professor)" % species)
	_show_dialogue([
		{"speaker": "professor", "text": "A fine partner! %s will watch your back." % species},
		{"speaker": "professor", "text": "Now: catch me any wild Pokémon from the tall grass. That is the errand."},
	])


# --------------------------------------------------------------------------
# Movement
# --------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if walk_test_running:
		return
	var handled := false
	if pause_open and pause_panel.visible:
		handled = MenuNav.handle_key(event, pause_panel, _close_pause)
	elif shop_panel.visible:
		handled = shop_panel.handle_key(event)
	elif starter_open:
		handled = MenuNav.handle_key(event, starter_panel, _close_starter_choice)
	if handled:
		_interact_pressed()
		_escape_pressed()


func _latch_menu_input() -> void:
	_interact_pressed()
	_escape_pressed()
	wait_for_movement_release = MenuNav.movement_pressed()


func _physics_process(delta: float) -> void:
	if walk_test_running:
		return
	is_moving_free = false
	if rest_open or offer_open:
		return
	var escape_now := _escape_pressed()
	var interact_now := _interact_pressed()
	if pause_open or shop_open or starter_open:
		return
	if escape_now and not (dialogue_open or encounter_pending):
		_open_pause()
		return
	if dialogue_open:
		if interact_now:
			if typing:
				typing = false
				dialogue_label.visible_characters = -1
			else:
				_advance_dialogue()
		return
	if encounter_pending:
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


func _free_step(wish: Vector2, delta: float) -> void:
	if absf(wish.x) > absf(wish.y):
		facing_dir = Vector2i(1 if wish.x > 0.0 else -1, 0)
	elif absf(wish.y) > 0.001:
		facing_dir = Vector2i(0, 1 if wish.y > 0.0 else -1)
	_running = Input.is_key_pressed(KEY_SHIFT)
	var speed := 175.0 if _running else 100.0
	var step := wish * speed * delta
	var before := player_pos
	var try_x := player_pos + Vector2(step.x, 0.0)
	if not _collides(try_x):
		player_pos.x = try_x.x
	var try_y := player_pos + Vector2(0.0, step.y)
	if not _collides(try_y):
		player_pos.y = try_y.y
	var moved_by := player_pos - before
	if moved_by.length() > 0.01:
		is_moving_free = true
		var new_tile := _tile_of_pos(player_pos)
		if _char_at(new_tile) == "g":
			grass_rustle_until = maxi(grass_rustle_until, Time.get_ticks_msec() + 175)
		if new_tile != player_tile:
			var old_tile := player_tile
			player_tile = new_tile
			_update_minimap()
			_on_enter_tile(old_tile, new_tile)


func _tile_of_pos(pos: Vector2) -> Vector2i:
	var tx := clampi(int(floor(pos.x / TILE)), 0, COLS - 1)
	var ty := clampi(int(floor((pos.y - 6.0) / TILE)), 0, ROWS - 1)
	return Vector2i(tx, ty)


func _feet_rect(pos: Vector2) -> Rect2:
	return Rect2(pos.x - 9, pos.y - 10, 18, 10)


func _collides(pos: Vector2) -> bool:
	var r := _feet_rect(pos)
	if r.position.x < 0.0 or r.position.y < 0.0 \
			or r.position.x + r.size.x > COLS * TILE or r.position.y + r.size.y > ROWS * TILE:
		return true
	var x0 := int(floor(r.position.x / TILE))
	var x1 := int(floor((r.position.x + r.size.x - 0.01) / TILE))
	var y0 := int(floor(r.position.y / TILE))
	var y1 := int(floor((r.position.y + r.size.y - 0.01) / TILE))
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			if not _is_walkable(Vector2i(tx, ty)):
				return true
	return false


func _on_enter_tile(old_tile: Vector2i, new_tile: Vector2i) -> void:
	# Door tiles are walkable entry points: stepping onto one triggers it.
	if new_tile == LAB_DOOR and not walk_test_running:
		_enter_lab()
	elif new_tile == SHOP_DOOR:
		_open_shop()
	elif new_tile == HOME_DOOR:
		_rest_at_home()
	var on_grass_before := _char_at(old_tile) == "g"
	var on_grass := _char_at(new_tile) == "g"
	if on_grass:
		grass_rustle_until = Time.get_ticks_msec() + 700
		if not on_grass_before:
			_olog("entered tall grass at %s" % str(new_tile))
		if GameState.party.is_empty():
			if not on_grass_before:
				_show_dialogue([{"speaker": "you", "text": "Wild Pokémon rustle in the grass… I need a partner first. Professor Hawthorne, by the house."}])
		elif not walk_test_running and grass_time >= 2.5 and _encounter_roll():
			_trigger_encounter()


func _trigger_encounter() -> void:
	encounter_pending = true
	grass_rustle_until = Time.get_ticks_msec() + 1000
	_olog("wild encounter! (%s)" % str(player_tile))
	grace_steps = 4
	await get_tree().create_timer(0.55).timeout
	_offer_battle(_roll_wild(), true)


func _try_move(dir: Vector2i) -> void:
	facing_dir = dir
	var target := player_tile + dir
	if not _is_walkable(target):
		return
	moving = true
	var old_tile := player_tile
	_running = Input.is_key_pressed(KEY_SHIFT)
	var duration := RUN_TIME if _running else WALK_TIME
	var tween := create_tween()
	tween.tween_property(self, "player_pos", _tile_to_feet(target), duration).set_trans(Tween.TRANS_LINEAR)
	await tween.finished
	player_tile = target
	moving = false
	_update_minimap()
	_on_enter_tile(old_tile, target)


# Emerald Route 102 land slots (pret/pokeemerald wild_encounters.json):
# slot odds 20/20/10/10/10/10/5/5/4/4/1/1 -> species 30/30/20/15/4/1.
const SLOT_ODDS := [20, 20, 10, 10, 10, 10, 5, 5, 4, 4, 1, 1]
const ROUTE102_SLOTS := [
	{"species": "Poochyena", "level": 3, "ability": "Run Away", "moves": ["Tackle"]},
	{"species": "Wurmple", "level": 3, "ability": "Shield Dust", "moves": ["Tackle", "String Shot"]},
	{"species": "Poochyena", "level": 4, "ability": "Run Away", "moves": ["Tackle", "Howl"]},
	{"species": "Wurmple", "level": 4, "ability": "Shield Dust", "moves": ["String Shot", "Poison Sting"]},
	{"species": "Lotad", "level": 3, "ability": "Swift Swim", "moves": ["Astonish"]},
	{"species": "Lotad", "level": 4, "ability": "Swift Swim", "moves": ["Astonish", "Growl"]},
	{"species": "Zigzagoon", "level": 3, "ability": "Pickup", "moves": ["Tackle", "Growl"]},
	{"species": "Zigzagoon", "level": 3, "ability": "Pickup", "moves": ["Tackle", "Growl"]},
	{"species": "Zigzagoon", "level": 4, "ability": "Pickup", "moves": ["Tackle", "Growl"]},
	{"species": "Ralts", "level": 4, "ability": "Synchronize", "moves": ["Disarming Voice", "Growl"]},
	{"species": "Zigzagoon", "level": 4, "ability": "Pickup", "moves": ["Tackle", "Growl"]},
	{"species": "Seedot", "level": 3, "ability": "Chlorophyll", "moves": ["Absorb", "Tackle"]},
]

# Route 1 pool (south of the gate, y >= 30), weighted with SLOT_ODDS:
# Rookidee/Yamper 30% each, Chewtle 20%, rarer Poochyena/Zigzagoon/Lotad/
# Seedot, and Wurmple/Ralts at 1% each. Abilities and moves are taken from
# data/cache/progression.json and are learned by the encountered level.
const ROUTE1_SLOTS := [
	{"species": "Rookidee", "level": 3, "ability": "Keen Eye", "moves": ["Peck", "Power Trip"]},
	{"species": "Yamper", "level": 3, "ability": "Ball Fetch", "moves": ["Tackle", "Nuzzle"]},
	{"species": "Chewtle", "level": 3, "ability": "Strong Jaw", "moves": ["Tackle", "Water Gun"]},
	{"species": "Rookidee", "level": 4, "ability": "Keen Eye", "moves": ["Peck", "Power Trip"]},
	{"species": "Yamper", "level": 4, "ability": "Ball Fetch", "moves": ["Tackle", "Nuzzle"]},
	{"species": "Chewtle", "level": 4, "ability": "Strong Jaw", "moves": ["Tackle", "Water Gun"]},
	{"species": "Poochyena", "level": 3, "ability": "Run Away", "moves": ["Tackle", "Howl"]},
	{"species": "Zigzagoon", "level": 3, "ability": "Pickup", "moves": ["Tackle", "Sand Attack"]},
	{"species": "Lotad", "level": 4, "ability": "Swift Swim", "moves": ["Astonish", "Absorb"]},
	{"species": "Seedot", "level": 4, "ability": "Chlorophyll", "moves": ["Tackle", "Absorb"]},
	{"species": "Ralts", "level": 4, "ability": "Synchronize", "moves": ["Disarming Voice", "Confusion"]},
	{"species": "Wurmple", "level": 3, "ability": "Shield Dust", "moves": ["Tackle", "String Shot"]},
]


func _route_level_offset() -> int:
	# Route 1 starts two levels hotter than town, a little hotter still
	# once Lia has been beaten, and one more after the first badge.
	var offset := 2
	if GameState.defeated_trainers.has("lia_route1"):
		offset += 1
	if GameState.has_first_badge:
		offset += 1
	return offset


func _roll_wild() -> Dictionary:
	var wild := _pick_encounter()
	wild.moves = GameState.MoveTutor.encounter_moves(wild, GameState.progression)
	return wild


func _pick_encounter() -> Dictionary:
	if player_tile.y >= Frontier.START_ROW:
		return Frontier.roll_wild(player_tile)
	# Town (y < 30) keeps ROUTE102_SLOTS and the original roll order exactly
	# (seeded journey: seed 136 at (18,10) -> Poochyena Lv3, as before).
	var on_route1 := player_tile.y >= 30
	var slots: Array = ROUTE1_SLOTS if on_route1 else ROUTE102_SLOTS
	var roll := randi_range(1, 100)
	var acc := 0
	var picked: Dictionary = slots[0]
	for i in range(slots.size()):
		acc += SLOT_ODDS[i]
		if roll <= acc:
			picked = slots[i]
			break
	var level_offset := _route_level_offset() if on_route1 else 0
	var natures := ["Hardy", "Jolly", "Adamant", "Timid", "Modest", "Calm"]
	return {
		"name": picked["species"],
		"shiny": randi_range(1, 400) == 1,
		"species": picked["species"],
		"ability": picked["ability"],
		"moves": picked["moves"].duplicate(),
		"nature": natures[randi_range(0, natures.size() - 1)],
		"evs": {},
		"level": int(picked["level"]) + level_offset,
	}


func _encounter_roll() -> bool:
	# Emerald step check: base rate 20 x16 = 320, rolled mod 2880 (~11.1%),
	# with lead-ability modifiers and a 4-step grace after each battle.
	if grace_steps > 0:
		grace_steps -= 1
		return false
	var mult := 1.0
	if not GameState.party.is_empty():
		var ab := String(GameState.party[0].get("ability", "")).to_lower()
		if ab == "illuminate":
			mult = 2.0
		elif ab == "stench" or ab == "white smoke":
			mult = 0.5
	return randi_range(0, 2879) < int(320.0 * mult)

func _process(delta: float) -> void:
	_update_actor_motion()
	var tick := Time.get_ticks_msec()
	_field_ground.refresh(get_canvas_transform().affine_inverse() * get_viewport_rect(), tick)
	queue_redraw()
	hint.visible = not (rest_open or offer_open or dialogue_open or starter_open or pause_open or shop_open or encounter_pending)
	if hint.visible:
		var target := player_tile + facing_dir
		var frontier_hint := Frontier.interaction_hint(target)
		if BERRY_BUSHES.has(target):
			hint.text = "E  Gather berries" if _berry_ready(target) else "E  Check berry bush (regrowing)"
		elif target in [NPC_TILE, TRAINER_TILE, SIGN_TILE, EXIT_SIGN, LAB_DOOR, SHOP_DOOR, HOME_DOOR]:
			hint.text = "E   Interact"
		elif not frontier_hint.is_empty():
			hint.text = frontier_hint
		else:
			hint.hide()
	# Grass timer: builds while standing/walking in tall grass; leaving
	# grass for over 0.5s resets it (brief edge hops don't).
	if pause_open or shop_open or starter_open or offer_open or rest_open:
		return
	if _char_at(player_tile) == "g":
		grass_time += delta
		grass_out_time = 0.0
	else:
		grass_out_time += delta
		if grass_out_time > 0.5:
			grass_time = 0.0
	if dialogue_open and typing:
		type_acc += delta * TYPE_SPEED
		var new_chars := int(type_acc)
		if new_chars > type_chars:
			if int(new_chars / 2) != int(type_chars / 2):
				_play_blip()
			type_chars = new_chars
			dialogue_label.visible_characters = mini(type_chars, dialogue_label.text.length())
			if type_chars >= dialogue_label.text.length():
				typing = false
				dialogue_label.visible_characters = -1
	camera.position = player_pos


func _update_actor_motion() -> void:
	var distance := _last_player_pos.distance_to(player_pos)
	_last_player_pos = player_pos
	if distance > FieldCompanion.TELEPORT_DISTANCE:
		_walk_phase = 0.0
	elif distance > 0.0:
		var stride_length := 54.0 if _running else 48.0
		_walk_phase = fposmod(_walk_phase + distance / stride_length, 1.0)
	_companion.update(GameState.party, player_pos, is_moving_free or moving)


# --------------------------------------------------------------------------
# Drawing (ground pass, then y-sorted objects/player)
# --------------------------------------------------------------------------

func _draw() -> void:
	# Only draw the camera region plus a margin for overhanging canopies.
	var area := (get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(112.0)
	var columns := range(maxi(0, floori(area.position.x / TILE)), mini(COLS, ceili(area.end.x / TILE)))
	var rows := range(maxi(0, floori(area.position.y / TILE)), mini(ROWS, ceili(area.end.y / TILE)))
	var drawables: Array[Dictionary] = []
	# House (5x4 tiles, door tile (8,7) is inside its blocked rect).
	drawables.append({
		"y": float((HOUSE_RECT.position.y + HOUSE_RECT.size.y) * TILE),
		"tex": tex["house_big"], "building": "lab",
		"rect": Rect2(193, 94, 224, 168),
		"shadow": {"rx": 70.0, "ry": 12.0},
		"depth_priority": -1,
	})
	drawables.append({
		"y": float((SHOP_RECT.position.y + SHOP_RECT.size.y) * TILE),
		"tex": tex["shop_big"], "building": "mart",
		"rect": Rect2(961, 702, 224, 168),
		"shadow": {"rx": 70.0, "ry": 12.0},
		"depth_priority": -1,
	})
	drawables.append({
		"y": float((HOME_RECT.position.y + HOME_RECT.size.y) * TILE),
		"tex": tex["house"], "building": "home",
		"rect": Rect2(HOME_RECT.position.x * TILE - 8, HOME_RECT.position.y * TILE - 10, 176, 144),
		"shadow": {"rx": 70.0, "ry": 12.0},
		"depth_priority": -1,
	})
	for y: int in rows:
		for x: int in columns:
			var ch: String = tiles[y][x]
			var tile_bottom := float((y + 1) * TILE)
			match ch:
				"T":
					drawables.append({"y": tile_bottom + 4.0, "tex": tex[["tree", "tree2", "tree3"][_tile_hash(x, y) % 3]],
						"rect": Rect2(x * TILE + 16 - 40, tile_bottom + 8 - 100, 80, 100),
						"shadow": {"rx": 32.0, "ry": 8.0}, "modulate": Frontier.tree_tint(Vector2i(x, y))})
				"B":
					var bush_tile := Vector2i(x, y)
					var ripe := BERRY_BUSHES.has(bush_tile) and _berry_ready(bush_tile)
					drawables.append({"y": tile_bottom, "tex": tex["bush"],
						"rect": Rect2(x * TILE, (y + 1) * TILE - 32, 32, 32),
						"shadow": {"rx": 13.0, "ry": 4.0},
						"berry_tile": bush_tile if ripe else Vector2i(-1, -1)})
				"r":
					drawables.append({"y": tile_bottom, "tex": tex["rock"],
						"rect": Rect2(x * TILE, (y + 1) * TILE - 32, 32, 32),
						"shadow": {"rx": 13.0, "ry": 4.0}})
				"F":
					drawables.append({"y": tile_bottom, "tex": tex["fence"],
						"rect": Rect2(x * TILE, (y + 1) * TILE - 32, 32, 32),
						"shadow": {"rx": 13.0, "ry": 4.0}})
	# Signs + Professor
	for sign_tile in [SIGN_TILE, EXIT_SIGN]:
		drawables.append({"y": float((sign_tile.y + 1) * TILE), "tex": tex["sign"],
			"rect": Rect2(sign_tile.x * TILE, sign_tile.y * TILE, 32, 32),
			"shadow": {"rx": 13.0, "ry": 4.0}})
	var npc_feet := _tile_to_feet(NPC_TILE)
	var npc_bob := sin(float(Time.get_ticks_msec()) * 0.003) * 1.5
	var npc_frame := int(Time.get_ticks_msec() / 700) % 2
	drawables.append({"y": npc_feet.y, "tex": tex["prof_down_%d" % npc_frame],
		"rect": Rect2(npc_feet.x - 16, npc_feet.y - 48 + npc_bob, 32, 48),
		"shadow": {"rx": 11.0, "ry": 4.0}, "depth_priority": 1, "occluder": false})
	var trainer_feet := _tile_to_feet(TRAINER_TILE)
	drawables.append({"y": trainer_feet.y, "tex": tex["npc_down_%d" % npc_frame],
		"rect": Rect2(trainer_feet.x - 16, trainer_feet.y - 48 + npc_bob, 32, 48),
		"shadow": {"rx": 11.0, "ry": 4.0}, "depth_priority": 1, "occluder": false})
	Frontier.append_drawables(self, drawables, area, npc_frame, npc_bob)
	var tick := Time.get_ticks_msec()
	var player_pose := WalkingPose.texture(facing_dir, _walk_phase, is_moving_free or moving, _running)
	var player_rect := WalkingPose.rect(player_pos, player_pose)
	drawables.append({"y": player_pos.y, "tex": player_pose,
		"rect": player_rect, "player": true, "depth_priority": 2})

	var companion_pose := _companion.texture() if not rest_open else null
	if companion_pose:
		var feet: Vector2 = _companion.position.round()
		var size := companion_pose.get_size()
		size *= minf(0.69, 30.0 / maxf(size.x, size.y))
		size = size.round()
		var lift := roundf(absf(sin(_companion.stride * TAU))) if _companion.walking else 0.0
		var rect := Rect2(feet - Vector2(floorf(size.x * 0.5), size.y + lift), size)
		drawables.append({"y": feet.y, "tex": companion_pose, "rect": rect,
			"flip_h": _companion.facing.x > 0, "occluder": false, "depth_priority": 1})
		_draw_shadow(feet + Vector2(0, 2), minf(13.0, size.x * 0.47), 3.0)
		_field_grass.append_foreground(drawables, feet, 0, tick)
	_field_grass.append_foreground(drawables, player_pos, grass_rustle_until, tick)

	# Cast shadows onto the ground so one tree's shadow can't darken its neighbor's canopy.
	_draw_shadow(player_pos + Vector2(0, 2), 15.0, 5.0)
	for d: Dictionary in drawables:
		if d.has("shadow"):
			var sh: Dictionary = d["shadow"]
			var rect: Rect2 = d["rect"]
			var base_center := Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + rect.size.y)
			_draw_shadow(base_center + Vector2(4.0, 2.0), float(sh["rx"]), float(sh["ry"]))

	drawables.sort_custom(_drawable_is_behind)
	var has_drawn_player := false
	var is_player_hidden := false
	for d: Dictionary in drawables:
		var sprite: Texture2D = d["tex"]
		var rect: Rect2 = d["rect"]
		var modulate_color: Color = d.get("modulate", Color.WHITE)
		if d.get("player", false):
			has_drawn_player = true
		elif has_drawn_player and not is_player_hidden and d.get("occluder", true) and modulate_color.a > 0.5:
			is_player_hidden = _sprites_overlap(player_pose, player_rect, sprite, rect)
		if d.get("flip_h", false):
			draw_set_transform(Vector2(rect.end.x, rect.position.y), 0.0, Vector2(-1, 1))
			draw_texture_rect(sprite, Rect2(Vector2.ZERO, rect.size), false, modulate_color)
			draw_set_transform(Vector2.ZERO)
		elif d.get("grass", false):
			var y := int(rect.position.y / TILE)
			var shade := Color("e0e4e2") if y >= Frontier.HEIGHTS_ROW else Color("eef3e6") if y >= Frontier.START_ROW else Color.WHITE
			var sway: float = d.get("rustle_x", 0.0)
			draw_texture_rect(sprite, Rect2(rect.position + Vector2(sway, 0), rect.size), false, shade)
			_field_grass.draw_rustle(self, rect, sway)
		else:
			draw_texture_rect(sprite, rect, false, modulate_color)
		if d.has("building") and area.intersects(rect):
			Architecture.draw(self, d["building"], rect.position)
		var berry_tile: Vector2i = d.get("berry_tile", Vector2i(-1, -1))
		if berry_tile.x >= 0:
			_draw_ripe_berries(rect, berry_tile)
	if is_player_hidden:
		var outline_margin := PLAYER_OUTLINE_WIDTH * player_rect.size / player_pose.get_size()
		var outline_rect := Rect2(player_rect.position - outline_margin, player_rect.size + 2.0 * outline_margin)
		draw_texture_rect(_player_outline(player_pose), outline_rect, false)


func _drawable_is_behind(a: Dictionary, b: Dictionary) -> bool:
	var depth_a: float = a["y"]
	var depth_b: float = b["y"]
	if depth_a != depth_b:
		return depth_a < depth_b
	var priority_a: int = a.get("depth_priority", 0)
	var priority_b: int = b.get("depth_priority", 0)
	if priority_a != priority_b:
		return priority_a < priority_b
	# Fixed world coordinates keep same-row canopies in order as visible tiles change.
	var rect_a: Rect2 = a["rect"]
	var rect_b: Rect2 = b["rect"]
	return rect_a.get_center().x < rect_b.get_center().x


func _sprite_mask(sprite: Texture2D) -> BitMap:
	if not _sprite_masks.has(sprite):
		var mask := BitMap.new()
		mask.create_from_image_alpha(sprite.get_image(), 0.5)
		_sprite_masks[sprite] = mask
	return _sprite_masks[sprite]


func _sprites_overlap(player_sprite: Texture2D, player_rect: Rect2, scenery: Texture2D, scenery_rect: Rect2) -> bool:
	var overlap := player_rect.intersection(scenery_rect)
	if not overlap.has_area():
		return false
	var player_mask := _sprite_mask(player_sprite)
	var scenery_mask := _sprite_mask(scenery)
	var player_pixel_size := player_rect.size / Vector2(player_mask.get_size())
	var scenery_pixel_size := scenery_rect.size / Vector2(scenery_mask.get_size())
	var scenery_bounds := Rect2i(Vector2i.ZERO, scenery_mask.get_size())
	var half_pixel := Vector2(0.5, 0.5)
	# Sample the centers of player texels in the overlap. Scene sprites can have different scales.
	var first := Vector2i(((overlap.position - player_rect.position) / player_pixel_size - half_pixel).ceil())
	var end := Vector2i(((overlap.end - player_rect.position) / player_pixel_size - half_pixel).ceil())
	for y: int in range(first.y, end.y):
		for x: int in range(first.x, end.x):
			if not player_mask.get_bit(x, y):
				continue
			var point := player_rect.position + (Vector2(x, y) + half_pixel) * player_pixel_size
			var scenery_pixel := Vector2i(((point - scenery_rect.position) / scenery_pixel_size).floor())
			if scenery_bounds.has_point(scenery_pixel) and scenery_mask.get_bitv(scenery_pixel):
				return true
	return false


func _player_outline(sprite: Texture2D) -> Texture2D:
	if _player_outlines.has(sprite):
		return _player_outlines[sprite]
	var source := sprite.get_image()
	source.convert(Image.FORMAT_RGBA8)
	var padding := Vector2i.ONE * PLAYER_OUTLINE_WIDTH
	var size := source.get_size() + padding * 2
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.blit_rect(source, Rect2i(Vector2i.ZERO, source.get_size()), padding)
	var solid := BitMap.new()
	solid.create_from_image_alpha(image, 0.5)
	var inner := solid.duplicate() as BitMap
	var outer := solid.duplicate() as BitMap
	var bounds := Rect2i(Vector2i.ZERO, size)
	inner.grow_mask(1, bounds)
	outer.grow_mask(PLAYER_OUTLINE_WIDTH, bounds)
	image.fill(Color.TRANSPARENT)
	for y: int in range(size.y):
		for x: int in range(size.x):
			if not solid.get_bit(x, y) and outer.get_bit(x, y):
				image.set_pixel(x, y, PLAYER_OUTLINE_INNER if inner.get_bit(x, y) else PLAYER_OUTLINE_OUTER)
	var outline := ImageTexture.create_from_image(image)
	_player_outlines[sprite] = outline
	return outline


func _tallgrass_mask(x: int, y: int) -> int:
	# Cardinal bits are followed by the four corners, clockwise from northeast.
	var mask := 0
	if _char_at(Vector2i(x, y - 1)) == "g":
		mask |= 1
	if _char_at(Vector2i(x + 1, y)) == "g":
		mask |= 2
	if _char_at(Vector2i(x, y + 1)) == "g":
		mask |= 4
	if _char_at(Vector2i(x - 1, y)) == "g":
		mask |= 8
	if _char_at(Vector2i(x + 1, y - 1)) == "g":
		mask |= 16
	if _char_at(Vector2i(x + 1, y + 1)) == "g":
		mask |= 32
	if _char_at(Vector2i(x - 1, y + 1)) == "g":
		mask |= 64
	if _char_at(Vector2i(x - 1, y - 1)) == "g":
		mask |= 128
	return mask


func _tile_hash(x: int, y: int) -> int:
	# Deterministic hash of tile coords -> 0..65535 (stable per tile, no RNG).
	var n: int = x + y * COLS
	n = (n ^ 61) ^ (n >> 16)
	n = n + (n << 3)
	n = n ^ (n >> 4)
	n = n * 0x27d4eb2d
	n = n ^ (n >> 15)
	return n & 0xffff


func _draw_ripe_berries(rect: Rect2, tile: Vector2i) -> void:
	# Small pixel clusters sitting on this bush's own 32x32 sprite; only
	# called for ripe BERRY_BUSHES, never for decorative bushes.
	var offsets := [Vector2(8, 13), Vector2(15, 9), Vector2(23, 12), Vector2(11, 20), Vector2(19, 21), Vector2(25, 19), Vector2(16, 15)]
	var outline := Color("4a0d1d")
	var reds := [Color("e63950"), Color("ef476f"), Color("d90429")]
	for i in range(offsets.size()):
		var center: Vector2 = rect.position + offsets[i]
		draw_circle(center, 4.0, outline)
		draw_circle(center, 3.2, reds[i % reds.size()])
		draw_circle(center + Vector2(-1.0, -1.2), 1.1, Color(1, 1, 1, 0.95))
	# Gentle twinkle so ripe bushes catch the eye at a glance.
	var twinkle := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.004 + float(_tile_hash(tile.x, tile.y) % 360) * 0.017)
	if twinkle > 0.55:
		var sparkle: Vector2 = rect.position + Vector2(15, 9)
		var arm := 5.0 * twinkle
		draw_line(sparkle + Vector2(-arm, 0), sparkle + Vector2(arm, 0), Color(1, 0.95, 0.6, twinkle), 1.5)
		draw_line(sparkle + Vector2(0, -arm), sparkle + Vector2(0, arm), Color(1, 0.95, 0.6, twinkle), 1.5)


func _draw_shadow(center: Vector2, rx: float, ry: float) -> void:
	draw_set_transform(center, 0.0, Vector2(1.0, ry / rx))
	draw_circle(Vector2.ZERO, rx, Color(0, 0, 0, 0.22))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _take_screenshot() -> void:
	await get_tree().create_timer(1.6).timeout
	get_window().grab_focus()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png("/tmp/opencode/overworld.png")
	_olog("screenshot saved err=%d size=%s" % [err, str(img.get_size())])
	get_tree().quit()


# --------------------------------------------------------------------------
# Scripted story test (--story-test): intro quest end-to-end headlessly.
# Talk to Professor -> choose Scorbunny -> simulate a catch -> quest reward.
# --------------------------------------------------------------------------

func _story_test() -> void:
	player_tile = SPAWN
	player_pos = _tile_to_feet(SPAWN)
	await get_tree().create_timer(0.3).timeout
	var ok := true
	if not GameState.party.is_empty():
		ok = false
		_olog("story-test FAIL party should start empty")
	# Stand south of the Professor, face him, talk.
	player_tile = NPC_TILE + Vector2i(0, 1)
	player_pos = _tile_to_feet(player_tile)
	facing_dir = Vector2i(0, -1)
	_interact()
	for i in range(6):
		await get_tree().create_timer(0.05).timeout
		if dialogue_open:
			_advance_dialogue()
	if not starter_open:
		ok = false
		_olog("story-test FAIL starter choice did not open")
	_choose_starter("Scorbunny")
	for i in range(6):
		await get_tree().create_timer(0.05).timeout
		if dialogue_open:
			_advance_dialogue()
	if GameState.party.size() != 1 or GameState.quest_stage != 2:
		ok = false
		_olog("story-test FAIL after starter: party=%d stage=%d" % [GameState.party.size(), GameState.quest_stage])
	# Simulate catching a wild Rookidee in the grass, then report back.
	GameState.add_caught({"species": "Rookidee", "level": 4, "ability": "Keen Eye", "moves": ["Peck", "Leer"], "nature": "Jolly", "evs": {}}, 0.6)
	_talk_professor()
	for i in range(6):
		await get_tree().create_timer(0.05).timeout
		if dialogue_open:
			_advance_dialogue()
	if GameState.quest_stage != 3 or GameState.money < 2000 or int(GameState.ball_counts["poke"]) < 10:
		ok = false
		_olog("story-test FAIL quest end: stage=%d money=%d poke=%d" % [GameState.quest_stage, GameState.money, int(GameState.ball_counts["poke"])])
	_olog("STORYTEST %s (party=%s money=%d balls=%s)" % ["PASS" if ok else "FAIL", str(GameState.party.map(func(m): return m["species"])), GameState.money, str(GameState.ball_counts)])
	if DisplayServer.get_name() != "headless":
		await GameAudio.stop_for_exit()
	get_tree().quit()


func _free_test() -> void:
	# Free pixel movement: 1s right = ~100px travelled, tile advances;
	# pushing north into the lab wall from the doorstep must not enter it.
	player_tile = SPAWN
	player_pos = _tile_to_feet(SPAWN)
	await get_tree().create_timer(0.2).timeout
	var ok := true
	var start_pos := player_pos
	for i in range(60):
		_free_step(Vector2(1, 0), 1.0 / 60.0)
	if player_pos.x - start_pos.x < 80.0:
		ok = false
		_olog("free-test FAIL eastward travel %.1fpx" % (player_pos.x - start_pos.x))
	# diagonal slide along the house front: place south of the lab, push NW
	player_tile = Vector2i(8, 8)
	player_pos = _tile_to_feet(player_tile)
	var y_before := player_pos.y
	for i in range(60):
		_free_step(Vector2(-0.7071, -0.7071), 1.0 / 60.0)
	if player_pos.y < y_before - 40.0:
		ok = false
		_olog("free-test FAIL crossed into house, y %.1f -> %.1f" % [y_before, player_pos.y])
	_olog("FREETEST %s (east dx=%.1f, wall-block y=%.1f tile=%s)" % ["PASS" if ok else "FAIL", player_pos.x - start_pos.x, player_pos.y, str(player_tile)])
	get_tree().quit()


# --------------------------------------------------------------------------
# Scripted walk test (--walk-test): proves movement + collision headlessly.
# Route: spawn (8,13) -> up to path (8,8) -> onto lab door tile (8,7) ->
# back down to (8,20) -> right to (16,20) -> up into tall grass (16,12).
# --------------------------------------------------------------------------

func _walk_test() -> void:
	player_tile = SPAWN
	player_pos = _tile_to_feet(SPAWN)
	await get_tree().create_timer(0.3).timeout
	var ok := true
	_olog("walk-test start tile=%s" % str(player_tile))

	for i in range(5):
		await _try_move(Vector2i(0, -1))
		await get_tree().create_timer(0.02).timeout
	if player_tile != Vector2i(8, 8):
		ok = false
		_olog("walk-test FAIL after ups: tile=%s expected (8,8)" % str(player_tile))
	await _try_move(Vector2i(0, -1))  # onto lab door tile: walkable entry point
	if player_tile != Vector2i(8, 7):
		ok = false
		_olog("walk-test FAIL lab door tile not reached: tile=%s expected (8,7)" % str(player_tile))
	else:
		_olog("walk-test lab door tile OK (reached (8,7); scene entry guarded in test)")
	await _try_move(Vector2i(0, 1))  # back to the doorstep (8,8)

	for i in range(12):
		await _try_move(Vector2i(0, 1))
	for i in range(8):
		await _try_move(Vector2i(1, 0))
	for i in range(8):
		await _try_move(Vector2i(0, -1))
		await get_tree().create_timer(0.02).timeout

	if player_tile != Vector2i(16, 12) or _char_at(player_tile) != "g":
		ok = false
		_olog("walk-test FAIL final tile=%s char=%s expected (16,12) tall grass" % [str(player_tile), _char_at(player_tile)])
	else:
		_olog("walk-test reached tall grass at (16,12)")

	_olog("WALKTEST %s (final tile=%s)" % ["PASS" if ok else "FAIL", str(player_tile)])
	get_tree().quit()

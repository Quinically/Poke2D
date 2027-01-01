extends Control
## Poke2D Gen 8 battle scene (Emerald-style layout, modernized).
##
## The Node sidecar (sidecar/server.mjs) is the authoritative battle engine:
## it runs pokemon-showdown `gen8customgame` and streams translated events over HTTP.
## This scene only presents events and sends choices back. It never computes
## damage, accuracy, speed order, status ticks, weather duration, etc.
##
## Start the full game with npm start, or run npm run sidecar when using the editor.
## Headless autoplay check: godot --headless res://battle/battle.tscn -- --autoplay

var sidecar_url := "http://127.0.0.1:%d" % (OS.get_environment("POKE_SIDECAR_PORT").to_int() if OS.has_environment("POKE_SIDECAR_PORT") else 8765)
const Items := preload("res://state/item_catalog.gd")
const MEDICINES := ["potion", "super_potion", "revive"]
const BALL_ORDER := ["poke", "great", "ultra", "master"]
const BALL_NAMES := {"poke": "Poké Ball", "great": "Great Ball", "ultra": "Ultra Ball", "master": "Master Ball"}
const TYPE_COLORS := {
	"normal": "#A8A77A", "fire": "#EE8130", "water": "#6390F0", "electric": "#F7D02C",
	"grass": "#7AC74C", "ice": "#96D9D6", "fighting": "#C22E28", "poison": "#A33EA1",
	"ground": "#E2BF65", "flying": "#A98FF3", "psychic": "#F95587", "bug": "#A6B91A",
	"rock": "#B6A136", "ghost": "#735797", "dragon": "#6F35FC", "dark": "#705746",
	"steel": "#B7B7CE", "fairy": "#D685AD",
}
const VIEW_W := 1280.0
const VIEW_H := 720.0
const BALL_REST := Vector2(958, 266)
const BALL_IMPACT := Vector2(958, 218)
const CAPTURE_AMBER := Color("ffe69d")
const CAPTURE_MINT := Color("9ff5c9")
const CAPTURE_CORAL := Color("ff9676")

var autoplay := false
var debug_events := false

# --- HTTP client state ---
# One short-lived HTTPRequest per call: sharing a single node lets a poll
# request silently swallow a choice POST (ERR_BUSY) and deadlock the battle.
var battle_id := ""
var since_seq := -1
var last_seq_seen := -1  # dedupe guard: drop any event with seq <= this
var poll_busy := false   # serialize event polls so batches can't overlap
var tech_file: FileAccess
var battle_done := false
var interrupted := false
var before_battle: Dictionary
var response_deadline := 0
var exp_bar: ProgressBar
const Tutor := preload("res://state/move_tutor.gd")
const PartyPanel := preload("res://overworld/party_panel.gd")
const MenuNav := preload("res://state/menu_navigation.gd")
const SummitCup := preload("res://overworld/summit_cup.gd")
const BadgeCeremony := preload("res://battle/badge_ceremony.gd")

# --- Battle presentation state ---
var event_queue: Array = []
var queue_processing := false
var pending_request: Dictionary = {}
var side_species := {"p1": "", "p2": ""}
var side_types := {"p1": [], "p2": []}
var side_hp := {"p1": 1.0, "p2": 1.0}
var side_status := {"p1": "", "p2": ""}
var side_level := {"p1": 50, "p2": 50}
var side_name := {"p1": "", "p2": ""}
var party_cache: Array = []  # from p1 request side.pokemon

# --- Nodes ---
var dialogue_label: Label
var enemy_name_label: Label
var enemy_level_label: Label
var enemy_hp_bar: ProgressBar
var enemy_hp_label: Label
var enemy_status_label: Label
var player_name_label: Label
var player_level_label: Label
var player_hp_bar: ProgressBar
var enemy_hp_fill: StyleBoxFlat
var player_hp_fill: StyleBoxFlat
var enemy_type_box: HBoxContainer
var player_type_box: HBoxContainer
var enemy_type_icon1: TextureRect
var enemy_type_icon2: TextureRect
var player_type_icon1: TextureRect
var player_type_icon2: TextureRect
var player_hp_label: Label
var player_status_label: Label
var enemy_anchor: Control
var player_anchor: Control
var enemy_sprite: TextureRect
var player_sprite: TextureRect
var enemy_placeholder: Label
var player_placeholder: Label
var fight_button: Button
var pokemon_button: Button
var main_menu: GridContainer
var move_area: VBoxContainer
var move_grid: GridContainer
var party_panel: PanelContainer
var party_back_button: Button
var bag_panel: PanelContainer
var bag_buttons: Array[Button] = []
var bag_title: Label
var bag_help: Label
var medicine_selected := ""
var used_medicine: Array[String] = []
var bag_button: Button
var run_button: Button
var ball_sprite: TextureRect
var _capture_fx: Control
var _capture_fx_tween: Tween
var _capture_fx_progress := 1.0
var _capture_fx_center := Vector2.ZERO
var _capture_fx_color := Color.WHITE
var _capture_fx_spread := 0.0
var _capture_fx_stars := false
var battle_bg: TextureRect
var wild_mode := false
var trainer_mode := false
var cup_mode := false  # rentals: no items, XP, money or Dynamax
var enemy_name := "Rival"
var allow_dynamax := false
var _battle_settled := false
var caught_received := false
var participants: Array[int] = []
var fainted_slots: Array = []  # player mons that fainted this battle (no XP)
var _active_participant_slot := -1
var _progression_notices: Array[String] = []
var fled_received := false
var move_buttons: Array = []
var party_buttons: Array = []
var dynamax_check: CheckBox
var log_panel: PanelContainer
var battle_log: RichTextLabel
var weather_tint: ColorRect
var rain_particles: CPUParticles2D
var snow_particles: CPUParticles2D
var cry_player: AudioStreamPlayer
var badge_ceremony  # live BadgeCeremony overlay while a gym ceremony is up
var enemy_base_pos := Vector2(820, 90)  # far platform, upper right
var player_base_pos := Vector2(130, 120)  # near platform, lower left
var test_battle := false  # --test-battle: hidden QA teams (burn/weather/Dynamax)
var autoplay_dynamaxed := false
var autoplay_burn_attempts := 0


func _ready() -> void:
	autoplay = OS.get_cmdline_user_args().has("--autoplay")
	debug_events = OS.get_cmdline_user_args().has("--debug-events")
	test_battle = OS.get_cmdline_user_args().has("--test-battle")
	_open_tech_log()

	_build_scene()
	_start_idle_bobs()
	GameState.sync_journal_species()
	before_battle = {
		"party": GameState.party.duplicate(true),
		"storage_size": GameState.storage.size(),
		"ball_counts": GameState.ball_counts.duplicate(),
		"caught_species": GameState.caught_species.duplicate(),
		"journal_species": GameState.journal_species.duplicate(),
		"total_caught": GameState.total_caught,
	}

	var poll_timer := Timer.new()
	poll_timer.wait_time = 0.12
	poll_timer.timeout.connect(_on_poll_timeout)
	add_child(poll_timer)
	poll_timer.start()

	if OS.get_cmdline_user_args().has("--wild-test"):
		GameState.pending_wild = {"name": "Rookidee", "species": "Rookidee", "ability": "Keen Eye", "moves": ["Peck", "Growl"], "nature": "Jolly", "evs": {}, "level": 50}
	if OS.get_cmdline_user_args().has("--trainer-test"):
		GameState.pending_trainer = {"name": "Picnicker Lia", "team": [
			{"name": "Rookidee", "species": "Rookidee", "ability": "Keen Eye", "moves": ["Peck", "Growl"], "nature": "Jolly", "evs": {}, "level": 50},
			{"name": "Yamper", "species": "Yamper", "ability": "Ball Fetch", "moves": ["Tackle", "Nuzzle"], "nature": "Adamant", "evs": {}, "level": 50},
		]}
	if OS.get_cmdline_user_args().has("--screenshot"):
		call_deferred("_take_screenshot")
	_start_battle()


func _draw() -> void:
	# Sky gradient bands.
	for i in range(28):
		var t := float(i) / 27.0
		var col := Color(0.30, 0.48, 0.78).lerp(Color(0.72, 0.83, 0.94), t)
		draw_rect(Rect2(0, t * 430.0, VIEW_W, 430.0 / 28.0 + 1.0), col)
	# Ground + low wide hills sitting on the horizon line.
	draw_rect(Rect2(0, 430, VIEW_W, VIEW_H - 430), Color(0.36, 0.55, 0.30))
	_draw_ellipse(Vector2(260, 462), 380, 34, Color(0.43, 0.63, 0.36))
	_draw_ellipse(Vector2(1020, 468), 430, 40, Color(0.40, 0.60, 0.34))
	# Battle platforms (Emerald-style): blue underside, pale rim, light
	# surface, feet contact shadow. Height ~18% of width, feet sit at
	# ~71-75% of each 96px sprite frame, not the texture bottom.
	_draw_ellipse(Vector2(990, 330), 214, 36, Color(0.42, 0.62, 0.84))
	_draw_ellipse(Vector2(990, 322), 214, 36, Color(0.76, 0.89, 0.96))
	_draw_ellipse(Vector2(990, 320), 202, 32, Color(0.88, 0.95, 0.99))
	_draw_ellipse(Vector2(990, 324), 64, 9, Color(0, 0, 0, 0.15))
	_draw_ellipse(Vector2(320, 402), 242, 42, Color(0.42, 0.62, 0.84))
	_draw_ellipse(Vector2(320, 394), 242, 42, Color(0.76, 0.89, 0.96))
	_draw_ellipse(Vector2(320, 392), 228, 38, Color(0.88, 0.95, 0.99))
	_draw_ellipse(Vector2(320, 396), 74, 11, Color(0, 0, 0, 0.15))


func _draw_ellipse(center: Vector2, rx: float, ry: float, col: Color) -> void:
	draw_set_transform(center, 0.0, Vector2(1.0, ry / rx))
	draw_circle(Vector2.ZERO, rx, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# --------------------------------------------------------------------------
# Scene construction (all UI in code so the scene file stays trivial)
# --------------------------------------------------------------------------

func _panel_style(bg: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = Color(0.10, 0.09, 0.14)
	s.set_border_width_all(4)
	s.set_corner_radius_all(10)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 6
	s.shadow_offset = Vector2(3, 3)
	s.set_content_margin_all(12)
	return s


func _make_label(text: String, size: int, color := Color(0.12, 0.12, 0.16)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(190, 52)
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	b.add_theme_color_override("font_hover_color", Color(0.05, 0.05, 0.10))
	b.add_theme_color_override("font_pressed_color", Color(0.05, 0.05, 0.10))
	b.add_theme_color_override("font_disabled_color", Color(0.88, 0.88, 0.88))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.93, 0.91, 0.85)
	normal.border_color = Color(0.16, 0.15, 0.22)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(8)
	normal.set_content_margin_all(6)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1.0, 0.97, 0.88)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.78, 0.74, 0.64)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.32, 0.32, 0.36)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_color_override("font_focus_color", Color(0.12, 0.12, 0.16))
	MenuNav.style_button(b)
	return b


func _info_panel(pos: Vector2, size: Vector2) -> Dictionary:
	var panel := PanelContainer.new()
	panel.position = pos
	panel.size = size
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.96, 0.94, 0.88, 0.95)))
	add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	var name_row := HBoxContainer.new()
	var name_label := _make_label("", 24)
	var level_label := _make_label("", 20)
	name_row.add_child(name_label)
	var type_box := HBoxContainer.new()
	type_box.add_theme_constant_override("separation", 4)
	type_box.visible = false
	name_row.add_child(type_box)
	var type_icon1 := TextureRect.new()
	type_icon1.custom_minimum_size = Vector2(52, 24)
	type_icon1.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	type_icon1.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	type_icon1.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	type_box.add_child(type_icon1)
	var type_icon2 := TextureRect.new()
	type_icon2.custom_minimum_size = Vector2(52, 24)
	type_icon2.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	type_icon2.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	type_icon2.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	type_box.add_child(type_icon2)
	level_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	name_row.add_child(level_label)
	vbox.add_child(name_row)

	var hp_bar := ProgressBar.new()
	hp_bar.min_value = 0
	hp_bar.max_value = 100
	hp_bar.value = 100
	hp_bar.show_percentage = false
	hp_bar.custom_minimum_size = Vector2(0, 16)
	var hp_bg := StyleBoxFlat.new()
	hp_bg.bg_color = Color(0.16, 0.16, 0.18)
	hp_bg.border_color = Color(0.08, 0.08, 0.10)
	hp_bg.set_border_width_all(1)
	hp_bg.set_corner_radius_all(3)
	var hp_fill := StyleBoxFlat.new()
	hp_fill.bg_color = Color(0.30, 0.85, 0.35)
	hp_fill.set_corner_radius_all(3)
	hp_bar.add_theme_stylebox_override("background", hp_bg)
	hp_bar.add_theme_stylebox_override("fill", hp_fill)
	vbox.add_child(hp_bar)

	var bottom_row := HBoxContainer.new()
	var status_label := _make_label("", 18, Color(0.75, 0.25, 0.15))
	var hp_label := _make_label("", 18)
	hp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bottom_row.add_child(status_label)
	bottom_row.add_child(hp_label)
	vbox.add_child(bottom_row)

	return {
		"name": name_label, "level": level_label, "hp_bar": hp_bar,
		"hp": hp_label, "status": status_label, "hp_fill": hp_fill, "vbox": vbox,
		"type_box": type_box, "type_icon1": type_icon1, "type_icon2": type_icon2,
	}


func _sprite_anchor(pos: Vector2, size: Vector2, back: bool) -> Dictionary:
	var anchor := Control.new()
	anchor.position = pos
	anchor.size = size
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(anchor)

	# Cached sprites are 96x96 with the Pokemon occupying only the middle
	# ~half of the frame, and KEEP_ASPECT_* modes draw at native size — so
	# force an explicit square rect (no distortion: square into square)
	# and let the sprite scale up ~3x like the handheld games.
	var tex := TextureRect.new()
	var side := minf(size.x, size.y)
	tex.position = Vector2((size.x - side) * 0.5, (size.y - side) * 0.5)
	tex.size = Vector2(side, side)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_SCALE
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	anchor.add_child(tex)

	var placeholder := _make_label("", 26, Color(1, 1, 1, 0.9))
	placeholder.set_anchors_preset(Control.PRESET_CENTER)
	placeholder.position = Vector2(size.x * 0.5 - 120, size.y * 0.5 - 14)
	placeholder.size = Vector2(240, 30)
	placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	anchor.add_child(placeholder)
	return {"anchor": anchor, "tex": tex, "placeholder": placeholder}


func _build_scene() -> void:
	# Generated tall-grass battle terrain (shown only in wild grass battles)
	battle_bg = TextureRect.new()
	battle_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	battle_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	battle_bg.stretch_mode = TextureRect.STRETCH_SCALE
	battle_bg.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	battle_bg.flip_h = true  # the art was drawn with the near platform on the right
	var bg_path := "res://assets/battle/terrain_grass_bg.png"
	if ResourceLoader.exists(bg_path):
		battle_bg.texture = load(bg_path)
	battle_bg.visible = false
	add_child(battle_bg)

	weather_tint = ColorRect.new()
	weather_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	weather_tint.color = Color(1, 1, 1, 0)
	weather_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(weather_tint)

	rain_particles = _make_particles(Color(0.65, 0.82, 1.0, 0.55), Vector2(0, 850), 650.0, 42)
	snow_particles = _make_particles(Color(1, 1, 1, 0.85), Vector2(12, 70), 60.0, 70)

	var foe := _sprite_anchor(enemy_base_pos, Vector2(340, 320), false)
	enemy_anchor = foe.anchor
	enemy_sprite = foe.tex
	enemy_placeholder = foe.placeholder

	var mine := _sprite_anchor(player_base_pos, Vector2(380, 360), true)
	player_anchor = mine.anchor
	player_sprite = mine.tex
	player_placeholder = mine.placeholder

	# Thrown-ball sprite for catch animations (hidden until a catch attempt).
	ball_sprite = TextureRect.new()
	ball_sprite.position = BALL_IMPACT
	ball_sprite.size = Vector2(64, 64)
	ball_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ball_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	ball_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ball_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ball_sprite.pivot_offset = Vector2(32, 32)
	ball_sprite.visible = false
	add_child(ball_sprite)

	_capture_fx = Control.new()
	_capture_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_capture_fx)
	_capture_fx.draw.connect(_draw_capture_fx)

	var enemy_info := _info_panel(Vector2(24, 18), Vector2(380, 100))
	enemy_name_label = enemy_info.name
	enemy_level_label = enemy_info.level
	enemy_hp_bar = enemy_info.hp_bar
	enemy_hp_fill = enemy_info.hp_fill
	enemy_type_box = enemy_info.type_box
	enemy_type_icon1 = enemy_info.type_icon1
	enemy_type_icon2 = enemy_info.type_icon2
	enemy_hp_label = enemy_info.hp
	enemy_hp_label.visible = false  # Emerald: no HP numbers on the enemy box
	enemy_status_label = enemy_info.status

	var player_info := _info_panel(Vector2(812, 417), Vector2(428, 92))
	player_name_label = player_info.name
	player_level_label = player_info.level
	player_hp_bar = player_info.hp_bar
	player_hp_fill = player_info.hp_fill
	player_type_box = player_info.type_box
	player_type_icon1 = player_info.type_icon1
	player_type_icon2 = player_info.type_icon2
	player_hp_label = player_info.hp
	player_status_label = player_info.status

	# EXP sliver under the player's HP
	var exp_row := HBoxContainer.new()
	exp_row.add_theme_constant_override("separation", 6)
	var exp_label := _make_label("EXP", 12, Color(0.35, 0.35, 0.42))
	exp_row.add_child(exp_label)
	exp_bar = ProgressBar.new()
	exp_bar.min_value = 0
	exp_bar.max_value = 100
	exp_bar.value = 0
	exp_bar.show_percentage = false
	exp_bar.custom_minimum_size = Vector2(0, 6)
	exp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var exp_fill := StyleBoxFlat.new()
	exp_fill.bg_color = Color(0.45, 0.75, 0.95)
	exp_fill.set_corner_radius_all(2)
	exp_bar.add_theme_stylebox_override("fill", exp_fill)
	var exp_bg := StyleBoxFlat.new()
	exp_bg.bg_color = Color(0.80, 0.80, 0.78)
	exp_bg.set_corner_radius_all(2)
	exp_bar.add_theme_stylebox_override("background", exp_bg)
	exp_row.add_child(exp_bar)
	player_info["vbox"].add_child(exp_row)

	_build_dialogue()
	_build_party_panel()
	_build_bag_panel()
	_build_log_panel()

	cry_player = AudioStreamPlayer.new()
	add_child(cry_player)


func _make_particles(col: Color, gravity: Vector2, speed: float, amount: int) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.position = Vector2(VIEW_W * 0.5, -10)
	p.amount = amount
	p.lifetime = 1.1
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(VIEW_W * 0.55, 8)
	p.direction = Vector2(0, 1)
	p.gravity = gravity
	p.initial_velocity_min = speed * 0.7
	p.initial_velocity_max = speed
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.2
	p.color = col
	p.emitting = false
	add_child(p)
	return p


func _build_dialogue() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 546)
	panel.size = Vector2(1248, 168)
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.97, 0.94, 0.97)))
	add_child(panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	panel.add_child(hbox)

	dialogue_label = _make_label("Waiting for the battle sidecar…", 24)
	dialogue_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialogue_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dialogue_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hbox.add_child(dialogue_label)

	# Right side of the dialogue box swaps between the main menu (2x2 grid:
	# FIGHT/BAG/POKEMON/RUN, Emerald-style) and the move grid. The battle
	# log is on Tab (see log panel title).
	main_menu = GridContainer.new()
	main_menu.columns = 2
	main_menu.add_theme_constant_override("h_separation", 8)
	main_menu.add_theme_constant_override("v_separation", 6)
	fight_button = _make_button("FIGHT")
	fight_button.custom_minimum_size = Vector2(150, 40)
	fight_button.pressed.connect(func() -> void: _show_moves())
	bag_button = _make_button("BAG")
	bag_button.custom_minimum_size = Vector2(150, 40)
	bag_button.pressed.connect(func() -> void: _show_bag())
	pokemon_button = _make_button("POKÉMON")
	pokemon_button.custom_minimum_size = Vector2(150, 40)
	pokemon_button.pressed.connect(func() -> void: _show_party())
	run_button = _make_button("RUN")
	run_button.custom_minimum_size = Vector2(150, 40)
	run_button.visible = false
	run_button.pressed.connect(func() -> void: _on_run_button())
	main_menu.add_child(fight_button)
	main_menu.add_child(bag_button)
	main_menu.add_child(pokemon_button)
	main_menu.add_child(run_button)
	hbox.add_child(main_menu)

	move_area = VBoxContainer.new()
	move_area.add_theme_constant_override("separation", 6)
	move_area.visible = false
	hbox.add_child(move_area)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	dynamax_check = CheckBox.new()
	dynamax_check.text = "Dynamax"
	dynamax_check.add_theme_font_size_override("font_size", 20)
	dynamax_check.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
	dynamax_check.add_theme_color_override("font_focus_color", Color(0.12, 0.12, 0.16))
	MenuNav.style_button(dynamax_check)
	header.add_child(dynamax_check)
	var header_spacer := Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(header_spacer)
	var back_button := _make_button("Back")
	back_button.custom_minimum_size = Vector2(110, 34)
	back_button.pressed.connect(func() -> void: _hide_menu())
	header.add_child(back_button)
	move_area.add_child(header)

	move_grid = GridContainer.new()
	move_grid.columns = 2
	move_grid.add_theme_constant_override("h_separation", 10)
	move_grid.add_theme_constant_override("v_separation", 8)
	move_area.add_child(move_grid)
	for i in range(4):
		var b := _make_button("—")
		b.custom_minimum_size = Vector2(300, 40)
		b.add_theme_font_size_override("font_size", 18)
		b.pressed.connect(_on_move_button.bind(i))
		move_grid.add_child(b)
		move_buttons.append(b)

	_set_main_menu_enabled(false)


func _build_party_panel() -> void:
	# Centered modal card for switching Pokemon (shown on POKEMON / forced
	# switch). Light panel matching the dialogue box.
	party_panel = PanelContainer.new()
	party_panel.position = Vector2(380, 120)
	party_panel.size = Vector2(520, 470)
	party_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.97, 0.94, 0.98)))
	party_panel.visible = false
	add_child(party_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	party_panel.add_child(vbox)
	vbox.add_child(_make_label("Choose a Pokémon", 24))

	for i in range(6):
		var b := _make_button("—")
		b.custom_minimum_size = Vector2(0, 50)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_on_party_button.bind(i))
		vbox.add_child(b)
		party_buttons.append(b)

	party_back_button = _make_button("Back")
	party_back_button.custom_minimum_size = Vector2(140, 40)
	party_back_button.pressed.connect(func() -> void: _hide_menu())
	vbox.add_child(party_back_button)


func _build_bag_panel() -> void:
	bag_panel = PanelContainer.new()
	bag_panel.add_theme_stylebox_override("panel", _panel_style(Color("fffaeb")))
	bag_panel.visible = false
	add_child(bag_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	bag_panel.add_child(vbox)
	bag_title = _make_label("Bag", 25)
	vbox.add_child(bag_title)
	for i in range(BALL_ORDER.size() + MEDICINES.size()):
		var button := _make_button("")
		button.custom_minimum_size = Vector2(0, 47)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 20)
		button.add_theme_constant_override("icon_max_width", 34)
		button.add_theme_constant_override("h_separation", 14)
		button.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		button.pressed.connect(_on_bag_row.bind(i))
		vbox.add_child(button)
		bag_buttons.append(button)
	bag_help = _make_label("", 17, Color("355354"))
	bag_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bag_help.custom_minimum_size = Vector2(552, 54)
	vbox.add_child(bag_help)
	var back_button := _make_button("Back")
	back_button.custom_minimum_size = Vector2(140, 42)
	back_button.pressed.connect(_bag_back)
	vbox.add_child(back_button)


func _build_log_panel() -> void:
	log_panel = PanelContainer.new()
	log_panel.position = Vector2(16, 140)
	log_panel.size = Vector2(580, 430)
	log_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.10, 0.10, 0.14, 0.96)))
	add_child(log_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	log_panel.add_child(vbox)
	vbox.add_child(_make_label("Battle log — Tab to toggle", 20, Color(0.95, 0.94, 0.88)))
	battle_log = RichTextLabel.new()
	battle_log.bbcode_enabled = false
	battle_log.scroll_following = true
	battle_log.add_theme_font_size_override("normal_font_size", 16)
	battle_log.add_theme_color_override("default_color", Color(0.92, 0.92, 0.92))
	battle_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(battle_log)
	log_panel.visible = false


func _toggle_log() -> void:
	log_panel.visible = not log_panel.visible


func _append_battle_log(line: String) -> void:
	if line == "":
		return
	if battle_log.get_line_count() > 400:
		battle_log.clear()
	battle_log.add_text(line + "\n")


func _describe_event(ev: Dictionary) -> String:
	var type := String(ev.get("type", ""))
	var poke := String(ev.get("pokemon", ev.get("target", "?")))
	match type:
		"turn":
			return "— Turn %d —" % int(ev.get("turn", 0))
		"move":
			return "%s used %s!" % [poke, String(ev.get("move", "?"))]
		"damage":
			return "%s takes damage (%d/%d HP)" % [poke, int(ev.get("hp", 0)), int(ev.get("maxhp", 0))]
		"heal":
			return "%s recovers (%d/%d HP)" % [poke, int(ev.get("hp", 0)), int(ev.get("maxhp", 0))]
		"status":
			return "%s is %s!" % [poke, _status_words(String(ev.get("status", "")))]
		"curestatus":
			return "%s recovered from its condition." % poke
		"weather":
			return "Weather: %s" % String(ev.get("weather", "?"))
		"switch", "drag":
			var side := String(ev.get("side", ""))
			if wild_mode and side == "p2" and type == "switch":
				return "A wild %s appeared!" % String(ev.get("species", "?"))
			var who := "You" if side == "p1" else enemy_name
			return "%s sent out %s! (%d/%d HP)" % [who, String(ev.get("species", "?")), int(ev.get("hp", 0)), int(ev.get("maxhp", 0))]
		"faint":
			return "%s fainted!" % poke
		"boost":
			return "%s's %s rose!" % [poke, _stat_words(String(ev.get("stat", "")))]
		"unboost":
			return "%s's %s fell!" % [poke, _stat_words(String(ev.get("stat", "")))]
		"ability":
			return "%s's %s activated!" % [poke, String(ev.get("ability", "?"))]
		"dynamax":
			return "%s Dynamaxed!" % poke
		"dynamaxend":
			return "%s returned to normal size." % poke
		"cant":
			return "%s can't move (%s)!" % [poke, String(ev.get("reason", ""))]
		"supereffective":
			return "Super effective!"
		"resisted":
			return "Not very effective…"
		"immune":
			return "No effect!"
		"crit":
			return "Critical hit!"
		"miss":
			return "%s missed!" % poke
		"sidestart", "sideend":
			return "%s: %s" % ["Side effect" if type == "sidestart" else "Side effect ended", String(ev.get("effect", "?"))]
		"fieldstart", "fieldend":
			return "%s: %s" % ["Field" if type == "fieldstart" else "Field ended", String(ev.get("effect", "?"))]
		"start", "end":
			return "%s: %s (%s)" % ["Effect started" if type == "start" else "Effect ended", String(ev.get("effect", "?")), poke]
		"catch_begin":
			return "You used the %s!" % _ball_display_name(String(ev.get("ball", "poke")))
		"catch_fail":
			return "The wild %s broke free! (%d shakes)" % [String(ev.get("species", "?")), int(ev.get("shakes", 0))]
		"caught":
			return "Gotcha! %s was caught!" % String(ev.get("species", "?"))
		"fled":
			return "Ran away safely!"
		"flee_fail":
			return "Can't escape!"
		"win":
			return "%s wins the battle!" % String(ev.get("winner", "?"))
		"tie":
			return "The battle is a tie."
	return ""


# --------------------------------------------------------------------------
# Technical log (logs/battle.log) — append-only, one line per noteworthy act
# --------------------------------------------------------------------------

func _open_tech_log() -> void:
	DirAccess.make_dir_recursive_absolute("user://logs")
	tech_file = FileAccess.open("user://logs/battle.log", FileAccess.READ_WRITE)
	if tech_file == null:
		tech_file = FileAccess.open("user://logs/battle.log", FileAccess.WRITE)
		if tech_file != null:
			tech_file.close()
			tech_file = FileAccess.open("user://logs/battle.log", FileAccess.READ_WRITE)
	if tech_file != null:
		tech_file.seek_end()
	_tech_log("=== Poke2D battle session start (autoplay=%s) ===" % str(autoplay))


func _tech_log(msg: String, verbose := false) -> void:
	var line := "%s %s" % [Time.get_datetime_string_from_system(), msg]
	if debug_events or not verbose:
		print("[tech] ", line)
	if tech_file != null:
		tech_file.seek_end()
		tech_file.store_line(line)
		tech_file.flush()


func _start_idle_bobs() -> void:
	for pair in [[enemy_anchor, enemy_base_pos], [player_anchor, player_base_pos]]:
		var anchor: Control = pair[0]
		var base: Vector2 = pair[1]
		var tween := create_tween().set_loops()
		tween.tween_property(anchor, "position:y", base.y + 7.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_property(anchor, "position:y", base.y, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# --------------------------------------------------------------------------
# Sidecar HTTP
# --------------------------------------------------------------------------

func _http(method: int, path: String, body: Dictionary, mode: String) -> void:
	var req := HTTPRequest.new()
	req.timeout = 10.0
	req.request_completed.connect(_on_http_completed.bind(mode, req))
	add_child(req)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var payload := JSON.stringify(body) if method == HTTPClient.METHOD_POST else ""
	if req.request(sidecar_url + path, headers, method, payload) != OK:
		req.queue_free()
		_interrupt("Could not send the battle request.")


func _interrupt(reason: String) -> void:
	if interrupted or battle_done:
		return
	interrupted = true
	event_queue.clear()
	pending_request.clear()
	_hide_menu()
	_set_main_menu_enabled(false)
	_tech_log(reason)
	var popup := AcceptDialog.new()
	popup.title = "Battle interrupted"
	popup.dialog_text = reason + "\nYour team and items will be restored to their pre-battle state.\nLaunch with npm start to run the local battle server."
	popup.ok_button_text = "Return to map"
	popup.confirmed.connect(_cancel_battle)
	popup.canceled.connect(_cancel_battle)
	var return_button := popup.get_ok_button()
	MenuNav.style_button(return_button)
	return_button.gui_input.connect(func(event: InputEvent) -> void:
		var key := event as InputEventKey
		if key != null and key.pressed and not key.echo and key.keycode in [KEY_E, KEY_Z]:
			return_button.accept_event()
			popup.confirmed.emit()
	)
	add_child(popup)
	popup.popup_centered()
	return_button.grab_focus()


func _cancel_battle() -> void:
	if cup_mode:
		SummitCup.abandon()
		GameState.pending_trainer = {}
		get_tree().change_scene_to_file("res://overworld/overworld.tscn")
		return
	for item in used_medicine:
		GameState.add_item(item)
	used_medicine.clear()
	GameState.party = before_battle.party
	GameState.storage.resize(before_battle.storage_size)
	GameState.ball_counts = before_battle.ball_counts
	GameState.caught_species = before_battle.caught_species
	GameState.journal_species = before_battle.journal_species
	GameState.total_caught = before_battle.total_caught
	GameState.pending_wild = {}
	GameState.pending_trainer = {}
	get_tree().change_scene_to_file("res://overworld/overworld.tscn")


func _on_http_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, mode: String, req: HTTPRequest) -> void:
	req.queue_free()
	if mode == "events":
		poll_busy = false
	_tech_log("http mode=%s result=%d code=%d bytes=%d" % [mode, result, code, body.size()], true)
	if interrupted or battle_done:
		return
	if result != HTTPRequest.RESULT_SUCCESS:
		_interrupt("Lost connection to the local battle server.")
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		_interrupt("The battle server sent an unreadable response.")
		return
	if code < 200 or code >= 300:
		_interrupt(String(parsed.get("error", "Battle request failed.")))
		return
	var data: Dictionary = parsed
	match mode:
		"start":
			battle_id = String(data.get("battle_id", data.get("battleId", "")))
			if battle_id == "":
				battle_id = String(data.get("id", ""))
			if battle_id.is_empty():
				_interrupt("The server could not start this battle.")
				return
			response_deadline = Time.get_ticks_msec() + 15000
			since_seq = -1
			for ev in data.get("events", []):
				_enqueue(ev)
			_set_dialogue("A battle started!")
		"events":
			for ev in data.get("events", []):
				_enqueue(ev)
			battle_done = bool(data.get("done", false))
		"choice":
			pass


func _start_battle() -> void:
	fainted_slots.clear()
	if battle_id != "":
		return
	# --test-battle swaps in QA teams that force burn (Will-O-Wisp), rain
	# (Drizzle Pelipper) and Dynamax so those UI paths can be verified
	# headlessly despite the small story roster. Wild battles (from the
	# overworld or --wild-test) use GameState's party + pending wild mon.
	var wild_set: Dictionary = GameState.pending_wild
	wild_mode = not wild_set.is_empty() and not test_battle
	var trainer_data: Dictionary = GameState.pending_trainer
	trainer_mode = not trainer_data.is_empty() and not wild_mode and not test_battle
	cup_mode = trainer_mode and bool(trainer_data.get("cup", false))
	allow_dynamax = test_battle or (trainer_mode and not cup_mode and GameState.dynamax_unlocked
		and (bool(trainer_data.get("gym", false)) or GameState.has_first_badge))
	if trainer_mode:
		enemy_name = String(trainer_data.get("name", "Rival"))
	run_button.visible = wild_mode
	battle_bg.visible = (wild_mode or trainer_mode) and battle_bg.texture != null
	if wild_mode:
		# The wild Pokemon is ALREADY standing in the grass when the arena
		# appears; only the trainer's Pokemon gets thrown out afterwards.
		_load_species("p2", String(wild_set.get("species", "")), wild_set.get("shiny", false))
		side_name["p2"] = String(wild_set.get("name", wild_set.get("species", "")))
		side_level["p2"] = int(wild_set.get("level", 5))
		side_types["p2"] = _known_types(String(wild_set.get("species", "")))
		_refresh_panels()
	var player_team: Array = _test_player_team() if test_battle else (
		GameState.party_to_sets() if not GameState.party.is_empty() else GameState.starter_sets())
	var enemy_team: Array = [wild_set] if wild_mode else (
		trainer_data.get("team", []) if trainer_mode else (_test_enemy_team() if test_battle else _default_enemy_team()))
	var battle_setup := {
		"player": {"name": "Ash", "team": player_team},
		"enemy": {"name": enemy_name, "team": enemy_team},
		"wild": wild_mode,
		"caughtSpeciesCount": GameState.caught_species.size(),
		"hasFirstBadge": GameState.has_first_badge,
	}
	var stock := {}
	for item: String in MEDICINES:
		stock[item] = 0 if cup_mode else GameState.item_count(item)
	battle_setup["medicine"] = stock
	if allow_dynamax:
		battle_setup["allowDynamax"] = true
	_http(HTTPClient.METHOD_POST, "/battles", battle_setup, "start")


func _default_player_team() -> Array:
	return [
		{"name": "Scorbunny", "species": "Scorbunny", "ability": "Blaze", "moves": ["Ember", "Quick Attack", "Double Kick", "Agility"], "nature": "Jolly", "evs": {"atk": 252, "spe": 252, "hp": 4}, "level": 50},
		{"name": "Grookey", "species": "Grookey", "ability": "Overgrow", "moves": ["Razor Leaf", "Branch Poke", "Rock Tomb", "Growth"], "nature": "Adamant", "evs": {"atk": 252, "spe": 252, "hp": 4}, "level": 50},
		{"name": "Sobble", "species": "Sobble", "ability": "Torrent", "moves": ["Water Gun", "Quick Attack", "Mud-Slap", "Growl"], "nature": "Modest", "evs": {"spa": 252, "spe": 252, "hp": 4}, "level": 50},
	]


func _default_enemy_team() -> Array:
	return [
		{"name": "Rookidee", "species": "Rookidee", "ability": "Keen Eye", "moves": ["Peck", "Fury Attack", "Rock Smash"], "nature": "Jolly", "evs": {"atk": 252, "spe": 252, "hp": 4}, "level": 50},
		{"name": "Yamper", "species": "Yamper", "ability": "Ball Fetch", "moves": ["Tackle", "Nuzzle", "Bite"], "nature": "Adamant", "evs": {"atk": 252, "spe": 252, "hp": 4}, "level": 50},
		{"name": "Chewtle", "species": "Chewtle", "ability": "Strong Jaw", "moves": ["Water Gun", "Bite", "Tackle"], "nature": "Adamant", "evs": {"atk": 252, "hp": 252, "def": 4}, "level": 50},
	]


func _test_player_team() -> Array:
	return [
		{"name": "Arcanine", "species": "Arcanine", "ability": "Intimidate", "moves": ["Will-O-Wisp", "Flare Blitz", "Extreme Speed", "Flamethrower"], "nature": "Adamant", "evs": {"atk": 252, "spe": 252, "hp": 4}, "level": 50},
		{"name": "Pelipper", "species": "Pelipper", "ability": "Drizzle", "moves": ["Surf", "Hurricane", "Roost", "U-turn"], "nature": "Modest", "evs": {"spa": 252, "hp": 252}, "level": 50},
		{"name": "Venusaur", "species": "Venusaur", "ability": "Overgrow", "moves": ["Giga Drain", "Sludge Bomb", "Sleep Powder", "Synthesis"], "nature": "Modest", "evs": {"spa": 252, "spe": 252, "hp": 4}, "level": 50},
	]


func _test_enemy_team() -> Array:
	return [
		{"name": "Ferrothorn", "species": "Ferrothorn", "ability": "Iron Barbs", "moves": ["Power Whip", "Gyro Ball", "Stealth Rock", "Leech Seed"], "nature": "Relaxed", "evs": {"hp": 252, "def": 252, "spd": 4}, "level": 50},
		{"name": "Garchomp", "species": "Garchomp", "ability": "Rough Skin", "moves": ["Earthquake", "Dragon Claw", "Swords Dance", "Stealth Rock"], "nature": "Jolly", "evs": {"atk": 252, "spe": 252, "hp": 4}, "level": 50},
		{"name": "Toxapex", "species": "Toxapex", "ability": "Merciless", "moves": ["Scald", "Toxic", "Poison Jab", "Baneful Bunker"], "nature": "Bold", "evs": {"hp": 252, "def": 252, "spe": 4}, "level": 50},
	]


func _on_poll_timeout() -> void:
	if interrupted or battle_id == "" or battle_done or poll_busy:
		return
	if response_deadline > 0 and Time.get_ticks_msec() > response_deadline and not queue_processing:
		_interrupt("No turn was received from the battle server.")
		return
	poll_busy = true
	_http(HTTPClient.METHOD_GET, "/battles/%s/events?since=%d" % [battle_id, since_seq], {}, "events")


func _send_choice(choice: Dictionary) -> void:
	if interrupted or battle_done or pending_request.is_empty():
		return
	if choice.get("type") != "team":
		GameAudio.play_effect("confirm")
	response_deadline = Time.get_ticks_msec() + 15000
	print("[battle] sent choice: ", JSON.stringify(choice))
	_tech_log("sent choice: %s" % JSON.stringify(choice))
	pending_request = {}
	_hide_menu()
	_set_main_menu_enabled(false)
	_http(HTTPClient.METHOD_POST, "/battles/%s/choice" % battle_id, {"choice": choice}, "choice")


func _input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or interrupted or is_instance_valid(badge_ceremony):
		return
	var key := key_event.keycode if key_event.keycode != KEY_NONE else key_event.physical_keycode
	if key == KEY_TAB:
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			_toggle_log()
		return
	if battle_done:
		return
	var menu: Control = main_menu
	var back := Callable()
	if move_area.visible:
		menu = move_area
		back = _hide_menu
	elif party_panel.visible:
		menu = party_panel
		if not _force_switch_needed():
			back = _hide_menu
	elif bag_panel.visible:
		menu = bag_panel
		back = _bag_back
	if MenuNav.handle_key(event, menu, back) or not event.pressed or event.echo:
		return
	if move_area.visible:
		if key >= KEY_1 and key <= KEY_4:
			_on_move_button(key - KEY_1)
	elif key == KEY_F and not fight_button.disabled:
		_show_moves()
	elif key == KEY_P and not pokemon_button.disabled:
		_show_party()


# --------------------------------------------------------------------------
# Event queue presentation
# --------------------------------------------------------------------------

func _enqueue(ev: Variant) -> void:
	if not (ev is Dictionary):
		return
	var d: Dictionary = ev
	var seq := int(d.get("seq", -1))
	if seq >= 0:
		if seq <= last_seq_seen:
			_tech_log("DUPLICATE event dropped seq=%d type=%s" % [seq, String(d.get("type", "?"))], true)
			return
		last_seq_seen = seq
		_tech_log("event seq=%d type=%s %s" % [seq, String(d.get("type", "?")), JSON.stringify(d).left(220)], true)
	since_seq = maxi(since_seq, seq)
	event_queue.append(d)
	if not queue_processing:
		queue_processing = true
		_process_queue()


func _process_queue() -> void:
	while not event_queue.is_empty():
		var ev: Dictionary = event_queue.pop_front()
		await _present(ev)
	queue_processing = false
	if debug_events:
		print("[battle] queue drained; pending_request_empty=", pending_request.is_empty(), " done=", battle_done)
	if battle_done or interrupted:
		_set_main_menu_enabled(false)
		return
	_try_show_menu()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _present(ev: Dictionary) -> void:
	var type := String(ev.get("type", "raw"))
	if debug_events:
		print("[battle] event seq=", ev.get("seq", -1), " type=", type, " queue_left=", event_queue.size())
	_append_battle_log(_describe_event(ev))
	match type:
		"error":
			_set_dialogue(String(ev.get("message", "Please choose another action.")))
			await _wait(0.65)
		"request":
			response_deadline = 0
			pending_request = ev.get("request", {})
			var side_req: Dictionary = pending_request.get("side", {})
			party_cache = side_req.get("pokemon", [])
			if not pending_request.get("teamPreview", false) and not _force_switch_needed():
				_track_participant(_active_slot())
			_refresh_exp()
		"turn":
			_set_dialogue("Turn %d" % int(ev.get("turn", 0)))
		"move":
			var side := String(ev.get("side", "p1"))
			GameAudio.play_move(ev)
			_set_dialogue("%s used %s!" % [String(ev.get("pokemon", "?")), String(ev.get("move", "?"))])
			await _lunge(side)
			await _wait(0.10)
		"damage", "heal":
			var ref := String(ev.get("target", ev.get("pokemon", "")))
			_update_hp_from_event(ref, ev)
			if type == "damage":
				GameAudio.play_effect("hit", 0.93 if ref.begins_with("p1") else 1.08, -4.0)
				_set_dialogue("%s took damage!" % String(ev.get("pokemon", "?")))
				await _flash_side(_side_of_ref(ref))
			else:
				_set_dialogue("%s recovered HP!" % String(ev.get("pokemon", "?")))
			await _wait(0.18)
		"status":
			var side := _side_of_ref(String(ev.get("target", "")))
			side_status[side] = String(ev.get("status", ""))
			_refresh_panels()
			_set_dialogue("%s was %s!" % [String(ev.get("pokemon", "?")), _status_words(String(ev.get("status", "")))])
			await _wait(0.28)
		"curestatus":
			var side := _side_of_ref(String(ev.get("target", "")))
			side_status[side] = ""
			_refresh_panels()
			_set_dialogue("%s recovered from its condition!" % String(ev.get("pokemon", "?")))
			await _wait(0.25)
		"weather":
			if not bool(ev.get("upkeep", false)):
				_apply_weather(String(ev.get("weather", "none")))
				await _wait(0.24)
		"switch", "drag":
			var side := String(ev.get("side", "p1"))
			if side == "p1" and ev.has("partyIndex"):
				_track_participant(int(ev.partyIndex))
			elif side == "p2":
				_track_participant(_active_participant_slot)
			_load_species(side, String(ev.get("species", "")), ev.get("shiny", false))
			side_name[side] = ("★ " if ev.get("shiny", false) else "") + String(ev.get("pokemon", ""))
			if ev.get("level") != null:
				side_level[side] = int(ev.level)
			var st: Variant = ev.get("status", "")
			side_status[side] = "" if st == null else str(st)
			if ev.get("types") is Array:
				side_types[side] = ev.types
			_update_hp_from_event("%s: %s" % [side + "a", ev.get("pokemon", "")], ev)
			_refresh_panels()
			_play_cry_for(side, _slug(String(ev.get("species", ""))))
			if wild_mode and side == "p2" and type == "switch":
				_set_dialogue("A wild %s appeared!" % String(ev.get("species", "?")))
				# already on the field from battle start: no enter animation
			else:
				_set_dialogue("%s sent out %s!" % [_side_display_name(side), String(ev.get("species", "?"))] if side == "p2" else "Go, %s!" % String(ev.get("pokemon", "?")))
				await _enter_animation(side)
			await _wait(0.16)
		"faint":
			var side := _side_of_ref(String(ev.get("target", "")))
			side_hp[side] = 0.0
			_refresh_panels()
			_set_dialogue("%s fainted!" % String(ev.get("pokemon", "?")))
			await _faint_animation(side)
			if side == "p1":
				var slot := int(ev.get("partyIndex", _active_slot()))
				fainted_slots.append(slot)
				if slot == _active_participant_slot:
					_active_participant_slot = -1
			elif side == "p2":
				_award_xp_for(String(side_species.get("p2", "")), int(side_level["p2"]))
			await _wait(0.18)
		"dynamax":
			var side := _side_of_ref(String(ev.get("target", "")))
			GameAudio.play_effect("power")
			_set_dialogue("%s Dynamaxed!" % String(ev.get("pokemon", "?")))
			await _scale_sprite(side, 1.55)
			await _wait(0.25)
		"dynamaxend":
			var side := _side_of_ref(String(ev.get("target", "")))
			await _scale_sprite(side, 1.0)
		"formechange":
			var side := _side_of_ref(String(ev.get("target", "")))
			var forme := String(ev.get("forme", ""))
			if not forme.contains("Dynamax"):
				await _scale_sprite(side, 1.0)
		"ability":
			_set_dialogue("%s's %s activated!" % [String(ev.get("pokemon", "?")), String(ev.get("ability", "?"))])
			await _wait(0.24)
		"cant":
			_set_dialogue("%s can't move! (%s)" % [String(ev.get("pokemon", "?")), String(ev.get("reason", ""))])
			await _wait(0.30)
		"supereffective":
			_set_dialogue("It's super effective!")
			await _wait(0.24)
		"resisted":
			_set_dialogue("It's not very effective…")
			await _wait(0.24)
		"immune":
			_set_dialogue("It doesn't affect the target…")
			await _wait(0.30)
		"crit":
			_set_dialogue("A critical hit!")
			await _wait(0.24)
		"miss":
			_set_dialogue("%s avoided the attack!" % String(ev.get("target", "?")))
			await _wait(0.30)
		"fail":
			_set_dialogue("The move failed!")
			await _wait(0.24)
		"boost":
			_set_dialogue("%s's %s %s!" % [String(ev.get("pokemon", "?")), _stat_words(String(ev.get("stat", ""))), "rose" if int(ev.get("change", 1)) > 0 else "fell"])
			await _wait(0.22)
		"unboost":
			_set_dialogue("%s's %s fell!" % [String(ev.get("pokemon", "?")), _stat_words(String(ev.get("stat", "")))])
			await _wait(0.22)
		"medicine":
			var item := String(ev.item)
			var slot := int(ev.partyIndex)
			if slot >= 0 and slot < GameState.party.size():
				fainted_slots.erase(slot)
				GameState.party[slot].hp_frac = float(ev.hp) / float(ev.maxhp)
			if GameState.consume_item(item):
				used_medicine.append(item)
			if ev.active:
				_update_hp_from_event("p1a", ev)
			GameAudio.play_effect("heal")
			var message := "%s restored %d HP to %s." % [Items.title(item), int(ev.restored), ev.pokemon]
			_set_dialogue(message)
			_append_battle_log(message)
			await _wait(0.55)
		"catch_begin":
			var ball := String(ev.get("ball", "poke"))
			GameState.ball_counts[ball] = maxi(0, int(GameState.ball_counts.get(ball, 0)) - 1)
			await _present_catch_begin(ev)
		"catch_shake":
			await _present_catch_shake(ev)
		"caught":
			caught_received = true
			GameAudio.play_effect("success")
			var caught_species := String(ev.get("species", "?"))
			var hp_frac := 1.0
			if float(ev.get("maxhp", 0)) > 0.0:
				hp_frac = float(ev.get("hp", 0)) / float(ev.get("maxhp", 1))
			# Catch XP goes to the pre-catch party (Gen 8 Exp All rules:
			# the caught Pokemon itself does not gain from its capture).
			_award_xp_for(String(GameState.pending_wild.get("species", "")), int(GameState.pending_wild.get("level", 5)))
			if GameState.party.size() >= 6:
				_record_progression(["%s was sent to PC storage." % caught_species])
			GameState.add_caught(GameState.pending_wild, hp_frac)
			_set_dialogue("Gotcha! %s was caught!" % caught_species)
			_play_cry_for("p2", _slug(caught_species))
			_tech_log("caught %s (party size now %d)" % [caught_species, GameState.party.size()])
			await _present_catch_success()
		"catch_fail":
			await _present_catch_failure(ev)
		"fled":
			fled_received = true
			ball_sprite.visible = false
			_set_dialogue("Ran away safely!")
			await _wait(0.48)
		"flee_fail":
			_set_dialogue("Can't escape!")
			await _wait(0.30)
		"win", "tie":
			await _end_battle(ev)
		"raw":
			if debug_events:
				print("[battle-raw] ", ev.get("line", ""))


func _end_battle(ev: Dictionary) -> void:
	if _battle_settled:
		return
	_battle_settled = true
	battle_done = true
	_apply_party_hp(ev.get("party_hp"))
	var won: bool = ev.get("winner", "") == "Ash"
	var outcome := ""
	if caught_received:
		outcome = "Caught %s!" % String(GameState.pending_wild.get("species", side_species["p2"]))
	elif fled_received:
		outcome = "Ran away safely!"
	elif ev.type == "tie":
		outcome = "The battle ended in a tie."
	elif won:
		GameAudio.play_effect("victory")
		outcome = "You defeated %s!" % enemy_name if trainer_mode else "Victory!"
	else:
		outcome = "You lost to %s!" % enemy_name if trainer_mode else "You lost the battle!"
	var lines: Array[String] = []
	if not (wild_mode or trainer_mode):
		await _present_battle_results(outcome, lines)
		return
	if cup_mode:
		await _present_battle_results(outcome, lines)
		SummitCup.finish_match(won)
		get_tree().change_scene_to_file("res://overworld/overworld.tscn")
		return
	if GameState.respawn_if_party_fainted():
		var place := "Willowmere Waystation" if GameState.last_healing_location == GameState.HEALING_WAYSTATION else "home in Aurea Town"
		lines.append("Back at %s, your team fully recovered." % place)
	var ceremony_info := {}
	if trainer_mode and won:
		var trainer_id := String(GameState.pending_trainer.get("id", "lia_route1"))
		var reward := int(GameState.pending_trainer.get("reward", 300))
		var is_gym_battle := _is_gym_trainer(trainer_id, GameState.pending_trainer)
		var first_gym_win := is_gym_battle and _is_first_gym_win(trainer_id)
		if not GameState.defeated_trainers.has(trainer_id):
			GameState.defeated_trainers.append(trainer_id)
		GameState.money += reward
		lines.append("You earned ₽%d!" % reward)
		if trainer_id == "aurea_gym" and first_gym_win:
			GameState.has_first_badge = true
		if is_gym_battle:
			ceremony_info = _badge_ceremony_info(trainer_id, first_gym_win, reward)
	var previous := GameState.party.duplicate(true)
	_record_progression(GameState.check_evolutions())
	_record_progression(_learn_moves(previous))
	if not fled_received:
		GameState.battles_completed += 1
	GameState.pending_trainer = {}
	GameState.pending_wild = {}
	GameState.autosave()
	for line: String in lines:
		_append_battle_log(line)
	if not fled_received:
		await _present_battle_results(outcome, lines)
	if not ceremony_info.is_empty():
		await _present_badge_ceremony(ceremony_info)
	get_tree().change_scene_to_file("res://overworld/overworld.tscn")


func _is_gym_trainer(trainer_id: String, data: Dictionary) -> bool:
	return trainer_id in ["aurea_gym", "tide_gym"] or bool(data.get("gym", false))


func _is_first_gym_win(trainer_id: String) -> bool:
	if GameState.defeated_trainers.has(trainer_id):
		return false
	if trainer_id == "aurea_gym" and GameState.has_first_badge:
		return false
	return true


func _badge_ceremony_info(trainer_id: String, first_win: bool, reward: int) -> Dictionary:
	var is_tide := trainer_id == "tide_gym"
	var badge_name := "Tide Badge" if is_tide else "Grove Badge"
	var perks := ""
	var next_text := ""
	var quote := ""
	if first_win:
		if is_tide:
			perks = "✓  Both badges collected\n✓  Tidewatch Lift unlocked"
			next_text = "Next:  Take the west lift back to Route 1"
			quote = "You made it from the low reeds to the highest tide. The lift is yours."
		else:
			perks = "✓  Trail south of Route 1 is now open\n✓  Dynamax unlocked in trainer battles\n✓  Wild Pokémon are easier to catch"
			next_text = "Next:  Head south — take the trail below Route 1"
			quote = "A badge is a promise. Take good care of the team that earned it."
	else:
		perks = "Rematch clear — your %s is already in the case.\nNo new badge this time." % badge_name
		next_text = "Next:  " + ("Take the west lift back to Route 1" if is_tide else "Head south — take the trail below Route 1")
		quote = "A clean win. Come back sharper and I'll be waiting."
	return {
		"gym_id": trainer_id,
		"badge_kind": "tide" if is_tide else "grove",
		"badge_name": badge_name,
		"trainer_name": enemy_name,
		"reward": reward,
		"is_first_win": first_win,
		"perks": perks,
		"next_destination": next_text,
		"quote": quote,
		"reveal_seconds": 1.35 if first_win else 0.65,
	}


func _present_badge_ceremony(info: Dictionary) -> void:
	var ceremony = BadgeCeremony.new()
	ceremony.name = "BadgeCeremony"
	ceremony.setup(info)
	badge_ceremony = ceremony
	_set_main_menu_enabled(false)
	_hide_menu()
	add_child(ceremony)
	move_child(ceremony, get_child_count() - 1)
	_tech_log("badge ceremony shown gym=%s first=%s" % [String(info.get("gym_id", "")), str(bool(info.get("is_first_win", false)))])
	await ceremony.dismissed
	badge_ceremony = null


func _learn_moves(previous: Array) -> Array:
	var lines: Array = []
	for i in previous.size():
		var mon: Dictionary = GameState.party[i]
		for move in Tutor.learn_on_level(mon, GameState.progression, previous[i].level, previous[i].species):
			lines.append("%s learned %s!" % [mon.species, move])
	return lines


func _active_slot() -> int:
	for member in party_cache:
		if member.get("active", false):
			return int(member.get("partyIndex", 0))
	return 0


func _refresh_exp() -> void:
	var index := _active_slot()
	if index < 0 or index >= GameState.party.size():
		return
	var mon: Dictionary = GameState.party[index]
	var growth: String = GameState.SPECIES_DATA.get(mon.species, {}).get("growth", "medium-fast")
	var start := GameState.xp_for_level(growth, mon.level)
	var end := GameState.xp_for_level(growth, mon.level + 1)
	exp_bar.value = 100.0 * (mon.xp - start) / (end - start) if end > start else 100.0


func _take_screenshot() -> void:
	await get_tree().create_timer(5.0).timeout
	get_window().grab_focus()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png("/tmp/opencode/battle.png")
	print("[battle] screenshot err=", err, " size=", img.get_size())
	get_tree().quit()


func _present_catch_begin(ev: Dictionary) -> void:
	var ball := String(ev.get("ball", "poke"))
	var path := "res://assets/balls/%s.png" % ball
	if ResourceLoader.exists(path):
		ball_sprite.texture = load(path)
	else:
		ball_sprite.texture = preload("res://assets/balls/poke.png")
	var critical := bool(ev.get("critical", false))
	ball_sprite.visible = true
	ball_sprite.modulate = Color.WHITE
	ball_sprite.scale = Vector2.ONE
	var hand := Vector2(321, 366)
	ball_sprite.position = hand
	GameAudio.play_effect("throw")
	_set_dialogue("You used the %s!" % _ball_display_name(ball))
	var flight := create_tween()
	flight.tween_method(func(progress: float) -> void:
		ball_sprite.position = hand.lerp(BALL_IMPACT, progress) - Vector2(0, 118.0 * sin(PI * progress))
		ball_sprite.rotation = -TAU * progress
	, 0.0, 1.0, 0.46)
	await flight.finished
	ball_sprite.rotation = 0.0
	_pulse_capture_fx(BALL_IMPACT, CAPTURE_MINT if critical else CAPTURE_AMBER, 54.0, 0.30)
	enemy_sprite.pivot_offset = enemy_sprite.size * 0.5
	var absorb := create_tween().set_parallel(true)
	absorb.tween_property(enemy_sprite, "modulate", Color(1.65, 1.22, 0.88, 0.70), 0.22)
	absorb.tween_property(enemy_sprite, "scale", Vector2(0.05, 0.05), 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await absorb.finished
	enemy_sprite.visible = false
	enemy_placeholder.hide()
	if critical:
		GameAudio.play_effect("shake", 1.28, -3.0)
	var drop := create_tween()
	drop.tween_property(ball_sprite, "position", BALL_REST, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	drop.tween_callback(_pulse_capture_fx.bind(BALL_REST, CAPTURE_AMBER, 46.0, 0.20, false))
	drop.tween_property(ball_sprite, "position", BALL_REST - Vector2(0, 18), 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	drop.parallel().tween_property(ball_sprite, "scale", Vector2(0.92, 1.08), 0.09)
	drop.tween_property(ball_sprite, "position", BALL_REST, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	drop.parallel().tween_property(ball_sprite, "scale", Vector2.ONE, 0.10)
	await drop.finished
	_set_dialogue("…")
	await _wait(0.65)


func _present_catch_shake(ev: Dictionary) -> void:
	if not ball_sprite.visible:
		return
	var beat := int(ev.get("index", 1))
	var critical := bool(ev.get("critical", false))
	var direction := -1.0 if beat % 2 == 1 else 1.0
	var amplitude := 9.0 + 3.0 * beat
	var color := CAPTURE_MINT if critical else CAPTURE_AMBER
	GameAudio.play_effect("shake", 0.90 + 0.10 * beat)
	_pulse_capture_fx(BALL_REST, color, 51.0 + 10.0 * beat, 0.28)
	var shake := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	shake.tween_property(ball_sprite, "rotation_degrees", direction * amplitude, 0.11)
	shake.parallel().tween_property(ball_sprite, "position", BALL_REST + Vector2(direction * 4.0, -5.0), 0.11)
	shake.tween_property(ball_sprite, "rotation_degrees", -direction * amplitude * 0.65, 0.14)
	shake.parallel().tween_property(ball_sprite, "position", BALL_REST - Vector2(direction * 4.0, 0), 0.14)
	shake.tween_property(ball_sprite, "rotation_degrees", 0.0, 0.11)
	shake.parallel().tween_property(ball_sprite, "position", BALL_REST, 0.11)
	shake.tween_interval(0.44 + 0.09 * beat)
	await shake.finished


func _present_catch_success() -> void:
	_pulse_capture_fx(BALL_REST, CAPTURE_MINT, 96.0, 0.58, true)
	ball_sprite.modulate = Color(1.7, 1.9, 1.4)
	var settle := create_tween()
	settle.tween_property(ball_sprite, "scale", Vector2(1.12, 1.12), 0.09)
	settle.parallel().tween_property(ball_sprite, "modulate", Color.WHITE, 0.27)
	settle.tween_property(ball_sprite, "scale", Vector2.ONE, 0.14)
	settle.tween_interval(0.32)
	await settle.finished


func _present_catch_failure(ev: Dictionary) -> void:
	var species := String(ev.get("species", ""))
	_set_dialogue("The wild %s broke free!" % species)
	_play_cry_for("p2", _slug(species))
	_pulse_capture_fx(BALL_REST, CAPTURE_CORAL, 108.0, 0.40, true)
	ball_sprite.hide()
	enemy_placeholder.show()
	enemy_sprite.visible = enemy_sprite.texture != null
	enemy_sprite.modulate = Color(1.7, 0.77, 0.64, 0.9)
	var destination := enemy_sprite.position
	enemy_sprite.position += BALL_REST - BALL_IMPACT
	var release := create_tween().set_parallel(true)
	release.tween_property(enemy_sprite, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	release.tween_property(enemy_sprite, "position", destination, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	release.tween_property(enemy_sprite, "modulate", Color.WHITE, 0.30)
	await release.finished
	await _wait(0.19)


func _pulse_capture_fx(ball_position: Vector2, color: Color, spread: float, seconds: float, stars := false) -> void:
	if _capture_fx_tween != null and _capture_fx_tween.is_running():
		_capture_fx_tween.kill()
	_capture_fx_center = ball_position + ball_sprite.pivot_offset
	_capture_fx_color = color
	_capture_fx_spread = spread
	_capture_fx_stars = stars
	_capture_fx_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_capture_fx_tween.tween_method(func(progress: float) -> void:
		_capture_fx_progress = progress
		_capture_fx.queue_redraw()
	, 0.0, 1.0, seconds)


func _draw_capture_fx() -> void:
	if _capture_fx_progress >= 1.0:
		return
	var tone := _capture_fx_color
	tone.a *= 1.0 - _capture_fx_progress
	for i: int in range(12):
		var angle := TAU * float(i) / 12.0
		var radius := lerpf(24.0, _capture_fx_spread, _capture_fx_progress)
		var point := (_capture_fx_center + Vector2.from_angle(angle) * radius).snapped(Vector2(3, 3))
		var pixel := 3.0 if i % 2 == 0 else 6.0
		_capture_fx.draw_rect(Rect2(point - Vector2.ONE * pixel * 0.5, Vector2.ONE * pixel), tone)
		if _capture_fx_stars and i % 2 == 0:
			_capture_fx.draw_rect(Rect2(point - Vector2(6, 1.5), Vector2(12, 3)), tone)
			_capture_fx.draw_rect(Rect2(point - Vector2(1.5, 6), Vector2(3, 12)), tone)


func _set_dialogue(text: String) -> void:
	dialogue_label.text = text


func _side_of_ref(ref: String) -> String:
	if ref.begins_with("p1"):
		return "p1"
	if ref.begins_with("p2"):
		return "p2"
	return "p1"


func _side_display_name(side: String) -> String:
	return enemy_name if side == "p2" else GameState.profile_name


func _update_hp_from_event(ref: String, ev: Dictionary) -> void:
	var side := _side_of_ref(ref)
	var hp := float(ev.get("hp", 0))
	var maxhp := float(ev.get("maxhp", 0))
	if maxhp > 0:
		side_hp[side] = clampf(hp / maxhp, 0.0, 1.0)
		_animate_hp_bar(side, side_hp[side] * 100.0)
	elif bool(ev.get("fainted", false)):
		side_hp[side] = 0.0
		_animate_hp_bar(side, 0.0)
	_refresh_panels(hp, maxhp, side)


func _animate_hp_bar(side: String, value: float) -> void:
	var bar: ProgressBar = player_hp_bar if side == "p1" else enemy_hp_bar
	var tween := create_tween()
	tween.tween_property(bar, "value", value, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _hp_color(frac: float) -> Color:
	if frac > 0.5:
		return Color(0.30, 0.85, 0.35)
	if frac > 0.2:
		return Color(0.95, 0.80, 0.25)
	return Color(0.90, 0.30, 0.25)


func _type_color(type_name: String) -> Color:
	return Color.html(String(TYPE_COLORS.get(type_name.to_lower(), "#888888")))


func _update_type_tag(box: HBoxContainer, icon1: TextureRect, icon2: TextureRect, types: Array) -> void:
	if box == null:
		return
	var icons := [icon1, icon2]
	var any_visible := false
	for i in range(icons.size()):
		var tex_rect: TextureRect = icons[i]
		if i < types.size():
			var path := "res://assets/types/%s.png" % String(types[i]).to_lower()
			if ResourceLoader.exists(path):
				tex_rect.texture = load(path)
				tex_rect.visible = true
				any_visible = true
			else:
				tex_rect.visible = false
		else:
			tex_rect.visible = false
	box.visible = any_visible


func _refresh_panels(hp := -1.0, maxhp := -1.0, side := "") -> void:
	player_name_label.text = side_name["p1"] if String(side_name["p1"]) != "" else String(side_species["p1"])
	player_level_label.text = "Lv. %d" % int(side_level["p1"])
	player_status_label.text = _status_words(String(side_status["p1"])).to_upper()
	if side == "p1" and hp >= 0 and maxhp > 0:
		player_hp_label.text = "%d / %d" % [int(hp), int(maxhp)]

	enemy_name_label.text = side_name["p2"] if String(side_name["p2"]) != "" else String(side_species["p2"])
	enemy_level_label.text = "Lv. %d" % int(side_level["p2"])
	enemy_status_label.text = _status_words(String(side_status["p2"])).to_upper()
	if side == "p2" and hp >= 0 and maxhp > 0:
		enemy_hp_label.text = "%d / %d" % [int(hp), int(maxhp)]
	_update_type_tag(player_type_box, player_type_icon1, player_type_icon2, side_types.get("p1", []))
	_update_type_tag(enemy_type_box, enemy_type_icon1, enemy_type_icon2, side_types.get("p2", []))
	if player_hp_fill != null:
		player_hp_fill.bg_color = _hp_color(float(side_hp["p1"]))
	if enemy_hp_fill != null:
		enemy_hp_fill.bg_color = _hp_color(float(side_hp["p2"]))


func _status_words(status: String) -> String:
	match status:
		"brn": return "burned"
		"psn": return "poisoned"
		"tox": return "badly poisoned"
		"par": return "paralyzed"
		"slp": return "asleep"
		"frz": return "frozen"
		"": return ""
		_: return status


func _stat_words(stat: String) -> String:
	match stat:
		"atk": return "Attack"
		"def": return "Defense"
		"spa": return "Sp. Atk"
		"spd": return "Sp. Def"
		"spe": return "Speed"
		"accuracy": return "accuracy"
		"evasion": return "evasiveness"
		_: return stat


func _apply_weather(weather: String) -> void:
	rain_particles.emitting = false
	snow_particles.emitting = false
	var tint := Color(1, 1, 1, 0)
	match weather:
		"RainDance":
			tint = Color(0.45, 0.55, 0.85, 0.16)
			rain_particles.emitting = true
			_set_dialogue("It started to rain!")
		"Sandstorm":
			tint = Color(0.85, 0.65, 0.35, 0.18)
			_set_dialogue("A sandstorm kicked up!")
		"SunnyDay":
			tint = Color(1.0, 0.85, 0.45, 0.14)
			_set_dialogue("The sunlight turned harsh!")
		"Snow":
			tint = Color(0.85, 0.90, 1.0, 0.16)
			snow_particles.emitting = true
			_set_dialogue("It started to snow!")
		"none":
			_set_dialogue("The weather cleared up.")
		_:
			_set_dialogue("%s took effect!" % weather)
	var tween := create_tween()
	tween.tween_property(weather_tint, "color", tint, 0.5)


func _lunge(side: String) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	var offset := Vector2(46, -34) if side == "p1" else Vector2(-46, 34)
	var start := tex.position
	var tween := create_tween()
	tween.tween_property(tex, "position", start + offset, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(tex, "position", start, 0.17).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


func _flash_side(side: String) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	if tex.texture == null:
		return
	var tween := create_tween()
	tween.tween_property(tex, "modulate", Color(1.6, 0.5, 0.5), 0.06)
	tween.tween_property(tex, "modulate", Color.WHITE, 0.12)
	await tween.finished


func _enter_animation(side: String) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	tex.modulate = Color(1, 1, 1, 0.2)
	tex.scale = Vector2(0.6, 0.6)
	tex.pivot_offset = tex.size * 0.5
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(tex, "modulate:a", 1.0, 0.24)
	tween.tween_property(tex, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tween.finished


func _faint_animation(side: String) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(tex, "position:y", tex.position.y + 52.0, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(tex, "modulate:a", 0.0, 0.32)
	await tween.finished
	tex.position.y -= 52.0


func _scale_sprite(side: String, amount: float) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	tex.pivot_offset = tex.size * 0.5
	var tween := create_tween()
	tween.tween_property(tex, "scale", Vector2(amount, amount), 0.30).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tween.finished


# --------------------------------------------------------------------------
# Sprites / cries (cached assets only; see tools/cache-data.mjs)
# --------------------------------------------------------------------------

func _slug(name: String) -> String:
	var s := name.to_lower()
	s = s.replace(".", "").replace("'", "")
	s = s.replace(" ", "-")
	for suffix in ["-dynamax", "-mega", "-gmax"]:
		if s.ends_with(suffix):
			s = s.left(s.length() - suffix.length())
	return s


func _known_types(species: String) -> Array:
	return GameState.progression.get(species, {}).get("types", [])


func _load_species(side: String, species: String, shiny := false) -> void:
	side_species[side] = species
	var path := PartyPanel.sprite_path(_slug(species), shiny, side == "p1")
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	var placeholder: Label = player_placeholder if side == "p1" else enemy_placeholder
	if ResourceLoader.exists(path):
		tex.texture = load(path)
		tex.visible = true
		tex.scale = Vector2.ONE
		tex.modulate = Color.WHITE
		tex.rotation = 0.0
		placeholder.text = ""
	else:
		tex.texture = null
		tex.visible = false
		placeholder.text = species


func _play_cry_for(_side: String, species_slug: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var path := "res://assets/cries/%s.ogg" % species_slug
	if ResourceLoader.exists(path):
		cry_player.stream = load(path)
		cry_player.play()


# --------------------------------------------------------------------------
# Choice UI
# --------------------------------------------------------------------------

func _set_main_menu_enabled(enabled: bool) -> void:
	fight_button.disabled = not enabled
	pokemon_button.disabled = not enabled
	bag_button.disabled = not enabled or not _has_battle_items()
	run_button.disabled = not enabled
	if enabled and main_menu.visible:
		var current := get_viewport().gui_get_focus_owner() as BaseButton
		MenuNav.focus_first(main_menu, current)


func _hide_menu() -> void:
	var previous := fight_button
	if bag_panel.visible:
		previous = bag_button
	elif party_panel.visible:
		previous = pokemon_button
	move_area.visible = false
	main_menu.visible = true
	party_panel.visible = false
	bag_panel.visible = false
	if not pending_request.is_empty():
		MenuNav.focus_first(main_menu, previous)


func _current_moves() -> Array:
	if pending_request.is_empty():
		return []
	var active_list: Array = pending_request.get("active", [])
	if active_list.is_empty():
		return []
	var active: Dictionary = active_list[0]
	var max_moves: Dictionary = active.get("maxMoves", {})
	# Gen 8 requests ALWAYS carry a maxMoves preview list. Only use it when
	# already Dynamaxed (signalled by canDynamax being absent/false);
	# otherwise it shadows the real moves (and its entries have no "id").
	if allow_dynamax and max_moves.has("maxMoves") and not bool(active.get("canDynamax", false)):
		return max_moves["maxMoves"]
	return active.get("moves", [])


func _can_dynamax() -> bool:
	if not allow_dynamax:
		return false
	var active_list: Array = pending_request.get("active", [])
	if active_list.is_empty():
		return false
	return bool(active_list[0].get("canDynamax", false))


func _prettify_move(id: String) -> String:
	var max_names := {
		"maxflare": "Max Flare", "maxstrike": "Max Strike", "maxguard": "Max Guard",
		"maxhail": "Max Hailstorm", "maxooze": "Max Ooze", "maxgeyser": "Max Geyser",
		"maxairstream": "Max Airstream", "maxdarkness": "Max Darkness",
		"maxknuckle": "Max Knuckle", "maxovergrowth": "Max Overgrowth",
		"maxsteelspike": "Max Steelspike", "maxlightning": "Max Lightning",
		"maxmindstorm": "Max Mindstorm", "maxrockfall": "Max Rockfall",
		"maxquack": "Max Quack", "maxstarfall": "Max Starfall",
		"maxwyrmwind": "Max Wyrmwind", "maxflutterby": "Max Flutterby",
		"maxmustard": "Max Mustard",
	}
	if max_names.has(id):
		return max_names[id]
	var words: Array = []
	for w in id.split("-"):
		words.append(w.capitalize())
	return " ".join(words)


func _track_participant(slot: int) -> void:
	if slot < 0:
		return
	_active_participant_slot = slot
	if not participants.has(slot):
		participants.append(slot)


func _award_xp_for(species: String, level: int) -> void:
	if species == "" or GameState.party.is_empty() or cup_mode:
		return
	var previous := GameState.party.duplicate(true)
	var notices := GameState.award_xp(species, level, participants, fainted_slots)
	participants.clear()
	notices.append_array(_learn_moves(previous))
	_record_progression(notices)
	_refresh_exp()
	_tech_log("XP from %s Lv%d: %s" % [species, level, str(notices)])


func _record_progression(lines: Array) -> void:
	for line: String in lines:
		_append_battle_log(line)
		if not line.begins_with("XP   "):
			_progression_notices.append(line)


func _present_battle_results(outcome: String, extra_lines: Array[String]) -> void:
	_set_dialogue(outcome)
	var rows := extra_lines.duplicate()
	var starting_party: Array = before_battle.party
	for index: int in range(starting_party.size()):
		var mon: Dictionary = GameState.party[index]
		var gained := int(mon.get("xp", 0)) - int(starting_party[index].get("xp", 0))
		if gained > 0:
			rows.append("%s   +%d XP" % [String(mon.species), gained])
	rows.append_array(_progression_notices)
	if rows.is_empty():
		await _wait(0.65)
		return
	if _progression_notices.any(func(line: String) -> bool:
		return line.contains(" grew to Lv. ") or line.contains(" evolved into ")
	):
		GameAudio.play_effect("level")

	var panel := PanelContainer.new()
	panel.name = "BattleResults"
	panel.position = Vector2(16, 546)
	panel.size = Vector2(1248, 168)
	var style := _panel_style(Color("213039"))
	style.border_color = Color("a8ca9d")
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 7)
	panel.add_child(body)
	var heading := HBoxContainer.new()
	body.add_child(heading)
	var title := _make_label(outcome, 26, Color("f8f0cf"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var advance := _make_button("Continue")
	advance.custom_minimum_size = Vector2(144, 36)
	heading.add_child(advance)
	advance.gui_input.connect(func(event: InputEvent) -> void:
		var key := event as InputEventKey
		if key != null and key.pressed and not key.echo and key.keycode in [KEY_E, KEY_Z]:
			advance.accept_event()
			advance.pressed.emit()
	)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 3)
	body.add_child(grid)
	var advance_timer := Timer.new()
	advance_timer.one_shot = true
	advance_timer.timeout.connect(advance.pressed.emit)
	panel.add_child(advance_timer)
	advance.grab_focus()
	const ROWS_PER_PAGE := 6
	for offset: int in range(0, rows.size(), ROWS_PER_PAGE):
		for entry: Node in grid.get_children():
			grid.remove_child(entry)
			entry.queue_free()
		var count := mini(ROWS_PER_PAGE, rows.size() - offset)
		advance.text = "Next" if offset + count < rows.size() else "Continue"
		for i: int in range(count):
			var line := _make_label(rows[offset + i], 20, Color("e1ecdd"))
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(line)
		advance_timer.start(1.25 + 0.28 * count)
		await advance.pressed
		advance_timer.stop()
	panel.queue_free()


func _apply_party_hp(fracs: Variant) -> void:
	# Persist end-of-battle HP fractions (team order == GameState.party
	# order) so damage carries over between battles until healed at home.
	if not (fracs is Array):
		return
	var arr: Array = fracs
	for i in range(mini(arr.size(), GameState.party.size())):
		GameState.party[i]["hp_frac"] = clampf(float(arr[i]), 0.0, 1.0)
	_tech_log("party HP persisted: %s" % str(arr))


func _move_tooltip(label: String, entry: Dictionary) -> String:
	# Hover info for a move button: type/category line, power/accuracy,
	# then the move description from the sidecar's Dex enrichment.
	var mtype := String(entry.get("type", ""))
	var category := String(entry.get("category", ""))
	var head := label
	if mtype != "" or category != "":
		head += "\n" + " · ".join([mtype.capitalize(), category].filter(func(s): return s != ""))
	var stats: Array = []
	var power := int(entry.get("power", 0))
	if power > 0:
		stats.append("Power %d" % power)
	if entry.get("accuracy") != null:
		stats.append("Accuracy %s%%" % str(entry.get("accuracy")))
	var priority := int(entry.get("priority", 0))
	if priority != 0:
		stats.append("Priority %+d" % priority)
	if not stats.is_empty():
		head += "\n" + " · ".join(stats)
	var desc := String(entry.get("desc", ""))
	if desc != "":
		head += "\n" + desc
	return head


func _show_moves() -> void:
	if pending_request.is_empty() or battle_done or _force_switch_needed():
		return
	var moves := _current_moves()
	if moves.is_empty():
		return
	move_area.visible = true
	main_menu.visible = false
	party_panel.visible = false
	bag_panel.visible = false
	dynamax_check.visible = _can_dynamax()
	if not dynamax_check.visible:
		dynamax_check.button_pressed = false
	for i in range(move_buttons.size()):
		var b: Button = move_buttons[i]
		if i < moves.size():
			var entry: Dictionary = moves[i]
			# Prefer the engine's display name ("Razor Leaf"); fall back to
			# prettifying the id/"move" slug ("maxflare" -> "Max Flare").
			var raw_move := String(entry.get("move", entry.get("id", "?")))
			var label := raw_move if raw_move.contains(" ") else _prettify_move(raw_move)
			if entry.has("pp") and entry.has("maxpp"):
				label += "   PP %d/%d" % [int(entry.pp), int(entry.maxpp)]
			b.text = label
			b.tooltip_text = _move_tooltip(label, entry)
			# Type icon (official Bulbapedia IC) when available, else tint.
			var mtype := String(entry.get("type", "")).to_lower()
			var icon_path := "res://assets/types/%s.png" % mtype
			if mtype != "" and ResourceLoader.exists(icon_path):
				b.icon = load(icon_path)
				b.expand_icon = true
				for state_name in ["normal", "hover", "pressed"]:
					var sb := b.get_theme_stylebox(state_name) as StyleBoxFlat
					if sb != null:
						sb.bg_color = Color(0.93, 0.91, 0.85) if state_name == "normal" else Color(0.85, 0.82, 0.74)
				b.add_theme_color_override("font_color", Color(0.12, 0.12, 0.16))
			else:
				b.icon = null
				if mtype != "":
					var tc := _type_color(mtype)
					for state_name in ["normal", "hover", "pressed"]:
						var sb2 := b.get_theme_stylebox(state_name) as StyleBoxFlat
						if sb2 != null:
							sb2.bg_color = tc.lightened(0.35) if state_name == "normal" else tc
					b.add_theme_color_override("font_color", Color(0.12, 0.12, 0.14) if tc.get_luminance() > 0.55 else Color.WHITE)
			if debug_events:
				print("[battle] move button ", i, ": '", label, "'")
			b.disabled = bool(entry.get("disabled", false)) or int(entry.get("pp", 1)) <= 0
			b.visible = true
		else:
			b.visible = false
			b.tooltip_text = ""
	var first_move: BaseButton
	for button: BaseButton in move_buttons:
		if button.visible and not button.disabled:
			first_move = button
			break
	MenuNav.focus_first(move_area, first_move)
	if autoplay:
		await _wait(0.15)
		# QA wild battle: weaken the target first, then throw balls.
		if wild_mode:
			if float(side_hp["p2"]) > 0.35:
				_on_move_button(0)
			else:
				_throw_ball("ultra")
		# QA test battle sequence: burn with Will-O-Wisp (retry on miss),
		# then Dynamax Flare Blitz — exercises status + Dynamax paths.
		elif test_battle and String(side_species["p1"]) == "Arcanine" and String(side_status["p2"]) == "" and autoplay_burn_attempts < 3:
			autoplay_burn_attempts += 1
			_on_move_button(0)
		elif test_battle and _can_dynamax() and not autoplay_dynamaxed and moves.size() > 1:
			autoplay_dynamaxed = true
			dynamax_check.button_pressed = true
			_on_move_button(1)
		else:
			_on_move_button(0)


func _show_party() -> void:
	if pending_request.is_empty() or battle_done:
		return
	move_area.visible = false
	main_menu.visible = false
	bag_panel.visible = false
	var must_switch := _force_switch_needed()
	party_back_button.visible = not must_switch
	for i in range(party_buttons.size()):
		var b: Button = party_buttons[i]
		if i < party_cache.size():
			var entry: Dictionary = party_cache[i]
			var details := String(entry.get("details", "?"))
			var condition := String(entry.get("condition", ""))
			var species := details.split(", ")[0]
			var type_str := ""
			for t in entry.get("types", []):
				type_str += ("/" if type_str != "" else "(") + String(t).capitalize()
			if type_str != "":
				type_str += ")"
			b.text = "%s%s   %s" % [species, type_str, condition]
			b.disabled = condition.ends_with(" fnt") or (i == _active_party_index() and not must_switch)
			b.visible = true
		else:
			b.visible = false
	party_panel.visible = true
	MenuNav.focus_first(party_panel)
	if autoplay:
		await _wait(0.15)
		var first := _first_alive_bench()
		if first >= 0:
			_on_party_button(first)


func _force_switch_needed() -> bool:
	var flags: Array = pending_request.get("forceSwitch", [])
	for f in flags:
		if bool(f):
			return true
	return false


func _active_party_index() -> int:
	for i in range(party_cache.size()):
		var entry: Dictionary = party_cache[i]
		if bool(entry.get("active", false)):
			return i
	return 0


func _first_alive_bench() -> int:
	var active_idx := _active_party_index()
	for i in range(party_cache.size()):
		var entry: Dictionary = party_cache[i]
		if i != active_idx and not String(entry.get("condition", "")).ends_with(" fnt"):
			return i
	return -1


func _on_move_button(index: int) -> void:
	if pending_request.is_empty() or not move_area.visible:
		return
	var moves := _current_moves()
	if index >= moves.size():
		return
	var entry: Dictionary = moves[index]
	if bool(entry.get("disabled", false)) or int(entry.get("pp", 1)) <= 0:
		return
	var choice := {"type": "move", "move": index + 1}
	if dynamax_check.visible and dynamax_check.button_pressed and _can_dynamax():
		choice["dynamax"] = true
	_send_choice(choice)


func _ball_display_name(ball: String) -> String:
	return String(BALL_NAMES.get(ball, ball))


func _has_battle_items() -> bool:
	if cup_mode:
		return false
	for item: String in MEDICINES:
		if GameState.item_count(item) > 0:
			return true
	return wild_mode and GameState.ball_counts.values().any(func(n): return n > 0)


func _bag_back() -> void:
	if medicine_selected.is_empty():
		_hide_menu()
	else:
		_show_bag()


func _show_bag() -> void:
	if pending_request.is_empty() or battle_done or _force_switch_needed() or _current_moves().is_empty():
		return
	move_area.hide()
	main_menu.hide()
	party_panel.hide()
	medicine_selected = ""
	bag_title.text = "Bag    /    Wild encounter" if wild_mode else "Bag    /    Medicine"
	bag_help.text = "Using medicine costs one turn. Choose a partner after selecting an item."
	if wild_mode and not GameState.has_first_badge and int(side_level.p2) > int(side_level.p1):
		bag_help.text = "Higher-level foe! Until the Grove Badge, switch to a partner at its level or higher for better odds. Medicine costs a turn."
	elif wild_mode:
		bag_help.text = "Low HP and status help. Sleep and freezing help most. Better balls raise the odds. Medicine costs a turn."
	for i in bag_buttons.size():
		var item: String = BALL_ORDER[i] if i < BALL_ORDER.size() else MEDICINES[i - BALL_ORDER.size()]
		var count := GameState.item_count(item)
		var button := bag_buttons[i]
		var ball := item in BALL_ORDER
		button.visible = count > 0 and (not ball or wild_mode)
		if not button.visible:
			continue
		button.icon = Items.icon(item)
		button.tooltip_text = Items.description(item)
		button.disabled = false
		button.text = "%s   ×%d" % [Items.title(item), count]
		if not ball:
			button.text += "       " + ("Half HP if fainted" if item == "revive" else "+%d HP" % Items.MEDICINE_HP[item])
	_center_bag()


func _center_bag() -> void:
	bag_panel.show()
	bag_panel.size = Vector2(612, 0)
	bag_panel.position = ((Vector2(VIEW_W, VIEW_H) - bag_panel.size) / 2.0).round()
	MenuNav.focus_first(bag_panel)


func _show_medicine_targets(item: String) -> void:
	medicine_selected = item
	bag_title.text = "%s    /    Choose a partner" % Items.title(item)
	bag_help.text = "Revive a partner that fainted in this battle." if item == "revive" else Items.description(item)
	for i in bag_buttons.size():
		var button := bag_buttons[i]
		button.visible = i < party_cache.size()
		if not button.visible:
			continue
		var mon: Dictionary = party_cache[i]
		var hp := String(mon.condition).split(" ")[0].split("/")
		var fainted := String(mon.condition).ends_with(" fnt")
		button.disabled = not fainted if item == "revive" else (fainted or hp.size() < 2 or hp[0] == hp[1])
		button.icon = Items.icon(item)
		button.tooltip_text = ""
		button.text = "%s   ·   %s" % [String(mon.details).split(", ")[0], mon.condition]
	_center_bag()


func _on_bag_row(index: int) -> void:
	if pending_request.is_empty() or not bag_panel.visible or not bag_buttons[index].visible or bag_buttons[index].disabled:
		return
	if not medicine_selected.is_empty():
		_send_choice({"type": "medicine", "item": medicine_selected, "partyIndex": int(party_cache[index].get("partyIndex", index))})
	elif index < BALL_ORDER.size():
		_throw_ball(BALL_ORDER[index])
	else:
		_show_medicine_targets(MEDICINES[index - BALL_ORDER.size()])


func _throw_ball(ball: String) -> void:
	if int(GameState.ball_counts.get(ball, 0)) <= 0:
		return
	_send_choice({"type": "catch", "ball": ball})


func _on_run_button() -> void:
	if pending_request.is_empty() or not wild_mode:
		return
	_send_choice({"type": "run"})


func _on_party_button(index: int) -> void:
	if pending_request.is_empty() or not party_panel.visible:
		return
	_send_choice({"type": "switch", "index": index + 1})


func _try_show_menu() -> void:
	if battle_done or pending_request.is_empty():
		return
	if bool(pending_request.get("wait", false)):
		return

	# Team preview: keep server order, start immediately.
	if bool(pending_request.get("teamPreview", false)):
		var order: Array = []
		for i in range(party_cache.size()):
			order.append(i + 1)
		_set_dialogue("The battle begins!")
		_send_choice({"type": "team", "order": order})
		return

	_set_main_menu_enabled(true)
	if _force_switch_needed():
		bag_button.disabled = true
		run_button.disabled = true
		_set_dialogue("Choose your next Pokémon!")
		_show_party()
	elif autoplay:
		_show_moves()
	else:
		_set_dialogue("What should %s do?" % String(side_species["p1"]))

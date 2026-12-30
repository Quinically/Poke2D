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
var bag_buttons: Array = []
var bag_button: Button
var run_button: Button
var ball_sprite: TextureRect
var sparkle_particles: CPUParticles2D
var burst_particles: CPUParticles2D
var battle_bg: TextureRect
var wild_mode := false
var trainer_mode := false
var enemy_name := "Rival"
var allow_dynamax := false
var _battle_settled := false
var caught_received := false
var participants: Array[int] = []
var fainted_slots: Array = []  # player mons that fainted this battle (no XP)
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
var enemy_base_pos := Vector2(120, 90)
var player_base_pos := Vector2(770, 120)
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
	before_battle = {
		"party": GameState.party.duplicate(true),
		"storage_size": GameState.storage.size(),
		"ball_counts": GameState.ball_counts.duplicate(),
		"caught_species": GameState.caught_species.duplicate(),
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
	_draw_ellipse(Vector2(290, 330), 214, 36, Color(0.42, 0.62, 0.84))
	_draw_ellipse(Vector2(290, 322), 214, 36, Color(0.76, 0.89, 0.96))
	_draw_ellipse(Vector2(290, 320), 202, 32, Color(0.88, 0.95, 0.99))
	_draw_ellipse(Vector2(290, 324), 64, 9, Color(0, 0, 0, 0.15))
	_draw_ellipse(Vector2(960, 402), 242, 42, Color(0.42, 0.62, 0.84))
	_draw_ellipse(Vector2(960, 394), 242, 42, Color(0.76, 0.89, 0.96))
	_draw_ellipse(Vector2(960, 392), 228, 38, Color(0.88, 0.95, 0.99))
	_draw_ellipse(Vector2(960, 396), 74, 11, Color(0, 0, 0, 0.15))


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
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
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
	ball_sprite.position = Vector2(258, 218)
	ball_sprite.size = Vector2(64, 64)
	ball_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ball_sprite.stretch_mode = TextureRect.STRETCH_SCALE
	ball_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	ball_sprite.pivot_offset = Vector2(32, 32)
	ball_sprite.visible = false
	add_child(ball_sprite)

	# Capture sparkles (success) and red burst particles (breakout)
	sparkle_particles = CPUParticles2D.new()
	sparkle_particles.amount = 18
	sparkle_particles.lifetime = 0.7
	sparkle_particles.one_shot = true
	sparkle_particles.explosiveness = 0.9
	sparkle_particles.direction = Vector2(0, -1)
	sparkle_particles.spread = 70.0
	sparkle_particles.gravity = Vector2(0, 60)
	sparkle_particles.initial_velocity_min = 40.0
	sparkle_particles.initial_velocity_max = 110.0
	sparkle_particles.scale_amount_min = 2.0
	sparkle_particles.scale_amount_max = 4.0
	sparkle_particles.color = Color(1.0, 0.95, 0.6, 0.9)
	sparkle_particles.emitting = false
	add_child(sparkle_particles)
	burst_particles = CPUParticles2D.new()
	burst_particles.amount = 24
	burst_particles.lifetime = 0.6
	burst_particles.one_shot = true
	burst_particles.explosiveness = 0.9
	burst_particles.direction = Vector2(0, -1)
	burst_particles.spread = 80.0
	burst_particles.gravity = Vector2(0, 120)
	burst_particles.initial_velocity_min = 60.0
	burst_particles.initial_velocity_max = 160.0
	burst_particles.scale_amount_min = 2.0
	burst_particles.scale_amount_max = 4.0
	burst_particles.color = Color(1.0, 0.35, 0.3, 0.9)
	burst_particles.emitting = false
	add_child(burst_particles)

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
	# Centered modal card for choosing a Poké Ball (wild battles only).
	bag_panel = PanelContainer.new()
	bag_panel.position = Vector2(380, 170)
	bag_panel.size = Vector2(520, 360)
	bag_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.98, 0.97, 0.94, 0.98)))
	bag_panel.visible = false
	add_child(bag_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	bag_panel.add_child(vbox)
	vbox.add_child(_make_label("Bag — Poké Balls", 24))

	for i in range(BALL_ORDER.size()):
		var b := _make_button("—")
		b.custom_minimum_size = Vector2(0, 50)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(_on_ball_button.bind(i))
		vbox.add_child(b)
		bag_buttons.append(b)

	var back_button := _make_button("Back")
	back_button.custom_minimum_size = Vector2(140, 40)
	back_button.pressed.connect(func() -> void: _hide_menu())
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
	DirAccess.make_dir_recursive_absolute("res://logs")
	tech_file = FileAccess.open("res://logs/battle.log", FileAccess.READ_WRITE)
	if tech_file == null:
		tech_file = FileAccess.open("res://logs/battle.log", FileAccess.WRITE)
		if tech_file != null:
			tech_file.close()
			tech_file = FileAccess.open("res://logs/battle.log", FileAccess.READ_WRITE)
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
	add_child(popup)
	popup.popup_centered()


func _cancel_battle() -> void:
	GameState.party = before_battle.party
	GameState.storage.resize(before_battle.storage_size)
	GameState.ball_counts = before_battle.ball_counts
	GameState.caught_species = before_battle.caught_species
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
	allow_dynamax = test_battle or (trainer_mode and GameState.dynamax_unlocked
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


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	if key == KEY_TAB:
		_toggle_log()
		return
	if move_area.visible:
		match key:
			KEY_1: _on_move_button(0)
			KEY_2: _on_move_button(1)
			KEY_3: _on_move_button(2)
			KEY_4: _on_move_button(3)
			KEY_ESCAPE: _hide_menu()
	elif key == KEY_F:
		_show_moves()
	elif key == KEY_P:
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
			await _wait(1.0)
		"request":
			response_deadline = 0
			pending_request = ev.get("request", {})
			var side_req: Dictionary = pending_request.get("side", {})
			party_cache = side_req.get("pokemon", [])
			if not pending_request.get("teamPreview", false) and not _force_switch_needed():
				var slot := _active_slot()
				if not participants.has(slot):
					participants.append(slot)
			_refresh_exp()
			await _wait(0.05)
		"turn":
			_set_dialogue("Turn %d" % int(ev.get("turn", 0)))
			await _wait(0.45)
		"move":
			var side := String(ev.get("side", "p1"))
			_set_dialogue("%s used %s!" % [String(ev.get("pokemon", "?")), String(ev.get("move", "?"))])
			await _lunge(side)
			await _wait(0.30)
		"damage", "heal":
			var ref := String(ev.get("target", ev.get("pokemon", "")))
			_update_hp_from_event(ref, ev)
			if type == "damage":
				GameAudio.play_effect("hit")
				await _flash_side(_side_of_ref(ref))
				_set_dialogue("%s took damage!" % String(ev.get("pokemon", "?")))
			else:
				_set_dialogue("%s recovered HP!" % String(ev.get("pokemon", "?")))
			await _wait(0.40)
		"status":
			var side := _side_of_ref(String(ev.get("target", "")))
			side_status[side] = String(ev.get("status", ""))
			_refresh_panels()
			_set_dialogue("%s was %s!" % [String(ev.get("pokemon", "?")), _status_words(String(ev.get("status", "")))])
			await _wait(0.45)
		"curestatus":
			var side := _side_of_ref(String(ev.get("target", "")))
			side_status[side] = ""
			_refresh_panels()
			_set_dialogue("%s recovered from its condition!" % String(ev.get("pokemon", "?")))
			await _wait(0.40)
		"weather":
			_apply_weather(String(ev.get("weather", "none")))
			await _wait(0.45)
		"switch", "drag":
			var side := String(ev.get("side", "p1"))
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
			await _wait(0.25)
		"faint":
			var side := _side_of_ref(String(ev.get("target", "")))
			side_hp[side] = 0.0
			_refresh_panels()
			_set_dialogue("%s fainted!" % String(ev.get("pokemon", "?")))
			await _faint_animation(side)
			await _wait(0.45)
			if side == "p1":
				fainted_slots.append(int(ev.get("partyIndex", _active_slot())))
			elif side == "p2":
				await _present_xp_lines(_award_xp_for(String(side_species.get("p2", "")), int(side_level["p2"])))
		"dynamax":
			var side := _side_of_ref(String(ev.get("target", "")))
			GameAudio.play_effect("power")
			_set_dialogue("%s Dynamaxed!" % String(ev.get("pokemon", "?")))
			await _scale_sprite(side, 1.55)
			await _wait(0.45)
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
			await _wait(0.40)
		"cant":
			_set_dialogue("%s can't move! (%s)" % [String(ev.get("pokemon", "?")), String(ev.get("reason", ""))])
			await _wait(0.45)
		"supereffective":
			_set_dialogue("It's super effective!")
			await _wait(0.35)
		"resisted":
			_set_dialogue("It's not very effective…")
			await _wait(0.35)
		"immune":
			_set_dialogue("It doesn't affect the target…")
			await _wait(0.35)
		"crit":
			_set_dialogue("A critical hit!")
			await _wait(0.35)
		"miss":
			_set_dialogue("%s avoided the attack!" % String(ev.get("target", "?")))
			await _wait(0.40)
		"fail":
			await _wait(0.25)
		"boost":
			_set_dialogue("%s's %s %s!" % [String(ev.get("pokemon", "?")), _stat_words(String(ev.get("stat", ""))), "rose" if int(ev.get("change", 1)) > 0 else "fell"])
			await _wait(0.30)
		"unboost":
			_set_dialogue("%s's %s fell!" % [String(ev.get("pokemon", "?")), _stat_words(String(ev.get("stat", "")))])
			await _wait(0.30)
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
			var catch_xp_lines := _award_xp_for(String(GameState.pending_wild.get("species", "")), int(GameState.pending_wild.get("level", 5)))
			if GameState.party.size() >= 6:
				catch_xp_lines.append("%s was sent to PC storage." % caught_species)
			GameState.add_caught(GameState.pending_wild, hp_frac)
			_set_dialogue("Gotcha! %s was caught!" % caught_species)
			_play_cry_for("p2", _slug(caught_species))
			_tech_log("caught %s (party size now %d)" % [caught_species, GameState.party.size()])
			ball_sprite.modulate = Color(2.0, 2.0, 1.4)
			sparkle_particles.position = Vector2(290, 318)
			sparkle_particles.restart()
			var glow := create_tween()
			glow.tween_property(ball_sprite, "modulate", Color.WHITE, 0.5)
			glow.tween_property(ball_sprite, "scale", Vector2(1.18, 1.18), 0.12)
			glow.tween_property(ball_sprite, "scale", Vector2.ONE, 0.18)
			await glow.finished
			await _wait(0.5)
			await _present_xp_lines(catch_xp_lines)
		"catch_fail":
			# breakout: red burst, Pokemon reforms expanding out of the ball
			burst_particles.position = Vector2(290, 300)
			burst_particles.restart()
			enemy_sprite.visible = true
			enemy_sprite.pivot_offset = enemy_sprite.size * 0.5
			enemy_sprite.scale = Vector2(0.06, 0.06)
			enemy_sprite.modulate = Color(2.2, 0.45, 0.45, 0.9)
			_play_cry_for("p2", _slug(String(ev.get("species", ""))))
			var rel := create_tween().set_parallel(true)
			rel.tween_property(enemy_sprite, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			rel.tween_property(enemy_sprite, "modulate", Color.WHITE, 0.45)
			await rel.finished
			ball_sprite.visible = false
			var fail_msgs := [
				"Oh, no! The Pokémon broke free!",
				"Darn! The Pokémon broke free!",
				"Aww! It appeared to be caught!",
				"Aargh! Almost had it!",
			]
			_set_dialogue(String(fail_msgs[clampi(int(ev.get("shakes", 0)), 0, 3)]))
			await _wait(0.5)
		"fled":
			fled_received = true
			ball_sprite.visible = false
			_set_dialogue("Ran away safely!")
			await _wait(0.4)
		"flee_fail":
			_set_dialogue("Can't escape!")
			await _wait(0.4)
		"win", "tie":
			await _end_battle(ev)
		"raw":
			if debug_events:
				print("[battle-raw] ", ev.get("line", ""))
		_:
			await _wait(0.22)


func _end_battle(ev: Dictionary) -> void:
	if _battle_settled:
		return
	_battle_settled = true
	battle_done = true
	_apply_party_hp(ev.get("party_hp"))
	var won: bool = ev.get("winner", "") == "Ash"
	var lines: Array = []
	if not (caught_received or fled_received):
		if ev.type == "tie":
			lines.append("The battle ended in a tie.")
		elif won:
			GameAudio.play_effect("victory")
			lines.append("You defeated %s!" % enemy_name if trainer_mode else "Victory!")
		else:
			lines.append("You lost to %s!" % enemy_name if trainer_mode else "You lost! Everything went black…")
	if not (wild_mode or trainer_mode):
		await _present_xp_lines(lines)
		return
	if not GameState.has_usable_party():
		GameState.heal_party()
		GameState.return_tile = Vector2i(8, 13)
		lines.append("Back in Aurea Town, your team fully recovered.")
	if trainer_mode and won:
		var trainer_id := String(GameState.pending_trainer.get("id", "lia_route1"))
		var reward := int(GameState.pending_trainer.get("reward", 300))
		if not GameState.defeated_trainers.has(trainer_id):
			GameState.defeated_trainers.append(trainer_id)
		GameState.money += reward
		lines.append("You earned ₽%d!" % reward)
		if trainer_id == "aurea_gym" and not GameState.has_first_badge:
			GameState.has_first_badge = true
			lines.append("You earned the Grove Badge!")
			lines.append("Wild Pokémon are easier to catch. You can Dynamax in trainer rematches!")
	var previous := GameState.party.duplicate(true)
	lines.append_array(GameState.check_evolutions())
	lines.append_array(_learn_moves(previous))
	if not fled_received:
		GameState.battles_completed += 1
	GameState.pending_trainer = {}
	GameState.pending_wild = {}
	GameState.autosave()
	await _present_xp_lines(lines)
	await _wait(0.6)
	get_tree().change_scene_to_file("res://overworld/overworld.tscn")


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
	ball_sprite.visible = true
	ball_sprite.modulate = Color.WHITE
	ball_sprite.rotation = 0.0
	ball_sprite.scale = Vector2.ONE
	ball_sprite.position = Vector2(950, 460)
	GameAudio.play_effect("throw")
	_set_dialogue("You used the %s!" % _ball_display_name(ball))
	# throw: spin through the air to the target's centre (290,250)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(ball_sprite, "position", Vector2(258, 218), 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(ball_sprite, "scale", Vector2(0.85, 0.85), 0.45)
	tw.tween_property(ball_sprite, "rotation_degrees", 360.0, 0.45)
	await tw.finished
	ball_sprite.rotation = 0.0
	# impact: target flashes red and collapses shrinking into the ball
	enemy_sprite.pivot_offset = enemy_sprite.size * 0.5
	var suck := create_tween().set_parallel(true)
	suck.tween_property(enemy_sprite, "modulate", Color(2.2, 0.45, 0.45, 1.0), 0.12)
	suck.tween_property(enemy_sprite, "scale", Vector2(0.06, 0.06), 0.35).set_delay(0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await suck.finished
	enemy_sprite.visible = false
	# ball drops to the platform surface and settles
	var drop := create_tween().set_parallel(true)
	drop.tween_property(ball_sprite, "position", Vector2(258, 266), 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	drop.tween_property(ball_sprite, "scale", Vector2.ONE, 0.28)
	await drop.finished


func _present_catch_shake(ev: Dictionary) -> void:
	if not ball_sprite.visible:
		return
	GameAudio.play_effect("shake")
	var breaking := bool(ev.get("breaks", false))
	var amp := 22.0 if breaking else 11.0
	if bool(ev.get("critical", false)):
		_set_dialogue("A critical capture!")
	# grounded wiggle on the platform (bigger hop on the breaking shake)
	var tw := create_tween()
	tw.tween_property(ball_sprite, "rotation_degrees", -amp, 0.09)
	tw.tween_property(ball_sprite, "rotation_degrees", amp, 0.15)
	tw.tween_property(ball_sprite, "rotation_degrees", 0.0, 0.10)
	if breaking:
		tw.tween_property(ball_sprite, "position:y", ball_sprite.position.y - 14.0, 0.12)
		tw.tween_property(ball_sprite, "position:y", ball_sprite.position.y, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tw.finished
	await _wait(0.10)


func _set_dialogue(text: String) -> void:
	dialogue_label.text = text


func _side_of_ref(ref: String) -> String:
	if ref.begins_with("p1"):
		return "p1"
	if ref.begins_with("p2"):
		return "p2"
	return "p1"


func _side_display_name(side: String) -> String:
	return enemy_name if side == "p2" else "Ash"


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
	tween.tween_property(tex, "position", start + offset, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(tex, "position", start, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


func _flash_side(side: String) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	if tex.texture == null:
		return
	var tween := create_tween()
	tween.tween_property(tex, "modulate", Color(1.6, 0.5, 0.5), 0.07)
	tween.tween_property(tex, "modulate", Color.WHITE, 0.18)
	await tween.finished


func _enter_animation(side: String) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	tex.modulate = Color(1, 1, 1, 0.2)
	tex.scale = Vector2(0.6, 0.6)
	tex.pivot_offset = tex.size * 0.5
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(tex, "modulate:a", 1.0, 0.35)
	tween.tween_property(tex, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tween.finished


func _faint_animation(side: String) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(tex, "position:y", tex.position.y + 60.0, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(tex, "modulate:a", 0.0, 0.6)
	await tween.finished
	tex.position.y -= 60.0


func _scale_sprite(side: String, amount: float) -> void:
	var tex: TextureRect = player_sprite if side == "p1" else enemy_sprite
	tex.pivot_offset = tex.size * 0.5
	var tween := create_tween()
	tween.tween_property(tex, "scale", Vector2(amount, amount), 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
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
	bag_button.disabled = not enabled or not wild_mode
	run_button.disabled = not enabled


func _hide_menu() -> void:
	move_area.visible = false
	main_menu.visible = true
	party_panel.visible = false
	bag_panel.visible = false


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


func _award_xp_for(species: String, level: int) -> Array:
	if species == "" or GameState.party.is_empty():
		return []
	var previous := GameState.party.duplicate(true)
	var notices := GameState.award_xp(species, level, participants, fainted_slots)
	participants.clear()
	notices.append_array(_learn_moves(previous))
	_refresh_exp()
	_tech_log("XP from %s Lv%d: %s" % [species, level, str(notices)])
	return notices


func _present_xp_lines(lines: Array) -> void:
	for line: String in lines:
		if line.contains(" grew to Lv. ") or line.contains(" evolved into "):
			GameAudio.play_effect("level")
		_append_battle_log(line)
		_set_dialogue(line)
		await _wait(0.85)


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
	if pending_request.is_empty() or battle_done:
		return
	var moves := _current_moves()
	if moves.is_empty():
		return
	move_area.visible = true
	main_menu.visible = false
	party_panel.visible = false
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
	main_menu.visible = true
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
	if bool(entry.get("disabled", false)):
		return
	var choice := {"type": "move", "move": index + 1}
	if dynamax_check.visible and dynamax_check.button_pressed and _can_dynamax():
		choice["dynamax"] = true
	_send_choice(choice)


func _ball_display_name(ball: String) -> String:
	return String(BALL_NAMES.get(ball, ball))


func _show_bag() -> void:
	if pending_request.is_empty() or battle_done or not wild_mode:
		return
	if _force_switch_needed() or _current_moves().is_empty():
		return
	move_area.visible = false
	main_menu.visible = true
	party_panel.visible = false
	for i in range(bag_buttons.size()):
		var ball: String = BALL_ORDER[i]
		var count := int(GameState.ball_counts.get(ball, 0))
		var b: Button = bag_buttons[i]
		b.text = "%s  x%d" % [_ball_display_name(ball), count]
		b.disabled = count <= 0
		b.visible = true
	bag_panel.visible = true


func _throw_ball(ball: String) -> void:
	if int(GameState.ball_counts.get(ball, 0)) <= 0:
		return
	_send_choice({"type": "catch", "ball": ball})


func _on_ball_button(index: int) -> void:
	if pending_request.is_empty() or not bag_panel.visible:
		return
	_throw_ball(BALL_ORDER[index])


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

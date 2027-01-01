extends CanvasLayer
## Summit Cup: draft three rentals, win three battles, trade after each win.
## The campaign team, bag, money and XP stay out of it. A run lives only in
## GameState.cup, so closing the game mid-cup simply ends the run.

signal closed

const Nav := preload("res://state/menu_navigation.gd")
const PartyPanel := preload("res://overworld/party_panel.gd")
const TILE := Vector2i(28, 83)
const WINS_KEY := "summit_cup.wins"
const BEST_KEY := "summit_cup.best"
const TRAINER_ID := "summit_cup"
const LEVEL := 50
const ROUNDS := 3
const TEAM_SIZE := 3
const FIRST_PRIZE_MONEY := 3000
const PRIZES := ["dawn_stone", "water_stone", "leaf_stone"]

const INK := Color("18343c")
const TEAL := Color("15766a")
const PAPER := Color("fff9e9")
const GOLD := Color("ffcb63")
const BOARD_ART := [
	".......xx.......",
	"......xaax......",
	".....xaccax.....",
	"......xaax......",
	".xxxxxxxxxxxxxx.",
	".xwwwwwwwwwwwwx.",
	".xwaaaaaaaaaawx.",
	".xwacccaacccawx.",
	".xwacaaaaaacawx.",
	".xwacccaacccawx.",
	".xwaaaaaaaaaawx.",
	".xwwwwwwwwwwwwx.",
	".xxxxxxxxxxxxxx.",
	"...xwx....xwx...",
	"...xwx....xwx...",
	"...xxx....xxx...",
]

# species: [types, ability, nature, EVs, moves]
const RENTALS := {
	"Cinderace": ["Fire", "Blaze", "Jolly", "fast_atk", ["Pyro Ball", "High Jump Kick", "Sucker Punch", "U-turn"]],
	"Rillaboom": ["Grass", "Overgrow", "Adamant", "fast_atk", ["Wood Hammer", "Knock Off", "High Horsepower", "Swords Dance"]],
	"Inteleon": ["Water", "Torrent", "Timid", "fast_spa", ["Surf", "Ice Beam", "Dark Pulse", "U-turn"]],
	"Corviknight": ["Flying / Steel", "Pressure", "Impish", "wall_def", ["Brave Bird", "Body Press", "Roost", "Bulk Up"]],
	"Boltund": ["Electric", "Strong Jaw", "Jolly", "fast_atk", ["Wild Charge", "Psychic Fangs", "Crunch", "Play Rough"]],
	"Drednaw": ["Water / Rock", "Strong Jaw", "Adamant", "fast_atk", ["Liquidation", "Stone Edge", "Crunch", "Swords Dance"]],
	"Dubwool": ["Normal", "Fluffy", "Impish", "wall_def", ["Body Press", "Double-Edge", "Cotton Guard", "Wild Charge"]],
	"Pelipper": ["Water / Flying", "Drizzle", "Modest", "bulky_spa", ["Surf", "Hurricane", "Ice Beam", "Roost"]],
	"Linoone": ["Normal", "Gluttony", "Adamant", "fast_atk", ["Extreme Speed", "Shadow Claw", "Seed Bomb", "Belly Drum"]],
	"Mightyena": ["Dark", "Intimidate", "Jolly", "fast_atk", ["Crunch", "Play Rough", "Sucker Punch", "Ice Fang"]],
	"Gardevoir": ["Psychic / Fairy", "Trace", "Timid", "fast_spa", ["Psychic", "Moonblast", "Thunderbolt", "Calm Mind"]],
	"Gallade": ["Psychic / Fighting", "Justified", "Jolly", "fast_atk", ["Sacred Sword", "Psycho Cut", "Leaf Blade", "Swords Dance"]],
	"Ludicolo": ["Water / Grass", "Swift Swim", "Modest", "fast_spa", ["Surf", "Giga Drain", "Ice Beam", "Leech Seed"]],
	"Shiftry": ["Grass / Dark", "Chlorophyll", "Adamant", "fast_atk", ["Leaf Blade", "Knock Off", "Sucker Punch", "Swords Dance"]],
	"Beautifly": ["Bug / Flying", "Swarm", "Timid", "fast_spa", ["Bug Buzz", "Air Slash", "Energy Ball", "Quiver Dance"]],
	"Toxapex": ["Poison / Water", "Merciless", "Bold", "wall_def", ["Scald", "Toxic", "Recover", "Venoshock"]],
	"Arcanine": ["Fire", "Intimidate", "Adamant", "fast_atk", ["Flare Blitz", "Extreme Speed", "Wild Charge", "Close Combat"]],
	"Venusaur": ["Grass / Poison", "Overgrow", "Modest", "bulky_spa", ["Giga Drain", "Sludge Bomb", "Sleep Powder", "Synthesis"]],
	"Ferrothorn": ["Grass / Steel", "Iron Barbs", "Relaxed", "wall_def", ["Power Whip", "Gyro Ball", "Leech Seed", "Stealth Rock"]],
	"Garchomp": ["Dragon / Ground", "Rough Skin", "Jolly", "fast_atk", ["Earthquake", "Dragon Claw", "Stone Edge", "Swords Dance"]],
}
const EV_SPREADS := {
	"fast_atk": {"atk": 252, "spe": 252, "hp": 4},
	"fast_spa": {"spa": 252, "spe": 252, "hp": 4},
	"bulky_spa": {"hp": 252, "spa": 252, "def": 4},
	"wall_def": {"hp": 252, "def": 252, "spd": 4},
}
# One rival is picked from each round's list.
const RIVALS := [
	[
		{"name": "Cup Runner Tavi", "tactic": "Hits first and hits hard, but can't take a punch.", "team": ["Boltund", "Linoone", "Cinderace"]},
		{"name": "Cup Runner Wren", "tactic": "Loves moves that never give you a clean turn.", "team": ["Beautifly", "Venusaur", "Shiftry"]},
	],
	[
		{"name": "Cup Veteran Noor", "tactic": "Calls rain on turn one. The whole team is built for it.", "team": ["Pelipper", "Ludicolo", "Drednaw"]},
		{"name": "Cup Veteran Bram", "tactic": "A wall of poison and thorns. Quick jabs won't break it.", "team": ["Ferrothorn", "Toxapex", "Dubwool"]},
	],
	[
		{"name": "Cup Ace Merrin", "tactic": "Sets up once, then sweeps. Don't give a free turn.", "team": ["Corviknight", "Gallade", "Garchomp"]},
	],
]

static var _texture: Dictionary = {}

var _field: Variant
var _column: VBoxContainer
var _status: Label
var _picks: Array[int] = []
var _trade_out := -1
var _trade_in := -1
var _confirm_button: Button
var _cards: Array[Button] = []


# --- Rules ------------------------------------------------------------------

static func is_open() -> bool:
	return GameState.defeated_trainers.has(GameState.TIDE_BADGE_TRAINER_ID)


static func wins() -> int:
	return int(GameState.harvests.get(WINS_KEY, 0))


static func rental(species: String) -> Dictionary:
	var row: Array = RENTALS[species]
	return {
		"name": species, "species": species, "level": LEVEL,
		"xp": GameState.xp_for_level(GameState._growth_of(species), LEVEL),
		"ability": row[1], "nature": row[2], "evs": EV_SPREADS[row[3]].duplicate(),
		"moves": row[4].duplicate(), "hp_frac": 1.0, "shiny": false,
	}


static func start_run() -> void:
	var rivals: Array = []
	for options: Array in RIVALS:
		rivals.append(options.pick_random())
	var pool: Array = RENTALS.keys()
	pool.shuffle()
	GameState.cup = {"phase": "draft", "round": 0, "rivals": rivals, "offer": pool.slice(0, 6), "team": []}


static func draft(species: Array) -> void:
	GameState.cup["team"] = species.duplicate()
	GameState.cup["phase"] = "preview"


static func trade(out_index: int, in_index: int) -> bool:
	var team: Array = GameState.cup["team"]
	var beaten: Array = _rival(int(GameState.cup["round"]) - 1)["team"]
	var species: String = beaten[in_index]
	if team.has(species):
		return false
	team[out_index] = species
	return true


## Called once per cup battle, after the results are shown.
static func finish_match(won: bool) -> void:
	GameState.end_rentals()
	GameState.pending_trainer = {}
	if not won:
		GameState.cup["phase"] = "lost"
		return
	var beaten := int(GameState.cup["round"]) + 1
	GameState.cup["round"] = beaten
	GameState.harvests[BEST_KEY] = maxi(int(GameState.harvests.get(BEST_KEY, 0)), beaten)
	if beaten < ROUNDS:
		GameState.cup["phase"] = "swap"
		return
	var prize: String = PRIZES[wins() % PRIZES.size()]
	GameState.cup["phase"] = "won"
	GameState.cup["prize"] = prize
	if wins() == 0:
		GameState.money += FIRST_PRIZE_MONEY
	GameState.add_item(prize)
	GameState.harvests[WINS_KEY] = wins() + 1


static func abandon() -> void:
	GameState.end_rentals()
	GameState.cup = {}


static func trainer_data() -> Dictionary:
	var rival := _rival(int(GameState.cup["round"]))
	return {
		"id": TRAINER_ID, "name": rival["name"], "reward": 0, "cup": true,
		"team": rival["team"].map(func(species: String) -> Dictionary: return rental(species)),
	}


static func _rival(round_index: int) -> Dictionary:
	return GameState.cup["rivals"][round_index]


# --- Field hooks --------------------------------------------------------------

static func interact(field: Variant) -> void:
	if not is_open():
		field._show_dialogue([{"speaker": "sign", "text": "SUMMIT CUP. Three battles with borrowed teams. Entry is open to Tide Badge holders."}])
		return
	var lines: Array = [{"speaker": "sign", "text": "SUMMIT CUP. Draft three rentals and win three battles in a row. Your own team rests here, and the cup gives no XP."}]
	if wins() > 0:
		lines = [{"speaker": "sign", "text": "SUMMIT CUP. Pennants earned: %d. A fresh set of rentals is waiting." % wins()}]
	field._show_dialogue(lines, open.bind(field))


static func open(field: Variant) -> void:
	if GameState.cup.is_empty():
		start_run()
	var panel := new()
	panel.name = "SummitCup"
	panel._field = field
	field.offer_open = true
	field.add_child(panel)


static func append_drawables(field: Variant, drawables: Array, area: Rect2) -> void:
	var feet: Vector2 = field._tile_to_feet(TILE)
	var rect := Rect2(feet - Vector2(16, 30), Vector2(32, 32))
	if area.intersects(rect):
		drawables.append({
			"y": feet.y, "tex": _board_texture(), "rect": rect,
			"shadow": {"rx": 12.0, "ry": 3.0}, "occluder": false,
		})


static func minimap_color() -> Color:
	return Color("ffe17d") if is_open() else Color("98b4a4")


static func _board_texture() -> Texture2D:
	var accent := Color("e9b949") if wins() > 0 else Color("61b9c6") if is_open() else Color("98b4a4")
	if not _texture.has(accent):
		var image := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		var palette := {"x": Color("263d3c"), "w": Color("835842"), "c": Color("fff0c0"), "a": accent}
		for y: int in BOARD_ART.size():
			for x: int in 16:
				if BOARD_ART[y][x] != ".":
					image.set_pixel(x, y, palette[BOARD_ART[y][x]])
		_texture[accent] = ImageTexture.create_from_image(image)
	return _texture[accent]


# --- Panel --------------------------------------------------------------------

func _ready() -> void:
	layer = 12
	var shade := ColorRect.new()
	shade.color = Color("102633a8")
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var panel := PanelContainer.new()
	panel.position = Vector2(90, 46)
	panel.size = Vector2(1100, 628)
	panel.add_theme_stylebox_override("panel", _style(PAPER, 22))
	add_child(panel)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 12)
	panel.add_child(_column)
	_show_phase()


func _input(event: InputEvent) -> void:
	if not is_queued_for_deletion():
		Nav.handle_key(event, _column, _leave)


func _show_phase() -> void:
	for child: Node in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	_cards.clear()
	_picks.clear()
	_trade_out = -1
	_trade_in = -1
	match String(GameState.cup["phase"]):
		"draft":
			_show_draft()
		"preview":
			_show_preview()
		"swap":
			_show_swap()
		_:
			_show_result()


func _show_draft() -> void:
	_heading("Draft your team", "Pick three. Your first pick leads.")
	var offer: Array = GameState.cup["offer"]
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	_column.add_child(grid)
	for index: int in offer.size():
		_cards.append(_card(grid, offer[index], _pick.bind(index)))
	_status = _text(_column, "Next, meet %s: %s" % [_rival(0)["name"], _rival(0)["tactic"]], 18)
	var row := _row()
	_confirm_button = _button(row, "Enter the cup", _enter_draft)
	_confirm_button.disabled = true
	_button(row, "Leave", _leave)
	Nav.focus_first(_column, _cards[0])


func _pick(index: int) -> void:
	if _picks.has(index):
		_picks.erase(index)
	elif _picks.size() < TEAM_SIZE:
		_picks.append(index)
	for card: int in _cards.size():
		var order := _picks.find(card)
		_mark(_cards[card], order >= 0, "" if order < 0 else "%d" % (order + 1))
	_confirm_button.disabled = _picks.size() != TEAM_SIZE
	if _picks.size() == TEAM_SIZE:
		_confirm_button.grab_focus()


func _enter_draft() -> void:
	var offer: Array = GameState.cup["offer"]
	draft(_picks.map(func(index: int) -> String: return offer[index]))
	_show_phase()


func _show_preview() -> void:
	var round_index := int(GameState.cup["round"])
	var rival := _rival(round_index)
	_heading("Round %d of %d" % [round_index + 1, ROUNDS], String(rival["name"]))
	_text(_column, String(rival["tactic"]), 21)
	_text(_column, "They lead with %s." % rival["team"][0], 18)
	_text(_column, "Your rentals, fully healed:", 18)
	var row := _row()
	for species: String in GameState.cup["team"]:
		_card(row, species, Callable())
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.add_child(spacer)
	var actions := _row()
	var fight := _button(actions, "Battle", _start_battle)
	_button(actions, "Give up this run", _leave)
	Nav.focus_first(_column, fight)


func _show_swap() -> void:
	var beaten := _rival(int(GameState.cup["round"]) - 1)
	_heading("You beat %s!" % beaten["name"], "Trade one rental for one of theirs, or keep your team.")
	_text(_column, "Your team", 18)
	var mine := _row()
	for index: int in TEAM_SIZE:
		_cards.append(_card(mine, GameState.cup["team"][index], _choose_trade.bind(index, true)))
	_text(_column, "Their team", 18)
	var theirs := _row()
	for index: int in TEAM_SIZE:
		var card := _card(theirs, beaten["team"][index], _choose_trade.bind(index, false))
		card.disabled = GameState.cup["team"].has(beaten["team"][index])
		_cards.append(card)
	var next := _rival(int(GameState.cup["round"]))
	_status = _text(_column, "Next, %s: %s" % [next["name"], next["tactic"]], 18)
	var actions := _row()
	_confirm_button = _button(actions, "Trade", _make_trade)
	_confirm_button.disabled = true
	var keep := _button(actions, "Keep team", _to_preview)
	Nav.focus_first(_column, keep)


func _choose_trade(index: int, own: bool) -> void:
	if own:
		_trade_out = index
	else:
		_trade_in = index
	for card: int in _cards.size():
		_mark(_cards[card], card == _trade_out or card == _trade_in + TEAM_SIZE and _trade_in >= 0)
	_confirm_button.disabled = _trade_out < 0 or _trade_in < 0


func _make_trade() -> void:
	trade(_trade_out, _trade_in)
	_to_preview()


func _to_preview() -> void:
	GameState.cup["phase"] = "preview"
	_show_phase()


func _show_result() -> void:
	var champion: bool = GameState.cup["phase"] == "won"
	if champion:
		_heading("Summit Cup won!", "Pennants earned: %d" % wins())
		var item: String = GameState.cup["prize"]
		var catalog := GameState.ItemCatalog
		var art := TextureRect.new()
		art.texture = catalog.icon(item)
		art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.custom_minimum_size.y = 160
		_column.add_child(art)
		var prize := "Prize: %s." % catalog.title(item)
		if wins() == 1:
			prize += " First-time bonus: ₽%d." % FIRST_PRIZE_MONEY
		_text(_column, prize, 22)
		_text(_column, catalog.description(item), 18)
		GameAudio.play_effect("badge")
	else:
		_heading("The run ends here", "You won %d of %d." % [int(GameState.cup["round"]), ROUNDS])
		_text(_column, "%s's plan: %s" % [_rival(int(GameState.cup["round"]))["name"], _rival(int(GameState.cup["round"]))["tactic"]], 20)
		_text(_column, "Best run: %d of %d. Your own team is just as you left it." % [int(GameState.harvests.get(BEST_KEY, 0)), ROUNDS], 18)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.add_child(spacer)
	var actions := _row()
	var again := _button(actions, "Draft again", _restart)
	var done := _button(actions, "Done", _leave)
	Nav.focus_first(_column, done if champion else again)


func _restart() -> void:
	start_run()
	_show_phase()


func _start_battle() -> void:
	GameState.pending_trainer = trainer_data()
	GameState.begin_rentals(GameState.cup["team"].map(func(species: String) -> Dictionary: return rental(species)))
	GameState.return_tile = _field.player_tile
	_field.encounter_pending = true
	get_tree().change_scene_to_file.call_deferred("res://battle/battle.tscn")


func _leave() -> void:
	if is_queued_for_deletion():
		return
	abandon()
	_field.offer_open = false
	_field._refresh_money()
	_field._latch_menu_input()
	closed.emit()
	queue_free()


# --- Widgets --------------------------------------------------------------------

func _heading(title: String, subtitle: String) -> void:
	_text(_column, title, 30)
	_text(_column, subtitle, 20, TEAL)


func _text(parent: Control, value: String, size: int, color := INK) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_column.add_child(row)
	return row


func _button(parent: Control, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 46
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 20)
	_paint(button, Color.WHITE)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## A rental card. Without an action it is display only and can't take focus.
func _card(parent: Control, species: String, action: Callable) -> Button:
	var card := Button.new()
	card.custom_minimum_size = Vector2(342, 134)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint(card, Color.WHITE)
	parent.add_child(card)
	if action.is_valid():
		card.pressed.connect(action)
	else:
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var body := HBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_theme_constant_override("separation", 6)
	card.add_child(body)
	body.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	var sprite := TextureRect.new()
	sprite.texture = load(PartyPanel.sprite_path(species, false))
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.custom_minimum_size = Vector2(116, 116)
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(sprite)
	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	body.add_child(info)
	var row: Array = RENTALS[species]
	_text(info, species, 21)
	_text(info, String(row[0]), 16, TEAL)
	_text(info, "%s,  %s\n%s,  %s" % row[4], 16)
	var tag := _text(card, "", 26, TEAL)
	tag.name = "Tag"
	tag.autowrap_mode = TextServer.AUTOWRAP_OFF
	tag.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tag.offset_left = -28.0
	tag.offset_top = 4.0
	return card


func _mark(card: Button, selected: bool, tag := "") -> void:
	_paint(card, Color("ffe9b0") if selected else Color.WHITE)
	(card.get_node("Tag") as Label).text = tag


func _paint(button: Button, color: Color) -> void:
	button.add_theme_stylebox_override("normal", _style(color, 8))
	button.add_theme_stylebox_override("hover", _style(color.lerp(GOLD, 0.35), 8))
	button.add_theme_stylebox_override("pressed", _style(GOLD, 8))
	button.add_theme_stylebox_override("disabled", _style(Color("e6e9e1"), 8))
	for state: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, INK)
	button.add_theme_color_override("font_disabled_color", Color("657377"))
	Nav.style_button(button, TEAL)


func _style(color: Color, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = INK
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(padding)
	return style

extends CanvasLayer
## Field Journal records species that the player has owned.
## Parent instantiates with new(), add_child()s it, and uses tree_exited
## to autosave / return to the pause menu. Esc or Close queue_free()s.

signal prize_claimed

const MenuNav := preload("res://state/menu_navigation.gd")
const INK := Color("18343c")
const TEAL := Color("14655a")
const TEAL_DARK := Color("0d3f4a")
const PAPER := Color("fff9e9")
const GOLD := Color("f2b758")
const MUTED := Color("5d6f72")

const ROUTE1_SPECIES := ["Rookidee", "Yamper", "Chewtle"]
const TOWN_SPECIES := ["Poochyena", "Zigzagoon", "Lotad", "Seedot", "Wurmple", "Ralts"]
const FRONTIER_SPECIES := ["Wingull", "Wooloo", "Mareanie"]

const SURVEY := [
	{"species": "Rookidee", "hint": "Route 1 grass · common"},
	{"species": "Yamper", "hint": "Route 1 grass · common"},
	{"species": "Chewtle", "hint": "Route 1 grass · uncommon"},
	{"species": "Poochyena", "hint": "Aurea Town grass · common"},
	{"species": "Zigzagoon", "hint": "Aurea Town grass · common"},
	{"species": "Lotad", "hint": "Aurea Town grass · uncommon"},
	{"species": "Seedot", "hint": "Aurea Town grass · uncommon"},
	{"species": "Wurmple", "hint": "Aurea Town grass · rare"},
	{"species": "Ralts", "hint": "Aurea Town grass · rare"},
	{"species": "Wingull", "hint": "Willowmere grass"},
	{"species": "Wooloo", "hint": "Willowmere grass"},
	{"species": "Mareanie", "hint": "Tidewatch Heights grass"},
]

const GOALS := [
	{"id": "route1_first_steps", "title": "Route 1 · First Tracks",
		"mode": "species", "species": ROUTE1_SPECIES, "need": 1,
		"desc": "Register Rookidee, Yamper or Chewtle.",
		"prize": "2× Potion", "potions": 2, "great": 0, "ultra": 0},
	{"id": "route1_complete_survey", "title": "Route 1 · Complete Survey",
		"mode": "species", "species": ROUTE1_SPECIES, "need": 3,
		"desc": "Register Rookidee, Yamper and Chewtle.",
		"prize": "2× Great Ball", "potions": 0, "great": 2, "ultra": 0},
	{"id": "aurea_commons", "title": "Aurea · Town Commons",
		"mode": "species", "species": TOWN_SPECIES, "need": 3,
		"desc": "Register 3 different species found in Aurea Town.",
		"prize": "2× Potion", "potions": 2, "great": 0, "ultra": 0},
	{"id": "growing_family", "title": "A Growing Family",
		"mode": "evolved", "species": [], "need": 1,
		"desc": "Evolve a partner or catch an evolved form.",
		"prize": "1× Ultra Ball", "potions": 0, "great": 0, "ultra": 1},
	{"id": "frontier_survey", "title": "Frontier Survey",
		"mode": "species", "species": FRONTIER_SPECIES, "need": 3,
		"desc": "Register Wingull, Wooloo and Mareanie.",
		"prize": "2× Ultra Ball", "potions": 0, "great": 0, "ultra": 2},
]

var _root: VBoxContainer
var _message := ""
var _claim_buttons: Dictionary[String, Button] = {}
var _thumbnails: Dictionary[String, Texture2D] = {}
var _gs_cache: Node
## Resolved via the tree (not the autoload identifier) so this script also
## compiles when preloaded by a --script SceneTree test harness.
var _gs: Node:
	get:
		if _gs_cache == null and is_inside_tree():
			_gs_cache = get_tree().root.get_node_or_null("GameState")
		return _gs_cache


func _ready() -> void:
	layer = 6
	_gs.sync_journal_species()
	var shade := ColorRect.new()
	shade.color = Color("0b2b33b3")
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var panel := PanelContainer.new()
	panel.name = "JournalPanel"
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 56
	panel.offset_right = -56
	panel.offset_top = 18
	panel.offset_bottom = -18
	panel.add_theme_stylebox_override("panel", _style(PAPER, 14, INK, 3, 18))
	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 10)
	panel.add_child(_root)
	_refresh()


func _input(event: InputEvent) -> void:
	if not is_queued_for_deletion() and _root != null:
		MenuNav.handle_key(event, _root, _close)


func _close() -> void:
	queue_free()


# --- public helpers (also used by tests) ------------------------------------

static func goal_by_id(goal_id: String) -> Dictionary:
	for goal: Dictionary in GOALS:
		if String(goal["id"]) == goal_id:
			return goal
	return {}


func goal_progress(goal: Dictionary) -> int:
	_gs.sync_journal_species()
	var recorded: Array = _gs.journal_species
	match String(goal.get("mode", "species")):
		"evolved":
			var evolved := _evolved_species()
			var count := 0
			for sp: String in evolved:
				if recorded.has(sp):
					count += 1
			return count
		_:
			var count := 0
			for sp: String in goal.get("species", []):
				if recorded.has(sp):
					count += 1
			return count


func goal_complete(goal: Dictionary) -> bool:
	return goal_progress(goal) >= int(goal.get("need", 1))


func claim_goal(goal_id: String) -> bool:
	var goal := goal_by_id(goal_id)
	if goal.is_empty() or not goal_complete(goal):
		return false
	if not _gs.claim_journal_prize(goal_id, int(goal["potions"]), int(goal["great"]), int(goal["ultra"])):
		return false
	prize_claimed.emit()
	_message = "Claimed %s for %s." % [goal["prize"], goal["title"]]
	_refresh()
	return true


func survey_progress() -> int:
	var count := 0
	for entry: Dictionary in SURVEY:
		if _gs.has_journal_species(String(entry["species"])):
			count += 1
	return count


func _evolved_species() -> Array:
	var out: Array = []
	for base: String in _gs.SPECIES_DATA:
		var evo: Variant = _gs.SPECIES_DATA[base].get("evo")
		if evo is Array and evo.size() == 2 and not out.has(String(evo[0])):
			out.append(String(evo[0]))
		for species: String in _gs.SPECIES_DATA[base].get("stones", {}).values():
			if not out.has(species):
				out.append(species)
	return out


static func sprite_path(species: String) -> String:
	var slug := species.to_lower().replace(" ", "-")
	return "res://assets/sprites/front/%s.png" % slug


# --- construction ------------------------------------------------------------

func _refresh() -> void:
	_claim_buttons.clear()
	for child in _root.get_children():
		_root.remove_child(child)
		child.queue_free()
	_build_header()
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root.add_child(body)
	_build_goals(body)
	_build_records(body)
	_build_footer()
	# Focus the first claimable prize, else Close.
	var preferred: BaseButton = null
	for goal: Dictionary in GOALS:
		var button: Button = _claim_buttons.get(String(goal["id"]))
		if button != null and not button.disabled:
			preferred = button
			break
	call_deferred("_focus_first", preferred)


func _focus_first(preferred: BaseButton) -> void:
	if is_inside_tree() and _root != null and not is_queued_for_deletion():
		MenuNav.focus_first(_root, preferred)


func _build_header() -> void:
	var band := PanelContainer.new()
	band.add_theme_stylebox_override("panel", _style(TEAL_DARK, 0, TEAL_DARK, 0, 18))
	_root.add_child(band)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	band.add_child(row)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(titles)
	_label(titles, "Field Journal", 29, GOLD)
	_label(titles, "Aurea Town, Route 1 and the Frontier", 15, Color("d7ece4"))
	var found := survey_progress()
	var tally := VBoxContainer.new()
	tally.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(tally)
	_label(tally, "%d of %d survey species" % [found, SURVEY.size()], 19, Color.WHITE)
	var close_button := _button(row, "Close  [Esc]", _close, true)
	close_button.custom_minimum_size = Vector2(134, 40)
	close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _build_goals(body: Control) -> void:
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 446
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	body.add_child(column)
	_label(column, "Survey goals", 22, INK)
	var scroll := ScrollContainer.new()
	scroll.name = "GoalScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 7)
	scroll.add_child(list)
	for goal: Dictionary in GOALS:
		_goal_card(list, goal)


func _goal_card(parent: Control, goal: Dictionary) -> void:
	var claimed: bool = _gs.has_journal_claim(String(goal["id"]))
	var have := goal_progress(goal)
	var need := int(goal["need"])
	var done := have >= need
	var card := PanelContainer.new()
	var bg := Color("eaf4ec") if claimed else (Color("fff3d6") if done else Color.WHITE)
	card.add_theme_stylebox_override("panel", _style(bg, 6, TEAL if done or claimed else Color("c9bfa5"), 1, 10))
	parent.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	card.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	_label(head, String(goal["title"]), 18, INK).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(head, "%d / %d" % [mini(have, need), need], 15, TEAL if claimed or done else MUTED)
	_label(col, String(goal["desc"]), 14, MUTED)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	col.add_child(foot)
	_label(foot, String(goal["prize"]), 15, Color("895b12")).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var button := _button(foot, "Claim", _claim.bind(String(goal["id"])), done and not claimed)
	button.custom_minimum_size = Vector2(120, 30)
	if claimed:
		button.text = "Claimed ✓"
		button.disabled = true
	elif not done:
		button.text = "Locked"
		button.disabled = true
	else:
		button.text = "Claim prize"
	_claim_buttons[String(goal["id"])] = button


func _build_records(body: Control) -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	body.add_child(column)
	var head := HBoxContainer.new()
	column.add_child(head)
	_label(head, "Field records", 24, INK).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(head, "%d recorded overall" % _gs.journal_recorded_species().size(), 16, MUTED)
	var bar := ProgressBar.new()
	bar.min_value = 0
	bar.max_value = SURVEY.size()
	bar.value = survey_progress()
	bar.show_percentage = false
	bar.custom_minimum_size.y = 10
	bar.add_theme_stylebox_override("background", _style(Color("e5dcc4"), 0, Color("c9bfa5"), 1, 8))
	bar.add_theme_stylebox_override("fill", _style(TEAL, 0, TEAL, 0, 8))
	column.add_child(bar)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 9)
	grid.add_theme_constant_override("v_separation", 8)
	column.add_child(grid)
	for entry: Dictionary in SURVEY:
		_species_card(grid, entry)


func _species_card(parent: Control, entry: Dictionary) -> void:
	var species := String(entry["species"])
	var known: bool = _gs.has_journal_species(species)
	var types: Array = _gs.progression.get(species, {}).get("types", [])
	var card := PanelContainer.new()
	card.custom_minimum_size.y = 101
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _style(Color("eaf4ec") if known else Color("f1ead6"), 6, TEAL if known else Color("c9bfa5"), 1, 10))
	parent.add_child(card)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 2)
	card.add_child(col)
	var tex := _sprite(species, 42)
	tex.modulate = Color.WHITE if known else Color(0.12, 0.21, 0.20, 0.45)
	col.add_child(tex)
	_label(col, species if known else "Undiscovered", 17, INK).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(col, (" · ".join(types)) if known and not types.is_empty() else String(entry["hint"]), 13, TEAL if known else MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_footer() -> void:
	var text := _message if not _message.is_empty() else "Arrow keys to move · Enter to claim · Esc to close"
	_label(_root, text, 15, TEAL_DARK if not _message.is_empty() else MUTED)


func _claim(goal_id: String) -> void:
	claim_goal(goal_id)


# --- small widgets -----------------------------------------------------------

func _label(parent: Control, value: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _button(parent: Control, title: String, action: Callable, active := false) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 44
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_stylebox_override("normal", _style(TEAL if active else Color.WHITE, 4, INK, 1, 7))
	button.add_theme_stylebox_override("hover", _style(GOLD, 4, INK, 1, 7))
	button.add_theme_stylebox_override("pressed", _style(Color("f7cf8a"), 4, INK, 1, 7))
	button.add_theme_stylebox_override("disabled", _style(Color("ece7d8"), 4, Color("b9bfae"), 1, 7))
	button.add_theme_color_override("font_color", Color.WHITE if active else INK)
	button.add_theme_color_override("font_disabled_color", MUTED)
	button.add_theme_color_override("font_hover_color", INK)
	button.add_theme_color_override("font_pressed_color", INK)
	MenuNav.style_button(button, GOLD)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _sprite(species: String, size: int) -> TextureRect:
	var tex := TextureRect.new()
	tex.custom_minimum_size = Vector2(size, size)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not _thumbnails.has(species):
		var path := sprite_path(species)
		if ResourceLoader.exists(path):
			var source := load(path) as Texture2D
			var region := AtlasTexture.new()
			region.atlas = source
			region.region = Rect2(source.get_image().get_used_rect())
			_thumbnails[species] = region
	tex.texture = _thumbnails.get(species)
	return tex


func _style(color: Color, padding: int, border: Color, border_width: int, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	if padding > 0:
		style.set_content_margin_all(padding)
	else:
		style.content_margin_left = 16
		style.content_margin_right = 16
		style.content_margin_top = 10
		style.content_margin_bottom = 10
	return style

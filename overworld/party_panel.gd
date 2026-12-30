extends CanvasLayer
## Shared by the field menu and the terminal inside the lab.
const Tutor := preload("res://state/move_tutor.gd")
const MenuNav := preload("res://state/menu_navigation.gd")
const INK := Color("18343c")
const TEAL := Color("15766a")
const PAPER := Color("fff9e9")
var column: VBoxContainer
var selected := 0
var stored := 0
var box_page := 0
var message := ""
var choosing_move := false
var replacing := ""

func _ready() -> void:
	layer = 5
	var shade := ColorRect.new()
	shade.color = Color("102633a8")
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var panel := PanelContainer.new()
	panel.position = Vector2(72, 53)
	panel.size = Vector2(1136, 614)
	panel.add_theme_stylebox_override("panel", _style(PAPER, 23))
	add_child(panel)
	column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)
	_refresh()

func _input(event: InputEvent) -> void:
	if not is_queued_for_deletion():
		MenuNav.handle_key(event, column, _back)

func _back() -> void:
	if not replacing.is_empty():
		replacing = ""
		_refresh()
	elif choosing_move:
		choosing_move = false
		_refresh("learn")
	else:
		queue_free()

func _style(color: Color, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = INK
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(padding)
	return style

func _label(parent: Control, value: String, size: int = 18) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", INK)
	parent.add_child(label)
	return label

func _button(parent: Control, title: String, action: Callable, active := false) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 44
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 17)
	button.add_theme_stylebox_override("normal", _style(TEAL if active else Color.WHITE, 7))
	button.add_theme_stylebox_override("hover", _style(Color("ffd484"), 7))
	button.add_theme_stylebox_override("pressed", _style(Color("f2b758"), 7))
	button.add_theme_stylebox_override("disabled", _style(Color("ebeee7"), 7))
	button.add_theme_color_override("font_color", Color.WHITE if active else INK)
	button.add_theme_color_override("font_disabled_color", Color("657377"))
	for state in ["hover", "pressed", "focus", "hover_pressed"]:
		button.add_theme_color_override("font_" + state + "_color", INK if state != "focus" or not active else Color.WHITE)
	MenuNav.style_button(button, Color("ffcb63") if active else TEAL)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	return row

func _list(parent: Control, width: int) -> VBoxContainer:
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = width
	list.add_theme_constant_override("separation", 9)
	parent.add_child(list)
	return list

func _refresh(focus_area := "team") -> void:
	for child in column.get_children():
		column.remove_child(child)
		child.queue_free()
	var head := _row(column)
	_label(head, "Party & PC", 30).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(head, "Potions ×%d     •     ₽ %d" % [GameState.potions, GameState.money], 19)
	_button(head, "Back   [Esc]", _back).size_flags_horizontal = Control.SIZE_SHRINK_END
	if GameState.party.is_empty():
		_label(column, "Meet the professor outside the lab to choose your first partner.")
		MenuNav.focus_first(column)
		return
	selected = clampi(selected, 0, GameState.party.size() - 1)
	stored = clampi(stored, 0, maxi(GameState.storage.size() - 1, 0))
	box_page = stored / 6
	var main := _row(column)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := _list(main, 308)
	var middle := _list(main, 432)
	var right := _list(main, 316)
	var team_button := _roster(left, GameState.party, false)
	var mon: Dictionary = GameState.party[selected]
	var move_button: Button
	if choosing_move:
		move_button = _move_list(middle, mon)
	else:
		move_button = _details(middle, mon)
	var storage_button := _roster(right, GameState.storage, true)
	_label(column, message if message != "" else "Select a party member and a stored Pokémon to swap them.")
	message = ""
	var focus := team_button
	if choosing_move or focus_area == "learn":
		focus = move_button
	elif focus_area == "storage" and storage_button != null:
		focus = storage_button
	MenuNav.focus_first(column, focus)

func _roster(list: Control, members: Array, box: bool) -> Button:
	var first := box_page * 6 if box else 0
	var selected_button: Button
	_label(list, ("Storage   ·   %d" % members.size()) if box else ("Team   ·   %d / 6" % members.size()), 22)
	for i in range(first, mini(first + 6, members.size())):
		var mon: Dictionary = members[i]
		var text := "%s%s   Lv.%d   ·   %d%%" % ["★ " if mon.get("shiny") else "", mon.species, mon.level, roundi(float(mon.hp_frac) * 100)]
		var button := _button(list, text, _select.bind(i, box), i == (stored if box else selected))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 50
		if i == (stored if box else selected):
			selected_button = button
	if not box:
		return selected_button
	if members.is_empty():
		_label(list, "Your next catch goes here\nwhen the team is full.")
		return null
	if members.size() > 6:
		var pages := _row(list)
		_button(pages, "Previous", _select.bind(first - 6, true)).disabled = first == 0
		_button(pages, "Next", _select.bind(first + 6, true)).disabled = first + 6 >= members.size()
	var actions := _row(list)
	_button(actions, "Withdraw", _act.bind("withdraw")).disabled = GameState.party.size() >= 6
	_button(actions, "Swap", _act.bind("swap"))
	return selected_button

func _select(index: int, box: bool) -> void:
	if box:
		stored = index
	else:
		selected = index
	choosing_move = false
	replacing = ""
	_refresh("storage" if box else "team")

func _details(list: Control, mon: Dictionary) -> Button:
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.custom_minimum_size.y = 142
	image.texture = load(sprite_path(mon.species, mon.get("shiny", false)))
	list.add_child(image)
	var types: Array = GameState.progression.get(mon.species, {}).get("types", [])
	_label(list, "%s   ·   %s" % [mon.species, " / ".join(types)], 22)
	var growth: String = GameState.SPECIES_DATA.get(mon.species, {}).get("growth", "medium-fast")
	var next := GameState.xp_for_level(growth, mon.level + 1)
	_label(list, "%s   ·   %s   ·   %s" % [mon.ability, mon.nature, "%d XP to level" % (next - mon.xp) if mon.level < 100 else "MAX"])
	var moves := _label(list, "   /   ".join(mon.moves), 17)
	moves.custom_minimum_size = Vector2(415, 56)
	moves.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := _row(list)
	_button(row, "Lead", _act.bind("lead")).disabled = selected == 0 or mon.hp_frac <= 0
	_button(row, "Deposit", _act.bind("deposit")).disabled = GameState.party.size() == 1
	_button(row, "Potion", _act.bind("potion")).disabled = GameState.potions == 0 or mon.hp_frac <= 0 or mon.hp_frac >= 1
	return _button(list, "Learn moves", _act.bind("learn"))

static func sprite_path(species: String, shiny: bool, back := false) -> String:
	var folder := "back" if back else "front"
	var slug := species.to_lower().replace(" ", "-")
	if shiny:
		for suffix in ["Shiny", "-shiny"]:
			var path := "res://assets/sprites/%s%s/%s.png" % [folder, suffix, slug]
			if ResourceLoader.exists(path):
				return path
	return "res://assets/sprites/%s/%s.png" % [folder, slug]

func _act(action: String) -> void:
	var ok := true
	match action:
		"deposit":
			ok = GameState.deposit(selected)
			stored = GameState.storage.size() - 1
		"withdraw":
			ok = GameState.withdraw(stored)
			selected = GameState.party.size() - 1
		"swap":
			ok = GameState.swap_storage(selected, stored)
		"lead":
			ok = GameState.set_lead(selected)
			selected = 0
		"potion":
			ok = GameState.use_potion(selected)
			message = "Used a Potion."
		"learn":
			choosing_move = true
	if not ok:
		message = "Keep at least one healthy member in your party."
	_refresh("storage" if action in ["deposit", "swap"] else "team")

func _move_list(list: Control, mon: Dictionary) -> Button:
	_label(list, "Learn a move" if replacing == "" else "Replace a move with " + replacing, 20)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 328
	scroll.follow_focus = true
	list.add_child(scroll)
	var choices := _list(scroll, 390)
	if replacing == "":
		for move in Tutor.available(mon, GameState.progression):
			_button(choices, move, _learn.bind(move, -1))
		if choices.get_child_count() == 0:
			_label(choices, "No more moves at this level.")
	else:
		for slot in mon.moves.size():
			_button(choices, mon.moves[slot], _learn.bind(replacing, slot))
	var cancel_button := _button(list, "Cancel", _back)
	var first_move := choices.get_child(0) as Button if choices.get_child_count() > 0 else null
	return first_move if first_move != null else cancel_button

func _learn(move: String, slot: int) -> void:
	var mon: Dictionary = GameState.party[selected]
	if slot == -1 and mon.moves.size() >= 4:
		replacing = move
		_refresh()
		return
	if Tutor.teach(mon, GameState.progression, move, slot):
		message = "%s learned %s!" % [mon.species, move]
	replacing = ""
	_back()

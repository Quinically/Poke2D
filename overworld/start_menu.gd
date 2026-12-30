extends Control
## A trainer owns a single save. Cards stay in creation order across sessions.
const FIELD := "res://overworld/overworld.tscn"
const Nav := preload("res://state/menu_navigation.gd")
const DISPLAY_FONT := preload("res://assets/fonts/Jersey10-Regular.ttf")
const INK := Color("193640")
const SOFT := Color("416467")
const PAPER := Color("fff4d9")
const CREAM := Color("fffbea")
const GREEN := Color("17605a")
const GOLD := Color("ffc35b")
const PER_PAGE := 3

var sheet: Control
var body: Control
var name_input: LineEdit
var feedback: Label
var submit_button: Button
var heading: Label
var page := 0
var editing := false
var editing_id := ""
var starting := false


func _ready() -> void:
	# Standalone overworld checks still launch from the exported game.
	if GameState.has_test_args():
		get_tree().change_scene_to_file.call_deferred(FIELD)
		return
	var landscape: Control = preload("res://overworld/title_landscape.gd").new()
	landscape.size = size
	landscape.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(landscape)
	_brand()
	_show_list()
	print("[menu] start menu ready")


func _brand() -> void:
	var shadow := _label(self, "Poke2D", Rect2(64, 61, 540, 158), 160, INK)
	var logo := _label(self, "Poke2D", Rect2(64, 53, 540, 158), 160, GOLD)
	for text: Label in [shadow, logo]:
		text.clip_text = false
		text.add_theme_font_override("font", DISPLAY_FONT)
		text.add_theme_color_override("font_outline_color", INK)
		text.add_theme_constant_override("outline_size", 18)
	logo.add_theme_color_override("font_shadow_color", Color("ed8435"))
	logo.add_theme_constant_override("shadow_offset_y", 5)
	var help := _label(self, "↑ ↓  Choose       Enter  Select       Esc  Back", Rect2(60, 649, 585, 44), 25, CREAM)
	help.add_theme_color_override("font_outline_color", INK)
	help.add_theme_constant_override("outline_size", 6)


func _style(fill: Color, border: Color, width := 3, depth := 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_border_width_all(width)
	box.border_color = border
	box.set_corner_radius_all(5)
	box.anti_aliasing = false
	if depth > 0:
		box.shadow_offset = Vector2(0, depth)
		box.shadow_color = border
		box.shadow_size = 1
	return box


func _label(parent: Node, text: String, rect: Rect2, points: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.position = rect.position
	label.size = rect.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _button(parent: Control, title: String, rect: Rect2, action: Callable, main := false) -> Button:
	var button := Button.new()
	button.text = title
	button.position = rect.position
	button.size = rect.size
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 26)
	for mode in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var fill := GOLD if main else CREAM
		if mode in ["hover", "focus"]:
			fill = Color("ffda80") if main else Color("d1f2da")
		elif mode in ["pressed", "hover_pressed"]:
			fill = Color("edac43") if main else Color("b0dfc5")
		button.add_theme_stylebox_override(mode, _style(fill, GREEN if mode == "focus" else INK,
				5 if mode == "focus" else 3, 0 if mode == "pressed" else 3))
		button.add_theme_color_override("font_color" if mode == "normal" else "font_" + mode + "_color", INK)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _make_sheet(title: String, height: int) -> void:
	if is_instance_valid(sheet):
		sheet.hide()
		sheet.queue_free()
	sheet = Panel.new()
	sheet.size = Vector2(560, height)
	sheet.position = Vector2(654, floorf((720 - height) * 0.5))
	sheet.add_theme_stylebox_override("panel", _style(PAPER, INK, 5, 8))
	add_child(sheet)
	var top := Panel.new()
	top.position = Vector2(5, 5)
	top.size = Vector2(550, 70)
	top.add_theme_stylebox_override("panel", _style(GREEN, GREEN, 0))
	sheet.add_child(top)
	heading = _label(top, title, Rect2(21, 0, 355, 68), 37, CREAM)
	body = Control.new()
	body.size = sheet.size
	body.mouse_filter = MOUSE_FILTER_IGNORE
	sheet.add_child(body)
	feedback = _label(body, "", Rect2(26, height - 124, 508, 46), 21, Color("a83832"))
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _show_list(preferred_id := "") -> void:
	editing = false
	var profiles := GameState.list_profiles()
	var pages := maxi(1, ceili(float(profiles.size()) / PER_PAGE))
	page = clampi(page, 0, pages - 1)
	var count := mini(PER_PAGE, profiles.size() - page * PER_PAGE)
	var height := 224 + count * 113 if count > 0 else 332
	_make_sheet("Load Game" if count else "Welcome", height)
	var focus: Button
	if pages > 1:
		_button(body, "<", Rect2(371, 17, 44, 42), _turn_page.bind(-1))
		_label(body, "%d / %d" % [page + 1, pages], Rect2(415, 12, 76, 52), 22, CREAM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_button(body, ">", Rect2(491, 17, 44, 42), _turn_page.bind(1))
	if count == 0:
		_label(body, "Your first adventure", Rect2(28, 97, 505, 45), 33, INK)
		_label(body, "Choose New Game to create a trainer and save your progress.", Rect2(28, 142, 505, 69), 23, SOFT).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for row in count:
		var i := page * PER_PAGE + row
		var save: Dictionary = profiles[i]
		var card := _save_row(save, row, i)
		if save.valid and (focus == null or save.id == preferred_id):
			focus = card
	var new_game := _button(body, "+  New Game", Rect2(24, height - 80, 346, 55), _edit_name.bind("", ""), true)
	_button(body, "Quit", Rect2(385, height - 80, 151, 55), _quit)
	if focus == null:
		focus = new_game
	focus.grab_focus()


func _save_row(save: Dictionary, row: int, index: int) -> Button:
	var y := 96 + row * 113
	var card := _button(body, "", Rect2(24, y, 411, 98), _load.bind(save.id))
	card.name = "Load%d" % (index + 1)
	card.tooltip_text = "Load " + str(save.name)
	card.disabled = not save.valid
	var lead := String(save.lead)
	var portrait := TextureRect.new()
	portrait.position = Vector2(10, 8)
	portrait.size = Vector2(80, 80)
	portrait.mouse_filter = MOUSE_FILTER_IGNORE
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = TEXTURE_FILTER_NEAREST
	var sprite := "res://assets/sprites/front/%s.png" % lead.to_lower()
	if not lead.is_empty() and ResourceLoader.exists(sprite):
		portrait.texture = load(sprite)
	else:
		portrait.texture = preload("res://assets/overworld/player_down_0.png")
	card.add_child(portrait)
	var trainer := _label(card, str(save.name), Rect2(95, 8, 265, 40), 31, INK)
	trainer.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label(card, "%02d" % (index + 1), Rect2(361, 10, 44, 30), 23, SOFT)
	var details := "%d / 2 badges   ·   %d caught" % [save.badges, save.caught]
	if lead.is_empty():
		details = "Aurea Town   ·   Getting started"
	if not save.valid:
		details = "Save unavailable"
	_label(card, details, Rect2(95, 50, 305, 35), 20, SOFT)
	var rename := _button(body, "Rename", Rect2(445, y, 91, 98), _edit_name.bind(save.id, save.name))
	rename.add_theme_font_size_override("font_size", 18)
	rename.disabled = not save.valid
	return card


func _turn_page(direction: int) -> void:
	var count := ceili(float(GameState.list_profiles().size()) / PER_PAGE)
	page = posmod(page + direction, maxi(1, count))
	_show_list()


func _edit_name(id: String, previous: String) -> void:
	editing = true
	editing_id = id
	_make_sheet("New Game" if id.is_empty() else "Rename Trainer", 356)
	_label(body, "Trainer name", Rect2(26, 92, 500, 42), 26, INK)
	name_input = LineEdit.new()
	name_input.position = Vector2(25, 138)
	name_input.size = Vector2(510, 60)
	name_input.max_length = 16
	name_input.keep_editing_on_text_submit = true
	name_input.placeholder_text = "Up to 16 characters"
	name_input.text = previous
	name_input.add_theme_font_size_override("font_size", 28)
	name_input.add_theme_color_override("font_color", INK)
	name_input.add_theme_color_override("font_placeholder_color", SOFT)
	name_input.add_theme_color_override("caret_color", GREEN)
	name_input.add_theme_color_override("selection_color", GREEN)
	for mode in ["normal", "focus"]:
		var style := _style(CREAM, GREEN if mode == "focus" else INK, 4)
		style.content_margin_left = 14
		name_input.add_theme_stylebox_override(mode, style)
	body.add_child(name_input)
	name_input.text_submitted.connect(func(_text: String) -> void: _submit())
	submit_button = _button(body, "Start Game" if id.is_empty() else "Save Name",
			Rect2(24, 276, 320, 55), _submit, true)
	_button(body, "Back", Rect2(357, 276, 179, 55), _back)
	name_input.grab_focus()
	name_input.select_all()


func _back() -> void:
	if editing:
		_show_list(editing_id)


func _submit() -> void:
	if starting:
		return
	if editing_id.is_empty():
		if GameState.create_profile(name_input.text):
			_enter_field()
			return
	elif GameState.rename_profile(editing_id, name_input.text):
		_show_list(editing_id)
		return
	feedback.text = GameState.profile_error
	name_input.grab_focus()


func _load(id: String) -> void:
	if starting:
		return
	if GameState.load_profile(id):
		_enter_field()
	else:
		feedback.text = GameState.profile_error


func _enter_field() -> void:
	starting = true
	GameAudio.play_effect("confirm")
	if get_tree().change_scene_to_file(FIELD) != OK:
		starting = false
		feedback.text = "Could not open Aurea Town."


func _quit() -> void:
	if starting:
		return
	starting = true
	if DisplayServer.get_name() != "headless":
		await GameAudio.stop_for_exit()
	get_tree().quit()


func _input(event: InputEvent) -> void:
	if not is_instance_valid(body) or starting or not event is InputEventKey:
		return
	if editing:
		if event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo:
				_back()
			return
		if name_input.has_focus():
			if event.pressed and event.keycode == KEY_DOWN:
				get_viewport().set_input_as_handled()
				submit_button.grab_focus()
			return
		if event.pressed and event.keycode == KEY_UP:
			get_viewport().set_input_as_handled()
			name_input.grab_focus()
			return
	Nav.handle_key(event, body, _back)

extends CanvasLayer
## No encounter state is committed until the player accepts this preview.
signal decided(accepted: bool)

const Nav := preload("res://state/menu_navigation.gd")
const PartyPanel := preload("res://overworld/party_panel.gd")
const INK := Color("173537")
const GOLD := Color("ffd678")

var panel := PanelContainer.new()
var accept := Button.new()
var decline := Button.new()
var closed := false
var cancelled := false  # Escape on a prompt where both buttons do something
var cancellable := false


## `options` can override heading, title, question, accept and decline. With
## `cancellable`, Escape leaves without choosing either button.
func present(field: Node, data: Dictionary, wild: bool, options := {}) -> void:
	cancellable = bool(options.get("cancellable", false))
	layer = 12
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.09, 0.11, 0.32)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	panel.position = Vector2(290, 442)
	panel.size = Vector2(700, 236)
	var border: StyleBoxFlat = field._panel_style(Color("fffae9"))
	border.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", border)
	add_child(panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 8)
	panel.add_child(stack)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	stack.add_child(row)
	var team: Array = [data] if wild else data.team
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var heading := "WILD ENCOUNTER" if wild else "TRAINER CHALLENGE"
	var title := String(data.name)
	if wild:
		title = "%s%s    Lv. %d" % ["★ " if data.shiny else "", data.species, data.level]
	elif data.has("reward"):
		heading += "    /    ₽%d" % int(data.reward)
	heading = String(options.get("heading", heading))
	title = String(options.get("title", title))
	info.add_child(_label(heading, 16, Color("187363")))
	info.add_child(_label(title, 28, INK))
	var question := "Approach or let it pass?" if wild else "Ready for a battle?"
	info.add_child(_label(String(options.get("question", question)), 19, INK))
	for mon: Dictionary in team:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		row.add_child(col)
		var sprite := TextureRect.new()
		sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.custom_minimum_size = Vector2(80, 80)
		sprite.texture = load(PartyPanel.sprite_path(mon.species, mon.get("shiny", false)))
		col.add_child(sprite)
		if not wild:
			var level := _label("Lv. %d" % mon.level, 16, INK)
			level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(level)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	stack.add_child(actions)
	for choice: Button in [accept, decline]:
		choice.text = String(options.get("accept", "Battle")) if choice == accept else String(options.get("decline", "Let it pass" if wild else "Not now"))
		choice.custom_minimum_size.y = 50
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.add_theme_font_size_override("font_size", 21)
		choice.focus_mode = Control.FOCUS_ALL
		Nav.style_button(choice, GOLD)
		choice.pressed.connect(_finish.bind(choice == accept))
		choice.focus_entered.connect(_highlight.bind(choice))
		actions.add_child(choice)
	var hint := _label("Arrows   Choose      Enter / E   Confirm      Esc   Back", 15, Color("456560"))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(hint)
	accept.grab_focus()
	GameAudio.play_effect("confirm")


func _label(copy: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = copy
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _highlight(selected: Button) -> void:
	for button: Button in [accept, decline]:
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(7)
		style.bg_color = Color("136e61") if selected == button else Color("d8e7df")
		for state in ["normal", "hover", "pressed"]:
			button.add_theme_stylebox_override(state, style)
		for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color"]:
			button.add_theme_color_override(state, Color.WHITE if selected == button else INK)


func _input(event: InputEvent) -> void:
	if closed or not (event is InputEventKey):
		return
	if event.pressed and event.keycode in [KEY_DOWN, KEY_RIGHT, KEY_LEFT, KEY_UP]:
		get_viewport().set_input_as_handled()
		(decline if event.keycode in [KEY_RIGHT, KEY_DOWN] else accept).grab_focus()
		return
	Nav.handle_key(event, panel, _cancel)


func _cancel() -> void:
	cancelled = cancellable
	_finish(false)


func _finish(accepted: bool) -> void:
	if closed:
		return
	closed = true
	hide()
	decided.emit(accepted)

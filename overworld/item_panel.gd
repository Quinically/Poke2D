extends Control
## The Mart and field bag share the same item list and detail card.

signal closed
signal changed(reason: String)

enum View { BUY, SELL, BAG, TARGET }

const Catalog := preload("res://state/item_catalog.gd")
const MenuNav := preload("res://state/menu_navigation.gd")
const INK := Color("263942")
const MUTED := Color("56676a")
const TEAL := Color("215e58")
const MINT := Color("d4e7d0")
const PAPER := Color("fff6df")
const CREAM := Color("f2e6c7")
const AMBER := Color("ffd879")

var _view := View.BUY
var _target_item := ""
var _rows_compact := false
var _title: Label
var _wallet: Label
var _body: VBoxContainer
var _tabs: HBoxContainer
var _buy_tab: Button
var _sell_tab: Button
var _rows: VBoxContainer
var _art: TextureRect
var _detail_name: Label
var _detail_text: Label
var _status: Label
var _back_button: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color("182830a8")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(784, 610)
	var frame := _style(PAPER, INK, 4, 18)
	frame.shadow_color = Color("1828309c")
	frame.shadow_size = 8
	frame.shadow_offset = Vector2(6, 8)
	panel.add_theme_stylebox_override("panel", frame)
	center.add_child(panel)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 12)
	panel.add_child(_body)

	var header := _box(_body, TEAL, INK, 10)
	var top := HBoxContainer.new()
	header.add_child(top)
	_title = _label(top, "", 30, PAPER)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wallet = _label(top, "", 24, AMBER)
	_wallet.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 8)
	_body.add_child(_tabs)
	_buy_tab = _button(_tabs, "Buy", _switch_view.bind(View.BUY))
	_buy_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sell_tab = _button(_tabs, "Sell", _switch_view.bind(View.SELL))
	_sell_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(content)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 4)
	content.add_child(_rows)
	_build_detail(content)

	_status = _label(_body, "", 16, INK)
	_status.custom_minimum_size.y = 23
	_back_button = _button(_body, "Leave", _back)
	_back_button.custom_minimum_size.y = 42


func open_shop() -> void:
	show()
	_switch_view(View.BUY)


func open_bag() -> void:
	show()
	_switch_view(View.BAG)


func handle_key(event: InputEvent) -> bool:
	var key_event := event as InputEventKey
	if key_event != null and (key_event.keycode == KEY_TAB or key_event.physical_keycode == KEY_TAB) and _tabs.visible:
		get_viewport().set_input_as_handled()
		if key_event.pressed and not key_event.echo:
			_switch_view(View.SELL if _view == View.BUY else View.BUY)
		return true
	return MenuNav.handle_key(event, self, _back)


func _build_detail(parent: Control) -> void:
	var card := _box(parent, CREAM, Color("998467"), 14)
	card.custom_minimum_size.x = 225
	var details := VBoxContainer.new()
	details.add_theme_constant_override("separation", 10)
	card.add_child(details)
	var picture := _box(details, MINT, Color("68857d"), 8)
	_art = TextureRect.new()
	_art.custom_minimum_size.y = 96
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art.texture_filter = TEXTURE_FILTER_NEAREST
	picture.add_child(_art)
	_detail_name = _label(details, "", 22)
	_detail_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_text = _label(details, "", 17)
	_detail_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _switch_view(view: View) -> void:
	_view = view
	_refresh()


func _refresh(preferred_id := "", message := "") -> void:
	var mart := _view == View.BUY or _view == View.SELL
	_title.text = "Aurea Mart" if mart else "Bag"
	_wallet.text = "₽ %d" % GameState.money
	_tabs.visible = mart
	_style_button(_buy_tab, _view == View.BUY)
	_style_button(_sell_tab, _view == View.SELL)
	_back_button.text = "Leave" if mart else ("Back to Bag" if _view == View.TARGET else "Close")
	_status.text = message
	if message.is_empty() and mart:
		_status.text = "Tab switches between Buy and Sell."
	for child: Node in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if _view == View.TARGET:
		_show_targets()
		return
	var items: Array[String] = Catalog.SHOP_ITEMS if _view == View.BUY else Catalog.INVENTORY_ITEMS
	# Long lists use shorter rows so the panel always fits the window.
	_rows_compact = items.filter(func(id: String) -> bool:
		return _view == View.BUY or GameState.item_count(id) > 0).size() > 7
	var first_available: Button
	var preferred: Button
	var first_id := ""
	for item_id: String in items:
		var count := GameState.item_count(item_id)
		if _view != View.BUY and count <= 0:
			continue
		var row := _add_item_row(item_id, count)
		if first_id.is_empty():
			first_id = item_id
		if row.disabled:
			continue
		if first_available == null:
			first_available = row
		if item_id == preferred_id:
			preferred = row
	if first_id.is_empty():
		_label(_rows, "You have nothing to sell." if _view == View.SELL else "Your bag is empty.", 21)
		_art.texture = null
		_detail_name.text = ""
		_detail_text.text = ""
	else:
		_show_item(preferred_id if preferred != null else first_id)
	if preferred == null:
		preferred = first_available if first_available != null else _back_button
	MenuNav.focus_first(self, preferred)


func _add_item_row(item_id: String, count: int) -> Button:
	var amount := "×%d" % count
	var unavailable := false
	if _view == View.BUY:
		var price := Catalog.buy_price(item_id)
		amount = "₽%d" % price
		unavailable = GameState.money < price or count >= GameState.MAX_JSON_INTEGER
	elif _view == View.SELL:
		var price := Catalog.sale_price(item_id)
		amount = "₽%d" % price
		unavailable = price <= 0 or GameState.money > GameState.MAX_JSON_INTEGER - price
	var row := _button(_rows, Catalog.title(item_id), _activate_item.bind(item_id))
	row.name = item_id
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.custom_minimum_size.y = 35 if _rows_compact else 44
	row.icon = Catalog.icon(item_id)
	row.expand_icon = true
	row.add_theme_constant_override("icon_max_width", 30)
	row.add_theme_constant_override("h_separation", 10)
	row.disabled = unavailable
	var metric := _label(row, amount, 17, MUTED if unavailable else TEAL)
	metric.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	metric.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	metric.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	metric.offset_right = -12
	row.focus_entered.connect(_show_item.bind(item_id))
	row.mouse_entered.connect(_show_item.bind(item_id))
	return row


func _show_item(item_id: String) -> void:
	_art.texture = Catalog.icon(item_id)
	_detail_name.text = Catalog.title(item_id)
	var note := ""
	match _view:
		View.BUY, View.SELL:
			note = "In bag: ×%d" % GameState.item_count(item_id)
		View.BAG:
			if Catalog.is_stone(item_id):
				note = "Select to choose who evolves."
			elif Catalog.is_medicine(item_id):
				note = "Select to choose a party member."
			elif Catalog.BALLS.has(item_id):
				note = "Use from the Bag in a wild battle."
		View.TARGET:
			note = "Choose who evolves. This is permanent." if Catalog.is_stone(item_id) else "Choose a party member to treat."
	_detail_text.text = Catalog.description(item_id)
	if not note.is_empty():
		_detail_text.text += "\n\n" + note


func _activate_item(item_id: String) -> void:
	match _view:
		View.BUY:
			if GameState.buy_item(item_id):
				changed.emit("shop purchase")
				_refresh(item_id, "Bought %s for ₽%d." % [Catalog.title(item_id), Catalog.buy_price(item_id)])
		View.SELL:
			if GameState.sell_item(item_id):
				changed.emit("shop sale")
				_refresh(item_id, "Sold %s for ₽%d." % [Catalog.title(item_id), Catalog.sale_price(item_id)])
		View.BAG:
			if Catalog.is_medicine(item_id) or Catalog.is_stone(item_id):
				_target_item = item_id
				_switch_view(View.TARGET)
			else:
				_show_item(item_id)


func _show_targets() -> void:
	_show_item(_target_item)
	var first_available: Button
	for index: int in GameState.party.size():
		var mon: Dictionary = GameState.party[index]
		var detail := "%d%% HP" % roundi(float(mon.hp_frac) * 100)
		var usable := GameState.can_use_medicine(_target_item, index)
		if Catalog.is_stone(_target_item):
			var evolved := GameState.stone_evolution(_target_item, index)
			usable = not evolved.is_empty()
			detail = "Lv. %d  →  %s" % [mon.level, evolved] if usable else "No effect"
		var button := _button(_rows, "%s  ·  %s" % [mon.species, detail], _use_item.bind(index))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 44
		button.disabled = not usable
		if first_available == null and not button.disabled:
			first_available = button
	if first_available == null:
		_status.text = "No party member can use this item right now."
	MenuNav.focus_first(self, first_available if first_available != null else _back_button)


func _use_item(index: int) -> void:
	if Catalog.is_stone(_target_item):
		var notices := GameState.use_stone(_target_item, index)
		if notices.is_empty():
			return
		GameAudio.play_effect("level")
		changed.emit("used " + Catalog.title(_target_item))
		_view = View.BAG
		_refresh(_target_item, "  ".join(notices))
		return
	if not GameState.use_medicine(_target_item, index):
		return
	var title := Catalog.title(_target_item)
	var species: String = GameState.party[index].species
	changed.emit("used " + title)
	_view = View.BAG
	_refresh(_target_item, "Used %s on %s." % [title, species])


func _back() -> void:
	if _view == View.TARGET:
		_view = View.BAG
		_refresh(_target_item)
	else:
		closed.emit()


func _button(parent: Control, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 36
	button.texture_filter = TEXTURE_FILTER_NEAREST
	button.add_theme_font_size_override("font_size", 19)
	_style_button(button)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _style_button(button: Button, selected := false) -> void:
	button.add_theme_stylebox_override("normal", _style(MINT if selected else PAPER, TEAL, 2, 8))
	button.add_theme_stylebox_override("hover", _style(Color("ffedba"), TEAL, 2, 8))
	button.add_theme_stylebox_override("pressed", _style(AMBER, INK, 2, 8))
	button.add_theme_stylebox_override("disabled", _style(Color("ede6d5"), Color("a9a28f"), 2, 8))
	for style: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		button.add_theme_color_override(style, INK)
	button.add_theme_color_override("font_disabled_color", MUTED)
	var focus := _style(Color.TRANSPARENT, TEAL, 4, 0)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus", focus)


func _label(parent: Control, value: String, font_size: int, color := INK) -> Label:
	var label := Label.new()
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _box(parent: Control, background: Color, edge: Color, padding: int) -> PanelContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", _style(background, edge, 2, padding))
	parent.add_child(box)
	return box


func _style(background: Color, edge: Color, border: int, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = edge
	style.set_border_width_all(border)
	style.set_content_margin_all(padding)
	return style

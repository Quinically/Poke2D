extends RefCounted


static func style_button(button: BaseButton, color := Color("087565")) -> void:
	var outline := StyleBoxFlat.new()
	outline.draw_center = false
	outline.border_color = color
	outline.set_border_width_all(4)
	outline.set_corner_radius_all(7)
	outline.set_content_margin_all(0)
	button.add_theme_stylebox_override("focus", outline)


static func focus_first(menu: Control, preferred: BaseButton = null) -> void:
	if not menu.is_visible_in_tree():
		return
	var buttons := _available_buttons(menu)
	if buttons.has(preferred):
		preferred.grab_focus()
	elif not buttons.is_empty():
		buttons[0].grab_focus()


static func handle_key(event: InputEvent, menu: Control, back := Callable()) -> bool:
	var key_event := event as InputEventKey
	if key_event == null or not menu.is_visible_in_tree():
		return false
	var key := key_event.keycode if key_event.keycode != KEY_NONE else key_event.physical_keycode
	var direction := Vector2.ZERO
	match key:
		KEY_LEFT:
			direction = Vector2.LEFT
		KEY_RIGHT:
			direction = Vector2.RIGHT
		KEY_UP:
			direction = Vector2.UP
		KEY_DOWN:
			direction = Vector2.DOWN
	var accept := key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_E, KEY_Z]
	if direction == Vector2.ZERO and not accept and key != KEY_ESCAPE:
		return false
	var viewport := menu.get_viewport()
	viewport.set_input_as_handled()
	if not key_event.pressed:
		return true
	if key == KEY_ESCAPE:
		if not key_event.echo and back.is_valid():
			back.call()
		return true
	var buttons := _available_buttons(menu)
	if buttons.is_empty():
		return true
	var focus := viewport.gui_get_focus_owner() as BaseButton
	if not buttons.has(focus):
		focus = buttons[0]
		focus.grab_focus()
	if accept and not key_event.echo:
		if focus.toggle_mode:
			focus.button_pressed = not focus.button_pressed
		focus.pressed.emit()
	elif direction != Vector2.ZERO:
		_move_focus(buttons, focus, direction)
	return true


static func movement_pressed() -> bool:
	return (
		Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_RIGHT)
		or Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_DOWN)
		or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_D)
		or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_S)
	)


static func _available_buttons(menu: Control) -> Array[BaseButton]:
	var buttons: Array[BaseButton] = []
	for node: Node in menu.find_children("*", "BaseButton", true, false):
		var button := node as BaseButton
		if button.is_visible_in_tree() and not button.disabled and button.focus_mode == Control.FOCUS_ALL:
			buttons.append(button)
	return buttons


static func _move_focus(buttons: Array[BaseButton], focus: BaseButton, direction: Vector2) -> void:
	var focused_rect := focus.get_global_rect()
	var origin := focused_rect.get_center()
	var lateral_axis := Vector2(absf(direction.y), absf(direction.x))
	var nearest: BaseButton
	var nearest_aligned := false
	var best_distance := INF
	for button in buttons:
		var rect := button.get_global_rect()
		var offset := rect.get_center() - origin
		var ahead := offset.dot(direction)
		if ahead <= 1.0:
			continue
		var lateral := absf(offset.dot(lateral_axis))
		var aligned := lateral < (focused_rect.size + rect.size).dot(lateral_axis) * 0.5
		var distance := ahead + 2.0 * lateral
		if (aligned and not nearest_aligned) or (aligned == nearest_aligned and distance < best_distance):
			nearest = button
			nearest_aligned = aligned
			best_distance = distance
	if nearest != null:
		nearest.grab_focus()

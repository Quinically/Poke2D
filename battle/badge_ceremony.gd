extends Control
## Original animated badge victory ceremony overlay (drawn entirely in code).
## Shown after a gym win; blocks dismissal until the reveal finishes, then
## waits for a deliberate E / Enter / Space / Z press or a click.

signal dismissed

class BadgeMedal:
	extends Node2D

	var kind := "grove"

	func _draw() -> void:
		# Rasterize the enamel artwork once at sprite resolution.
		draw_set_transform(Vector2(24, 24), 0.0, Vector2(0.225, 0.225))
		var c := Vector2.ZERO
		var r := 94.0
		var gold_dark := Color("9a5c35")
		var gold := Color("e6a74e")
		var gold_light := Color("ffe59c")
		var enamel := Color("185239") if kind == "grove" else Color("18496b")
		var enamel_light := Color("25734c") if kind == "grove" else Color("226383")
		draw_circle(c + Vector2(0, 4), r + 5.0, Color("372939"))
		# Gold enamel medal: rim, beaded edge, enamel disc, inner rings.
		draw_circle(c, r, gold_dark)
		draw_circle(c, r * 0.95, gold)
		draw_circle(c, r * 0.90, gold_light)
		for i in range(24):
			var a := float(i) * TAU / 24.0
			draw_circle(c + Vector2(cos(a), sin(a)) * r * 0.875, 3.2, gold_dark if i % 2 == 0 else gold)
		draw_circle(c, r * 0.81, enamel)
		for i in range(8):
			var a0 := float(i) * TAU / 8.0 + 0.2
			var pts := PackedVector2Array([c])
			for s in range(5):
				var a := a0 + (TAU / 8.0) * float(s) / 4.0
				pts.append(c + Vector2(cos(a), sin(a)) * r * 0.81)
			if i % 2 == 0:
				draw_colored_polygon(pts, enamel_light)
		draw_arc(c, r * 0.81, 0.0, TAU, 72, gold, 5.0)
		draw_arc(c, r * 0.73, 0.0, TAU, 72, gold_dark, 4.0)
		if kind == "grove":
			_draw_grove(c, r)
		else:
			_draw_tide(c, r)
	func _leaf_points(center: Vector2, length: float, width: float, angle: float) -> PackedVector2Array:
		var dir := Vector2(cos(angle), sin(angle))
		var perp := Vector2(-dir.y, dir.x)
		var pts := PackedVector2Array()
		for i in range(17):
			var f := float(i) / 16.0
			pts.append(center + dir * ((f - 0.5) * length) + perp * (sin(f * PI) * width))
		for i in range(16, -1, -1):
			var f := float(i) / 16.0
			pts.append(center + dir * ((f - 0.5) * length) - perp * (sin(f * PI) * width))
		return pts

	func _draw_leaf(center: Vector2, length: float, width: float, angle_deg: float, col: Color, vein: Color) -> void:
		var angle := deg_to_rad(angle_deg)
		draw_colored_polygon(_leaf_points(center, length, width, angle), col)
		draw_colored_polygon(_leaf_points(center - Vector2(sin(angle), -cos(angle)) * width * 0.35, length * 0.72, width * 0.45, angle), col.lightened(0.28))
		var dir := Vector2(cos(angle), sin(angle))
		var perp := Vector2(-dir.y, dir.x)
		draw_line(center - dir * length * 0.48, center + dir * length * 0.48, vein, 4.6)
		for i in range(-2, 3):
			if i == 0:
				continue
			var base := center + dir * (float(i) * length * 0.13)
			draw_line(base, base + perp * width * 0.55 + dir * length * 0.08, vein, 3.8)
			draw_line(base, base - perp * width * 0.55 + dir * length * 0.08, vein, 3.8)

	func _draw_grove(c: Vector2, r: float) -> void:
		var deep := Color(0.04, 0.30, 0.16)
		var leaf := Color(0.22, 0.72, 0.34)
		var leaf_dark := Color(0.08, 0.48, 0.22)
		var gold := Color(0.98, 0.78, 0.28)
		_draw_leaf(c + Vector2(-r * 0.30, r * 0.18), r * 0.72, r * 0.20, -145.0, leaf_dark, deep)
		_draw_leaf(c + Vector2(r * 0.30, r * 0.18), r * 0.72, r * 0.20, -35.0, leaf_dark, deep)
		_draw_leaf(c + Vector2(0, -r * 0.18), r * 1.08, r * 0.30, -90.0, leaf, deep)
		# Curled stem + golden berries at the base.
		draw_arc(c + Vector2(0, r * 0.42), r * 0.16, PI * 0.15, PI * 1.25, 24, gold, 4.0)
		for p in [Vector2(-0.20, 0.34), Vector2(0.0, 0.42), Vector2(0.20, 0.34)]:
			draw_circle(c + p * r, r * 0.07, gold)
			draw_circle(c + p * r + Vector2(-r * 0.02, -r * 0.02), r * 0.025, Color(1, 0.95, 0.7))

	func _draw_tide(c: Vector2, r: float) -> void:
		var deep := Color(0.02, 0.20, 0.42)
		var mid := Color(0.06, 0.48, 0.72)
		var foam := Color(0.92, 0.99, 1.0)
		var gold := Color(0.98, 0.78, 0.28)
		# Layered wave bands along the base.
		for band in range(3):
			var y := r * (0.18 + float(band) * 0.17)
			var pts := PackedVector2Array()
			for i in range(25):
				var f := float(i) / 24.0
				pts.append(c + Vector2((f - 0.5) * r * 1.45, y + sin(f * TAU * 2.0 + float(band) * 1.3) * r * 0.07))
			for i in range(24, -1, -1):
				var f := float(i) / 24.0
				pts.append(c + Vector2((f - 0.5) * r * 1.45, y + r * 0.13 + sin(f * TAU * 2.0 + float(band) * 1.3) * r * 0.07))
			draw_colored_polygon(pts, deep.lightened(0.12 * float(band)) if band == 0 else mid.darkened(0.08 * float(2 - band)))
		# Cresting curl: spiral polyline with foam head.
		var curl_c := c + Vector2(r * 0.22, -r * 0.28)
		var spiral := PackedVector2Array()
		for i in range(41):
			var f := float(i) / 40.0
			var a := -PI * 0.4 + f * TAU * 1.55
			var rad := r * (0.52 - f * 0.34)
			spiral.append(curl_c + Vector2(cos(a), sin(a)) * rad)
		draw_polyline(spiral, mid, r * 0.20)
		draw_polyline(spiral, foam, r * 0.07)
		# Wave body sweeping up to the crest.
		var body := PackedVector2Array([
			c + Vector2(-r * 0.62, r * 0.48), c + Vector2(-r * 0.30, r * 0.10),
			c + Vector2(r * 0.05, -r * 0.05), c + Vector2(r * 0.42, -r * 0.38),
			c + Vector2(r * 0.66, -r * 0.30), c + Vector2(r * 0.62, r * 0.02),
			c + Vector2(r * 0.30, r * 0.30), c + Vector2(-r * 0.10, r * 0.48),
		])
		draw_colored_polygon(body, mid)
		draw_polyline(spiral, foam, r * 0.05)
		for p in [Vector2(0.52, -0.58), Vector2(0.68, -0.48), Vector2(0.44, -0.42), Vector2(0.76, -0.28), Vector2(0.30, -0.60)]:
			draw_circle(c + p * r, r * 0.09, foam)
		for p in [Vector2(-0.42, -0.30), Vector2(-0.55, -0.08), Vector2(0.05, 0.48)]:
			draw_circle(c + p * r, r * 0.055, gold)

class BadgeView:
	extends Control

	var kind := "grove"
	var reveal := 0.0
	var shine := -1.2
	var elapsed := 0.0
	var scale_factor := 1.0
	var medal_texture: ViewportTexture

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var viewport := SubViewport.new()
		viewport.size = Vector2i(48, 48)
		viewport.transparent_bg = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(viewport)
		var medal := BadgeMedal.new()
		medal.kind = kind
		viewport.add_child(medal)
		medal_texture = viewport.get_texture()

	func _process(delta: float) -> void:
		elapsed += delta
		shine += delta * 1.1
		if shine > 2.2:
			shine = -1.4
		queue_redraw()

	func _draw() -> void:
		var center := (size * 0.5 + Vector2(0, sin(elapsed * 2.1) * 4.0 - (1.0 - reveal) * 26.0)).snapped(Vector2(4, 4))
		var extent := 8.0 * roundf(26.0 * scale_factor * (0.55 + 0.45 * reveal))
		if medal_texture != null:
			var square := Vector2(extent, extent)
			draw_texture_rect(medal_texture, Rect2(center - square * 0.5, square), false)
		var gold := Color(1.0, 0.82, 0.47, clampf(reveal, 0.0, 1.0))
		# Twinkle on the coin's rim while the surrounding flecks drift.
		if shine > -1.0 and shine < 1.0:
			var angle := -PI * 0.5 + shine * 1.3
			var gleam := center + Vector2(sin(angle), -cos(angle)) * extent * 0.40
			_glint(gleam, Color("fff3bd"))
		for i in range(10):
			var angle := elapsed * 0.25 + float(i) * TAU / 10.0
			var offset := Vector2(cos(angle) * 1.27, sin(angle) * 0.83) * (extent * 0.55 + float(i % 3) * 7.0)
			var point := (center + offset).snapped(Vector2(4, 4))
			if sin(elapsed * 4.0 + float(i) * 1.7) > 0.4:
				_glint(point, gold)
			else:
				draw_rect(Rect2(point, Vector2(4, 4)), Color(gold, gold.a * 0.48))

	func _glint(at: Vector2, color: Color) -> void:
		var point := at.snapped(Vector2(4, 4))
		draw_rect(Rect2(point + Vector2(-6, -2), Vector2(12, 4)), color)
		draw_rect(Rect2(point + Vector2(-2, -6), Vector2(4, 12)), color)
		draw_rect(Rect2(point - Vector2(2, 2), Vector2(4, 4)), Color("fff5ca", color.a))


var gym_id := ""
var badge_kind := "grove"
var badge_name := "Grove Badge"
var trainer_name := ""
var reward := 0
var is_first_win := true
var perks_text := ""
var next_text := ""
var quote_text := ""
var can_confirm := false
var is_dismissed := false
var reveal_seconds := 1.35

var continue_button: Button
var title_label: Label
var subtitle_label: Label
var reward_label: Label
var perks_label: Label
var next_label: Label
var prompt_label: Label
var badge_view: BadgeView
var dim_rect: ColorRect
var panel: PanelContainer
var sparkles: CPUParticles2D


func setup(data: Dictionary) -> void:
	gym_id = String(data.get("gym_id", data.get("trainer_id", "")))
	badge_kind = String(data.get("badge_kind", "tide" if gym_id == "tide_gym" else "grove"))
	badge_name = String(data.get("badge_name", "Tide Badge" if badge_kind == "tide" else "Grove Badge"))
	trainer_name = String(data.get("trainer_name", "the Gym Leader"))
	reward = int(data.get("reward", 0))
	is_first_win = bool(data.get("is_first_win", true))
	perks_text = String(data.get("perks", ""))
	next_text = String(data.get("next_destination", ""))
	quote_text = String(data.get("quote", ""))
	reveal_seconds = float(data.get("reveal_seconds", 1.35 if is_first_win else 0.65))


func _ready() -> void:
	name = "BadgeCeremony"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL

	dim_rect = ColorRect.new()
	dim_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim_rect.color = Color(0.015, 0.025, 0.07, 0.0)
	dim_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim_rect)

	panel = PanelContainer.new()
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = 730.0
	panel.offset_bottom = 672.0
	panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	panel.add_theme_stylebox_override("panel", _ceremony_frame())
	panel.modulate.a = 0.0
	add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)
	var heading := _label("◆  GYM VICTORY  ◆", 16, Color("efc674"))
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(heading)
	title_label = _label("%s Earned!" % badge_name if is_first_win else "Victory — Rematch Clear!", 40, Color(1.0, 0.96, 0.86))
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title_label)
	subtitle_label = _label("You defeated %s%s!" % [trainer_name, " again" if not is_first_win else ""], 20, Color(0.78, 0.86, 0.98))
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(subtitle_label)

	badge_view = BadgeView.new()
	badge_view.kind = badge_kind
	badge_view.scale_factor = 1.0 if is_first_win else 0.78
	badge_view.custom_minimum_size = Vector2(0, 206)
	badge_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_view.clip_contents = true
	vbox.add_child(badge_view)

	reward_label = _label("₽%d  ·  Prize money" % reward, 25, Color(1.0, 0.85, 0.42))
	reward_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(reward_label)

	perks_label = _label(perks_text if not perks_text.is_empty() else ("Your %s is already in the case." % badge_name), 19, Color(0.92, 0.95, 1.0))
	perks_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	perks_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(perks_label)

	next_label = _label(next_text, 19, Color(0.55, 0.95, 0.75) if badge_kind == "grove" else Color(0.55, 0.85, 1.0))
	next_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	next_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(next_label)

	if not quote_text.is_empty():
		var quote := _label("“%s”" % quote_text, 16, Color(0.66, 0.72, 0.86))
		quote.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(quote)

	continue_button = Button.new()
	continue_button.text = "Continue…"
	continue_button.custom_minimum_size = Vector2(300, 54)
	continue_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	continue_button.disabled = true
	continue_button.add_theme_font_size_override("font_size", 23)
	continue_button.add_theme_color_override("font_color", Color(0.10, 0.10, 0.14))
	continue_button.add_theme_color_override("font_hover_color", Color(0.05, 0.05, 0.10))
	continue_button.add_theme_color_override("font_pressed_color", Color(0.05, 0.05, 0.10))
	continue_button.add_theme_color_override("font_focus_color", Color("302832"))
	continue_button.add_theme_color_override("font_disabled_color", Color(0.55, 0.55, 0.58))
	for state_name in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.98, 0.78, 0.26)
		sb.border_color = Color(0.55, 0.38, 0.08)
		sb.set_border_width_all(2)
		sb.anti_aliasing = false
		sb.border_blend = false
		sb.set_border_width(SIDE_BOTTOM, 5)
		sb.set_content_margin_all(8)
		if state_name == "disabled":
			sb.bg_color = Color(0.42, 0.42, 0.46)
		elif state_name == "hover":
			sb.bg_color = Color(1.0, 0.88, 0.45)
		elif state_name == "pressed":
			sb.bg_color = Color(0.88, 0.66, 0.20)
		continue_button.add_theme_stylebox_override(state_name, sb)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = Color("fff1c5")
	focus.set_border_width_all(2)
	focus.anti_aliasing = false
	continue_button.add_theme_stylebox_override("focus", focus)
	continue_button.pressed.connect(_on_continue_pressed)
	vbox.add_child(continue_button)

	prompt_label = _label("Press  E  ·  Enter  ·  Space  ·  Z  —  or click Continue", 15, Color(0.62, 0.70, 0.88))
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(prompt_label)

	sparkles = CPUParticles2D.new()
	sparkles.amount = 42 if is_first_win else 16
	sparkles.lifetime = 1.0
	sparkles.one_shot = true
	sparkles.explosiveness = 0.9
	sparkles.fixed_fps = 18
	sparkles.fract_delta = false
	sparkles.direction = Vector2(0, -1)
	sparkles.spread = 180.0
	sparkles.gravity = Vector2(0, 90)
	sparkles.initial_velocity_min = 60.0
	sparkles.initial_velocity_max = 190.0
	sparkles.scale_amount_min = 3.0
	sparkles.scale_amount_max = 5.0
	sparkles.color = Color(1.0, 0.88, 0.42, 0.95)
	sparkles.emitting = false
	sparkles.z_index = 10
	badge_view.add_child(sparkles)
	call_deferred("_layout")
	call_deferred("_place_sparkles")

	_animate_reveal()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and panel != null:
		_layout()


func _layout() -> void:
	var vp := get_viewport_rect().size
	if vp.x < 10.0 or vp.y < 10.0:
		vp = Vector2(1280, 720)
	var panel_size := Vector2(minf(730.0, vp.x - 24.0), minf(672.0, vp.y - 20.0))
	panel.position = (vp - panel_size) * 0.5
	panel.size = panel_size
	_place_sparkles()


func _ceremony_frame() -> StyleBoxTexture:
	# A nine-slice frame keeps the stair-step corners the same size as the panel resizes.
	var frame := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	frame.fill_rect(Rect2i(4, 12, 28, 20), Color("182429"))
	frame.fill_rect(Rect2i(0, 8, 28, 20), Color("342b34"))
	frame.fill_rect(Rect2i(4, 4, 20, 24), Color("342b34"))
	frame.fill_rect(Rect2i(8, 0, 12, 28), Color("342b34"))
	frame.fill_rect(Rect2i(4, 8, 20, 16), Color("ddb469"))
	frame.fill_rect(Rect2i(8, 4, 12, 20), Color("ddb469"))
	frame.fill_rect(Rect2i(8, 8, 12, 12), Color("547363"))
	frame.fill_rect(Rect2i(12, 12, 4, 4), Color("223a38"))
	var style := StyleBoxTexture.new()
	style.texture = ImageTexture.create_from_image(frame)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(side, 12 if side in [SIDE_LEFT, SIDE_TOP] else 16)
		style.set_content_margin(side, 22)
	return style


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _place_sparkles() -> void:
	if badge_view != null and is_instance_valid(badge_view):
		sparkles.global_position = badge_view.global_position + badge_view.size * 0.5


func _animate_reveal() -> void:
	var tw := create_tween().set_parallel(true)
	tw.tween_property(dim_rect, "color", Color("172929", 0.80 if is_first_win else 0.66), 0.45)
	tw.tween_property(panel, "modulate:a", 1.0, 0.40)
	tw.tween_property(badge_view, "reveal", 1.0, 0.85 if is_first_win else 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var fx := create_tween()
	fx.tween_interval(0.55 if is_first_win else 0.35)
	fx.tween_callback(_burst)
	var gate := create_tween()
	gate.tween_interval(reveal_seconds)
	gate.tween_callback(_enable_confirm)


func _burst() -> void:
	if is_dismissed:
		return
	_place_sparkles()
	sparkles.restart()
	if is_first_win:
		GameAudio.play_effect("badge")
		badge_view.shine = -1.0


func _enable_confirm() -> void:
	if is_dismissed:
		return
	can_confirm = true
	continue_button.disabled = false
	continue_button.text = "Continue  ▶"
	continue_button.grab_focus()
	var pulse := create_tween().set_loops()
	pulse.tween_property(prompt_label, "modulate:a", 0.45, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse.tween_property(prompt_label, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func try_confirm() -> bool:
	if is_dismissed or not can_confirm:
		return false
	is_dismissed = true
	can_confirm = false
	GameAudio.play_effect("confirm")
	continue_button.disabled = true
	continue_button.text = "Continue…"
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.28)
	tw.tween_callback(_finish)
	return true


func _finish() -> void:
	dismissed.emit()
	queue_free()


func _on_continue_pressed() -> void:
	try_confirm()


func _input(event: InputEvent) -> void:
	if is_dismissed:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			get_viewport().set_input_as_handled()
			try_confirm()
		return
	if event is InputEventKey:
		var ev := event as InputEventKey
		if not ev.pressed or ev.echo:
			return
		var code := ev.keycode
		if code == KEY_NONE:
			code = ev.physical_keycode
		if code in [KEY_E, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_Z]:
			get_viewport().set_input_as_handled()
			try_confirm()

extends CanvasLayer
## Short dusk-to-sunrise healing overlay shown when resting (home or camp).
##
## The parent instantiates this, adds it as a child, then awaits play():
##   var sequence := preload("res://overworld/rest_sequence.gd").new()
##   add_child(sequence)
##   await sequence.play()
##   sequence.queue_free()
##   GameState.heal_party()  # the caller owns the actual state change
##   GameState.autosave()
##
## This node only reads GameState.party (it snapshots species, level,
## shiny and hp_frac at play() time) and draws the party's own front
## sprites. It never writes game state.

signal finished

const TOTAL_SECONDS := 2.5
const INK := Color("1b2a3a")
const CREAM := Color("fff6df")
const GOLD := Color("ffd98a")
const CARD_BG := Color("223a38")
const CARD_BORDER := Color("ddb469")

var _playing := false
var _sky: SkyBackdrop
var _header: Label
var _subheader: Label
var _cards_box: HBoxContainer
var _message_panel: PanelContainer
var _message_label: Label
var _fade_rect: ColorRect
var _bars: Array[HpBar] = []
var _pct_labels: Array[Label] = []
var _sprites: Array[TextureRect] = []
var _halos: Array[Panel] = []
var _time := 0.0


class SkyBackdrop:
	extends Control
	var t := 0.0:
		set(value):
			t = clampf(value, 0.0, 1.0)
			queue_redraw()
	var time := 0.0:
		set(value):
			time = value
			queue_redraw()

	func _draw() -> void:
		var w := size.x
		var horizon := 548.0
		# Dusk -> twilight -> sunrise sky, drawn as crisp horizontal bands.
		var top_dusk := Color("34314f")
		var bot_dusk := Color("cf7d57")
		var top_mid := Color("514366")
		var bot_mid := Color("f29a6a")
		var top_dawn := Color("52899b")
		var bot_dawn := Color("ffc98a")
		var top: Color
		var bot: Color
		if t < 0.5:
			var k := t * 2.0
			top = top_dusk.lerp(top_mid, k)
			bot = bot_dusk.lerp(bot_mid, k)
		else:
			var k2 := (t - 0.5) * 2.0
			top = top_mid.lerp(top_dawn, k2)
			bot = bot_mid.lerp(bot_dawn, k2)
		var bands := 8
		for i in bands:
			var f := float(i) / float(bands - 1)
			var y0 := horizon * float(i) / float(bands)
			draw_rect(Rect2(0, y0, w, ceilf(horizon / float(bands))), top.lerp(bot, f))
		var sky_light := Color("e5ae82").lerp(Color("f7d6a0"), t)
		for i in range(7):
			var x := float((i * 229 + 70) % 1280)
			var y := 164.0 + float((i * 47) % 276)
			var cloud := Color(sky_light, 0.15 + 0.14 * t)
			draw_rect(Rect2(x, y, 88, 8), cloud)
			draw_rect(Rect2(x + 16, y - 8, 48, 8), cloud)
			draw_rect(Rect2(x + 32, y + 8, 76, 4), cloud)
		var star_alpha := clampf(1.0 - t * 1.4, 0.0, 1.0)
		for i in range(56):
			var pos := Vector2((i * 197 + 53) % 1280, (i * 137 + 31) % 398).snapped(Vector2(4, 4))
			var twinkle := sin(time * 2.0 + float(i) * 1.7)
			var star := Color("fff3c4", star_alpha * (0.55 + 0.4 * twinkle))
			_spark(pos, star, i % 7 == 0 and twinkle > 0.0)

		var moon_pos := Vector2(188, lerpf(120.0, 300.0, t)).snapped(Vector2(4, 4))
		var moon_alpha := clampf(1.0 - t * 1.6, 0.0, 1.0)
		_orb(moon_pos, 6, Color("f5e8b7", moon_alpha))
		draw_rect(Rect2(moon_pos + Vector2(-12, 8), Vector2(8, 4)), Color("b3a88c", moon_alpha))
		draw_rect(Rect2(moon_pos + Vector2(4, -16), Vector2(8, 4)), Color("fff9da", moon_alpha))

		var sun_pos := Vector2(w * 0.85, lerpf(horizon + 54.0, 438.0, t)).snapped(Vector2(4, 4))
		_orb(sun_pos, 17, Color("ffe2a1", 0.25 * t))
		_orb(sun_pos, 12, Color("f2ae64").lerp(Color("fff3bd"), t))
		draw_rect(Rect2(sun_pos + Vector2(-40, 8), Vector2(80, 4)), sky_light)
		draw_rect(Rect2(sun_pos + Vector2(-32, 20), Vector2(64, 4)), sky_light)
		_hills(w, Color("494263").lerp(Color("4c7471"), t), 0.0, 492.0, 26.0)
		_hills(w, Color("333e55").lerp(Color("385958"), t), 0.35, 528.0, 20.0)

		var ground := Color("263941").lerp(Color("2e5147"), t)
		draw_rect(Rect2(0, horizon, w, size.y - horizon), ground)
		draw_rect(Rect2(0, horizon + 38, w, size.y - horizon), ground.darkened(0.12))
		draw_rect(Rect2(0, horizon + 106, w, size.y - horizon), ground.darkened(0.23))
		for i in range(112):
			var x := float((i * 173 + 41) % 1280)
			var y := horizon + float((i * 83 + 11) % 170)
			var patch := Vector2(x, y).snapped(Vector2(4, 4))
			draw_rect(Rect2(patch, Vector2(4 + (i % 4) * 4, 4)), ground.lightened(0.08) if i % 3 == 0 else ground.darkened(0.26))

		var pine := Color("202c3b").lerp(Color("223f38"), t)
		_pine(Vector2(64, horizon + 34), 148, pine)
		_pine(Vector2(124, horizon + 46), 100, pine.lightened(0.06))
		_pine(Vector2(w - 66, horizon + 42), 136, pine)
		_pine(Vector2(w - 130, horizon + 26), 92, pine.lightened(0.06))
		for i in range(44):
			var speed := 26.0 + float(i % 4) * 9.0
			var my := horizon + 130.0 - fmod(time * speed + float(i) * 61.0, 330.0)
			var mx := float((i * 173 + 41) % 1280) + sin(time * 1.3 + float(i) * 2.1) * 14.0
			var a := (0.35 + 0.35 * sin(time * 3.0 + float(i) * 1.3)) * (0.35 + 0.65 * t)
			_spark(Vector2(mx, my).snapped(Vector2(4, 4)), Color("ffe29a", a), i % 6 == 0)

	func _spark(at: Vector2, color: Color, cross: bool) -> void:
		draw_rect(Rect2(at, Vector2(4, 4)), color)
		if cross:
			draw_rect(Rect2(at + Vector2(-4, 0), Vector2(4, 4)), color)
			draw_rect(Rect2(at + Vector2(4, 0), Vector2(4, 4)), color)
			draw_rect(Rect2(at + Vector2(0, -4), Vector2(4, 4)), color)
			draw_rect(Rect2(at + Vector2(0, 4), Vector2(4, 4)), color)

	func _orb(center: Vector2, radius: int, color: Color) -> void:
		for row in range(-radius, radius + 1):
			var half_width := floorf(sqrt(float(radius * radius - row * row))) * 4.0
			draw_rect(Rect2(center + Vector2(-half_width, row * 4), Vector2(half_width * 2 + 4, 4)), color)

	func _hills(w: float, color: Color, phase: float, base_y: float, amp: float) -> void:
		for x in range(0, ceili(w), 12):
			var y := base_y + sin(x * 0.008 + phase * 6.0) * amp + sin(x * 0.021 + phase * 3.0) * amp * 0.4
			var stepped := snappedf(y, 8.0)
			draw_rect(Rect2(x, stepped, 12, size.y - stepped), color)

	func _pine(base: Vector2, height: int, color: Color) -> void:
		draw_rect(Rect2(base + Vector2(-6, -36), Vector2(12, 36)), color.darkened(0.12))
		for row in range(0, height - 16, 4):
			var spread := (0.7 + float(row) / float(height)) * float(row % 40 + 8)
			var half_width := snappedf(spread, 4.0)
			var edge := base + Vector2(-half_width, 16 - height + row)
			draw_rect(Rect2(edge, Vector2(half_width * 2 + 4, 4)), color)
			if row % 40 < 20:
				draw_rect(Rect2(edge, Vector2(half_width + 4, 4)), color.lightened(0.08))


class HpBar:
	extends Control
	var frac := 0.0:
		set(value):
			frac = clampf(value, 0.0, 1.0)
			queue_redraw()

	func _ready() -> void:
		custom_minimum_size = Vector2(0, 14)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("ddb469"))
		draw_rect(Rect2(Vector2.ZERO, size).grow(-2), Color("18242b"))
		var filled := roundf((size.x - 8.0) * frac)
		if filled <= 0.0:
			return
		var tint := _color_for(frac)
		draw_rect(Rect2(4, 4, filled, size.y - 8), tint)
		draw_rect(Rect2(4, 4, filled, 2), tint.lightened(0.28))
		for x in range(20, 4 + int(filled), 16):
			draw_rect(Rect2(x, 4, 2, size.y - 8), tint.darkened(0.24))

	func _color_for(value: float) -> Color:
		if value < 0.25:
			return Color("e05252")
		if value < 0.5:
			return Color("f2a33c")
		if value < 1.0:
			return Color("a8c93f")
		return Color("58cc6b")


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_sky = SkyBackdrop.new()
	_sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_sky)

	_header = _make_label("Resting at dusk…", 36, CREAM)
	_header.position = Vector2(0, 52)
	_header.size = Vector2(1280, 48)
	root.add_child(_header)

	_subheader = _make_label("A quiet moment to recover beneath the evening sky", 17, Color("ffe9b8"))
	_subheader.position = Vector2(0, 104)
	_subheader.size = Vector2(1280, 26)
	root.add_child(_subheader)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.offset_top = 70.0
	center.offset_bottom = -110.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)
	_cards_box = HBoxContainer.new()
	_cards_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards_box.add_theme_constant_override("separation", 16)
	_cards_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_cards_box)

	_message_panel = PanelContainer.new()
	_message_panel.position = Vector2(340, 596)
	_message_panel.size = Vector2(600, 58)
	_message_panel.add_theme_stylebox_override("panel", _panel_style(Color("fff6df"), 14))
	_message_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message_panel.modulate.a = 0.0
	root.add_child(_message_panel)
	_message_label = _make_label("Your party settles in for a quiet rest…", 20, INK)
	_message_panel.add_child(_message_label)

	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0, 0, 0, 1)
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_fade_rect)


## Plays the ~2.5s sequence and returns when it is done. Safe to call
## again after finishing; calls while playing simply wait for the end.
func play() -> void:
	if _playing:
		await finished
		return
	_playing = true
	_time = 0.0
	_build_party()
	_sky.t = 0.0
	visible = true
	_fade_rect.color.a = 1.0
	_message_panel.modulate.a = 0.0
	_header.text = "Resting at dusk…"
	_subheader.text = "A quiet moment to recover beneath the evening sky"
	_message_label.text = "Your party settles in for a quiet rest…"
	# The caller supplies the sound; fire the heal cue exactly once.
	if has_node("/root/GameAudio") and GameAudio.has_method("play_effect"):
		GameAudio.play_effect("heal")

	var tween := create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(_fade_rect, "color:a", 0.0, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.parallel().tween_property(_sky, "t", 1.0, 1.95).set_delay(0.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.parallel().tween_property(_message_panel, "modulate:a", 1.0, 0.4).set_delay(0.45)
	for i in _bars.size():
		var bar := _bars[i]
		tween.parallel().tween_property(bar, "frac", 1.0, 1.0).set_delay(0.3 + float(i) * 0.13).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_callback(_show_healed).set_delay(1.9)
	tween.parallel().tween_property(_fade_rect, "color:a", 1.0, 0.25).set_delay(TOTAL_SECONDS - 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await tween.finished
	_playing = false
	visible = false
	finished.emit()


func _process(delta: float) -> void:
	if not _playing:
		return
	_time += delta
	_sky.time = _time
	for i in _bars.size():
		var bar := _bars[i]
		var pct := _pct_labels[i]
		var text := "%d%%" % roundi(bar.frac * 100.0)
		if pct.text != text:
			pct.text = text
		# Fainted / hurt sprites look dim and lift as health returns.
		var lift := lerpf(0.45, 1.0, bar.frac)
		_sprites[i].modulate = Color(lift, lift, lift, 1.0)
		_sprites[i].position.y = snappedf(sin(_time * 2.2 + float(i) * 1.1) * 3.0, 2.0)
		_halos[i].modulate.a = 0.65 + 0.3 * sin(_time * 2.6 + float(i) * 0.9)


func _show_healed() -> void:
	_header.text = "Fully healed!"
	_subheader.text = "Morning light fills the clearing"
	_message_label.text = "Fully healed! Everyone is ready for a new day."


func _build_party() -> void:
	for child in _cards_box.get_children():
		_cards_box.remove_child(child)
		child.queue_free()
	_bars.clear()
	_pct_labels.clear()
	_sprites.clear()
	_halos.clear()
	var party: Array = []
	if has_node("/root/GameState"):
		var snapshot: Array = GameState.party
		party = snapshot.duplicate(true)
	var count := party.size()
	if count == 0:
		return
	var card_w := clampf((1120.0 - float(count - 1) * 16.0) / float(count), 150.0, 224.0)
	for i in count:
		var mon: Dictionary = party[i]
		var species := String(mon.get("species", ""))
		var level := int(mon.get("level", 5))
		var shiny := bool(mon.get("shiny", false))
		var start_frac := clampf(float(mon.get("hp_frac", 1.0)), 0.0, 1.0)

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(card_w, 252)
		card.add_theme_stylebox_override("panel", _panel_style(CARD_BG, 12))
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cards_box.add_child(card)

		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 7)
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(column)

		# Sprite stage: pulsing warm halo behind the party's own texture.
		var stage := Control.new()
		stage.custom_minimum_size = Vector2(card_w - 24.0, 118)
		stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(stage)
		var halo := Panel.new()
		var halo_style := StyleBoxFlat.new()
		halo_style.bg_color = Color("b08953")
		halo_style.border_color = Color("d9b875")
		halo_style.set_border_width_all(4)
		halo_style.set_border_width(SIDE_BOTTOM, 8)
		halo_style.anti_aliasing = false
		halo.add_theme_stylebox_override("panel", halo_style)
		halo.position = Vector2(stage.custom_minimum_size.x * 0.5 - 52.0, 7)
		halo.size = Vector2(104, 104)
		halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.add_child(halo)
		_halo_sprite(stage, species, shiny)
		_halos.append(halo)

		var name_label := _make_label(species, 19, CREAM)
		column.add_child(name_label)
		var meta := _make_label("Lv.%d%s" % [level, "   ★ SHINY" if shiny else ""], 14, GOLD if shiny else Color("cfe0ea"))
		column.add_child(meta)

		var bar := HpBar.new()
		bar.frac = start_frac
		column.add_child(bar)
		_bars.append(bar)

		var pct := _make_label("%d%%" % roundi(start_frac * 100.0), 14, CREAM)
		pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		column.add_child(pct)
		_pct_labels.append(pct)


func _halo_sprite(stage: Control, species: String, shiny: bool) -> void:
	var sprite := TextureRect.new()
	sprite.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var path := sprite_path(species, shiny)
	if ResourceLoader.exists(path):
		sprite.texture = _cropped(load(path) as Texture2D)
	stage.add_child(sprite)
	_sprites.append(sprite)


## Front sprites carry large transparent padding; crop to the artwork
## so each party member fills its card stage.
static func _cropped(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	var image := tex.get_image()
	if image == null or image.is_empty():
		return tex
	var used := image.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0 or used.size == image.get_size():
		return tex
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = used.grow(4.0).intersection(Rect2(0, 0, image.get_width(), image.get_height()))
	return atlas


func _make_label(value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	label.add_theme_constant_override("outline_size", 3 if color != INK else 0)
	return label


func _panel_style(color: Color, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = CARD_BORDER if color == CARD_BG else INK
	style.set_border_width_all(3)
	style.set_border_width(SIDE_BOTTOM, 6)
	style.anti_aliasing = false
	style.set_content_margin_all(padding)
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 3
	style.shadow_offset = Vector2(3, 5)
	return style


static func sprite_path(species: String, shiny: bool) -> String:
	var slug := species.to_lower().replace(" ", "-")
	if shiny:
		for suffix in ["Shiny", "-shiny"]:
			var path := "res://assets/sprites/front%s/%s.png" % [suffix, slug]
			if ResourceLoader.exists(path):
				return path
	return "res://assets/sprites/front/%s.png" % slug

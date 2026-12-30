extends Node
## Automatic music and pooled sound effects.
## Registered as the `GameAudio` autoload in project.godot.
## Music follows the current scene (field in the overworld/lab, battle
## music in battles). F7 toggles music only, F8 mutes everything.
## Settings persist in user://audio.cfg. Silent in headless runs.

signal settings_changed

const CONFIG_PATH := "user://audio.cfg"
const CONFIG_SECTION := "audio"
const FIELD_TRACK_PATH := "res://assets/audio/field.ogg"
const BATTLE_TRACK_PATH := "res://assets/audio/battle.ogg"
const EFFECTS_DIR := "res://assets/audio/"
const OVERWORLD_SCENE_PATH := "res://overworld/overworld.tscn"
const LAB_SCENE_PATH := "res://overworld/interior.tscn"
const BATTLE_SCENE_PATH := "res://battle/battle.tscn"
const FADE_SECONDS := 0.8
const SILENCE_DB := -40.0
const SFX_POOL_SIZE := 8
const MASTER_BUS_FALLBACK := 0

var music_enabled := true
var muted := false

var _headless := false
var _closing := false
var _master_bus := MASTER_BUS_FALLBACK
var _music_players: Array[AudioStreamPlayer] = []
var _active_music := 0
var _playing_track := ""  # Track on the active music player; "" when silent.
var _fade_tween: Tween
var _music_cache: Dictionary = {}  # path -> AudioStream (looping duplicate)
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cache: Dictionary = {}  # path -> AudioStream
var _sfx_next := 0
var _toast_layer: CanvasLayer
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_headless = DisplayServer.get_name() == "headless"
	_master_bus = AudioServer.get_bus_index("Master")
	if _master_bus < 0:
		_master_bus = MASTER_BUS_FALLBACK
	_load_settings()
	AudioServer.set_bus_mute(_master_bus, muted)
	if _headless:
		return
	# Give the mixer time to release Ogg playbacks on window close.
	get_tree().auto_accept_quit = false
	get_tree().root.close_requested.connect(_on_close_requested)
	for i in 2:
		var player := AudioStreamPlayer.new()
		player.volume_db = SILENCE_DB
		add_child(player)
		_music_players.append(player)
	for i in SFX_POOL_SIZE:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_sfx_players.append(player)
	_build_toast()
	get_tree().scene_changed.connect(_on_scene_changed)
	_update_music.call_deferred()


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match (event as InputEventKey).keycode:
		KEY_F7:
			_toggle_music()
			get_viewport().set_input_as_handled()
		KEY_F8:
			_toggle_muted()
			get_viewport().set_input_as_handled()


## Plays res://assets/audio/<cue>.wav (e.g. "blip_sign") on a pooled
## player, so short effects can overlap. Missing cues are skipped.
func play_effect(cue: String, pitch := 1.0, gain_db := 0.0) -> void:
	if _headless or cue.is_empty() or cue.contains("/") or cue.contains("\\") or cue.contains(":"):
		return
	var path := EFFECTS_DIR + cue + ".wav"
	var stream := _sfx_cache.get(path) as AudioStream
	if stream == null:
		if not ResourceLoader.exists(path):
			return
		stream = load(path) as AudioStream
		if stream == null:
			return
		_sfx_cache[path] = stream
	var player := _next_sfx_player()
	if player == null:
		return
	player.stream = stream
	player.pitch_scale = pitch
	player.volume_db = gain_db
	player.play()


const ELEMENT_CUES := {
	"Flying": "wind", "Rock": "ground", "Ghost": "dark",
	"Dragon": "growl", "Fighting": "slam",
	"Fairy": "fairy", "Electric": "electric", "Psychic": "psychic",
	"Grass": "grass", "Water": "water", "Fire": "fire", "Ice": "ice",
	"Poison": "poison", "Ground": "ground", "Steel": "steel",
	"Bug": "bug", "Dark": "dark",
}


func move_cue(event: Dictionary) -> String:
	match String(event.get("move", "")):
		"Scratch", "Slash", "Fury Swipes", "Peck", "Fury Cutter", "Metal Claw":
			return "claw"
		"Quick Attack", "Extreme Speed", "Agility", "U-turn":
			return "rush"
		"Growl", "Howl", "Roar", "Snarl", "Screech":
			return "growl"
		"Sand Attack", "Tail Whip", "Leer", "String Shot", "Taunt":
			return "debuff"
		"Protect", "Max Guard", "Defense Curl", "Harden", "Work Up", "Swords Dance":
			return "buff"
	var fallback := "buff" if event.get("category") == "Status" else "slam"
	return ELEMENT_CUES.get(event.get("moveType", ""), fallback)


func play_move(event: Dictionary) -> void:
	var move := String(event.get("move", ""))
	if move.begins_with("Max ") or move.begins_with("G-Max "):
		play_effect("move_max", 1.0, -6.0)
	# Vary timbre without touching the random stream used for wild encounters.
	var pitch := 0.94 + float(abs(move.hash()) % 15) / 100.0
	if event.get("side") == "p2":
		pitch *= 0.96
	var power := int(event.get("power", 0))
	play_effect("move_" + move_cue(event), pitch, -6.0 if power >= 75 else -8.0)


func _next_sfx_player() -> AudioStreamPlayer:
	if _sfx_players.is_empty():
		return null
	for offset in _sfx_players.size():
		var idx := (_sfx_next + offset) % _sfx_players.size()
		if not _sfx_players[idx].playing:
			_sfx_next = (idx + 1) % _sfx_players.size()
			return _sfx_players[idx]
	var player := _sfx_players[_sfx_next]
	_sfx_next = (_sfx_next + 1) % _sfx_players.size()
	return player


func _on_scene_changed() -> void:
	_update_music.call_deferred()


## Starts (or crossfades to) the track for the current scene, unless
## music is off or the track file is missing. The same track is never
## restarted.
func _update_music() -> void:
	if _closing or _headless or _music_players.is_empty():
		return
	var desired := _track_for_current_scene()
	if desired.is_empty() or not music_enabled:
		_fade_out_music()
		_playing_track = ""
		return
	if desired == _playing_track and _music_players[_active_music].playing:
		return
	var stream := _load_music_stream(desired)
	if stream == null:
		_fade_out_music()
		_playing_track = ""
		return
	_crossfade_to(stream)
	_playing_track = desired


func _track_for_current_scene() -> String:
	var scene := get_tree().current_scene
	if scene == null:
		return ""
	var path := scene.scene_file_path
	if path.is_empty():
		path = scene.name.to_lower()
	if path == BATTLE_SCENE_PATH or path == "battle":
		return BATTLE_TRACK_PATH
	if path == "res://overworld/start_menu.tscn" or path == OVERWORLD_SCENE_PATH or path == LAB_SCENE_PATH or path == "overworld" or path == "interior":
		return FIELD_TRACK_PATH
	return ""


func _load_music_stream(path: String) -> AudioStream:
	var cached := _music_cache.get(path) as AudioStream
	if cached != null:
		return cached
	if not ResourceLoader.exists(path):
		return null
	var loaded := load(path) as AudioStream
	if loaded == null:
		return null
	# Duplicate so forcing loop doesn't mutate a stream shared elsewhere.
	var stream := loaded.duplicate() as AudioStream
	if stream == null:
		stream = loaded
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_music_cache[path] = stream
	return stream


func _crossfade_to(stream: AudioStream) -> void:
	_kill_fade_tween()
	var incoming := _music_players[1 - _active_music]
	var outgoing := _music_players[_active_music]
	incoming.stream = stream
	incoming.volume_db = SILENCE_DB
	incoming.play()
	_active_music = 1 - _active_music
	_fade_tween = create_tween()
	_fade_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(incoming, "volume_db", 0.0, FADE_SECONDS)
	if outgoing.playing:
		_fade_tween.parallel().tween_property(outgoing, "volume_db", SILENCE_DB, FADE_SECONDS)
		_fade_tween.tween_callback(outgoing.stop)


func _fade_out_music() -> void:
	_kill_fade_tween()
	# Toggling during a scene crossfade can leave both players running.
	for player in _music_players:
		if not player.playing:
			continue
		if _fade_tween == null:
			_fade_tween = create_tween().set_parallel()
			_fade_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_fade_tween.tween_property(player, "volume_db", SILENCE_DB, FADE_SECONDS)
		_fade_tween.tween_callback(player.stop).set_delay(FADE_SECONDS)


func _kill_fade_tween() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null


func _on_close_requested() -> void:
	if _closing:
		return
	_closing = true
	get_tree().paused = true
	await stop_for_exit()
	get_tree().quit()


func stop_for_exit() -> void:
	_kill_fade_tween()
	for player: AudioStreamPlayer in _music_players + _sfx_players:
		player.stop()
	# The mixer releases queued streams asynchronously, even with Dummy audio.
	var deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _toggle_music() -> void:
	music_enabled = not music_enabled
	_save_settings()
	_update_music()
	_show_toast("Music: On (F7)" if music_enabled else "Music: Off (F7)")


func _toggle_muted() -> void:
	muted = not muted
	AudioServer.set_bus_mute(_master_bus, muted)
	_save_settings()
	_show_toast("Sound: Muted (F8)" if muted else "Sound: On (F8)")


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	music_enabled = bool(cfg.get_value(CONFIG_SECTION, "music_enabled", true))
	muted = bool(cfg.get_value(CONFIG_SECTION, "muted", false))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(CONFIG_SECTION, "music_enabled", music_enabled)
	cfg.set_value(CONFIG_SECTION, "muted", muted)
	cfg.save(CONFIG_PATH)
	settings_changed.emit()


func _build_toast() -> void:
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 128
	add_child(_toast_layer)
	_toast_panel = PanelContainer.new()
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.anchor_left = 1.0
	_toast_panel.anchor_right = 1.0
	_toast_panel.offset_left = -190.0
	_toast_panel.offset_right = -12.0
	_toast_panel.offset_top = 12.0
	_toast_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	_toast_panel.add_theme_stylebox_override("panel", style)
	_toast_label = Label.new()
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 14)
	_toast_panel.add_child(_toast_label)
	_toast_layer.add_child(_toast_panel)
	_toast_panel.modulate.a = 0.0
	_toast_panel.visible = false


func _show_toast(text: String) -> void:
	if _headless or _toast_panel == null:
		return
	_toast_label.text = text
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_panel.visible = true
	_toast_panel.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_toast_tween.tween_interval(1.4)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.4)
	_toast_tween.tween_callback(func() -> void: _toast_panel.visible = false)

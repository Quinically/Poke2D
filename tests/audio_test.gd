extends SceneTree
## Audio tests against the real GameAudio autoload and overworld scene:
## field music loops on the overworld, all named effects load/play, music
## switches to the battle track, and F7/F8 toggles persist to audio.cfg.
## Needs a real display (headless GameAudio stays silent). Run isolated:
##   TMP=$(mktemp -d)
##   POKE_QA_HOME=$TMP XDG_DATA_HOME=$TMP godot --audio-driver Dummy \
##     --disable-vsync --script res://tests/audio_test.gd
## The guard below aborts before any config/save write unless
## POKE_QA_HOME matches an absolute XDG_DATA_HOME with no audio.cfg yet,
## so a real user profile is never touched.

const OVERWORLD_SCENE := "res://overworld/overworld.tscn"
const FIELD_TRACK := "res://assets/audio/field.ogg"
const BATTLE_TRACK := "res://assets/audio/battle.ogg"
const EFFECTS := ["confirm", "hit", "throw", "shake", "success", "level", "power", "victory", "badge", "heal",
	"move_fire", "move_water", "move_grass", "move_electric", "move_ice", "move_psychic",
	"move_ground", "move_wind", "move_poison", "move_dark", "move_bug", "move_steel",
	"move_fairy", "move_claw", "move_slam", "move_rush", "move_growl", "move_buff",
	"move_debuff", "move_max"]
const CONFIG_PATH := "user://audio.cfg"

var _audio: Node
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not _guard_ok():
		quit(1)
		return
	_audio = root.get_node_or_null("GameAudio")
	if not _expect(_audio != null, "GameAudio autoload present"):
		_finish()
		return
	_expect(DisplayServer.get_name() != "headless", "real display (not headless)")
	_expect(not bool(_audio.get("_headless")), "GameAudio not in headless/silent mode")
	_expect(bool(_audio.get("music_enabled")) and not bool(_audio.get("muted")),
		"fresh profile starts music on, unmuted")
	_expect(not FileAccess.file_exists(CONFIG_PATH), "no audio.cfg before first toggle")

	change_scene_to_file(OVERWORLD_SCENE)
	await scene_changed
	await process_frame
	await process_frame
	var field_scene := current_scene
	if not _expect(field_scene != null and field_scene.scene_file_path == OVERWORLD_SCENE,
			"overworld scene loads"):
		_finish()
		return
	_expect(String(_audio.get("_playing_track")) == FIELD_TRACK, "field track playing on overworld")
	_expect_active_music(FIELD_TRACK, "field")

	_test_effects()

	# Field -> battle switch without booting the battle scene/server.
	var battle_stub := Node.new()
	battle_stub.name = "Battle"
	root.add_child(battle_stub)
	current_scene = battle_stub
	_audio.call("_update_music")
	_expect(String(_audio.get("_playing_track")) == BATTLE_TRACK, "battle track starts in battle")
	_expect_active_music(BATTLE_TRACK, "battle")
	current_scene = field_scene
	root.remove_child(battle_stub)
	battle_stub.free()
	_audio.call("_update_music")
	_expect(String(_audio.get("_playing_track")) == FIELD_TRACK, "field track resumes after battle stub")
	_expect_active_music(FIELD_TRACK, "field again")

	await _test_toggles()
	await _audio.call("stop_for_exit")
	_finish()


func _guard_ok() -> bool:
	var qa := OS.get_environment("POKE_QA_HOME")
	var xdg := OS.get_environment("XDG_DATA_HOME")
	if qa.is_empty() or xdg.is_empty() or not qa.is_absolute_path() \
			or not xdg.is_absolute_path() or qa.simplify_path() != xdg.simplify_path():
		printerr("AUDIO FAIL: set POKE_QA_HOME to the same fresh absolute path as XDG_DATA_HOME")
		return false
	if FileAccess.file_exists(CONFIG_PATH):
		printerr("AUDIO FAIL: audio.cfg already exists; use a fresh temporary XDG_DATA_HOME")
		return false
	return true


func _test_effects() -> void:
	for sample: Array in [["Tackle", "Normal", "slam"], ["Scratch", "Normal", "claw"],
			["Ember", "Fire", "fire"], ["Growl", "Normal", "growl"], ["Max Geyser", "Water", "water"]]:
		var event := {"move": sample[0], "moveType": sample[1]}
		_expect(_audio.call("move_cue", event) == sample[2], "sound for " + sample[0])
	for cue: String in EFFECTS:
		var path := "res://assets/audio/" + cue + ".wav"
		_expect(ResourceLoader.exists(path) and load(path) is AudioStream, "effect loads: " + cue)
		_audio.call("play_effect", cue)
		var cache: Dictionary = _audio.get("_sfx_cache")
		var stream := cache.get(path) as AudioStream
		_expect(stream != null, "effect cached by play_effect: " + cue)
		var played := false
		for player: AudioStreamPlayer in _audio.get("_sfx_players"):
			if player.stream == stream and player.playing:
				played = true
		_expect(played, "effect playing on pooled player: " + cue)


func _test_toggles() -> void:
	_send_key(KEY_F7)
	_expect(not bool(_audio.get("music_enabled")), "F7 turns music off")
	_expect(String(_audio.get("_playing_track")) == "", "music track cleared when off")
	_expect_cfg(false, false, "after F7 off")
	await create_timer(1.0).timeout
	for player: AudioStreamPlayer in _audio.get("_music_players"):
		_expect(not player.playing, "F7 silences both sides of a crossfade")

	_send_key(KEY_F7)
	_expect(bool(_audio.get("music_enabled")), "F7 turns music back on")
	_expect(String(_audio.get("_playing_track")) == FIELD_TRACK, "F7 restarts field track")
	_expect_active_music(FIELD_TRACK, "after F7 on")
	_expect_cfg(true, false, "after F7 on")

	_send_key(KEY_F8)
	_expect(bool(_audio.get("muted")), "F8 mutes")
	_expect(AudioServer.is_bus_mute(int(_audio.get("_master_bus"))), "F8 mutes master bus")
	_expect_cfg(true, true, "after F8 mute")

	# Persistence: scramble memory, reload from audio.cfg alone.
	_audio.set("music_enabled", false)
	_audio.set("muted", false)
	_audio.call("_load_settings")
	_expect(bool(_audio.get("music_enabled")) and bool(_audio.get("muted")),
		"settings reload from audio.cfg")

	_send_key(KEY_F8)
	_expect(not bool(_audio.get("muted")), "F8 unmutes")
	_expect(not AudioServer.is_bus_mute(int(_audio.get("_master_bus"))), "master bus unmuted")
	_expect_cfg(true, false, "after F8 unmute")


func _send_key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	_audio.call("_unhandled_key_input", event)


func _expect_cfg(music: bool, muted: bool, label: String) -> void:
	var cfg := ConfigFile.new()
	if not _expect(cfg.load(CONFIG_PATH) == OK, "audio.cfg readable " + label):
		return
	_expect(bool(cfg.get_value("audio", "music_enabled", not music)) == music
		and bool(cfg.get_value("audio", "muted", not muted)) == muted,
		"audio.cfg persists music=%s muted=%s %s" % [music, muted, label])


func _expect_active_music(track: String, label: String) -> void:
	var players: Array = _audio.get("_music_players")
	var idx := int(_audio.get("_active_music"))
	if not _expect(players.size() == 2 and idx >= 0 and idx < players.size(),
			"two music players (%s)" % label):
		return
	var player := players[idx] as AudioStreamPlayer
	_expect(player.playing, "active music player playing (%s)" % label)
	_expect(player.stream is AudioStreamOggVorbis
		and (player.stream as AudioStreamOggVorbis).loop,
		"active music stream loops (%s)" % label)
	_expect(player.stream.resource_path == track or String(_audio.get("_playing_track")) == track,
		"active music stream is %s (%s)" % [track, label])


func _expect(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		printerr("AUDIO FAIL: ", message)
	return condition


func _finish() -> void:
	if _failures == 0:
		print("AUDIO PASS")
		quit(0)
	else:
		printerr("AUDIO FAIL: %d failure(s)" % _failures)
		quit(1)

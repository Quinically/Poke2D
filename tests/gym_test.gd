extends SceneTree
## Exercises the lab through keyboard input in a disposable save directory.

const LAB_SCENE := "res://overworld/interior.tscn"
const BATTLE_SCENE := "res://battle/battle.tscn"

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var qa_home := OS.get_environment("POKE_QA_HOME")
	if not _check(not qa_home.is_empty() and qa_home == OS.get_environment("XDG_DATA_HOME")
			and not FileAccess.file_exists("user://save.json")
			and not FileAccess.file_exists("user://save.json.bak"), "Use a clean, isolated save directory"):
		return
	var state := root.get_node("GameState")
	state.add_starter("Sobble")
	state.add_starter("Scorbunny")
	state.quest_stage = 2
	state.defeated_trainers = ["lia_route1"]
	change_scene_to_file(LAB_SCENE)
	await scene_changed
	var lab := current_scene
	await _walk(KEY_RIGHT, Vector2i(9, 9))
	await _walk(KEY_UP, Vector2i(9, 5))
	if _failed:
		return

	await _tap(KEY_E)
	_check(lab.dialogue_label.text.contains("catching assignment") and not lab.dialogue_actions.visible,
		"Lia's defeat alone leaves the challenge locked")
	await _tap(KEY_E)
	state.quest_stage = 3
	state.defeated_trainers.clear()
	await _tap(KEY_E)
	_check(lab.dialogue_label.text.contains("Picnicker Lia") and not lab.dialogue_actions.visible,
		"The catching assignment alone leaves the challenge locked")
	_check(not state.dynamax_unlocked and state.pending_trainer.is_empty(), "No band or battle while locked")
	await _tap(KEY_E)

	state.defeated_trainers.append("lia_route1")
	await _tap(KEY_E)
	_check(lab.dialogue_label.text.contains("Dynamax Band") and state.dynamax_unlocked, "Fern gifts the band")
	_check(FileAccess.file_exists("user://save.json"), "Fern autosaves the gift")
	state.dynamax_unlocked = false
	_check(state.load_game() and state.dynamax_unlocked, "The band survives a save reload")
	await _tap(KEY_E)
	_check(lab.dialogue_label.text.contains("three turns"), "Fern explains how Dynamax works")
	await _tap(KEY_E)
	_check(lab.dialogue_actions.visible and lab.dialogue_label.text.contains("Grove Badge"), "Fern offers the first challenge")
	await _tap(KEY_RIGHT)
	await _tap(KEY_E)
	_check(not lab.dialogue_open and state.pending_trainer.is_empty(), "The keyboard can decline the challenge")
	await _walk(KEY_LEFT, Vector2i(3, 5))
	await _walk(KEY_UP, Vector2i(3, 3))
	await _tap(KEY_E)
	var deposit := _visible_button("Deposit")
	if not _check(lab.terminal_open and deposit != null, "The visible lab terminal opens the PC"):
		return
	state.return_tile = Vector2i(3, 3)
	deposit.pressed.emit()
	await _tap(KEY_ESCAPE)
	_check(not lab.terminal_open and state.party.size() == 1 and state.storage.size() == 1,
		"The PC moves a party member into storage and closes")
	state.storage.clear()
	_check(state.load_game() and state.storage.size() == 1 and state.storage[0].species == "Sobble"
		and state.return_tile == Vector2i(8, 8), "PC changes persist and load at the outdoor lab doorstep")
	await _walk(KEY_RIGHT, Vector2i(9, 3))
	await _tap(KEY_DOWN)

	await _tap(KEY_E)
	_check(lab.dialogue_actions.visible and lab.dialogue_label.text.contains("₽900"),
		"Fern offers the first challenge again")
	for button: Button in lab.dialogue_actions.get_children():
		_check(root.get_visible_rect().encloses(button.get_global_rect()), "Button is within the viewport: " + button.text)
	if _failed:
		return

	_key(KEY_E, true)
	_key(KEY_E, false)
	var pending: Dictionary = state.pending_trainer
	if not _check(pending.get("id") == "aurea_gym" and pending.get("name") == "Leader Fern" and pending.get("gym") == true,
			"Accepting the challenge queues a gym trainer"):
		return
	_check(pending.get("reward") == 900, "The first challenge has the correct prize")
	var team: Array = pending.get("team", [])
	if not _check(team.size() == 2, "Fern fields two Pokémon"):
		return
	for member: Dictionary in team:
		var sprite_path := "res://assets/sprites/front/%s.png" % String(member.species).to_lower()
		_check(member.level >= 8 and member.level <= 10 and not member.moves.is_empty() and ResourceLoader.exists(sprite_path),
			"Fern's %s has an early-game level, moves and a cached sprite" % member.species)
	_check(state.return_tile == Vector2i(8, 8), "Return from the battle to the lab doorstep")
	await scene_changed
	_check(current_scene.scene_file_path == BATTLE_SCENE, "The battle scene opens")
	if not _failed:
		print("GYM PASS")
		quit()


func _visible_button(caption: String) -> Button:
	for button: Button in current_scene.find_children("*", "Button", true, false):
		if button.text == caption and button.is_visible_in_tree() and not button.disabled:
			return button
	return null


func _check(ok: bool, message: String) -> bool:
	if not ok:
		_failed = true
		push_error("GYM FAIL: " + message)
		quit(1)
	return ok


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(code: Key) -> void:
	_key(code, true)
	await physics_frame
	await physics_frame
	_key(code, false)
	await physics_frame
	await physics_frame


func _walk(code: Key, target: Vector2i) -> void:
	_key(code, true)
	for frame: int in 300:
		await physics_frame
		var feet: Vector2 = current_scene._tile_to_feet(target)
		if current_scene.player_pos.distance_to(feet) < 2.0:
			break
	_key(code, false)
	await physics_frame
	_check(current_scene.player_tile == target, "Walk to tile %s" % target)

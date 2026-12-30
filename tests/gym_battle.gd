extends SceneTree
## Plays Fern's first challenge and rematch against the battle sidecar.

const LAB_DOORSTEP := Vector2i(8, 8)
const STARTING_MONEY := 2000

var state: Node


func _initialize() -> void:
	call_deferred("_run")


func _process(_delta: float) -> bool:
	if current_scene and current_scene.name == "Battle":
		OS.delay_msec(5)
	return false


func _run() -> void:
	var qa_home := OS.get_environment("POKE_QA_HOME")
	if not _check(not qa_home.is_empty() and qa_home == OS.get_environment("XDG_DATA_HOME")
			and not FileAccess.file_exists("user://save.json")
			and not FileAccess.file_exists("user://save.json.bak"), "Use a clean, isolated save directory"):
		return
	state = root.get_node("GameState")
	for level: int in [10, 9]:
		state.add_caught({"species": "Scorbunny", "level": level, "ability": "Blaze", "moves": ["Ember"]}, 1.0)
	state.quest_stage = 3
	state.defeated_trainers.append("lia_route1")
	state.money = STARTING_MONEY
	change_scene_to_file("res://overworld/interior.tscn")
	await scene_changed
	if not await _approach_fern():
		return
	await _tap(KEY_E)
	if not _check(state.dynamax_unlocked and current_scene.dialogue_label.text.contains("Dynamax Band"),
			"Fern gives the Dynamax Band after Lia and the catching assignment"):
		return
	await _tap(KEY_E)
	await _tap(KEY_E)
	if not _check(current_scene.dialogue_actions.visible and current_scene.dialogue_label.text.contains("₽900"),
			"Fern offers the first challenge"):
		return
	await _tap(KEY_E)
	if not await _win_with_dynamax(true, KEY_E):
		return
	if not _check(state.has_first_badge and state.money == STARTING_MONEY + 900
			and state.defeated_trainers.count("aurea_gym") == 1 and current_scene.player_tile == LAB_DOORSTEP,
			"First gym victory pays ₽900 and awards the Grove Badge at the lab doorstep"):
		return
	state.has_first_badge = false
	state.dynamax_unlocked = false
	state.money = 0
	if not _check(state.load_game() and state.has_first_badge and state.dynamax_unlocked
			and state.money == STARTING_MONEY + 900 and state.return_tile == LAB_DOORSTEP,
			"Reload restores the badge, band, reward and outdoor return point"):
		return

	await _tap(KEY_UP)
	await _tap(KEY_E)
	if not _check(current_scene and current_scene.name == "Interior", "Re-enter the gym from the doorstep"):
		return
	if not await _approach_fern():
		return
	await _tap(KEY_E)
	if not _check(current_scene.dialogue_actions.visible and current_scene.dialogue_label.text.contains("rematch")
			and current_scene.dialogue_label.text.contains("₽300"), "Fern recognizes the saved badge and offers a rematch"):
		return
	await _tap(KEY_E)
	if not await _win_with_dynamax(false, KEY_ENTER):
		return
	if not _check(state.has_first_badge and state.money == STARTING_MONEY + 1200
			and state.defeated_trainers.count("aurea_gym") == 1 and current_scene.player_tile == LAB_DOORSTEP,
			"Rematch pays ₽300 and preserves the single badge and trainer record"):
		return
	print("GYM BATTLE PASS")
	quit()


func _win_with_dynamax(expect_first: bool, dismiss_key: Key) -> bool:
	var toggled := false
	var used_max_flare := false
	var ceremony_checked := false
	var ceremony_dismiss_sent := false
	var ceremony_seen := false
	for frame: int in 1500:
		await create_timer(0.05).timeout
		var battle := current_scene
		if not battle:
			continue
		if battle.name == "Overworld":
			return _check(used_max_flare and ceremony_seen and ceremony_dismiss_sent,
					"Dynamax/Max Flare confirmed and the badge ceremony was dismissed before returning")
		if not _check(battle.name == "Battle" and not battle.interrupted, "Gym battle stays connected"):
			return false
		var ceremony = battle.get_node_or_null("BadgeCeremony")
		if ceremony != null:
			ceremony_seen = true
			if not ceremony_checked:
				ceremony_checked = true
				var expected_reward := "₽900" if expect_first else "₽300"
				var perks_ok: bool = ceremony.perks_label.text.contains("Trail south") if expect_first \
						else ceremony.perks_label.text.contains("already in the case")
				var next_ok: bool = ceremony.next_label.text.contains("Route 1") if expect_first \
						else ceremony.next_label.text.contains("Next:")
				if not _check(ceremony.visible and ceremony.gym_id == "aurea_gym"
						and ceremony.badge_name == "Grove Badge" and ceremony.badge_kind == "grove"
						and bool(ceremony.is_first_win) == expect_first
						and ceremony.reward_label.text.contains(expected_reward)
						and ceremony.continue_button != null
						and ceremony.title_label.text.contains("Grove Badge" if expect_first else "Rematch")
						and perks_ok and next_ok,
						"Badge ceremony shows trainer, money, perks and next destination"):
					return false
				# A deliberate confirm during the reveal must not dismiss it.
				if not ceremony.can_confirm:
					if not _check(not ceremony.try_confirm()
							and battle.get_node_or_null("BadgeCeremony") == ceremony,
							"Early confirm is ignored during the badge reveal"):
						return false
			if ceremony.can_confirm and not ceremony_dismiss_sent:
				ceremony_dismiss_sent = true
				if not _check(not ceremony.continue_button.disabled
						and ceremony.continue_button.text.contains("Continue"),
						"Continue prompt arms only after the reveal"):
					return false
				await _tap(dismiss_key)
				await create_timer(0.1).timeout
				if not _check(battle.get_node_or_null("BadgeCeremony") == null or bool(ceremony.is_dismissed),
						"Deliberate confirm dismisses the badge ceremony"):
					return false
			continue
		var log_text: String = battle.battle_log.get_parsed_text()
		used_max_flare = used_max_flare or (log_text.contains("Scorbunny Dynamaxed!") and log_text.contains("Max Flare"))
		if battle.party_panel.visible:
			for button: Button in battle.party_buttons:
				if button.visible and not button.disabled:
					button.pressed.emit()
					break
		elif not battle.fight_button.disabled:
			battle.fight_button.pressed.emit()
			if not toggled:
				if not _check(battle.dynamax_check.is_visible_in_tree(), "Dynamax is offered with the Band"):
					return false
				battle.dynamax_check.button_pressed = true
				toggled = true
			else:
				if not _check(not battle.dynamax_check.visible, "The Band can only be activated once per battle"):
					return false
			battle.move_buttons[0].pressed.emit()
	return _check(false, "The gym battle did not finish")


func _approach_fern() -> bool:
	if not await _walk(KEY_RIGHT, Vector2i(9, 9)):
		return false
	return await _walk(KEY_UP, Vector2i(9, 5))


func _walk(code: Key, target: Vector2i) -> bool:
	_key(code, true)
	for frame: int in 300:
		await physics_frame
		var feet: Vector2 = current_scene._tile_to_feet(target)
		if current_scene.player_pos.distance_to(feet) < 2.0:
			break
	_key(code, false)
	await physics_frame
	return _check(current_scene.player_tile == target, "Walk to tile %s" % target)


func _tap(code: Key) -> void:
	_key(code, true)
	await physics_frame
	await physics_frame
	_key(code, false)
	await physics_frame
	await physics_frame


func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _check(ok: bool, message: String) -> bool:
	if not ok:
		push_error("GYM BATTLE FAIL: " + message)
		quit(1)
	return ok

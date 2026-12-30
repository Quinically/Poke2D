extends SceneTree
## Second badge end-to-end: decline then accept Maris's offer at Tidewatch
## Summit, play the real sidecar battle to the Tide Badge ceremony, and
## confirm the win persists (money, trainer record, return tile) on reload.

var frontier: Script
const STAND_TILE := Vector2i(24, 85)  # terrace tile south of Leader Maris (24, 84)
const STARTING_MONEY := 2000

var state: Node
var expected_money := STARTING_MONEY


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
	frontier = load("res://overworld/frontier.gd")
	# Leveled team: starters a few levels over Maris's Lv.17-20 water team.
	state.add_caught({"species": "Grookey", "level": 25, "ability": "Overgrow",
			"moves": ["Razor Leaf", "Branch Poke", "Rock Tomb", "Growth"]}, 1.0)
	state.add_caught({"species": "Scorbunny", "level": 24, "ability": "Blaze",
			"moves": ["Ember", "Quick Attack", "Double Kick", "Agility"]}, 1.0)
	state.add_caught({"species": "Sobble", "level": 23, "ability": "Torrent",
			"moves": ["Water Gun", "Quick Attack", "Mud-Slap", "Growl"]}, 1.0)
	# Cleared gates: first badge plus every frontier mark before the summit.
	state.has_first_badge = true
	state.dynamax_unlocked = true
	state.quest_stage = 3
	state.defeated_trainers.append_array([frontier.GATE_SCOUT, frontier.RIDGE_RANGER, frontier.LAKE_KEEPER])
	state.money = STARTING_MONEY
	state.return_tile = STAND_TILE
	var reward: int = int(frontier.TRAINERS[frontier.SUMMIT_LEADER]["reward"])
	expected_money = STARTING_MONEY + reward
	if not _check(not frontier.blocks(Vector2i(24, 80)) and state.has_usable_party(),
			"Summit stairs are open and the preloaded party is usable"):
		return
	change_scene_to_file("res://overworld/overworld.tscn")
	await scene_changed
	await physics_frame
	await physics_frame
	if not _check(current_scene.name == "Overworld" and current_scene.player_tile == STAND_TILE,
			"Spawn on the summit terrace at the return tile"):
		return
	current_scene.facing_dir = Vector2i(0, -1)  # face Maris at (24, 84)

	# First approach: arrow over to "Not now" and decline; nothing is queued.
	current_scene._interact()
	var prompt := await _wait_for_offer()
	if prompt == null:
		return
	var buttons := prompt.find_children("*", "Button", true, false)
	if not _check(buttons.size() == 2 and buttons[0].text == "Battle" and buttons[1].text == "Not now"
			and prompt.visible and buttons[0].has_focus(), "Maris's offer shows Battle / Not now, focused on Battle"):
		return
	await _tap(KEY_RIGHT)
	if not _check(buttons[1].has_focus(), "Right arrow moves focus to Not now"):
		return
	await _tap(KEY_E)
	await create_timer(0.25).timeout
	if not _check(current_scene.name == "Overworld" and not current_scene.offer_open
			and state.pending_trainer.is_empty() and state.defeated_trainers.count(frontier.SUMMIT_LEADER) == 0,
			"Arrow decline leaves the terrace, queues no battle and records no defeat"):
		return

	# Second approach: arrow back to Battle and accept the offer.
	current_scene._interact()
	prompt = await _wait_for_offer()
	if prompt == null:
		return
	buttons = prompt.find_children("*", "Button", true, false)
	await _tap(KEY_RIGHT)
	if not _check(buttons[1].has_focus(), "Right arrow moves focus to Not now again"):
		return
	await _tap(KEY_LEFT)
	if not _check(buttons[0].has_focus(), "Left arrow moves focus back to Battle"):
		return
	await _tap(KEY_E)
	if not current_scene or current_scene.name != "Battle":
		await scene_changed
	var pending: Dictionary = state.pending_trainer
	if not _check(current_scene.name == "Battle" and pending.get("id") == frontier.SUMMIT_LEADER
			and pending.get("name") == "Leader Maris" and bool(pending.get("gym"))
			and int(pending.get("reward", 0)) == reward and (pending.get("team", []) as Array).size() == 3
			and state.return_tile == STAND_TILE,
			"Accepting Maris's offer queues the tide_gym battle from the terrace"):
		return
	if not await _win_battle(reward):
		return
	if not _check(current_scene.name == "Overworld" and current_scene.player_tile == STAND_TILE
			and state.money == expected_money
			and state.defeated_trainers.count(frontier.SUMMIT_LEADER) == 1,
			"Tide Badge win pays out, records Maris and returns to the terrace"):
		return

	# Persistence: wipe the in-memory win, then reload from the isolated save.
	state.money = 0
	state.defeated_trainers.erase(frontier.SUMMIT_LEADER)
	if not _check(state.load_game() and state.money == expected_money
			and state.defeated_trainers.count(frontier.SUMMIT_LEADER) == 1
			and state.return_tile == STAND_TILE and state.party.size() == 3,
			"Reload restores the Tide Badge record, payout and return point"):
		return
	print("SUMMIT PASS")
	quit()


func _wait_for_offer() -> Node:
	for frame: int in 200:
		await physics_frame
		if current_scene == null or current_scene.name != "Overworld":
			continue
		if current_scene.dialogue_open:
			await _tap(KEY_E)
			continue
		if current_scene.offer_open:
			for child: Node in current_scene.get_children():
				if child is CanvasLayer:
					for button: Button in child.find_children("*", "Button", true, false):
						if button.text == "Battle":
							return child
	_check(false, "Maris's battle offer opened after _interact()")
	return null


func _win_battle(reward: int) -> bool:
	var ceremony_checked := false
	var ceremony_dismiss_sent := false
	var ceremony_seen := false
	for frame: int in 1500:
		await create_timer(0.03).timeout
		var battle := current_scene
		if not battle:
			continue
		if battle.name == "Overworld":
			return _check(ceremony_seen and ceremony_dismiss_sent,
					"Tide Badge ceremony was confirmed before returning to the overworld")
		if not _check(battle.name == "Battle" and not battle.interrupted, "Summit battle stays connected"):
			return false
		var ceremony = battle.get_node_or_null("BadgeCeremony")
		if ceremony != null:
			ceremony_seen = true
			if not ceremony_checked:
				ceremony_checked = true
				if not _check(ceremony.visible and ceremony.gym_id == frontier.SUMMIT_LEADER
						and ceremony.badge_name == "Tide Badge" and ceremony.badge_kind == "tide"
						and bool(ceremony.is_first_win)
						and ceremony.reward_label.text.contains("₽%d" % reward)
						and ceremony.title_label.text.contains("Tide Badge")
						and ceremony.perks_label.text.contains("Tidewatch Lift")
						and ceremony.next_label.text.contains("Route 1")
						and ceremony.continue_button != null,
						"Tide ceremony shows Maris, the ₽%d prize, perks and next destination" % reward):
					return false
				if not ceremony.can_confirm:
					if not _check(not ceremony.try_confirm()
							and battle.get_node_or_null("BadgeCeremony") == ceremony,
							"Early confirm is ignored during the Tide reveal"):
						return false
			if ceremony.can_confirm and not ceremony_dismiss_sent:
				ceremony_dismiss_sent = true
				if not _check(not ceremony.continue_button.disabled
						and ceremony.continue_button.text.contains("Continue"),
						"Continue prompt arms only after the Tide reveal"):
					return false
				await _tap(KEY_E)
				await create_timer(0.1).timeout
				if not _check(battle.get_node_or_null("BadgeCeremony") == null or bool(ceremony.is_dismissed),
						"Deliberate confirm dismisses the Tide ceremony"):
					return false
			continue
		if battle.party_panel.visible:
			for button: Button in battle.party_buttons:
				if button.visible and not button.disabled:
					button.pressed.emit()
					break
		elif not battle.fight_button.disabled:
			battle.fight_button.pressed.emit()
			battle.move_buttons[0].pressed.emit()
	return _check(false, "The summit battle did not finish")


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
		push_error("SUMMIT FAIL: " + message)
		quit(1)
	return ok

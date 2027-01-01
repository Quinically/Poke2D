extends SceneTree
## Summit Cup end to end: real sidecar battles with rentals, trades, a loss and
## the prize, while the campaign party, bag, money and save stay untouched.

const STAND_TILE := Vector2i(28, 84)

var state: Node
var cup: Script


func _initialize() -> void:
	call_deferred("_run")


func _process(_delta: float) -> bool:
	if current_scene and current_scene.name == "Battle":
		OS.delay_msec(5)
	return false


func _run() -> void:
	var qa_home := OS.get_environment("POKE_QA_HOME")
	if not _check(not qa_home.is_empty() and qa_home == OS.get_environment("XDG_DATA_HOME")
			and not FileAccess.file_exists("user://save.json"), "Use a clean, isolated save directory"):
		return
	state = root.get_node("GameState")
	cup = load("res://overworld/summit_cup.gd")
	state.add_caught({"species": "Grookey", "level": 22, "ability": "Overgrow", "moves": ["Razor Leaf"]}, 0.5)
	state.quest_stage = 3
	state.has_first_badge = true
	state.dynamax_unlocked = true
	state.potions = 3
	state.money = 500
	state.return_tile = STAND_TILE
	state.save_game()
	var before := JSON.stringify(state.party)

	await _open_field()
	current_scene._interact()
	if not _check(current_scene.player_tile == STAND_TILE and current_scene.dialogue_open, "The cup board is reachable and readable"):
		return
	await _finish_dialogue()
	if not _check(not current_scene.offer_open, "The cup stays closed without the Tide Badge"):
		return
	state.defeated_trainers.append(state.TIDE_BADGE_TRAINER_ID)

	# Draft with the keyboard.
	current_scene._interact()
	await _finish_dialogue()
	var panel := _panel()
	if not _check(panel != null and state.cup["phase"] == "draft" and panel._cards.size() == 6, "The board opens a draft of six"):
		return
	await _tap(KEY_E)
	await _tap(KEY_RIGHT)
	await _tap(KEY_E)
	if not _check(panel._confirm_button.disabled, "Two picks are not enough"):
		return
	await _tap(KEY_DOWN)
	await _tap(KEY_E)
	if not _check(not panel._confirm_button.disabled and panel._confirm_button.has_focus(), "Three picks arm the entry button"):
		return
	await _tap(KEY_E)
	if not _check(state.cup["phase"] == "preview" and state.cup["team"].size() == 3, "The draft leads to the first rival"):
		return

	for round_index: int in cup.ROUNDS:
		if not await _fight(100, true):
			return
		if round_index < cup.ROUNDS - 1:
			if not _check(state.cup["phase"] == "swap" and int(state.cup["round"]) == round_index + 1, "A win offers a trade"):
				return
			panel = _panel()
			if round_index == 0:
				var wanted := -1
				for index: int in 3:
					if not panel._cards[3 + index].disabled:
						wanted = index
				if wanted >= 0:
					var species: String = state.cup["rivals"][0]["team"][wanted]
					panel._cards[1].pressed.emit()
					panel._cards[3 + wanted].pressed.emit()
					panel._confirm_button.pressed.emit()
					if not _check(state.cup["team"][1] == species, "The traded rental joins the team"):
						return
			else:
				await _tap(KEY_E)  # Keep team has focus
			if not _check(state.cup["phase"] == "preview", "The next rival is previewed"):
				return
	if not _check(state.cup["phase"] == "won" and cup.wins() == 1 and state.item_count("dawn_stone") == 1
			and state.money == 500 + cup.FIRST_PRIZE_MONEY, "The first cup pays the Dawn Stone and bonus once"):
		return
	if not _check(state.load_game() and cup.wins() == 1 and state.item_count("dawn_stone") == 1
			and JSON.stringify(state.party) == JSON.stringify(state.campaign_party()), "The prize is already saved"):
		return
	if not _check(_same_party(before), "Three cup battles leave the campaign team untouched"):
		return
	if not _check(state.potions == 3 and state.battles_completed == 0 and state.journal_species == ["Grookey"],
			"Rentals never reach the bag, battle count or Journal"):
		return

	# A loss ends the run. load_game cleared the run, so draft again.
	await _open_field()
	cup.start_run()
	cup.draft(["Beautifly", "Pelipper", "Linoone"])
	cup.open(current_scene)
	if not await _fight(1, false):
		return
	if not _check(state.cup["phase"] == "lost" and cup.wins() == 1 and _same_party(before)
			and current_scene.player_tile == STAND_TILE, "A loss ends the run beside the board without healing or hurting the team"):
		return
	await _tap(KEY_ESCAPE)
	await process_frame
	if not _check(state.cup.is_empty() and not current_scene.offer_open and current_scene.get_node_or_null("SummitCup") == null,
			"Escape closes the cup and returns control"):
		return

	# Saving during a rental battle must write the real team.
	state.begin_rentals([cup.rental("Garchomp")])
	state.save_game()
	if not _check(state.load_game() and _same_party(before), "A save during a cup battle keeps the campaign team"):
		return
	print("CUP PASS")
	quit()


func _fight(level: int, expect_win: bool) -> bool:
	_panel()._start_battle()
	# Fixed outcomes keep the check deterministic; the battles are real.
	for mon: Dictionary in state.party:
		mon["level"] = level
	await scene_changed
	for frame: int in 3000:
		await create_timer(0.03).timeout
		var battle := current_scene
		if battle == null:
			continue
		if battle.name == "Overworld":
			await process_frame
			return _check((state.cup["phase"] != "lost") == expect_win, "The cup battle ends as set up")
		if not _check(not battle.interrupted and battle.cup_mode and not battle.allow_dynamax, "Cup battles stay connected without Dynamax"):
			return false
		if battle.party_panel.visible:
			for button: Button in battle.party_buttons:
				if button.visible and not button.disabled:
					button.pressed.emit()
					break
		elif not battle.fight_button.disabled:
			if not _check(battle.bag_button.disabled or not battle.bag_button.visible, "The bag is closed in cup battles"):
				return false
			battle.fight_button.pressed.emit()
			for button: Button in battle.move_buttons:
				if button.visible and not button.disabled:
					button.pressed.emit()
					break
	return _check(false, "The cup battle did not finish")


func _same_party(before: String) -> bool:
	var saved: Array = JSON.parse_string(before)
	return (state.party.size() == saved.size() and state.party[0]["species"] == saved[0]["species"]
		and int(state.party[0]["level"]) == int(saved[0]["level"]) and int(state.party[0]["xp"]) == int(saved[0]["xp"])
		and is_equal_approx(float(state.party[0]["hp_frac"]), float(saved[0]["hp_frac"])))


func _open_field() -> void:
	change_scene_to_file("res://overworld/overworld.tscn")
	await scene_changed
	await physics_frame
	await physics_frame
	current_scene.facing_dir = Vector2i.UP


func _panel() -> Node:
	return current_scene.get_node_or_null("SummitCup")


func _finish_dialogue() -> void:
	while current_scene.dialogue_open:
		current_scene._advance_dialogue()
	await process_frame


func _tap(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await physics_frame
		await physics_frame


func _check(ok: bool, message: String) -> bool:
	if not ok:
		push_error("CUP FAIL: " + message)
		quit(1)
	return ok

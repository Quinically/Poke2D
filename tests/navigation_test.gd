extends SceneTree
## XDG_DATA_HOME=$(mktemp -d) godot --headless --script res://tests/navigation_test.gd

const SAVE_PATHS := ["user://save.json", "user://save.json.bak", "user://save.json.tmp"]

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not _expect(not OS.get_environment("XDG_DATA_HOME").is_empty(), "Use an isolated XDG_DATA_HOME"):
		quit(1)
		return
	for path: String in SAVE_PATHS:
		if not _expect(not FileAccess.file_exists(path), "Save directory must be empty"):
			quit(1)
			return
	await _test_field_menus()
	await _test_gym_menu()
	await _test_battle_menus()
	if _failures == 0:
		print("NAVIGATION PASS")
	quit(0 if _failures == 0 else 1)


func _test_field_menus() -> void:
	change_scene_to_file("res://overworld/overworld.tscn")
	await scene_changed
	var field := current_scene
	var state := root.get_node("GameState")
	field._open_starter_choice()
	await process_frame
	_expect(_focused("Scorbunny"), "Starter menu starts on Scorbunny")
	await _tap(KEY_RIGHT)
	_expect(_focused("Grookey"), "Right arrow moves across starter cards")
	await _tap(KEY_ESCAPE)
	_expect(not field.starter_open and state.party.is_empty(), "Escape backs out of starter selection")
	field._open_starter_choice()
	await process_frame
	await _tap(KEY_RIGHT)
	await _tap(KEY_SPACE)
	_expect(state.party.size() == 1 and state.party[0].species == "Grookey", "Space chooses only the focused starter")
	_expect(field.dialogue_open and field.dialogue_index == 0, "Starter confirmation leaves the first dialogue line open")
	field._advance_dialogue()
	field._advance_dialogue()

	await _tap(KEY_ESCAPE)
	_expect(field.pause_open and _focused("Resume"), "Escape opens pause with Resume focused")
	await _tap(KEY_DOWN)
	_expect(_focused("Party & PC"), "Down selects Party & PC")
	await _tap(KEY_ENTER)
	_expect(_focused("Grookey"), "Enter opens Party & PC on the lead Pokémon")
	await _tap(KEY_RIGHT)
	_expect(_focused("Learn moves"), "Right reaches the enabled move action while disabled actions are skipped")
	await _tap(KEY_Z)
	_expect(_focused("Cancel"), "Z opens the move list and focuses Cancel when no move is available")
	await _tap(KEY_ESCAPE)
	_expect(_focused("Learn moves"), "Escape returns from learning moves to its menu action")
	await _tap(KEY_ESCAPE)
	_expect(field.pause_open and _focused("Party & PC"), "Escape returns to the pause button that opened the PC")
	await _test_party_details(state)
	await _tap(KEY_DOWN)
	await _tap(KEY_DOWN)
	_expect(_focused("Field Journal"), "Down reaches the Field Journal in pause")
	await _tap(KEY_ENTER)
	_expect(not field.pause_panel.visible and _focused("Close"), "Enter opens the journal with a focused Close button")
	await _tap(KEY_ESCAPE)
	_expect(field.pause_panel.visible and _focused("Field Journal"), "Escape returns from the journal to its pause button")
	await _tap(KEY_DOWN)
	await _tap(KEY_DOWN)
	_expect(_focused("Font · Pixel"), "Arrow keys reach the font setting")
	var pixel: Font = field.pause_body.get_theme_font("font")
	await _tap(KEY_ENTER)
	var config := ConfigFile.new()
	_expect(_focused("Font · Classic") and field.pause_body.get_theme_font("font") != pixel
		and config.load("user://display.cfg") == OK and config.get_value("display", "font") == "Classic",
		"Switching fonts updates the current menu and saves the setting")
	await _tap(KEY_ENTER)
	_expect(_focused("Font · Pixel") and field.pause_panel.get_rect().end.y <= 720,
		"Font selection wraps and fits the viewport")
	await _tap(KEY_ESCAPE)
	_expect(not field.pause_open, "Escape closes pause once")

	state.money = 300
	var initial_potions: int = state.potions
	field._open_shop()
	await process_frame
	_expect(_focused("Potion"), "Shop focuses the first affordable item")
	var feet: Vector2 = field.player_pos
	await _tap(KEY_DOWN)
	_expect(_focused("Poké Ball"), "Down selects the next affordable item")
	await _tap(KEY_DOWN)
	_expect(_focused("Leave"), "Down skips unaffordable items")
	await _tap(KEY_UP)
	await _tap(KEY_UP)
	await _tap(KEY_E)
	_expect(field.shop_open and state.potions == initial_potions + 1 and state.money == 0,
		"E purchases one focused item and keeps the shop open")
	_expect(_focused("Leave"), "Focus moves to Leave when nothing is affordable")
	_expect(field.player_pos == feet, "Shop navigation does not move the player")
	_key(KEY_DOWN, true)
	await _tap(KEY_ESCAPE)
	await physics_frame
	_expect(not field.shop_open and not field.pause_open and field.player_pos == feet,
		"Escape closes only the shop and blocks an arrow held during the transition")
	_key(KEY_DOWN, false)


func _test_party_details(state: Node) -> void:
	state.party[0]["level"] = 12
	state.party[0]["moves"] = ["Scratch", "Growl", "Branch Poke", "Taunt"]
	await _tap(KEY_ENTER)
	await _tap(KEY_RIGHT)
	await _tap(KEY_ENTER)
	_expect(_focused("Razor Leaf"), "A teachable move gets the initial focus")
	await _tap(KEY_SPACE)
	_expect(_focused("Scratch"), "A full move set opens the replacement list")
	await _tap(KEY_ESCAPE)
	_expect(_focused("Razor Leaf"), "Escape backs out of replacement to the move list")
	await _tap(KEY_Z)
	await _tap(KEY_DOWN)
	_expect(_focused("Growl"), "Down reaches the second replacement slot")
	await _tap(KEY_E)
	_expect(state.party[0].moves[1] == "Razor Leaf" and _focused("Learn moves"), "E replaces the focused move slot")
	await _tap(KEY_ESCAPE)

	state.add_starter("Sobble")
	state.deposit(1)
	await _tap(KEY_ENTER)
	await _tap(KEY_RIGHT)
	_expect(_focused("Sobble"), "Right moves from the party roster to storage")
	await _tap(KEY_Z)
	_expect(_focused("Sobble"), "Selecting a stored Pokémon preserves its focus")
	await _tap(KEY_DOWN)
	if _focused("Swap"):
		await _tap(KEY_LEFT)
	_expect(_focused("Withdraw"), "Arrow keys reach Withdraw under storage")
	await _tap(KEY_ENTER)
	_expect(state.storage.is_empty() and state.party.size() == 2 and _focused("Sobble"),
		"Enter withdraws the stored Pokémon and focuses it in the party")
	await _tap(KEY_ESCAPE)


func _test_gym_menu() -> void:
	change_scene_to_file("res://overworld/interior.tscn")
	await scene_changed
	var gym := current_scene
	gym._offer_challenge()
	await process_frame
	_expect(_focused("Challenge"), "Gym prompt focuses Challenge")
	await _tap(KEY_RIGHT)
	_expect(_focused("Not now"), "Right focuses the decline option")
	await _tap(KEY_SPACE)
	_expect(not gym.dialogue_open, "Space declines the gym challenge")


func _test_battle_menus() -> void:
	var state := root.get_node("GameState")
	state.ball_counts = {"poke": 0, "great": 1, "ultra": 0, "master": 0}
	var fixture := load("res://tests/navigation_battle_fixture.gd") as GDScript
	if not _expect(fixture != null and fixture.can_instantiate(), "Battle fixture loads"):
		return
	var battle: Control = fixture.new()
	current_scene.add_child(battle)
	battle.wild_mode = true
	battle.allow_dynamax = true
	battle.run_button.show()
	battle.party_cache = [
		{"details": "Grookey, L5", "condition": "20/20", "active": true},
		{"details": "Yamper, L5", "condition": "0 fnt"},
		{"details": "Rookidee, L5", "condition": "20/20"},
	]
	var normal_request := {"active": [{"canDynamax": true, "moves": [
		{"move": "Scratch", "pp": 0}, {"move": "Growl", "pp": 10},
	]}]}
	battle.side_level = {"p1":5, "p2":8}
	normal_request["catchOdds"] = {"great":0.004}
	battle.pending_request = normal_request
	battle._try_show_menu()
	await process_frame
	_expect(_focused("FIGHT"), "Battle starts on FIGHT")
	await _tap(KEY_RIGHT)
	_expect(_focused("BAG"), "Right focuses BAG")
	await _tap(KEY_ENTER)
	_expect(_focused("Great Ball"), "Bag focuses the first stocked item")
	_expect(battle.bag_buttons[1].text == "Great Ball   ×1" and battle.bag_help.text.contains("Grove Badge"),
		"The ball row shows its stock and the bag still explains the badge penalty")
	await _tap(KEY_DOWN)
	_expect(_focused("Potion"), "Down skips empty ball rows and reaches the Potion bought at the Mart")
	_expect(not battle.bag_buttons[0].visible and not battle.bag_buttons[2].visible, "Empty ball slots are hidden")
	await _tap(KEY_DOWN)
	_expect(_focused("Back"), "Down skips out-of-stock medicines")
	await _tap(KEY_SPACE)
	_expect(_focused("BAG"), "Activating Back restores BAG focus")
	await _tap(KEY_LEFT)
	await _tap(KEY_Z)
	_expect(_focused("Growl"), "Moves focus skips a move without PP")
	await _tap(KEY_UP)
	_expect(_focused("Back"), "Up from the right move reaches Back")
	await _tap(KEY_LEFT)
	_expect(_focused("Dynamax"), "Left reaches the Dynamax toggle")
	await _tap(KEY_E)
	_expect(battle.dynamax_check.button_pressed, "E toggles Dynamax")
	await _tap(KEY_ESCAPE)
	_expect(_focused("FIGHT"), "Escape restores FIGHT focus")
	await _tap(KEY_DOWN)
	_expect(_focused("POKÉMON"), "Down focuses POKÉMON")
	await _tap(KEY_SPACE)
	_expect(_focused("Rookidee"), "Switching skips active and fainted Pokémon")
	await _tap(KEY_ESCAPE)
	_expect(_focused("POKÉMON"), "Escape restores POKÉMON focus")
	await _tap(KEY_RIGHT)
	_expect(_focused("RUN"), "Right reaches RUN in a wild battle")
	await _tap(KEY_ENTER)
	_expect(battle.choice == {"type": "run"}, "Enter runs from a wild battle")

	battle.wild_mode = false
	battle.party_cache[0]["condition"] = "8/20"
	battle.party_cache[0]["partyIndex"] = 2
	battle.pending_request = normal_request
	battle._try_show_menu()
	battle._show_bag()
	await process_frame
	_expect(_focused("Potion") and not battle.bag_buttons[1].visible, "Trainers permit medicine but no balls")
	await _tap(KEY_ENTER)
	_expect(_focused("Grookey"), "Medicine targets only injured members")
	await _tap(KEY_ENTER)
	_expect(battle.choice == {"type":"medicine", "item":"potion", "partyIndex":2}, "Use original party slot after switching")
	battle.wild_mode = true
	battle.party_cache[0]["condition"] = "0 fnt"
	battle.pending_request = {"forceSwitch": [true]}
	battle._try_show_menu()
	await process_frame
	_expect(_focused("Rookidee"), "A forced switch focuses the healthy reserve")
	await _tap(KEY_ESCAPE)
	_expect(battle.party_panel.visible and _focused("Rookidee"), "Escape cannot leave a forced switch")
	await _tap(KEY_Z)
	_expect(battle.choice == {"type": "switch", "index": 3}, "Z switches to the focused Pokémon")

	battle.pending_request = normal_request
	battle._try_show_menu()
	await _tap(KEY_F)
	_expect(_focused("Growl"), "F still opens Moves")
	await _tap(KEY_1)
	_expect(battle.move_area.visible, "Numeric shortcuts skip unavailable moves")
	await _tap(KEY_2)
	_expect(battle.choice == {"type": "move", "move": 2, "dynamax": true}, "The move shortcut submits the selected Dynamax move")

	battle.pending_request = normal_request
	battle._try_show_menu()
	await _tap(KEY_RIGHT)
	await _tap(KEY_SPACE)
	await _tap(KEY_E)
	_expect(battle.choice == {"type": "catch", "ball": "great"}, "E throws the focused Poké Ball")


func _focused(prefix: String) -> bool:
	var focused := root.gui_get_focus_owner()
	return focused is Button and focused.text.begins_with(prefix)


func _tap(code: Key) -> void:
	_key(code, true)
	await physics_frame
	await physics_frame
	_key(code, false)
	await physics_frame
	await process_frame


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _expect(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		printerr("NAVIGATION FAIL: ", message)
	return condition

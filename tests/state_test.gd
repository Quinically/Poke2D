extends SceneTree

const State := preload("res://state/game_state.gd")
const SAVE_PATH := "user://save.json"
const TEST_SAVE_PATHS := [SAVE_PATH, SAVE_PATH + ".bak", SAVE_PATH + ".tmp"]

var _failures := 0


func _initialize() -> void:
	for path: String in TEST_SAVE_PATHS:
		if FileAccess.file_exists(path):
			printerr("Run state tests with an empty XDG_DATA_HOME to isolate the save files.")
			quit(1)
			return
	_test_capture_overflow()
	_test_party_management()
	_test_potions_and_healing()
	_test_healing_checkpoint()
	_test_progression()
	_test_starter_moves()
	_test_load_legacy_save()
	_test_save_field_validation()
	_test_autosave()
	_test_backup_recovery()
	for path: String in TEST_SAVE_PATHS:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	print("State tests: %d failure(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_capture_overflow() -> void:
	var state := State.new()
	state.add_starter("Scorbunny")
	for i: int in range(6):
		state.add_caught({"species": "Rookidee", "moves": ["Peck"], "shiny": i == 5}, 0.5)
	_expect(state.party.size() == 6, "The active party holds at most six Pokémon")
	_expect(state.storage.size() == 1, "The seventh Pokémon goes to storage")
	_expect(state.storage.size() == 1 and state.storage[0].shiny, "A stored capture retains its shiny flag")
	_expect(state.total_caught == 6, "Stored captures count toward the total")
	state.free()


func _test_party_management() -> void:
	var state := State.new()
	state.add_starter("Scorbunny")
	state.add_starter("Grookey")
	state.add_starter("Sobble")
	state.party[1].hp_frac = 0.0
	_expect(state.has_usable_party(), "A healthy party member can enter battle")
	_expect(not state.set_lead(1), "A fainted Pokémon cannot be selected as lead")
	_expect(state.set_lead(2), "A healthy Pokémon can be selected as lead")
	_expect(state.party[0].species == "Sobble" and state.party[1].species == "Scorbunny", "Changing lead preserves the other members' order")
	_expect(not state.deposit(-1), "Negative party indices are invalid")
	_expect(state.deposit(2), "A fainted party member can be deposited")
	_expect(state.deposit(1), "A healthy party member can be deposited if another remains")
	_expect(not state.deposit(0), "The last healthy member cannot be deposited")
	_expect(not state.swap_storage(0, 0), "Storage cannot swap the last healthy member for a fainted one")
	_expect(state.swap_storage(0, 1), "Storage can swap the last healthy member for a healthy one")
	_expect(state.party[0].species == "Scorbunny", "Storage swap replaces the selected party slot")
	_expect(state.withdraw(0), "A storage member can be withdrawn into a free slot")
	_expect(state.party[1].species == "Grookey", "Withdrawing appends to the active party")
	for i: int in range(4):
		state.add_starter("Sobble")
	_expect(not state.withdraw(0), "A full party cannot withdraw a seventh member")
	state.free()


func _test_potions_and_healing() -> void:
	var state := State.new()
	state.add_starter("Scorbunny")
	state.add_starter("Grookey")
	state.add_starter("Sobble")
	state.potions = 2
	state.party[0].level = 50
	state.party[0].hp_frac = 50.0 / 126.0
	state.party[1].hp_frac = 0.0
	_expect(state.use_potion(0), "A damaged Pokémon can use a Potion")
	_expect(is_equal_approx(state.party[0].hp_frac, 70.0 / 126.0), "A Potion restores exactly 20 HP")
	_expect(not state.use_potion(1) and not state.use_potion(2), "A Potion cannot revive a fainted member or be used at full HP")
	_expect(not state.use_potion(3) and state.potions == 1, "An unsuccessful Potion attempt leaves inventory intact")
	state.party[0].hp_frac = 120.0 / 126.0
	_expect(state.use_potion(0) and state.party[0].hp_frac == 1.0, "A Potion caps healing at maximum HP")
	_expect(state.potions == 0, "A successful Potion attempt consumes one from inventory")
	for mon: Dictionary in state.party:
		mon.hp_frac = 0.0
	_expect(not state.has_usable_party(), "A fully fainted party cannot enter battle")
	state.heal_party()
	_expect(state.party[1].hp_frac == 1.0 and state.has_usable_party(), "Party healing restores fainted Pokémon")
	state.free()


func _test_healing_checkpoint() -> void:
	var state := State.new()
	var summit_tile := Vector2i(24, 85)
	state.return_tile = summit_tile
	_expect(not state.respawn_if_party_fainted() and state.return_tile == summit_tile, "A new game keeps its spawn when the party is empty")
	state.add_starter("Scorbunny")
	state.add_starter("Sobble")
	state.party[0].hp_frac = 0.0
	_expect(not state.respawn_if_party_fainted() and state.return_tile == summit_tile, "A usable reserve prevents respawn")
	state.party[1].hp_frac = 0.0
	_expect(state.respawn_if_party_fainted() and state.return_tile == Vector2i(3, 26), "A full faint defaults to the tile outside home")
	_expect(state.party.all(func(mon: Dictionary) -> bool: return mon.hp_frac == 1.0), "Respawn heals every member")
	state.return_tile = summit_tile
	state.party[0].hp_frac = 0.4
	state.rest_at_healing_location(State.HEALING_WAYSTATION)
	_expect(state.party[0].hp_frac == 1.0 and state.return_tile == summit_tile, "Rest heals and records a checkpoint without moving the player")
	_expect(state.save_game(), "A rest can be saved")
	state.rest_at_healing_location()
	_expect(state.last_healing_location == State.HEALING_HOME, "Resting at home resets the checkpoint")
	_expect(state.load_game() and state.return_tile == summit_tile
		and state.last_healing_location == State.HEALING_WAYSTATION, "A healthy save restores its exact position and the separate checkpoint")
	for mon: Dictionary in state.party:
		mon.hp_frac = 0.0
	_expect(state.save_game() and state.load_game(), "A save with an all-fainted party remains loadable")
	_expect(state.return_tile == Vector2i(26, 51)
		and state.party.all(func(mon: Dictionary) -> bool: return mon.hp_frac == 1.0), "Loading an all-fainted party at the summit heals it outside the waystation")
	state.free()


func _test_progression() -> void:
	var state := State.new()
	state.add_caught({"species": "Rookidee", "level": 38, "moves": ["Peck"], "ability": "Big Pecks", "shiny": true}, 1.0)
	state.add_caught({"species": "Rookidee", "level": 38, "moves": ["Peck"]}, 1.0)
	_expect(state.xp_amount("Poochyena", 5, 5, true) == 57, "Equal-level participant receives scaled XP")
	_expect(state.xp_amount("Poochyena", 5, 5, false) == 29, "Bench receives reduced XP")
	_expect(state.xp_amount("Poochyena", 5, 10, true) < 57, "Overlevelled team gains less XP")
	var original_xp: int = state.party[0].xp
	state.award_xp("Poochyena", 38, [1], [0])
	_expect(state.party[0].xp == original_xp and state.party[1].xp == original_xp + 426, "Experience exclusions use party indices even for duplicate species")
	state.check_evolutions()
	_expect(state.party[0].species == "Corviknight" and state.party[0].shiny, "A shiny Pokémon remains shiny through evolution")
	var battle_set: Dictionary = state.party_to_sets()[0]
	_expect(battle_set.get("shiny", false), "The battle set retains the evolved Pokémon's shiny flag")
	_expect(battle_set.ability == "Mirror Armor", "A hidden ability evolves into the hidden ability of the evolved species")
	state.party.clear()
	state.add_caught({"species":"Ralts", "level":19, "moves":["Confusion"]}, 1.0)
	state.check_evolutions()
	_expect(state.party[0].species == "Ralts", "Ralts waits for level 20")
	state.party[0].level = 20
	state.check_evolutions()
	_expect(state.party[0].species == "Kirlia", "Ralts evolves at level 20")
	_expect(state.use_stone("dawn_stone", 0).is_empty(), "A stone you don't have does nothing")
	_expect(not state.buy_item("dawn_stone"), "The Dawn Stone is not for sale")
	state.add_item("water_stone")
	state.add_item("dawn_stone")
	state.party[0].ability = "Trace"
	_expect(state.use_stone("water_stone", 0).is_empty() and state.item_count("water_stone") == 1, "A stone with no effect is kept")
	_expect(state.use_stone("dawn_stone", 0).size() >= 1 and state.party[0].species == "Gallade"
		and state.item_count("dawn_stone") == 0, "A Dawn Stone evolves Kirlia and is spent")
	_expect(state.party[0].ability in ["Steadfast", "Justified"], "The evolved Pokémon gets one of its own abilities")
	_expect("Slash" in state.party[0].moves, "Stone evolution teaches the evolution move")
	_expect(state.has_journal_species("Ralts"), "The Journal traces a stone evolution to its first stage")
	state.party[0].level = 40
	state.check_evolutions()
	_expect(state.party[0].species == "Gallade", "Gallade stays Gallade")
	_expect(int(state._save_data()["stones"]["water_stone"]) == 1, "Stones are saved")
	var legacy := {"species":"Seedot", "level":10, "xp":1165, "moves":["Tackle"]}
	var migrated: Dictionary = state._validated_members([legacy], 2)[0]
	_expect(migrated.level == 10 and migrated.xp >= state.xp_for_level("medium-slow", 10)
		and migrated.xp < state.xp_for_level("medium-slow", 11), "Seedot keeps progress across the growth correction")
	state.free()


func _test_starter_moves() -> void:
	var state := State.new()
	var expected := {"Scorbunny": ["Tackle", "Growl"], "Grookey": ["Scratch", "Growl"], "Sobble": ["Pound", "Growl"]}
	for starter_set: Dictionary in state.starter_sets():
		var species: String = starter_set.species
		state.add_starter(species)
		var mon: Dictionary = state.party.back()
		_expect(mon.level == 5 and mon.moves == expected[species], "%s starts with its two level 5 moves in battle order" % species)
		_expect(starter_set.moves == mon.moves, "The standalone battle uses the same starter moves")
	state.free()


func _test_load_legacy_save() -> void:
	var starter := {"species": "Scorbunny", "level": 50, "hp_frac": 0.5, "moves": ["Ember"], "evs": {"hp": 4}}
	var legacy_party: Array = [starter]
	for i: int in range(6):
		legacy_party.append({"species": "Rookidee", "moves": ["Peck"], "shiny": i == 5})
	legacy_party.append(false)
	_expect(_write_save(JSON.stringify({"party": legacy_party, "money": 600})), "The legacy fixture can be written")
	var state := State.new()
	_expect(state.load_game(), "An old save remains loadable")
	_expect(state.party.size() == 6, "Loading a legacy party enforces the active party cap")
	_expect(state.party[0].level == 50 and state.party[0].xp == 117360, "A legitimate level 50 starter retains its level and receives matching XP")
	_expect(state.party[0].moves == ["Ember"], "A legacy starter keeps its saved moves")
	if state.storage.size() == 1:
		_expect(state.storage[0].species == "Rookidee" and state.storage[0].shiny, "Legacy overflow migrates to storage intact")
	else:
		_expect(false, "Legacy overflow migrates to storage and non-Pokémon entries are skipped")
	_expect(state.money == 600, "Legacy currencies are preserved")
	_expect(state.battles_completed == 0 and state.harvests.is_empty() and not state.dynamax_unlocked, "Old saves receive progress defaults")
	_expect(state.last_healing_location == State.HEALING_HOME, "Old saves default to the home checkpoint")
	state.free()


func _test_save_field_validation() -> void:
	var malformed := {
		"party": [{"species": "Scorbunny", "moves": ["Ember", 1], "evs": {"hp": 4, "atk": {}},
			"nature": 2, "hp_frac": [], "shiny": {}}],
		"storage": [{"species": "Sobble", "moves": ["Water Gun"], "shiny": true}],
		"caught_species": [null, "Sobble"],
		"return_tile": [false],
		"last_healing_location": "unknown",
		"ball_counts": {"poke": 9, "great": []},
		"has_first_badge": [true],
		"battles_completed": -3,
		"harvests": {"route_berry": 0, "shed_berry": 3, "old_shrub": -3, "new_shrub": 1.5, "path": "2", "": 0},
		"dynamax_unlocked": "true",
		"money": "99",
	}
	_expect(_write_save(JSON.stringify(malformed)), "The mixed-type save fixture can be written")
	var state := State.new()
	_expect(state.load_game(), "Usable records load when some fields have corrupted types")
	_expect(state.party[0].moves == ["Ember"] and state.party[0].evs == {"hp": 4, "atk": 0}, "Invalid move and EV values are sanitized")
	_expect(state.party[0].nature == "Jolly" and state.party[0].hp_frac == 1.0 and not state.party[0].shiny, "Invalid party fields use safe defaults")
	_expect(state.money == 0 and not state.has_first_badge and state.return_tile == Vector2i(8, 13), "Invalid player fields use safe defaults")
	_expect(state.last_healing_location == State.HEALING_HOME, "An unknown checkpoint defaults to home")
	_expect(state.battles_completed == 0 and not state.dynamax_unlocked, "Invalid progress fields use safe defaults")
	_expect(state.harvests == {"route_berry": 0, "shed_berry": 3}, "Only valid harvest keys and counts are retained")
	_expect(state.ball_counts.poke == 9 and state.ball_counts.great == 0 and state.caught_species == ["Sobble"], "Valid values in mixed-type collections are retained")
	_expect(state.storage.size() == 1 and state.storage[0].shiny, "A valid stored Pokémon remains intact")
	state.free()


func _test_autosave() -> void:
	var state := State.new()
	state.add_starter("Grookey")
	state.battles_completed = 4
	state.harvests = {"route_berry": 0, "shed_berry": 3}
	state.dynamax_unlocked = true
	state.has_first_badge = true
	if state.has_test_args():
		_expect(not state.autosave(), "Test-mode launch arguments suppress autosaves")
		state.free()
		return
	_expect(state.autosave(), "Autosave writes the settled state")
	state.battles_completed = 5
	state.pending_wild = {"species": "Rookidee"}
	_expect(not state.autosave(), "Autosave is suppressed during a pending wild battle")
	state.pending_wild.clear()
	state.pending_trainer = {"name": "Picnicker Lia"}
	_expect(not state.autosave(), "Autosave is suppressed during a pending trainer battle")
	state.pending_trainer.clear()
	state.harvests.clear()
	state.dynamax_unlocked = false
	state.has_first_badge = false
	_expect(state.load_game() and state.battles_completed == 4, "Loading restores settled battle progress")
	_expect(state.harvests == {"route_berry": 0, "shed_berry": 3}, "Loading restores saved harvests")
	_expect(state.dynamax_unlocked and state.has_first_badge, "Loading restores the Dynamax unlock and first badge")
	state.free()


func _test_backup_recovery() -> void:
	var state := State.new()
	state.add_starter("Sobble")
	state.money = 100
	state.potions = 3
	_expect(state.save_game(), "The player can save a healthy party and inventory")
	state.money = 200
	state.potions = 1
	_expect(state.save_game(), "The player can replace their previous save")
	_expect(state.load_game() and state.money == 200 and state.potions == 1, "Loading uses the latest valid save")
	_expect(_write_save('{"party": {}}'), "The invalid primary fixture can be written")
	_expect(state.load_game() and state.money == 100 and state.potions == 3, "A malformed primary falls back to the prior valid save")
	state.money = 300
	_expect(state.save_game(), "The player can save again after recovery")
	_expect(_write_save("truncated"), "The truncated primary fixture can be written")
	_expect(state.load_game() and state.money == 100, "Replacing a broken primary preserves the available backup")
	state.free()


func _write_save(contents: String) -> bool:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(contents)
	file.close()
	return written


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr(message)

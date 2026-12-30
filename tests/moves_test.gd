extends SceneTree

const MoveTutor = preload("res://state/move_tutor.gd")
const PROGRESSION_PATH := "res://data/cache/progression.json"

var _failures := 0


func _initialize() -> void:
	var progression: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PROGRESSION_PATH))
	var wild := {"species": "Ralts", "level": 4, "moves": ["Disarming Voice", "Confusion"]}
	var early := MoveTutor.encounter_moves(wild, progression)
	_expect("Confusion" not in early and "Disarming Voice" in early, "Wild encounters exclude future moves")
	wild.level = 6
	_expect("Confusion" in MoveTutor.encounter_moves(wild, progression), "Scaled wild Pokémon learn unlocked moves")
	_test_available(progression)
	_test_teach(progression)
	_test_starters_learn_at_level_six(progression)
	_test_learn_on_level(progression)
	_test_learn_on_evolution(progression)
	print("Move tutor tests: %d failure(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_available(progression: Dictionary) -> void:
	var mon := {"species": "Cinderace", "level": 35, "moves": ["Ember"]}
	var moves := MoveTutor.available(mon, progression)
	_expect("Pyro Ball" in moves, "Cinderace can relearn its evolution move")
	_expect("Counter" in moves, "Cinderace can relearn Scorbunny's earlier level-up moves")
	_expect(moves.count("Agility") == 1, "Shared level-up moves appear once")
	_expect("Ember" not in moves, "The tutor excludes equipped moves")
	_expect("Court Change" not in moves and "Double-Edge" not in moves, "The tutor excludes future moves")
	_expect("Flamethrower" not in moves, "The tutor excludes moves unavailable by level-up")


func _test_teach(progression: Dictionary) -> void:
	var mon := {"species": "Scorbunny", "level": 12, "moves": ["Tackle", "Growl", "Ember"]}
	_expect(MoveTutor.teach(mon, progression, "Quick Attack"), "An eligible move fills a free slot")
	_expect(not MoveTutor.teach(mon, progression, "Double Kick"), "A full set needs a replacement slot")
	_expect(not MoveTutor.teach(mon, progression, "Double Kick", 4), "A replacement slot must exist")
	_expect(not MoveTutor.teach(mon, progression, "Double Kick", -2), "A negative replacement slot is invalid")
	_expect(not MoveTutor.teach(mon, progression, "Flame Charge", 1), "A future move cannot be taught")
	_expect(not MoveTutor.teach(mon, progression, "Tackle", 1), "An equipped move cannot be taught twice")
	_expect(MoveTutor.teach(mon, progression, "Double Kick", 1), "An eligible move can replace a selected slot")
	_expect(mon.moves == ["Tackle", "Double Kick", "Ember", "Quick Attack"], "Teaching preserves other slots")


func _test_learn_on_level(progression: Dictionary) -> void:
	var mon := {"species": "Scorbunny", "level": 12, "moves": ["Tackle", "Ember"]}
	var learned := MoveTutor.learn_on_level(mon, progression, 5, "Scorbunny")
	_expect(learned == ["Quick Attack", "Double Kick"], "A level jump can auto-learn moves from multiple levels")
	_expect(mon.moves == ["Tackle", "Ember", "Quick Attack", "Double Kick"], "Auto-learning fills free slots only")
	mon.level = 17
	_expect(MoveTutor.learn_on_level(mon, progression, 12, "Scorbunny").is_empty(), "A full set never forgets a move on level-up")
	_expect(mon.moves == ["Tackle", "Ember", "Quick Attack", "Double Kick"], "A full set remains intact")


func _test_starters_learn_at_level_six(progression: Dictionary) -> void:
	var scorbunny := {"species": "Scorbunny", "level": 6, "moves": ["Tackle", "Growl"]}
	_expect(MoveTutor.learn_on_level(scorbunny, progression, 5, "Scorbunny") == ["Ember"], "Scorbunny learns Ember at level 6")
	_expect(scorbunny.moves == ["Tackle", "Growl", "Ember"], "Ember leaves Scorbunny's existing moves intact")
	var grookey := {"species": "Grookey", "level": 6, "moves": ["Scratch", "Growl"]}
	_expect(MoveTutor.learn_on_level(grookey, progression, 5, "Grookey") == ["Branch Poke"], "Grookey learns Branch Poke at level 6")
	_expect(grookey.moves == ["Scratch", "Growl", "Branch Poke"], "Branch Poke leaves Grookey's existing moves intact")


func _test_learn_on_evolution(progression: Dictionary) -> void:
	var mon := {"species": "Cinderace", "level": 35, "moves": ["Tackle", "Counter"]}
	var learned := MoveTutor.learn_on_level(mon, progression, 35, "Raboot")
	_expect(learned == ["Pyro Ball"], "A same-level evolution can auto-learn its evolution move")
	_expect(MoveTutor.learn_on_level(mon, progression, 35, "Cinderace").is_empty(), "Staying at the same level learns nothing")
	mon.level = 36
	_expect(MoveTutor.learn_on_level(mon, progression, 35, "Cinderace").is_empty(), "A pre-evolution's later levels are available through the tutor")
	_expect("Double-Edge" in MoveTutor.available(mon, progression), "The tutor can teach a pre-evolution's level-up move")
	var rillaboom := {"species": "Rillaboom", "level": 35, "moves": ["Branch Poke"]}
	var evolution_moves := MoveTutor.learn_on_level(rillaboom, progression, 35, "Grookey")
	_expect(evolution_moves == ["Double Hit", "Drum Beating"], "A multi-stage evolution learns evolution moves in stage order")


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr(message)

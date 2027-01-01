extends Node
## Persistent game state shared by the overworld and battle scenes.
## Registered as the `GameState` autoload in project.godot.

const STARTERS := {
	"Scorbunny": {"type": "Fire", "ability": "Blaze", "moves": ["Tackle", "Growl"], "nature": "Jolly", "evs": {"atk": 252, "spe": 252, "hp": 4}},
	"Grookey": {"type": "Grass", "ability": "Overgrow", "moves": ["Scratch", "Growl"], "nature": "Adamant", "evs": {"atk": 252, "spe": 252, "hp": 4}},
	"Sobble": {"type": "Water", "ability": "Torrent", "moves": ["Pound", "Growl"], "nature": "Modest", "evs": {"spa": 252, "spe": 252, "hp": 4}},
}

const MoveTutor := preload("res://state/move_tutor.gd")
const ItemCatalog := preload("res://state/item_catalog.gd")
const ProfileStore := preload("res://state/profile_store.gd")
const STARTER_LEVEL := 5
const MAX_PARTY_SIZE := 6
const PROGRESSION_PATH := "res://data/cache/progression.json"
const ROSTER_PATH := "res://data/cache/roster.json"
const SAVE_PATH := ProfileStore.LEGACY_SAVE_PATH
const BACKUP_PATH := SAVE_PATH + ".bak"
const TEMP_SAVE_PATH := SAVE_PATH + ".tmp"
const SAVE_VERSION := 3
const DEFAULT_SPAWN_TILE := Vector2i(8, 13)
const TIDE_BADGE_TRAINER_ID := "tide_gym"
const HEALING_HOME := "home"
const HEALING_WAYSTATION := "willowmere_waystation"
const HOME_RESPAWN_TILE := Vector2i(3, 26)
const WAYSTATION_RESPAWN_TILE := Vector2i(26, 51)
const DEFAULT_BALL_COUNTS := {"poke": 5, "great": 0, "ultra": 0, "master": 0}
const MAX_JSON_INTEGER := 9_007_199_254_740_991

# Published base-XP yields and growth rates for the current roster
# (standard Pokedex values). "evo": [species, level] for level-up
# evolutions reachable in-game. "stones": {item: species} for evolution items.
const SPECIES_DATA := {
	"Wingull": {"base_xp": 54, "growth": "medium-fast", "evo": ["Pelipper", 25]},
	"Pelipper": {"base_xp": 154, "growth": "medium-fast"},
	"Wooloo": {"base_xp": 122, "growth": "medium-fast", "evo": ["Dubwool", 24]},
	"Dubwool": {"base_xp": 172, "growth": "medium-fast"},
	"Mareanie": {"base_xp": 61, "growth": "medium-fast", "evo": ["Toxapex", 38]},
	"Toxapex": {"base_xp": 173, "growth": "medium-fast"},
	"Scorbunny": {"base_xp": 62, "growth": "medium-slow", "evo": ["Raboot", 16]},
	"Raboot": {"base_xp": 147, "growth": "medium-slow", "evo": ["Cinderace", 35]},
	"Cinderace": {"base_xp": 265, "growth": "medium-slow"},
	"Grookey": {"base_xp": 62, "growth": "medium-slow", "evo": ["Thwackey", 16]},
	"Thwackey": {"base_xp": 147, "growth": "medium-slow", "evo": ["Rillaboom", 35]},
	"Rillaboom": {"base_xp": 265, "growth": "medium-slow"},
	"Sobble": {"base_xp": 62, "growth": "medium-slow", "evo": ["Drizzile", 16]},
	"Drizzile": {"base_xp": 147, "growth": "medium-slow", "evo": ["Inteleon", 35]},
	"Inteleon": {"base_xp": 265, "growth": "medium-slow"},
	"Poochyena": {"base_xp": 56, "growth": "medium-fast", "evo": ["Mightyena", 18]},
	"Mightyena": {"base_xp": 147, "growth": "medium-fast"},
	"Wurmple": {"base_xp": 56, "growth": "medium-fast", "evo": ["Silcoon", 7]},
	"Silcoon": {"base_xp": 72, "growth": "medium-fast", "evo": ["Beautifly", 10]},
	"Beautifly": {"base_xp": 178, "growth": "medium-fast"},
	"Lotad": {"base_xp": 44, "growth": "medium-slow", "evo": ["Lombre", 14]},
	"Lombre": {"base_xp": 119, "growth": "medium-slow", "stones": {"water_stone": "Ludicolo"}},
	"Ludicolo": {"base_xp": 240, "growth": "medium-slow"},
	"Zigzagoon": {"base_xp": 56, "growth": "medium-fast", "evo": ["Linoone", 20]},
	"Linoone": {"base_xp": 147, "growth": "medium-fast"},
	"Ralts": {"base_xp": 40, "growth": "slow", "evo": ["Kirlia", 20]},
	"Kirlia": {"base_xp": 97, "growth": "slow", "evo": ["Gardevoir", 30], "stones": {"dawn_stone": "Gallade"}},
	"Gardevoir": {"base_xp": 233, "growth": "slow"},
	"Gallade": {"base_xp": 233, "growth": "slow"},
	"Seedot": {"base_xp": 44, "growth": "medium-slow", "evo": ["Nuzleaf", 14]},
	"Nuzleaf": {"base_xp": 119, "growth": "medium-slow", "stones": {"leaf_stone": "Shiftry"}},
	"Shiftry": {"base_xp": 240, "growth": "medium-slow"},
	"Rookidee": {"base_xp": 49, "growth": "medium-slow", "evo": ["Corvisquire", 18]},
	"Corvisquire": {"base_xp": 128, "growth": "medium-slow", "evo": ["Corviknight", 38]},
	"Corviknight": {"base_xp": 248, "growth": "medium-slow"},
	"Yamper": {"base_xp": 54, "growth": "fast", "evo": ["Boltund", 25]},
	"Boltund": {"base_xp": 172, "growth": "fast", "ability": "Strong Jaw"},
	"Chewtle": {"base_xp": 57, "growth": "medium-fast", "evo": ["Drednaw", 22]},
	"Drednaw": {"base_xp": 170, "growth": "medium-fast"},
}


var party: Array = []  # {species, level, xp, ability, moves, nature, evs, hp_frac, shiny}
var storage: Array = []
var potions := 0
var super_potions := 0
var revives := 0
var berries := 0
var stones: Dictionary = {}  # evolution stones, item id -> count
var progression: Dictionary:
	get:
		if not _progression_loaded:
			var data: Variant = ProfileStore.read_json(PROGRESSION_PATH)
			if data is Dictionary:
				progression = data
			_progression_loaded = true
		return progression
var pending_wild: Dictionary = {}  # wild set awaiting a battle, or {}
var pending_trainer: Dictionary = {}  # {name, team:[sets]} awaiting a trainer battle
var defeated_trainers: Array = []  # Trainer IDs with rematches unlocked.
var return_tile := DEFAULT_SPAWN_TILE  # where the overworld resumes after battle
var last_healing_location := HEALING_HOME
var caught_species: Array = []  # distinct species caught (critical-capture dex count)
var journal_species: Array = []  # persistent journal record: owned/caught species, incl. stored + evolved forms
var journal_claimed: Array = []  # field-journal goal ids whose one-time prize was claimed
var total_caught := 0
var ball_counts := DEFAULT_BALL_COUNTS.duplicate()
var money := 0
var has_first_badge := false
var battles_completed := 0
var harvests: Dictionary = {}
var dynamax_unlocked := false

# Summit Cup. The run is never saved. While a cup battle is on, `party` holds the
# rentals and the campaign team waits here, so a save always writes the real one.
var cup: Dictionary = {}
var _campaign_party: Array = []
var _rentals_active := false

# Intro quest: 0 = meet the Professor, 1 = (in starter choice), 2 = catch one
# for the Professor, 3 = done.
var quest_stage := 0
var quest_baseline_caught := 0

var profile_name := ""
var profile_error := ""

var _active_profile_id := ""
var _progression_loaded := false
var _base_hp_by_slug: Dictionary = {}


func _ready() -> void:
	# The journey's second QA process boots directly into the previous save.
	if not has_test_args() and _qa_script_path() == "res://tests/edge_cases.gd":
		load_game()


func xp_for_level(growth: String, level: int) -> int:
	var n := clampi(level, 1, 100)
	if n == 1:
		return 0
	match growth:
		"fast":
			return int(4.0 * pow(float(n), 3.0) / 5.0)
		"medium-slow":
			return maxi(0, int(floor(1.2 * pow(float(n), 3.0) - 15.0 * pow(float(n), 2.0) + 100.0 * n - 140.0)))
		"slow":
			return int(5.0 * pow(float(n), 3.0) / 4.0)
		_:  # medium-fast (and erratic/fluctuating fallbacks; not in roster)
			return int(pow(float(n), 3.0))


func level_for_xp(species: String, xp: int) -> int:
	var growth := _growth_of(species)
	var lvl := 1
	while lvl < 100 and xp_for_level(growth, lvl + 1) <= xp:
		lvl += 1
	return lvl


# Generation VIII level scaling, with no traded or held-item bonuses.
# https://bulbapedia.bulbagarden.net/wiki/Experience#Gain_formula
func xp_amount(species: String, level: int, recipient_level: int, participated: bool) -> int:
	var base := int(SPECIES_DATA.get(species, {}).get("base_xp", 50))
	var share := floori(base * level / (5.0 if participated else 10.0))
	var scale_factor := pow((2.0 * level + 10.0) / (level + recipient_level + 10.0), 2.5)
	return floori(share * scale_factor + 1.0)


func award_xp(species: String, level: int, participants: Array, exclude_indices: Array) -> Array:
	var notices: Array = []
	var gains: Array[String] = []
	for index: int in range(party.size()):
		var mon: Dictionary = party[index]
		if exclude_indices.has(index) or not _is_usable(mon):
			continue
		var sp := String(mon.get("species", ""))
		var growth := _growth_of(sp)
		var total := int(mon.get("xp", xp_for_level(growth, int(mon.get("level", 5)))))
		var old_level := int(mon.get("level", level_for_xp(sp, total)))
		if old_level >= 100:
			continue
		var amount := xp_amount(species, level, old_level, participants.has(index))
		gains.append("%s +%d" % [sp, amount])
		total += amount
		var new_level := level_for_xp(sp, total)
		total = mini(total, xp_for_level(growth, 100))
		mon["xp"] = total
		mon["level"] = new_level
		if new_level > old_level:
			notices.append("%s grew to Lv. %d!" % [sp, new_level])
	if not gains.is_empty():
		notices.push_front("XP   " + "   ·   ".join(gains))
	return notices


func check_evolutions() -> Array:
	var notices: Array = []
	for mon: Dictionary in party:
		var guard := 0
		while guard < 3:
			guard += 1
			var sp := String(mon.get("species", ""))
			var evo: Variant = SPECIES_DATA.get(sp, {}).get("evo", null)
			if evo == null:
				break
			if int(mon.get("level", 1)) < int(evo[1]):
				break
			var from := sp
			sp = String(evo[0])
			mon["species"] = sp
			record_journal_species(sp)
			mon["ability"] = _evolved_ability(from, sp, String(mon.get("ability", "")))
			notices.append("%s evolved into %s!" % [from, sp])
	return notices


func stone_evolution(item_id: String, index: int) -> String:
	if index < 0 or index >= party.size() or item_count(item_id) <= 0:
		return ""
	return String(SPECIES_DATA.get(party[index].get("species", ""), {}).get("stones", {}).get(item_id, ""))


## Returns the messages to show, or an empty array when the stone has no effect.
func use_stone(item_id: String, index: int) -> Array[String]:
	var notices: Array[String] = []
	var evolved := stone_evolution(item_id, index)
	if evolved.is_empty() or not consume_item(item_id):
		return notices
	var mon: Dictionary = party[index]
	var from := String(mon["species"])
	mon["species"] = evolved
	mon["ability"] = _evolved_ability(from, evolved, String(mon.get("ability", "")))
	record_journal_species(evolved)
	notices.append("%s evolved into %s!" % [from, evolved])
	for move: String in MoveTutor.learn_on_level(mon, progression, int(mon["level"]), from):
		notices.append("%s learned %s!" % [evolved, move])
	return notices


func campaign_party() -> Array:
	return _campaign_party if _rentals_active else party


func begin_rentals(team: Array) -> void:
	if not _rentals_active:
		_campaign_party = party
		_rentals_active = true
	party = team


func end_rentals() -> void:
	if _rentals_active:
		party = _campaign_party
		_campaign_party = []
		_rentals_active = false


func add_starter(species: String) -> void:
	var d: Dictionary = STARTERS[species]
	_add_to_collection({
		"species": species,
		"level": STARTER_LEVEL,
		"xp": xp_for_level(_growth_of(species), STARTER_LEVEL),
		"ability": d["ability"],
		"moves": starter_moves(species),
		"nature": d["nature"],
		"evs": d["evs"].duplicate(),
		"hp_frac": 1.0,
		"shiny": false,
	})
	if not caught_species.has(species):
		caught_species.append(species)
	record_journal_species(species)


func starter_moves(species: String) -> Array:
	var moves := MoveTutor.available({"species": species, "level": STARTER_LEVEL}, progression)
	# The learnset is alphabetical within a level. Put the attack in slot one.
	if moves.size() == 2 and moves.has("Growl"):
		moves.erase("Growl")
		moves.append("Growl")
		return moves
	return STARTERS[species]["moves"].duplicate()


func starter_sets() -> Array:
	# Standalone battle-scene fallback (F6 testing before the intro quest).
	var sets: Array = []
	for species: String in ["Scorbunny", "Grookey", "Sobble"]:
		var d: Dictionary = STARTERS[species]
		sets.append({
			"name": species,
			"species": species,
			"ability": d["ability"],
			"moves": starter_moves(species),
			"nature": d["nature"],
			"evs": d["evs"],
			"level": STARTER_LEVEL,
			"shiny": false,
		})
	return sets


func party_to_sets() -> Array:
	var sets: Array = []
	for mon: Dictionary in party:
		sets.append({
			"name": mon["species"],
			"species": mon["species"],
			"ability": mon.get("ability", ""),
			"moves": mon["moves"],
			"nature": mon.get("nature", "Serious"),
			"evs": _saved_evs(mon.get("evs")),
			"level": int(mon.get("level", 5)),
			"hp_frac": clampf(float(mon.get("hp_frac", 1.0)), 0.0, 1.0),
			"shiny": _saved_bool(mon.get("shiny")),
		})
	return sets


func has_test_args() -> bool:
	var args := OS.get_cmdline_user_args()
	for a: String in ["--walk-test", "--story-test", "--interior-test", "--free-test", "--autoplay", "--test-battle", "--wild-test", "--trainer-test"]:
		if args.has(a):
			return true
	return false


func autosave() -> bool:
	if has_test_args() or not pending_wild.is_empty() or not pending_trainer.is_empty():
		return false
	return save_game()


func list_profiles() -> Array[Dictionary]:
	var profiles: Array[Dictionary] = []
	for id: String in ProfileStore.ids():
		var snapshot := _profile_snapshot(id)
		var data: Dictionary = snapshot["data"]
		var members: Array = data.get("party", [])
		var lead: Dictionary = members.front() if not members.is_empty() else {}
		var badges := int(_saved_bool(data.get("has_first_badge")))
		if TIDE_BADGE_TRAINER_ID in _saved_strings(data.get("defeated_trainers")):
			badges += 1
		profiles.append({
			"id": id,
			"name": ProfileStore.display_name(id),
			"badges": badges,
			"caught": _saved_int(data.get("total_caught"), 0),
			"lead": lead.get("species", ""),
			"level": lead.get("level", 0),
			"saved_at": snapshot["saved_at"],
			"valid": not data.is_empty(),
		})
	return profiles


func create_profile(display_name: String) -> bool:
	var clean_name := display_name.strip_edges()
	if not _validate_profile_name(clean_name):
		return false
	var fresh_save := {"version": SAVE_VERSION, "party": []}
	var id := ProfileStore.create(clean_name, fresh_save)
	if id.is_empty():
		profile_error = "Could not save the new profile."
		return false
	_apply_save(fresh_save)
	_active_profile_id = id
	profile_name = clean_name
	return true


func load_profile(id: String) -> bool:
	profile_error = ""
	if id not in ProfileStore.ids():
		profile_error = "Profile not found."
		return false
	var snapshot := _profile_snapshot(id)
	var data: Dictionary = snapshot["data"]
	if data.is_empty():
		profile_error = "This profile has no readable save."
		return false
	_apply_save(data)
	_active_profile_id = id
	profile_name = ProfileStore.display_name(id)
	return true


func rename_profile(id: String, display_name: String) -> bool:
	if id not in ProfileStore.ids():
		profile_error = "Profile not found."
		return false
	var clean_name := display_name.strip_edges()
	if not _validate_profile_name(clean_name, id):
		return false
	if not ProfileStore.rename_profile(id, clean_name):
		profile_error = "Could not rename the profile."
		return false
	if id == _active_profile_id:
		profile_name = clean_name
	return true


func save_game() -> bool:
	profile_error = ""
	var id := _active_profile_id
	if id.is_empty():
		# Standalone state instances and the original QA scripts use the legacy API.
		if is_inside_tree() and _qa_script_path().is_empty() and not has_test_args():
			profile_error = "Select a profile before saving."
			return false
		id = ProfileStore.LEGACY_ID
	var path := ProfileStore.save_path(id)
	if not ProfileStore.write_save(path, _save_data(), not _read_save(path).is_empty()):
		profile_error = "Could not write the profile save."
		return false
	_active_profile_id = id
	profile_name = ProfileStore.display_name(id)
	return true


func load_game() -> bool:
	return load_profile(ProfileStore.LEGACY_ID if _active_profile_id.is_empty() else _active_profile_id)


func _save_data() -> Dictionary:
	var data := {
		"version": SAVE_VERSION,
		"party": campaign_party(),
		"storage": storage,
		"potions": potions,
		"super_potions": super_potions,
		"revives": revives,
		"berries": berries,
		"stones": stones,
		"money": money,
		"quest_stage": quest_stage,
		"quest_baseline_caught": quest_baseline_caught,
		"total_caught": total_caught,
		"caught_species": caught_species,
		"journal_species": journal_species,
		"journal_claimed": journal_claimed,
		"ball_counts": ball_counts,
		"has_first_badge": has_first_badge,
		"battles_completed": battles_completed,
		"harvests": harvests,
		"dynamax_unlocked": dynamax_unlocked,
		"defeated_trainers": defeated_trainers,
		"return_tile": [return_tile.x, return_tile.y],
		"last_healing_location": last_healing_location,
	}
	return data


func _profile_snapshot(id: String) -> Dictionary:
	var path := ProfileStore.save_path(id)
	var data := _read_save(path)
	if data.is_empty():
		path += ".bak"
		data = _read_save(path)
	return {"data": data, "saved_at": 0 if data.is_empty() else int(FileAccess.get_modified_time(path))}


func _validate_profile_name(clean_name: String, except_id: String = "") -> bool:
	profile_error = ""
	if clean_name.is_empty():
		profile_error = "Enter a profile name."
		return false
	if clean_name.length() > ProfileStore.MAX_NAME_LENGTH:
		profile_error = "Profile names can have up to %d characters." % ProfileStore.MAX_NAME_LENGTH
		return false
	for id: String in ProfileStore.ids():
		if id != except_id and clean_name.nocasecmp_to(ProfileStore.display_name(id)) == 0:
			profile_error = "That profile name is already in use."
			return false
	return true


func _qa_script_path() -> String:
	var args := OS.get_cmdline_args()
	for index: int in range(args.size() - 1):
		if args[index] in ["--script", "-s"]:
			var path := ProjectSettings.localize_path(args[index + 1]).simplify_path()
			if path.begins_with("tests/"):
				path = "res://" + path
			return path if path.begins_with("res://tests/") else ""
	return ""


func _apply_save(data: Dictionary) -> void:
	pending_wild = {}
	pending_trainer = {}
	cup = {}
	_campaign_party = []
	_rentals_active = false
	party = data["party"]
	storage = _validated_members(data.get("storage"), _saved_int(data.get("version"), 1))
	if party.size() > MAX_PARTY_SIZE:
		storage.append_array(party.slice(MAX_PARTY_SIZE))
		party.resize(MAX_PARTY_SIZE)
	money = _saved_int(data.get("money"), 0)
	potions = _saved_int(data.get("potions"), 0)
	super_potions = _saved_int(data.get("super_potions"), 0)
	revives = _saved_int(data.get("revives"), 0)
	berries = _saved_int(data.get("berries"), 0)
	stones = {}
	var saved_stones: Variant = data.get("stones")
	if saved_stones is Dictionary:
		for item_id: String in ItemCatalog.STONES:
			stones[item_id] = _saved_int(saved_stones.get(item_id), 0)
	quest_stage = _saved_int(data.get("quest_stage"), 0, 0, 3)
	quest_baseline_caught = _saved_int(data.get("quest_baseline_caught"), 0)
	total_caught = _saved_int(data.get("total_caught"), 0)
	caught_species = _saved_strings(data.get("caught_species"))
	journal_species = _saved_strings(data.get("journal_species"))
	journal_claimed = _saved_strings(data.get("journal_claimed"))
	defeated_trainers = _saved_strings(data.get("defeated_trainers"))
	ball_counts = DEFAULT_BALL_COUNTS.duplicate()
	var saved_balls: Variant = data.get("ball_counts")
	if saved_balls is Dictionary:
		for ball: String in ball_counts:
			ball_counts[ball] = _saved_int(saved_balls.get(ball), ball_counts[ball])
	has_first_badge = _saved_bool(data.get("has_first_badge"))
	battles_completed = _saved_int(data.get("battles_completed"), 0)
	harvests = _saved_harvests(data.get("harvests"))
	dynamax_unlocked = _saved_bool(data.get("dynamax_unlocked"))
	var tile: Variant = data.get("return_tile")
	return_tile = DEFAULT_SPAWN_TILE
	if tile is Array and tile.size() == 2:
		return_tile.x = _saved_int(tile[0], DEFAULT_SPAWN_TILE.x, -2_147_483_648, 2_147_483_647)
		return_tile.y = _saved_int(tile[1], DEFAULT_SPAWN_TILE.y, -2_147_483_648, 2_147_483_647)
	var healing_location := _saved_string(data.get("last_healing_location"), HEALING_HOME)
	last_healing_location = HEALING_WAYSTATION if healing_location == HEALING_WAYSTATION else HEALING_HOME
	respawn_if_party_fainted()
	# Legacy saves have no journal record: seed it from what was caught/owned.
	sync_journal_species()


func add_caught(wild_set: Dictionary, hp_frac: float) -> void:
	if wild_set.is_empty():
		return
	_add_to_collection({
		"species": wild_set["species"],
		"level": wild_set.get("level", 5),
		"xp": xp_for_level(_growth_of(String(wild_set["species"])), int(wild_set.get("level", 5))),
		"ability": wild_set.get("ability", ""),
		"moves": wild_set.get("moves", []),
		"nature": wild_set.get("nature", "Serious"),
		"evs": wild_set.get("evs", {}),
		"hp_frac": clampf(hp_frac, 0.0, 1.0),
		"shiny": _saved_bool(wild_set.get("shiny")),
	})
	total_caught += 1
	if not caught_species.has(wild_set["species"]):
		caught_species.append(wild_set["species"])
	record_journal_species(String(wild_set["species"]))


# --- Field journal record -------------------------------------------------
# Owned-only: party + storage catches (and starters), kept after evolution,
# deposit/withdraw, or any later party change. Battles seen never counts.

func record_journal_species(species: String) -> bool:
	var added := false
	for sp: String in _journal_ancestors(species) + [species]:
		if not sp.strip_edges().is_empty() and not journal_species.has(sp):
			journal_species.append(sp)
			added = true
	return added


func sync_journal_species() -> void:
	for species: String in caught_species:
		record_journal_species(species)
	for mon: Dictionary in campaign_party() + storage:
		record_journal_species(String(mon.get("species", "")))


func has_journal_species(species: String) -> bool:
	sync_journal_species()
	return journal_species.has(species)


func journal_recorded_species() -> Array:
	sync_journal_species()
	return journal_species.duplicate()


func has_journal_claim(goal_id: String) -> bool:
	return journal_claimed.has(goal_id)


func claim_journal_prize(goal_id: String, potion_count := 0, great_count := 0, ultra_count := 0) -> bool:
	if goal_id.strip_edges().is_empty() or journal_claimed.has(goal_id):
		return false
	journal_claimed.append(goal_id)
	potions += maxi(potion_count, 0)
	ball_counts["great"] = int(ball_counts.get("great", 0)) + maxi(great_count, 0)
	ball_counts["ultra"] = int(ball_counts.get("ultra", 0)) + maxi(ultra_count, 0)
	return true


func _journal_ancestors(species: String) -> Array:
	var parent_by_child := {}
	for base: String in SPECIES_DATA:
		var evo: Variant = SPECIES_DATA[base].get("evo")
		if evo is Array and evo.size() == 2:
			parent_by_child[String(evo[0])] = base
		for evolved: String in SPECIES_DATA[base].get("stones", {}).values():
			parent_by_child[evolved] = base
	var chain: Array = []
	var current := species
	var guard := 0
	while parent_by_child.has(current) and guard < 8:
		current = String(parent_by_child[current])
		chain.push_front(current)
		guard += 1
	return chain


func deposit(index: int) -> bool:
	if index < 0 or index >= party.size() or party.size() == 1:
		return false
	if _is_usable(party[index]) and not _has_usable_party_except(index):
		return false
	storage.append(party.pop_at(index))
	return true


func withdraw(index: int) -> bool:
	if index < 0 or index >= storage.size() or party.size() >= MAX_PARTY_SIZE:
		return false
	party.append(storage.pop_at(index))
	return true


func swap_storage(party_index: int, storage_index: int) -> bool:
	if party_index < 0 or party_index >= party.size() or storage_index < 0 or storage_index >= storage.size():
		return false
	var incoming: Dictionary = storage[storage_index]
	var outgoing: Dictionary = party[party_index]
	if _is_usable(outgoing) and not _is_usable(incoming) and not _has_usable_party_except(party_index):
		return false
	party[party_index] = incoming
	storage[storage_index] = outgoing
	return true


func set_lead(index: int) -> bool:
	if index < 0 or index >= party.size() or not _is_usable(party[index]):
		return false
	party.push_front(party.pop_at(index))
	return true


func has_usable_party() -> bool:
	return _has_usable_party_except(-1)


func use_potion(index: int) -> bool:
	return use_medicine("potion", index)


func item_count(item_id: String) -> int:
	match item_id:
		"potion":
			return potions
		"super_potion":
			return super_potions
		"revive":
			return revives
		"berry":
			return berries
		"water_stone", "leaf_stone", "dawn_stone":
			return int(stones.get(item_id, 0))
	return int(ball_counts.get(item_id, 0)) if ItemCatalog.BALLS.has(item_id) else 0


func add_item(item_id: String, count: int = 1) -> bool:
	var current := item_count(item_id)
	if not ItemCatalog.INVENTORY_ITEMS.has(item_id) or count <= 0 or count > MAX_JSON_INTEGER - current:
		return false
	_set_item_count(item_id, current + count)
	return true


func consume_item(item_id: String) -> bool:
	var count := item_count(item_id)
	if count <= 0:
		return false
	_set_item_count(item_id, count - 1)
	return true


func buy_item(item_id: String) -> bool:
	var price := ItemCatalog.buy_price(item_id)
	if price <= 0 or money < price or not add_item(item_id):
		return false
	money -= price
	return true


func sell_item(item_id: String) -> bool:
	var price := ItemCatalog.sale_price(item_id)
	if price <= 0 or money > MAX_JSON_INTEGER - price or not consume_item(item_id):
		return false
	money += price
	return true


func can_use_medicine(item_id: String, index: int) -> bool:
	return item_count(item_id) > 0 and _medicine_fraction(item_id, index) > 0.0


func use_medicine(item_id: String, index: int) -> bool:
	var healed_fraction := _medicine_fraction(item_id, index)
	if healed_fraction <= 0.0 or not consume_item(item_id):
		return false
	party[index]["hp_frac"] = healed_fraction
	return true


func heal_party() -> void:
	for mon: Dictionary in party:
		mon["hp_frac"] = 1.0


func rest_at_healing_location(location: String = HEALING_HOME) -> void:
	if party.is_empty():
		return
	last_healing_location = HEALING_WAYSTATION if location == HEALING_WAYSTATION else HEALING_HOME
	heal_party()


func respawn_if_party_fainted() -> bool:
	if party.is_empty() or has_usable_party():
		return false
	return_tile = WAYSTATION_RESPAWN_TILE if last_healing_location == HEALING_WAYSTATION else HOME_RESPAWN_TILE
	heal_party()
	return true


func _set_item_count(item_id: String, count: int) -> void:
	match item_id:
		"potion":
			potions = count
		"super_potion":
			super_potions = count
		"revive":
			revives = count
		"berry":
			berries = count
		"water_stone", "leaf_stone", "dawn_stone":
			stones[item_id] = count
		_:
			ball_counts[item_id] = count


func _medicine_fraction(item_id: String, index: int) -> float:
	if not ItemCatalog.is_medicine(item_id) or index < 0 or index >= party.size():
		return 0.0
	var mon: Dictionary = party[index]
	var max_hp := _max_hp(mon)
	if max_hp <= 0:
		return 0.0
	var fraction := float(mon.get("hp_frac", 1.0))
	var hp := maxi(1, roundi(fraction * max_hp)) if fraction > 0.0 else 0
	var healed_hp := ItemCatalog.healed_hp(item_id, hp, max_hp)
	return float(healed_hp) / max_hp if healed_hp > hp else 0.0


func _growth_of(species: String) -> String:
	return String(SPECIES_DATA.get(species, {}).get("growth", "medium-fast"))


func _add_to_collection(mon: Dictionary) -> void:
	if party.size() < MAX_PARTY_SIZE:
		party.append(mon)
	else:
		storage.append(mon)


func _has_usable_party_except(index: int) -> bool:
	for member_index: int in range(party.size()):
		if member_index != index and _is_usable(party[member_index]):
			return true
	return false


func _is_usable(mon: Dictionary) -> bool:
	return float(mon.get("hp_frac", 1.0)) > 0.0


func _max_hp(mon: Dictionary) -> int:
	var species := String(mon["species"])
	var base_hp := int(progression.get(species, {}).get("hp", 0))
	if base_hp <= 0:
		if _base_hp_by_slug.is_empty():
			var roster: Variant = ProfileStore.read_json(ROSTER_PATH)
			if roster is Array:
				for entry: Dictionary in roster:
					_base_hp_by_slug[entry["slug"]] = int(entry["stats"]["hp"])
		base_hp = int(_base_hp_by_slug.get(species.to_lower().replace(" ", "-"), 0))
	if base_hp <= 1:
		return base_hp
	var level := clampi(int(mon.get("level", 5)), 1, 100)
	var ev := clampi(int(mon.get("evs", {}).get("hp", 0)), 0, 252)
	# Showdown defaults unspecified IVs to 31 and rounds down EVs before scaling.
	return floori((2 * base_hp + 31 + floori(ev / 4.0)) * level / 100.0) + level + 10


func _evolved_ability(previous: String, evolved: String, ability: String) -> String:
	var previous_slots: Dictionary = progression.get(previous, {}).get("ability_slots", {})
	var evolved_slots: Dictionary = progression.get(evolved, {}).get("ability_slots", {})
	for slot: String in previous_slots:
		if previous_slots[slot] == ability and not evolved_slots.is_empty():
			return String(evolved_slots.get(slot, evolved_slots["0"]))
	var previous_abilities: Array = progression.get(previous, {}).get("abilities", [])
	var evolved_abilities: Array = progression.get(evolved, {}).get("abilities", [])
	if not evolved_abilities.is_empty():
		var index := previous_abilities.find(ability)
		return String(evolved_abilities[index] if index >= 0 and index < evolved_abilities.size() else evolved_abilities[0])
	return String(SPECIES_DATA.get(evolved, {}).get("ability", ability))


func _read_save(path: String) -> Dictionary:
	var parsed: Variant = ProfileStore.read_json(path)
	if not parsed is Dictionary or not parsed.get("party") is Array:
		return {}
	var data: Dictionary = parsed
	var members := _validated_members(data["party"], _saved_int(data.get("version"), 1))
	if members.is_empty() and not data["party"].is_empty():
		return {}
	data["party"] = members
	return data


func _validated_members(value: Variant, version: int) -> Array:
	var members: Array = []
	if not value is Array:
		return members
	for entry: Variant in value:
		if not entry is Dictionary:
			continue
		var species: Variant = entry.get("species")
		if not species is String or species.strip_edges().is_empty():
			continue
		var mon: Dictionary = entry.duplicate()
		var starter: Dictionary = STARTERS.get(species, {})
		var growth := _growth_of(species)
		var level := _saved_int(mon.get("level"), 5, 1, 100)
		var level_xp := xp_for_level(growth, level)
		mon["level"] = level
		var limit := maxi(level_xp, xp_for_level(growth, level + 1) - 1)
		var changed_curve: bool = version == 1 and species in ["Scorbunny", "Raboot", "Cinderace", "Grookey", "Thwackey", "Rillaboom", "Yamper", "Boltund"]
		if changed_curve or (version < 3 and species in ["Seedot", "Nuzleaf"]):
			# Preserve level and progress through the old medium-fast curve.
			var old_start := xp_for_level("medium-fast", level)
			var span := maxi(1, xp_for_level("medium-fast", level + 1) - old_start)
			var earned := _saved_int(mon.get("xp"), old_start, old_start, old_start + span - 1) - old_start
			mon["xp"] = level_xp + floori(float(earned) * (limit - level_xp + 1) / span)
		else:
			mon["xp"] = _saved_int(mon.get("xp"), level_xp, level_xp, limit)
		mon["ability"] = _saved_string(mon.get("ability"), starter.get("ability", ""))
		mon["nature"] = _saved_string(mon.get("nature"), starter.get("nature", "Serious"))
		mon["moves"] = _saved_strings(mon.get("moves", starter.get("moves", [])))
		mon["evs"] = _saved_evs(mon.get("evs", starter.get("evs", {})))
		var fraction: Variant = mon.get("hp_frac")
		mon["hp_frac"] = clampf(float(fraction), 0.0, 1.0) if _is_number(fraction) else 1.0
		mon["shiny"] = _saved_bool(mon.get("shiny"))
		members.append(mon)
	return members


func _saved_evs(value: Variant) -> Dictionary:
	var evs: Dictionary = {}
	if value is Dictionary:
		for stat: String in ["hp", "atk", "def", "spa", "spd", "spe"]:
			if value.has(stat):
				evs[stat] = _saved_int(value[stat], 0, 0, 252)
	return evs


func _saved_harvests(value: Variant) -> Dictionary:
	var saved: Dictionary = {}
	if value is Dictionary:
		for key: Variant in value:
			if key is String and not key.strip_edges().is_empty():
				var count: Variant = value[key]
				if _is_number(count) and count >= 0 and count <= MAX_JSON_INTEGER and floor(count) == count:
					saved[key] = int(count)
	return saved


func _saved_strings(value: Variant) -> Array:
	var items: Array = []
	if value is Array:
		for item: Variant in value:
			if item is String and not item.strip_edges().is_empty():
				items.append(item)
	return items


func _saved_string(value: Variant, fallback: String) -> String:
	return value if value is String else fallback


func _saved_bool(value: Variant) -> bool:
	return value is bool and value


func _saved_int(value: Variant, fallback: int, minimum := 0, maximum := MAX_JSON_INTEGER) -> int:
	if not _is_number(value):
		return fallback
	return int(clampf(float(value), float(minimum), float(maximum)))


func _is_number(value: Variant) -> bool:
	return value is int or (value is float and is_finite(value))

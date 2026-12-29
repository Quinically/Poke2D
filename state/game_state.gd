extends Node
## Persistent game state shared by the overworld and battle scenes.
## Registered as the `GameState` autoload in project.godot.

const STARTERS := {
	"Scorbunny": {"type": "Fire", "ability": "Blaze", "moves": ["Tackle", "Growl"], "nature": "Jolly", "evs": {"atk": 252, "spe": 252, "hp": 4}},
	"Grookey": {"type": "Grass", "ability": "Overgrow", "moves": ["Scratch", "Growl"], "nature": "Adamant", "evs": {"atk": 252, "spe": 252, "hp": 4}},
	"Sobble": {"type": "Water", "ability": "Torrent", "moves": ["Pound", "Growl"], "nature": "Modest", "evs": {"spa": 252, "spe": 252, "hp": 4}},
}

const MoveTutor := preload("res://state/move_tutor.gd")
const STARTER_LEVEL := 5
const MAX_PARTY_SIZE := 6
const POTION_HP := 20
const PROGRESSION_PATH := "res://data/cache/progression.json"
const ROSTER_PATH := "res://data/cache/roster.json"
const SAVE_PATH := "user://save.json"
const BACKUP_PATH := "user://save.json.bak"
const TEMP_SAVE_PATH := "user://save.json.tmp"
const DEFAULT_BALL_COUNTS := {"poke": 5, "great": 0, "ultra": 0, "master": 0}
const MAX_JSON_INTEGER := 9_007_199_254_740_991

# Published base-XP yields and growth rates for the current roster
# (standard Pokedex values). "evo": [species, level] for level-up
# evolutions reachable in-game; stone evolutions (Ludicolo/Nuzleaf+) stop.
const SPECIES_DATA := {
	"Scorbunny": {"base_xp": 62, "growth": "medium-slow", "evo": ["Raboot", 16]},
	"Raboot": {"base_xp": 142, "growth": "medium-slow", "evo": ["Cinderace", 35]},
	"Cinderace": {"base_xp": 239, "growth": "medium-slow"},
	"Grookey": {"base_xp": 62, "growth": "medium-slow", "evo": ["Thwackey", 16]},
	"Thwackey": {"base_xp": 142, "growth": "medium-slow", "evo": ["Rillaboom", 35]},
	"Rillaboom": {"base_xp": 239, "growth": "medium-slow"},
	"Sobble": {"base_xp": 62, "growth": "medium-slow", "evo": ["Drizzile", 16]},
	"Drizzile": {"base_xp": 142, "growth": "medium-slow", "evo": ["Inteleon", 35]},
	"Inteleon": {"base_xp": 239, "growth": "medium-slow"},
	"Poochyena": {"base_xp": 56, "growth": "medium-fast", "evo": ["Mightyena", 18]},
	"Mightyena": {"base_xp": 147, "growth": "medium-fast"},
	"Wurmple": {"base_xp": 39, "growth": "medium-fast", "evo": ["Silcoon", 7]},
	"Silcoon": {"base_xp": 72, "growth": "medium-fast", "evo": ["Beautifly", 10]},
	"Beautifly": {"base_xp": 178, "growth": "medium-fast"},
	"Lotad": {"base_xp": 53, "growth": "medium-slow", "evo": ["Lombre", 14]},
	"Lombre": {"base_xp": 148, "growth": "medium-slow"},
	"Zigzagoon": {"base_xp": 56, "growth": "medium-fast", "evo": ["Linoone", 20]},
	"Linoone": {"base_xp": 128, "growth": "medium-fast"},
	"Ralts": {"base_xp": 40, "growth": "slow", "evo": ["Kirlia", 16]},
	"Kirlia": {"base_xp": 144, "growth": "slow", "evo": ["Gardevoir", 30]},
	"Gardevoir": {"base_xp": 259, "growth": "slow"},
	"Seedot": {"base_xp": 53, "growth": "medium-fast", "evo": ["Nuzleaf", 14]},
	"Nuzleaf": {"base_xp": 141, "growth": "medium-fast"},
	"Rookidee": {"base_xp": 53, "growth": "medium-slow", "evo": ["Corvisquire", 18]},
	"Corvisquire": {"base_xp": 144, "growth": "medium-slow", "evo": ["Corviknight", 38]},
	"Corviknight": {"base_xp": 241, "growth": "medium-slow"},
	"Yamper": {"base_xp": 56, "growth": "fast", "evo": ["Boltund", 25]},
	"Boltund": {"base_xp": 177, "growth": "fast", "ability": "Strong Jaw"},
	"Chewtle": {"base_xp": 56, "growth": "medium-fast", "evo": ["Drednaw", 22]},
	"Drednaw": {"base_xp": 177, "growth": "medium-fast"},
}


var party: Array = []  # {species, level, xp, ability, moves, nature, evs, hp_frac, shiny}
var storage: Array = []
var potions := 0
var progression: Dictionary:
	get:
		if not _progression_loaded:
			var data: Variant = _read_json(PROGRESSION_PATH)
			if data is Dictionary:
				progression = data
			_progression_loaded = true
		return progression
var pending_wild: Dictionary = {}  # wild set awaiting a battle, or {}
var pending_trainer: Dictionary = {}  # {name, team:[sets]} awaiting a trainer battle
var defeated_trainers: Array = []  # Trainer IDs with rematches unlocked.
var return_tile := Vector2i(8, 13)  # where the overworld resumes after battle
var caught_species: Array = []  # distinct species caught (critical-capture dex count)
var total_caught := 0
var ball_counts := DEFAULT_BALL_COUNTS.duplicate()
var money := 0
var has_first_badge := false
var battles_completed := 0
var harvests: Dictionary = {}
var dynamax_unlocked := false

# Intro quest: 0 = meet the Professor, 1 = (in starter choice), 2 = catch one
# for the Professor, 3 = done.
var quest_stage := 0
var quest_baseline_caught := 0

var _progression_loaded := false
var _base_hp_by_slug: Dictionary = {}


func _ready() -> void:
	if not has_test_args():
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
			mon["ability"] = _evolved_ability(from, sp, String(mon.get("ability", "")))
			notices.append("%s evolved into %s!" % [from, sp])
	return notices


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


func save_game() -> bool:
	var data := {
		"version": 2,
		"party": party,
		"storage": storage,
		"potions": potions,
		"money": money,
		"quest_stage": quest_stage,
		"quest_baseline_caught": quest_baseline_caught,
		"total_caught": total_caught,
		"caught_species": caught_species,
		"ball_counts": ball_counts,
		"has_first_badge": has_first_badge,
		"battles_completed": battles_completed,
		"harvests": harvests,
		"dynamax_unlocked": dynamax_unlocked,
		"defeated_trainers": defeated_trainers,
		"return_tile": [return_tile.x, return_tile.y],
	}
	var file := FileAccess.open(TEMP_SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(JSON.stringify(data, "", true, true))
	file.flush()
	written = written and file.get_error() == OK
	file.close()
	if not written:
		DirAccess.remove_absolute(TEMP_SAVE_PATH)
		return false
	# Keep the existing backup if the primary was already corrupt.
	if not _read_save(SAVE_PATH).is_empty() and DirAccess.rename_absolute(SAVE_PATH, BACKUP_PATH) != OK:
		DirAccess.remove_absolute(TEMP_SAVE_PATH)
		return false
	if DirAccess.rename_absolute(TEMP_SAVE_PATH, SAVE_PATH) != OK:
		DirAccess.remove_absolute(TEMP_SAVE_PATH)
		return false
	return true


func load_game() -> bool:
	var data := _read_save(SAVE_PATH)
	if data.is_empty():
		data = _read_save(BACKUP_PATH)
	if data.is_empty():
		return false
	party = data["party"]
	storage = _validated_members(data.get("storage"), _saved_int(data.get("version"), 1))
	if party.size() > MAX_PARTY_SIZE:
		storage.append_array(party.slice(MAX_PARTY_SIZE))
		party.resize(MAX_PARTY_SIZE)
	money = _saved_int(data.get("money"), 0)
	potions = _saved_int(data.get("potions"), 0)
	quest_stage = _saved_int(data.get("quest_stage"), 0, 0, 3)
	quest_baseline_caught = _saved_int(data.get("quest_baseline_caught"), 0)
	total_caught = _saved_int(data.get("total_caught"), 0)
	caught_species = _saved_strings(data.get("caught_species"))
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
	return_tile = Vector2i(8, 13)
	if tile is Array and tile.size() == 2:
		return_tile.x = _saved_int(tile[0], 8, -2_147_483_648, 2_147_483_647)
		return_tile.y = _saved_int(tile[1], 13, -2_147_483_648, 2_147_483_647)
	return true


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
		"hp_frac": clampf(hp_frac, 0.05, 1.0),
		"shiny": _saved_bool(wild_set.get("shiny")),
	})
	total_caught += 1
	if not caught_species.has(wild_set["species"]):
		caught_species.append(wild_set["species"])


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
	if potions <= 0 or index < 0 or index >= party.size():
		return false
	var mon: Dictionary = party[index]
	var fraction := float(mon.get("hp_frac", 1.0))
	if fraction <= 0.0 or fraction >= 1.0:
		return false
	var max_hp := _max_hp(mon)
	if max_hp <= 0:
		return false
	var hp := maxi(1, roundi(fraction * max_hp))
	if hp >= max_hp:
		return false
	mon["hp_frac"] = float(mini(max_hp, hp + POTION_HP)) / max_hp
	potions -= 1
	return true


func heal_party() -> void:
	for mon: Dictionary in party:
		mon["hp_frac"] = 1.0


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
			var roster: Variant = _read_json(ROSTER_PATH)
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
	var parsed: Variant = _read_json(path)
	if not parsed is Dictionary or not parsed.get("party") is Array:
		return {}
	var data: Dictionary = parsed
	var members := _validated_members(data["party"], _saved_int(data.get("version"), 1))
	if members.is_empty() and not data["party"].is_empty():
		return {}
	data["party"] = members
	return data


func _read_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var json := JSON.new()
	var error := json.parse(file.get_as_text())
	file.close()
	return json.data if error == OK else null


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
		if version == 1 and species in ["Scorbunny", "Raboot", "Cinderace", "Grookey", "Thwackey", "Rillaboom", "Yamper", "Boltund"]:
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

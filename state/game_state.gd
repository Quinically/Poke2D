extends Node
## Persistent game state shared by the overworld and battle scenes.
## Registered as the `GameState` autoload in project.godot.

const STARTERS := {
	"Scorbunny": {"type": "Fire", "ability": "Blaze", "moves": ["Ember", "Quick Attack", "Double Kick", "Agility"], "nature": "Jolly", "evs": {"atk": 252, "spe": 252, "hp": 4}},
	"Grookey": {"type": "Grass", "ability": "Overgrow", "moves": ["Razor Leaf", "Branch Poke", "Rock Tomb", "Growth"], "nature": "Adamant", "evs": {"atk": 252, "spe": 252, "hp": 4}},
	"Sobble": {"type": "Water", "ability": "Torrent", "moves": ["Water Gun", "Quick Attack", "Mud-Slap", "Growl"], "nature": "Modest", "evs": {"spa": 252, "spe": 252, "hp": 4}},
}

# Published base-XP yields and growth rates for the current roster
# (standard Pokedex values). "evo": [species, level] for level-up
# evolutions reachable in-game; stone evolutions (Ludicolo/Nuzleaf+) stop.
const SPECIES_DATA := {
	"Scorbunny": {"base_xp": 62, "growth": "medium-fast", "evo": ["Raboot", 16]},
	"Raboot": {"base_xp": 142, "growth": "medium-fast", "evo": ["Cinderace", 35]},
	"Cinderace": {"base_xp": 239, "growth": "medium-fast"},
	"Grookey": {"base_xp": 62, "growth": "medium-fast", "evo": ["Thwackey", 16]},
	"Thwackey": {"base_xp": 142, "growth": "medium-fast", "evo": ["Rillaboom", 35]},
	"Rillaboom": {"base_xp": 239, "growth": "medium-fast"},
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
	"Yamper": {"base_xp": 56, "growth": "medium-fast", "evo": ["Boltund", 25]},
	"Boltund": {"base_xp": 177, "growth": "medium-fast", "ability": "Strong Jaw"},
	"Chewtle": {"base_xp": 56, "growth": "medium-fast", "evo": ["Drednaw", 22]},
	"Drednaw": {"base_xp": 177, "growth": "medium-fast"},
}


func _growth_of(species: String) -> String:
	return String(SPECIES_DATA.get(species, {}).get("growth", "medium-fast"))


func xp_for_level(growth: String, level: int) -> int:
	var n := clampi(level, 1, 100)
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


func xp_amount(species: String, level: int, trainer_battle: bool) -> int:
	# Gen 8 yield: floor(base_yield * level / 7), trainers x1.5.
	var base := int(SPECIES_DATA.get(species, {}).get("base_xp", 50))
	var mult := 1.5 if trainer_battle else 1.0
	return maxi(1, int(floor(float(base * level) / 7.0 * mult)))


func award_xp(amount: int, exclude_names: Array) -> Array:
	# Gen 8 style: every non-fainted party member gains the full amount.
	# Returns level-up notices. Fainted-at-start mons (hp_frac 0) and mons
	# that fainted this battle (exclude_names) gain nothing.
	var notices: Array = []
	if amount <= 0:
		return notices
	for mon in party:
		var sp := String(mon.get("species", ""))
		if exclude_names.has(sp):
			continue
		if float(mon.get("hp_frac", 1.0)) <= 0.0:
			continue
		var growth := _growth_of(sp)
		var total := int(mon.get("xp", xp_for_level(growth, int(mon.get("level", 5)))))
		var old_level := int(mon.get("level", level_for_xp(sp, total)))
		total += amount
		var new_level := level_for_xp(sp, total)
		total = mini(total, xp_for_level(growth, 100))
		mon["xp"] = total
		mon["level"] = new_level
		if new_level > old_level:
			notices.append("%s grew to Lv. %d!" % [sp, new_level])
	return notices


func check_evolutions() -> Array:
	var notices: Array = []
	for mon in party:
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
			var ab := String(SPECIES_DATA.get(sp, {}).get("ability", ""))
			if ab != "":
				mon["ability"] = ab
			notices.append("%s evolved into %s!" % [from, sp])
	return notices


var party: Array = []  # {species, level, xp, ability, moves, nature, evs, hp_frac}
var pending_wild: Dictionary = {}  # wild set awaiting a battle, or {}
var pending_trainer: Dictionary = {}  # {name, team:[sets]} awaiting a trainer battle
var defeated_trainers: Array = []  # trainer ids already beaten (no rematch yet)
var return_tile := Vector2i(8, 13)  # where the overworld resumes after battle
var caught_species: Array = []  # distinct species caught (critical-capture dex count)
var total_caught := 0
var ball_counts := {"poke": 5, "great": 0, "ultra": 0, "master": 0}
var money := 0
var has_first_badge := false

# Intro quest: 0 = meet the Professor, 1 = (in starter choice), 2 = catch one
# for the Professor, 3 = done.
var quest_stage := 0
var quest_baseline_caught := 0


func add_starter(species: String) -> void:
	var d: Dictionary = STARTERS[species]
	party.append({
		"species": species,
		"level": 5,
		"xp": xp_for_level(_growth_of(species), 5),
		"ability": d["ability"],
		"moves": d["moves"].duplicate(),
		"nature": d["nature"],
		"evs": d["evs"].duplicate(),
		"hp_frac": 1.0,
	})
	if not caught_species.has(species):
		caught_species.append(species)


func starter_sets() -> Array:
	# Standalone battle-scene fallback (F6 testing before the intro quest).
	var sets: Array = []
	for species in ["Scorbunny", "Grookey", "Sobble"]:
		var d: Dictionary = STARTERS[species]
		sets.append({
			"name": species,
			"species": species,
			"ability": d["ability"],
			"moves": d["moves"],
			"nature": d["nature"],
			"evs": d["evs"],
			"level": 5,
		})
	return sets


func _ready() -> void:
	if not has_test_args():
		load_game()


func party_to_sets() -> Array:
	var sets: Array = []
	for mon in party:
		var evs_clean := {}
		for k in mon.get("evs", {}):
			evs_clean[k] = int(mon["evs"][k])
		sets.append({
			"name": mon["species"],
			"species": mon["species"],
			"ability": mon.get("ability", ""),
			"moves": mon["moves"],
			"nature": mon.get("nature", "Serious"),
			"evs": evs_clean,
			"level": int(mon.get("level", 5)),
			"hp_frac": clampf(float(mon.get("hp_frac", 1.0)), 0.0, 1.0),
		})
	return sets


const SAVE_PATH := "user://save.json"


func has_test_args() -> bool:
	var args := OS.get_cmdline_user_args()
	for a in ["--walk-test", "--story-test", "--interior-test", "--free-test", "--autoplay", "--test-battle", "--wild-test", "--trainer-test"]:
		if args.has(a):
			return true
	return false


func save_game() -> bool:
	var data := {
		"party": party,
		"money": money,
		"quest_stage": quest_stage,
		"quest_baseline_caught": quest_baseline_caught,
		"total_caught": total_caught,
		"caught_species": caught_species,
		"ball_counts": ball_counts,
		"has_first_badge": has_first_badge,
		"defeated_trainers": defeated_trainers,
		"return_tile": [return_tile.x, return_tile.y],
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return false
	var d: Dictionary = parsed
	party = d.get("party", [])
	money = int(d.get("money", 0))
	quest_stage = int(d.get("quest_stage", 0))
	quest_baseline_caught = int(d.get("quest_baseline_caught", 0))
	total_caught = int(d.get("total_caught", 0))
	caught_species = d.get("caught_species", [])
	ball_counts = d.get("ball_counts", {"poke": 5, "great": 0, "ultra": 0, "master": 0})
	has_first_badge = bool(d.get("has_first_badge", false))
	defeated_trainers = d.get("defeated_trainers", [])
	var rt: Array = d.get("return_tile", [8, 13])
	return_tile = Vector2i(int(rt[0]), int(rt[1]))
	# Migrate dev-placeholder starters (created at Lv50 or without a
	# level field before the fix) down to the story starter level.
	for mon in party:
		if STARTERS.has(mon.get("species", "")) and (not mon.has("level") or int(mon.get("level", 5)) == 50):
			mon["level"] = 5
	# Backfill XP totals for saves predating XP (xp = threshold of level).
	for mon in party:
		if not mon.has("xp"):
			mon["xp"] = xp_for_level(_growth_of(String(mon.get("species", ""))), int(mon.get("level", 5)))
	return true


func add_caught(wild_set: Dictionary, hp_frac: float) -> void:
	if wild_set.is_empty():
		return
	party.append({
		"species": wild_set["species"],
		"level": wild_set.get("level", 5),
		"xp": xp_for_level(_growth_of(String(wild_set["species"])), int(wild_set.get("level", 5))),
		"ability": wild_set.get("ability", ""),
		"moves": wild_set.get("moves", []),
		"nature": wild_set.get("nature", "Serious"),
		"evs": wild_set.get("evs", {}),
		"hp_frac": clampf(hp_frac, 0.05, 1.0),
	})
	total_caught += 1
	if not caught_species.has(wild_set["species"]):
		caught_species.append(wild_set["species"])

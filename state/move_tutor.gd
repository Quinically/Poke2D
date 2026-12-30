extends RefCounted
## Level-up learning and move recall for persistent party records.

const MAX_MOVES := 4


static func available(mon: Dictionary, progression: Dictionary) -> Array[String]:
	var result: Array[String] = []
	var equipped: Array = mon.get("moves", [])
	var species := String(mon.get("species", ""))
	var level := int(mon.get("level", 1))
	for stage: String in _evolution_line(species, progression):
		for move: String in _moves_at_levels(stage, progression, 0, level):
			if move not in equipped and move not in result:
				result.append(move)
	return result


static func teach(mon: Dictionary, progression: Dictionary, move: String, slot: int = -1) -> bool:
	var equipped: Array = mon.get("moves", [])
	if move not in available(mon, progression):
		return false
	if slot == -1 and equipped.size() < MAX_MOVES:
		equipped.append(move)
	elif slot >= 0 and slot < mini(equipped.size(), MAX_MOVES):
		equipped[slot] = move
	else:
		return false
	mon["moves"] = equipped
	return true


static func learn_on_level(
	mon: Dictionary, progression: Dictionary, old_level: int, old_species: String,
) -> Array[String]:
	var learned: Array[String] = []
	var equipped: Array = mon.get("moves", [])
	if equipped.size() >= MAX_MOVES:
		return learned

	var species := String(mon.get("species", ""))
	var level := int(mon.get("level", 1))
	var candidates: Array[String] = []
	var line := _evolution_line(species, progression)
	var previous_stage := line.find(old_species)
	# A large XP award can evolve through several stages in one batch.
	for index: int in range(previous_stage - 1, -1, -1):
		candidates.append_array(_moves_at_levels(line[index], progression, 0, 0))
	candidates.append_array(_moves_at_levels(species, progression, maxi(1, old_level + 1), level))
	for move: String in candidates:
		if equipped.size() >= MAX_MOVES:
			break
		if move not in equipped:
			equipped.append(move)
			learned.append(move)
	if not learned.is_empty():
		mon["moves"] = equipped
	return learned


static func _evolution_line(species: String, progression: Dictionary) -> Array[String]:
	var line: Array[String] = []
	while progression.has(species) and species not in line:
		line.append(species)
		species = String(progression[species].get("prevo", ""))
	return line


static func _moves_at_levels(
	species: String, progression: Dictionary, first_level: int, last_level: int,
) -> Array[String]:
	var moves: Array[String] = []
	for entry: Array in progression.get(species, {}).get("moves", []):
		var level := int(entry[0])
		if level >= first_level and level <= last_level:
			moves.append(String(entry[1]))
	return moves


## Encounter tables supply preferred moves. Only equip moves the species
## can have learned at its current level, then fill from recent level-ups.
static func encounter_moves(mon: Dictionary, progression: Dictionary) -> Array[String]:
	var eligible := _moves_at_levels(mon.species, progression, 0, int(mon.level))
	var result: Array[String] = []
	for move: String in mon.moves:
		if eligible.has(move) and not result.has(move):
			result.append(move)
	eligible.reverse()
	for move in eligible:
		if result.size() == MAX_MOVES:
			break
		if not result.has(move):
			result.append(move)
	return result

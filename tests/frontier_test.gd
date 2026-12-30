extends SceneTree
## Frontier integration test. Run with an empty XDG_DATA_HOME.

const OVERWORLD := "res://overworld/overworld.tscn"
const CARDINALS := [Vector2i.UP, Vector2i.LEFT, Vector2i.DOWN, Vector2i.RIGHT]
const ROAD_TERRAIN := ["p", "b", "t", "a"]
const NORTH_APPROACH := Vector2i(8, 39)
const SCOUT_APPROACH := Vector2i(19, 49)
const CROSSING_APPROACH := Vector2i(33, 61)
const RANGER_APPROACH := Vector2i(23, 69)
const KEEPER_APPROACH := Vector2i(34, 74)
const SUMMIT_APPROACH := Vector2i(24, 79)
const BOSS_APPROACH := Vector2i(24, 83)

var _frontier: Script
var _state: Variant
var _field: Variant
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for suffix: String in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists("user://save.json" + suffix):
			push_error("Use an empty XDG_DATA_HOME for frontier tests.")
			quit(1)
			return
	_state = root.get_node("GameState")
	_frontier = load("res://overworld/frontier.gd")
	_state.add_starter("Grookey")
	_state.quest_stage = 3
	_state.defeated_trainers = ["aurea_gym", "lia_route1"]
	_state.return_tile = NORTH_APPROACH
	change_scene_to_file(OVERWORLD)
	await scene_changed
	_field = current_scene
	_field.walk_test_running = true

	if not await _test_willowmere():
		quit(1)
		return
	if not _test_heights():
		quit(1)
		return
	if not await _test_shortcut():
		quit(1)
		return
	if _failures == 0:
		print("FRONTIER PASS")
	quit(0 if _failures == 0 else 1)


func _test_willowmere() -> bool:
	_check(_field.player_tile == NORTH_APPROACH, "Route 1 save resumes at the estuary gate")
	_field._free_step(Vector2.DOWN, float(_field.TILE) / 100.0)
	_check(_field.player_tile == NORTH_APPROACH, "Collision keeps an unbadged player off the bridge")
	_check(_path(NORTH_APPROACH, SCOUT_APPROACH).is_empty(), "No path bypasses the Grove Badge gate")
	_interact(_frontier.ESTUARY_GATE)
	_check(_field.dialogue_label.text.contains("Grove Badge"), "The estuary gate names its requirement")
	_close_dialogue()

	_state.has_first_badge = true
	_check(_field._objective().contains("Iona"), "The Grove Badge points the player to Willowmere")
	if not _check(_walk_to(SCOUT_APPROACH, true), "Willowmere's road leads from Aurea to Iona"):
		return false
	_check(_field.camera.limit_bottom == _frontier.ROWS * _field.TILE, "The camera reaches the expanded world")
	_check(_field.minimap_rect.texture.get_height() == _frontier.ROWS - _frontier.START_ROW, "The minimap shows the frontier map")
	_roll_region(Vector2i(15, 47), _frontier.WILLOWMERE_WILD, ["Wingull", "Wooloo", "Beautifly"])
	_check(_path(SCOUT_APPROACH, RANGER_APPROACH).is_empty(), "The boardwalk stays closed until Iona is beaten")
	if not _offer(_frontier.SCOUT_TILE, _frontier.GATE_SCOUT):
		return false

	var great_before := int(_state.ball_counts["great"])
	var potions_before := int(_state.potions)
	_check(_walk_to(Vector2i(16, 57)), "The lookout cache is accessible off the main trail")
	_check(_walk_to(_frontier.Survey.LOOKOUT_LANDING, true) and _walk_to(Vector2i(16, 57), true),
		"The marked lookout spur goes around the cache to the tram")
	_interact(_frontier.CACHE)
	_check(int(_state.ball_counts["great"]) == great_before + 2 and _state.potions == potions_before + 1, "The lookout cache adds Great Balls and a Potion")
	_close_dialogue()
	_interact(_frontier.CACHE)
	_check(int(_state.ball_counts["great"]) == great_before + 2 and _state.potions == potions_before + 1, "The cache can only be claimed once")
	_close_dialogue()

	_check(_walk_to(Vector2i(26, 51), true), "The marked road reaches the waystation front door")
	_state.party[0]["hp_frac"] = 0.25
	_interact(_frontier.WAYSTATION_DOOR)
	_check(_field.rest_open, "The waystation starts the shared rest sequence")
	for frame: int in range(360):
		if not _field.rest_open:
			break
		await physics_frame
	_check(is_equal_approx(float(_state.party[0]["hp_frac"]), 1.0), "The waystation restores party HP")
	_check(_state.load_game() and _state.harvests.has(_frontier.CACHE_KEY)
		and _state.return_tile == Vector2i(26, 51), "Rest autosaves the waypoint and the claimed cache")

	_check(_walk_to(CROSSING_APPROACH, true), "The marked road leads from the waystation to the boardwalk")
	_interact(Vector2i(33, _frontier.CROSSING_ROW))
	_check(_field.dialogue_label.text.contains("Iona"), "The closed boardwalk points back to Iona")
	_close_dialogue()
	_state.defeated_trainers.append(_frontier.GATE_SCOUT)
	return true


func _test_heights() -> bool:
	_check(_walk_to(_frontier.HEIGHTS_SIGN + Vector2i.DOWN, true),
		"The Heights sign is readable from the marked trail")
	_interact(_frontier.HEIGHTS_SIGN)
	_check(_field.dialogue_label.text.contains("Tidewatch Heights"), "The roadside sign identifies the Heights")
	_close_dialogue()
	if not _check(_walk_to(RANGER_APPROACH, true), "Iona's victory opens the marked road into Tidewatch Heights"):
		return false
	_roll_region(Vector2i(27, 69), _frontier.HEIGHTS_WILD, ["Mareanie", "Corvisquire", "Mightyena"])
	_check(_field._objective().contains("Orrin and Ada"), "The objective tracks both ridge marks")
	_check(_path(RANGER_APPROACH, BOSS_APPROACH).is_empty(), "No path bypasses the summit stair gate")
	if not _offer(_frontier.RANGER_TILE, _frontier.RIDGE_RANGER):
		return false
	_state.defeated_trainers.append(_frontier.RIDGE_RANGER)
	_check(_field._objective().contains("Ada"), "The remaining ridge mark is named after the first win")
	_check(_path(RANGER_APPROACH, BOSS_APPROACH).is_empty(), "One mark cannot open the summit")
	if not _check(_walk_to(KEEPER_APPROACH, true), "The ranger's trail connects to Ada's lakeside path"):
		return false
	if not _offer(_frontier.KEEPER_TILE, _frontier.LAKE_KEEPER):
		return false
	_state.defeated_trainers.append(_frontier.LAKE_KEEPER)

	_check(_walk_to(SUMMIT_APPROACH, true), "The summit stairs connect to the marked trail")
	_check(_field._objective().contains("Leader Maris"), "After both marks, the objective names Maris")
	_check(_walk_to(BOSS_APPROACH, true), "Both marks open the summit staircase to the terrace")
	if not _offer(_frontier.LEADER_TILE, _frontier.SUMMIT_LEADER):
		return false
	var payload: Dictionary = _trainer_data(_frontier.LEADER_TILE)
	_check(payload.get("gym") == true and payload["team"].size() == 3 and payload["reward"] > 0,
		"Maris's offer contains the Tide gym ID, three opponents and a prize")
	_close_dialogue()
	_check(_walk_to(_frontier.SUMMIT_LANDING), "The summit lift is reachable from Maris")
	_interact(_frontier.SUMMIT_LIFT)
	_check(_field.player_tile == _frontier.SUMMIT_LANDING and _field.dialogue_label.text.contains("Tide Badge"),
		"The lift stays closed before the Tide Badge")
	_close_dialogue()
	return true


func _test_shortcut() -> bool:
	_state.defeated_trainers.append(_frontier.SUMMIT_LEADER)
	_interact(_frontier.SUMMIT_LIFT)
	_check(_field.player_tile == _frontier.TOWN_LANDING and _state.return_tile == _frontier.TOWN_LANDING,
		"The summit lift brings the player to Route 1 and updates the save location")
	_close_dialogue()
	_check(_field._objective().contains("Tide Badge earned"), "The completed objective acknowledges the Tide Badge")
	_interact(_frontier.TOWN_LIFT)
	_check(_field.player_tile == _frontier.SUMMIT_LANDING, "The Route 1 lift runs back to the summit")
	_state.defeated_trainers.clear()
	_check(_state.load_game() and _frontier.SUMMIT_LEADER in _state.defeated_trainers
		and _frontier.LAKE_KEEPER in _state.defeated_trainers and _state.return_tile == _frontier.SUMMIT_LANDING,
		"The two badge routes and the lift destination persist on disk")
	change_scene_to_file(OVERWORLD)
	await scene_changed
	_field = current_scene
	_check(_field.player_tile == _frontier.SUMMIT_LANDING, "Reloading the scene starts at the saved summit landing")
	_check(_field.camera.get_screen_center_position().distance_to(_field.player_pos) < 2.0,
		"The camera centers on the restored frontier location immediately")
	return true


func _roll_region(tile: Vector2i, slots: Array, exclusives: Array) -> void:
	_check(_field._char_at(tile) == "g", "The encounter test starts on grass at %s" % tile)
	var old_tile: Vector2i = _field.player_tile
	_field.player_tile = tile
	var species_levels: Dictionary = {}
	for slot: Array in slots:
		species_levels[slot[0]] = slot[1]
	var visited: Dictionary = {}
	seed(91042)
	for attempt: int in range(180):
		var wild: Dictionary = _field._roll_wild()
		var species := String(wild.get("species"))
		if not _check(species_levels.get(species) == wild.get("level") and not wild["moves"].is_empty(),
			"Encounter %d uses a valid regional species and level" % attempt):
			break
		visited[species] = true
	for species: String in exclusives:
		_check(visited.has(species), "The region produces %s" % species)
	_field.player_tile = old_tile


func _trainer_data(tile: Vector2i) -> Dictionary:
	_interact(tile)
	if not _check(_field.dialogue_open and _field.dialogue_callback.is_valid(),
		"The trainer introduces themselves and offers a match"):
		return {}
	var args: Array = _field.dialogue_callback.get_bound_arguments()
	var id: String = args[0]["id"]
	_check(_field.portrait_rect.visible and _field.portrait_rect.texture != null
		and _field.portrait_rect.texture == _frontier.Portraits.texture(id)
		and _field.speaker_label.text == _frontier.TRAINERS[id]["name"],
		"%s has a matching portrait and name" % id)
	return args[0]


func _offer(tile: Vector2i, expected_id: String) -> bool:
	var payload := _trainer_data(tile)
	if not _check(payload.get("id") == expected_id and payload.get("team", []).size() >= 2,
		"%s stages a valid opponent team" % expected_id):
		return false
	_close_dialogue()
	if not _check(_field.offer_open and _state.pending_trainer.is_empty(), "Battle waits for confirmation"):
		return false
	var declined := false
	for button: Button in _field.find_children("*", "Button", true, false):
		if button.text == "Not now" and button.is_visible_in_tree():
			button.pressed.emit()
			declined = true
			break
	return _check(declined and not _field.offer_open and _state.pending_trainer.is_empty(),
		"The player can decline the trainer match and resume exploring")


func _interact(tile: Vector2i) -> void:
	var delta: Vector2i = tile - _field.player_tile
	if _check(delta in CARDINALS, "Interaction target %s is adjacent to %s" % [tile, _field.player_tile]):
		_field.facing_dir = delta
		_field._interact()


func _close_dialogue() -> void:
	if _field.dialogue_open:
		_field._advance_dialogue()


func _walk_to(destination: Vector2i, road_only := false) -> bool:
	var steps := _path(_field.player_tile, destination, road_only)
	if _field.player_tile != destination and steps.is_empty():
		return false
	for tile: Vector2i in steps:
		var direction: Vector2i = tile - _field.player_tile
		_field._free_step(Vector2(direction), float(_field.TILE) / 100.0)
		if _field.player_tile != tile:
			return false
	return true


func _path(start: Vector2i, destination: Vector2i, road_only := false) -> Array[Vector2i]:
	var open: Array[Vector2i] = [start]
	var came_from: Dictionary = {start: start}
	var cursor := 0
	while cursor < open.size() and not came_from.has(destination):
		var here := open[cursor]
		cursor += 1
		for direction: Vector2i in CARDINALS:
			var next := here + direction
			if (not came_from.has(next) and _field._is_walkable(next)
					and (not road_only or _field._char_at(next) in ROAD_TERRAIN)):
				came_from[next] = here
				open.append(next)
	var steps: Array[Vector2i] = []
	if came_from.has(destination):
		var tile := destination
		while tile != start:
			steps.push_front(tile)
			tile = came_from[tile]
	return steps


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		printerr("FRONTIER FAIL: ", message)
	return condition

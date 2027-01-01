extends SceneTree
## Tests the Willowmere survey through the overworld's walking and interaction entry points.

const OVERWORLD := "res://overworld/overworld.tscn"
const CARDINALS := [Vector2i.UP, Vector2i.LEFT, Vector2i.DOWN, Vector2i.RIGHT]
const ESTUARY_APPROACH := Vector2i(8, 39)
const BOARD_APPROACH := Vector2i(25, 51)
const SITE_APPROACHES := [Vector2i(12, 45), Vector2i(17, 57), Vector2i(33, 57)]

var _field: Variant
var _state: Variant
var _frontier: Script
var _survey: Script
var _failures := 0
var _approach_next := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for suffix: String in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists("user://save.json" + suffix):
			push_error("Use an empty XDG_DATA_HOME for survey tests.")
			quit(1)
			return
	_state = root.get_node("GameState")
	_frontier = load("res://overworld/frontier.gd")
	_survey = load("res://overworld/survey.gd")
	_state.add_starter("Grookey")
	_state.quest_stage = 3
	_state.return_tile = ESTUARY_APPROACH
	await _open_field()

	_check(_path(ESTUARY_APPROACH, BOARD_APPROACH).is_empty(), "The Grove Badge still gates the survey")
	_state.has_first_badge = true
	var great_before := int(_state.ball_counts["great"])
	var potions_before := int(_state.potions)
	var catches_before := int(_state.total_caught)
	_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("0/3"), "The noticeboard introduces the survey")
	_check(_walk_and_interact(_survey.STATION_LANDING, _survey.TRAM_STATION).contains("closed")
		and _field.player_tile == _survey.STATION_LANDING, "The tram requires a filed report")
	_check(_walk_and_interact(SITE_APPROACHES[0], _survey.SITES[0]).contains("observation logged"), "Reedbank records an observation")
	_check(_walk_and_interact(SITE_APPROACHES[0], _survey.SITES[0]).contains("already logged"), "One post counts once")

	_state.harvests.clear()
	_check(_state.load_game(), "An observation is saved immediately")
	await _open_field()
	_check(_field.player_tile == SITE_APPROACHES[0], "The save resumes at the observed post")
	_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("1/3"), "The partial report survives reload")
	_check(int(_state.ball_counts["great"]) == great_before, "Partial progress cannot pay out")

	for site: int in range(1, SITE_APPROACHES.size()):
		_check(_walk_and_interact(SITE_APPROACHES[site], _survey.SITES[site]).contains("observation logged"),
			"Observation %d is reachable without tall grass" % (site + 1))
	_check(_walk_and_interact(_survey.STATION_LANDING, _survey.TRAM_STATION).contains("closed"),
		"Completing the observations still requires reporting back")
	_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("survey filed")
		and int(_state.ball_counts["great"]) == great_before + 1, "The first report awards one Great Ball")
	_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("Wingull")
		and int(_state.ball_counts["great"]) == great_before + 1, "The initial reward can only be claimed once")

	_state.harvests.clear()
	_state.ball_counts["great"] = 0
	_check(_state.load_game() and int(_state.ball_counts["great"]) == great_before + 1,
		"The first reward survives reload")
	await _open_field()
	_check(_path(_survey.STATION_LANDING, _survey.LOOKOUT_LANDING).size() >= 15, "The tram saves a walk across Willowmere")
	_check(_walk_and_interact(_survey.STATION_LANDING, _survey.TRAM_STATION).contains("to the lookout")
		and _field.player_tile == _survey.LOOKOUT_LANDING, "The tram survives reload and takes the player to the lookout")
	_check(_walk_and_interact(_survey.LOOKOUT_LANDING, _survey.TRAM_LOOKOUT).contains("to the waystation")
		and _field.player_tile == _survey.STATION_LANDING, "The lookout tram runs in both directions")
	_check(_state.load_game() and _state.return_tile == _survey.STATION_LANDING, "The tram saves its destination")

	_check(_walk_and_interact(SITE_APPROACHES[1], _survey.SITES[1]).contains("current sighting"),
		"Only the featured site accepts the current sighting")
	_check(_walk_and_interact(SITE_APPROACHES[0], _survey.SITES[0]).contains("Sighting logged"),
		"The rotation can be completed by observing")
	_state.harvests.clear()
	_check(_state.load_game(), "A pending sighting can be reloaded")
	_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("received a Potion")
		and _state.potions == potions_before + 1, "The sighting report awards one Potion")
	_state.harvests.clear()
	_check(_state.load_game(), "The sighting payout can be reloaded")
	_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("Wooloo")
		and _state.potions == potions_before + 1, "The next sighting persists without another payout")
	for site: int in [1, 2]:
		_check(_walk_and_interact(SITE_APPROACHES[site], _survey.SITES[site]).contains("Sighting logged"),
			"The next sighting can be observed at site %d" % site)
		_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("received a Potion"),
			"The next sighting can be filed from site %d" % site)
	_check(_state.potions == potions_before + 3 and int(_state.harvests[_survey.GATHERING_LEFT_KEY]) == 5,
		"Every third report opens a rare gathering")
	_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("Wingull"), "The three sightings rotate back to Wingull")

	_check(_state.total_caught == catches_before and _state.battles_completed == 0
		and _state.pending_trainer.is_empty() and _state.pending_wild.is_empty(),
		"The survey and sightings work without battles or catches")
	_test_gathering()
	await _test_approach()
	_check(_path(BOARD_APPROACH, Vector2i(33, _frontier.HEIGHTS_ROW + 1)).is_empty(),
		"The survey shortcut does not open the boardwalk")
	_test_props()
	if _failures == 0:
		print("SURVEY PASS")
	quit(0 if _failures == 0 else 1)


func _test_gathering() -> void:
	# The player owns Grookey, so the two other partners are on offer.
	_check(_survey.gathering_options() == ["Scorbunny", "Sobble"], "Gatherings offer the partners you did not choose")
	_check(_survey._gathering_species() == "Sobble", "The second answer follows the second group")
	_field.player_tile = Vector2i(12, 47)
	var found := 0
	for encounter: int in 5:
		var wild: Dictionary = _field._roll_wild()
		if wild["species"] == "Sobble":
			found += 1
			_check(wild["moves"].size() > 0 and int(wild["level"]) >= 12, "A gathering encounter is ready to battle")
	_check(found >= 1 and int(_state.harvests[_survey.GATHERING_LEFT_KEY]) == 0, "A gathering lasts five encounters and always appears")
	_check(_survey.roll_gathering().is_empty(), "The usual encounters return afterwards")
	_field.player_tile = BOARD_APPROACH
	_field.player_pos = _field._tile_to_feet(BOARD_APPROACH)


func _test_approach() -> void:
	_approach_next = true
	_walk_and_interact(SITE_APPROACHES[0], _survey.SITES[0])
	_check(_state.pending_wild.get("species") == "Wingull" and _state.harvests.has(_survey.APPROACHED_KEY)
		and not _state.harvests.has(_survey.SIGHTING_KEY), "Approaching queues the featured Pokémon")
	_state.pending_wild = {}
	await scene_changed
	await _open_field()
	_check(_walk_and_interact(SITE_APPROACHES[0], _survey.SITES[0]).contains("moved on") and _state.pending_wild.is_empty(),
		"After approaching, the sighting can still be logged once")
	_check(_walk_and_interact(BOARD_APPROACH, _survey.BOARD).contains("received a Potion")
		and not _state.harvests.has(_survey.APPROACHED_KEY), "Filing resets the next sighting")


func _prompt() -> Node:
	for child: Node in _field.get_children():
		if child.has_signal("decided") and not child.is_queued_for_deletion():
			return child
	return null


func _open_field() -> void:
	change_scene_to_file(OVERWORLD)
	await scene_changed
	_field = current_scene
	_field.walk_test_running = true


func _test_props() -> void:
	var drawables: Array = []
	_survey.append_drawables(_field, drawables, Rect2(0, 0, _field.COLS * _field.TILE, _frontier.ROWS * _field.TILE))
	_check(drawables.size() == _survey.SITES.size() + 3, "All survey props have original pixel sprites")
	for prop: Dictionary in drawables:
		var texture: Texture2D = prop["tex"]
		_check(texture.get_size() == Vector2(16, 16), "Survey props have a 16-pixel texture")


func _walk_and_interact(approach: Vector2i, target: Vector2i) -> String:
	for tile: Vector2i in _path(_field.player_tile, approach):
		var direction: Vector2i = tile - _field.player_tile
		_field._free_step(Vector2(direction), float(_field.TILE) / 100.0)
		if not _check(_field.player_tile == tile, "Movement reaches %s" % tile):
			return ""
	if not _check(_field.player_tile == approach and target - approach in CARDINALS,
		"Interaction target %s is accessible from dry ground at %s" % [target, approach]):
		return ""
	_check(_frontier.interaction_hint(target).begins_with("E"), "Survey prop %s has an interaction hint" % target)
	_field.facing_dir = target - approach
	_field._interact()
	var lines := PackedStringArray()
	while _field.dialogue_open or _field.offer_open:
		if _field.offer_open:
			_prompt()._finish(_approach_next)
			_approach_next = false
			continue
		lines.append(String(_field.dialogue_label.text))
		_field._advance_dialogue()
	return "\n".join(lines)


func _path(start: Vector2i, destination: Vector2i) -> Array[Vector2i]:
	var open: Array[Vector2i] = [start]
	var came_from: Dictionary = {start: start}
	var cursor := 0
	while cursor < open.size() and not came_from.has(destination):
		var here := open[cursor]
		cursor += 1
		for direction: Vector2i in CARDINALS:
			var next := here + direction
			if not came_from.has(next) and _field._is_walkable(next) and _field._char_at(next) != "g":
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
		printerr("SURVEY FAIL: ", message)
	return condition

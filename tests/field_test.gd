extends SceneTree
## Field tests: regional species, Lia/badge level scaling, per-bush berry
## regrowth, save reload, and objective gates against the real overworld
## scene. Run with a fresh XDG_DATA_HOME, e.g.
##   XDG_DATA_HOME=$(mktemp -d) godot --headless --script res://tests/field_test.gd

const OVERWORLD_SCENE := "res://overworld/overworld.tscn"
const LAB_SCENE := "res://overworld/interior.tscn"
const SAVE_PATHS := ["user://save.json", "user://save.json.bak", "user://save.json.tmp"]

var _state
var _scene
var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for path: String in SAVE_PATHS:
		if FileAccess.file_exists(path):
			printerr("Run field tests with an empty XDG_DATA_HOME to isolate the save files.")
			quit(1)
			return
	_state = root.get_node("GameState")
	change_scene_to_file(OVERWORLD_SCENE)
	await scene_changed
	_scene = current_scene
	if not _expect(_scene != null and _scene.scene_file_path == OVERWORLD_SCENE, "overworld scene loads"):
		_finish()
		return
	# Direct API calls only from here on; keep the scene from walking away.
	_scene.set("walk_test_running", true)
	_test_regional_species_and_levels()
	_test_berry_regrowth()
	_test_save_reload()
	_test_objective_gates()
	_test_scenery_rendering()
	_test_aurea_roads()
	await _test_lab_exit()
	_finish()


func _finish() -> void:
	for path: String in SAVE_PATHS:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	if _failures == 0:
		print("FIELD PASS")
		quit(0)
	else:
		printerr("FIELD FAIL: %d failure(s)" % _failures)
		quit(1)


func _expect(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		printerr("FIELD FAIL: ", message)
	return condition


func _reset_state() -> void:
	_state.party = []
	_state.storage = []
	_state.pending_wild = {}
	_state.pending_trainer = {}
	_state.defeated_trainers = []
	_state.caught_species = []
	_state.total_caught = 0
	_state.money = 0
	_state.potions = 0
	_state.berries = 0
	_state.ball_counts = {"poke": 5, "great": 0, "ultra": 0, "master": 0}
	_state.has_first_badge = false
	_state.battles_completed = 0
	_state.harvests = {}
	_state.dynamax_unlocked = false
	_state.quest_stage = 3
	_state.quest_baseline_caught = 0
	_state.return_tile = Vector2i(8, 13)


# ---------------------------------------------------------------------------
# Regional species and level scaling
# ---------------------------------------------------------------------------

func _test_regional_species_and_levels() -> void:
	var town_tile := Vector2i(18, 10)     # tall grass east of the lab, y < 30
	var route_tile := Vector2i(15, 36)    # Route 1 tall grass, y >= 30
	_expect(_scene._char_at(town_tile) == "g", "town test tile is tall grass")
	_expect(_scene._char_at(route_tile) == "g", "Route 1 test tile is tall grass")

	var town_bases := _slot_bases(_scene.ROUTE102_SLOTS)
	var route_bases := _slot_bases(_scene.ROUTE1_SLOTS)
	_expect(not town_bases.is_empty() and not route_bases.is_empty(), "both regional tables are populated")
	for species: String in ["Rookidee", "Yamper", "Chewtle"]:
		_expect(route_bases.has(species), "Route 1 table has %s" % species)
		_expect(not town_bases.has(species), "town table lacks Route 1 species %s" % species)
	_expect(town_bases.has("Poochyena") and town_bases.has("Wurmple"),
		"town table keeps its Route 102 species")

	# Property check over real rolls: every roll belongs to the region the
	# player is standing in, at a table level plus the current offset.
	_reset_state()
	_scene.set("player_tile", town_tile)
	_roll_region(town_bases, 0, "town before Lia/badge")
	_scene.set("player_tile", route_tile)
	var base_offset: int = _scene._route_level_offset()
	_roll_region(route_bases, base_offset, "Route 1 before Lia/badge")

	_state.defeated_trainers = ["lia_route1"]
	var after_lia: int = _scene._route_level_offset()
	_expect(after_lia == base_offset + 1, "beating Lia raises Route 1 levels by one")
	_roll_region(route_bases, after_lia, "Route 1 after Lia")
	_scene.set("player_tile", town_tile)
	_roll_region(town_bases, 0, "town levels unchanged after Lia")

	_state.has_first_badge = true
	var after_badge: int = _scene._route_level_offset()
	_expect(after_badge == after_lia + 1, "the first badge raises Route 1 levels by one more")
	_scene.set("player_tile", route_tile)
	_roll_region(route_bases, after_badge, "Route 1 after badge")


func _slot_bases(slots: Array) -> Dictionary:
	var bases: Dictionary = {}
	for slot: Dictionary in slots:
		var species := String(slot.get("species", ""))
		if species.is_empty() or not slot.has("level"):
			continue
		if not bases.has(species):
			bases[species] = []
		bases[species].append(int(slot["level"]))
	return bases


func _roll_region(bases: Dictionary, offset: int, label: String) -> void:
	for attempt: int in range(40):
		var wild: Dictionary = _scene._roll_wild()
		var species := String(wild.get("species", ""))
		if not _expect(bases.has(species), "%s roll %d species %s is regional" % [label, attempt, species]):
			return
		var expected_levels: Array = bases[species].duplicate()
		for i: int in range(expected_levels.size()):
			expected_levels[i] = int(expected_levels[i]) + offset
		if not _expect(expected_levels.has(int(wild.get("level", -1))),
				"%s roll %d %s level matches its slot plus offset %d" % [label, attempt, species, offset]):
			return


# ---------------------------------------------------------------------------
# Berry bushes: independent regrowth after exactly 3 completed battles
# ---------------------------------------------------------------------------

func _test_berry_regrowth() -> void:
	_reset_state()
	var bushes: Array = _scene.BERRY_BUSHES
	var regrow: int = int(_scene.BERRY_REGROW_BATTLES)
	if not _expect(bushes.size() >= 2 and regrow > 0, "at least two berry bushes with regrowth configured"):
		return
	var bush_a: Vector2i = bushes[0]
	var bush_b: Vector2i = bushes[1]
	_state.battles_completed = 10
	_expect(_scene._berry_ready(bush_a) and _scene._berry_ready(bush_b), "both bushes start ripe")

	_gather(bush_a)
	_expect(_state.berries == 1 and _state.money == 0, "harvesting adds one berry to the bag")
	_expect(not _scene._berry_ready(bush_a), "harvested bush A is regrowing")
	_expect(_scene._berry_ready(bush_b), "bush B stays ripe after A is harvested")

	# B is harvested two battles later, so their clocks must differ.
	_advance_battles(regrow - 1)
	_expect(not _scene._berry_ready(bush_a), "bush A still regrowing one battle early")
	_gather(bush_b)
	_advance_battles(1)
	_expect(_scene._berry_ready(bush_a), "bush A ripe after %d completed battles" % regrow)
	_expect(not _scene._berry_ready(bush_b), "bush B still regrowing on its own clock")
	_gather(bush_a)
	_expect(_state.berries == 3 and _state.money == 0, "second harvest of A adds another berry")

	_advance_battles(regrow - 2)
	_expect(not _scene._berry_ready(bush_b), "bush B still regrowing one battle early")
	_expect(not _scene._berry_ready(bush_a), "bush A regrowing again after its second harvest")
	_advance_battles(1)
	_expect(_scene._berry_ready(bush_b), "bush B ripe after %d completed battles" % regrow)
	_gather(bush_b)
	_expect(_state.berries == 4 and _state.money == 0, "second harvest of B adds another berry")


func _gather(bush: Vector2i) -> void:
	_scene._gather_berries(bush)
	_close_dialogue()


func _advance_battles(count: int) -> void:
	_state.battles_completed += count


func _close_dialogue() -> void:
	# _gather_berries opens a one-line dialogue with no callback.
	if _scene.get("dialogue_open"):
		_scene._advance_dialogue()


# ---------------------------------------------------------------------------
# Save / reload
# ---------------------------------------------------------------------------

func _test_save_reload() -> void:
	_reset_state()
	_state.add_starter("Grookey")
	_state.add_caught({"species": "Rookidee", "level": 6, "moves": ["Peck", "Growl"]}, 0.75)
	_state.money = 4321
	_state.potions = 2
	_state.berries = 3
	_state.ball_counts = {"poke": 7, "great": 1, "ultra": 0, "master": 0}
	_state.defeated_trainers = ["lia_route1"]
	_state.has_first_badge = true
	_state.battles_completed = 7
	var bush_a: Vector2i = _scene.BERRY_BUSHES[0]
	var bush_b: Vector2i = _scene.BERRY_BUSHES[1]
	_state.harvests = {_scene._berry_key(bush_a): 5, _scene._berry_key(bush_b): 7}
	_state.quest_stage = 3
	_state.return_tile = Vector2i(15, 36)
	var expected_harvests: Dictionary = _state.harvests.duplicate()
	_expect(_state.save_game(), "save_game writes the settled field state")

	_reset_state()
	_expect(_state.party.is_empty() and _state.money == 0, "in-memory state scrambled before reload")
	_expect(_state.load_game(), "load_game restores the saved state")
	_expect(_state.party.size() == 2 and _state.party[0].species == "Grookey"
		and _state.party[1].species == "Rookidee" and int(_state.party[1].level) == 6,
		"party survives save reload")
	_expect(_state.money == 4321 and _state.potions == 2 and _state.berries == 3
		and int(_state.ball_counts.get("poke", 0)) == 7, "money and items survive save reload")
	_expect(_state.defeated_trainers == ["lia_route1"] and _state.has_first_badge
		and _state.battles_completed == 7 and _state.quest_stage == 3
		and _state.return_tile == Vector2i(15, 36), "progress flags survive save reload")
	_expect(_state.harvests == expected_harvests, "berry harvest clocks survive save reload")
	_expect(not _scene._berry_ready(bush_a) and not _scene._berry_ready(bush_b),
		"reloaded bushes are still regrowing at their saved battle counts")


# ---------------------------------------------------------------------------
# Objective gates
# ---------------------------------------------------------------------------

func _test_objective_gates() -> void:
	_reset_state()
	_state.quest_stage = 0
	_expect(String(_scene._objective()).to_lower().contains("professor"), "no party: objective points to the professor")

	_state.add_starter("Scorbunny")
	_state.quest_stage = 2
	_state.quest_baseline_caught = _state.total_caught
	_expect(String(_scene._objective()).contains("Catch a wild Pokémon"),
		"starter chosen but nothing caught: objective is to catch")
	_state.add_caught({"species": "Poochyena", "level": 3, "moves": ["Tackle"]}, 1.0)
	_expect(String(_scene._objective()).contains("Report your catch"),
		"a catch after the baseline moves the objective to the professor")

	_state.quest_stage = 3
	_state.defeated_trainers = []
	_state.has_first_badge = false
	_expect(String(_scene._objective()).contains("Lia"),
		"quest done, Lia unbeaten: objective is to challenge Lia")
	_state.defeated_trainers = ["lia_route1"]
	_expect(String(_scene._objective()).to_lower().contains("gym"),
		"Lia beaten without a badge: objective is the gym challenge")
	_state.has_first_badge = true
	_expect(String(_scene._objective()).contains("Willowmere"),
		"Grove Badge earned: objective points to Willowmere")

	# Lia herself is gated twice: unfinished quest, then unusable party.
	_state.quest_stage = 2
	_state.pending_trainer = {}
	_scene._talk_trainer()
	_expect(String(( _scene.get("dialogue_label") as Label).text).contains("finish the professor")
		and _state.pending_trainer.is_empty(), "Lia refuses battle before the catch errand is reported")
	_close_dialogue()

	_state.quest_stage = 3
	for mon: Dictionary in _state.party:
		mon["hp_frac"] = 0.0
	_scene._talk_trainer()
	_expect(String((_scene.get("dialogue_label") as Label).text).contains("Bring a partner")
		and _state.pending_trainer.is_empty(), "Lia refuses battle without a usable Pokémon")
	_close_dialogue()

	_state.heal_party()
	_state.defeated_trainers = []
	_state.has_first_badge = false
	_scene._talk_trainer()
	_expect(String((_scene.get("dialogue_label") as Label).text).contains("battle")
		and _state.pending_trainer.is_empty(),
		"gates open with a usable party; the battle starts only after her dialogue")
	# Deliberately do not advance this dialogue: its callback would leave the scene.
	_scene.set("dialogue_open", false)
	_scene.get("dialogue_panel").hide()


func _test_scenery_rendering() -> void:
	var left := {"y": 36.0, "rect": Rect2(0, -60, 80, 100)}
	var right := {"y": 36.0, "rect": Rect2(32, -60, 80, 100)}
	var player := {"y": 36.0, "rect": Rect2(0, -12, 32, 48), "depth_priority": 2}
	var drawables: Array[Dictionary] = [right, player, left]
	drawables.sort_custom(Callable(_scene, "_drawable_is_behind"))
	_expect(drawables == [left, right, player], "same-depth trees draw left to right and the player draws in front")

	var tree_sprite: Texture2D = _scene.tex["tree"]
	var walking_pose: Script = load("res://overworld/walking_pose.gd")
	var player_sprite: Texture2D = walking_pose.texture(Vector2i.DOWN, 0.0, false, false)
	var tree_rect := Rect2(0, 0, 80, 100)
	_expect(_scene._sprites_overlap(player_sprite, walking_pose.rect(Vector2(40, 58), player_sprite), tree_sprite, tree_rect),
		"opaque canopy pixels obscure the player at the tree's drawn scale")
	_expect(not _scene._sprites_overlap(player_sprite, walking_pose.rect(Vector2(0, 16), player_sprite), tree_sprite, tree_rect),
		"overlapping sprite bounds with transparent pixels leave the player clear")


func _test_aurea_roads() -> void:
	_reset_state()
	var lab_approach := Vector2i(8, 8)
	_scene.player_tile = lab_approach
	_scene.player_pos = _scene._tile_to_feet(lab_approach)
	for y: int in range(9, _scene.Frontier.START_ROW):
		if not _take_road_step(Vector2i(8, y)):
			return
	_expect(not _scene._is_walkable(Vector2i(7, 29)) and not _scene._is_walkable(Vector2i(10, 29)),
		"Route 1's fence still frames the road")
	for y: int in range(_scene.Frontier.START_ROW - 2, 26, -1):
		if not _take_road_step(Vector2i(8, y)):
			return
	for x: int in range(7, _scene.HOME_DOOR.x - 1, -1):
		if not _take_road_step(Vector2i(x, 27)):
			return
	if not _take_road_step(_scene.HOME_DOOR + Vector2i.DOWN):
		return
	_take_road_step(Vector2i(_scene.HOME_DOOR.x, 27))
	for x: int in range(_scene.HOME_DOOR.x + 1, _scene.SHOP_DOOR.x + 1):
		if not _take_road_step(Vector2i(x, 27)):
			return
	_expect(not _scene._is_walkable(_scene.SHOP_DOOR + Vector2i.LEFT),
		"the Mart wall still blocks movement")


func _take_road_step(tile: Vector2i) -> bool:
	if not _expect(_scene._char_at(tile) == "p", "visible dirt road at %s" % tile):
		return false
	var direction: Vector2i = tile - _scene.player_tile
	_scene._free_step(Vector2(direction), float(_scene.TILE) / 100.0)
	return _expect(_scene.player_tile == tile, "the player can walk along the road to %s" % tile)


func _test_lab_exit() -> void:
	var doorstep := Vector2i(8, 8)
	_scene.player_tile = doorstep
	_scene.player_pos = _scene._tile_to_feet(doorstep)
	_scene.walk_test_running = false
	_scene._free_step(Vector2.UP, float(_scene.TILE) / 100.0)
	if not _expect(await _wait_for_scene(LAB_SCENE), "walking through the lab door enters the lab"):
		return

	var lab: Variant = current_scene
	lab._free_step(Vector2.DOWN, float(lab.TILE) / 100.0)
	_expect(lab.exiting, "stepping onto the lab's exit mat starts the return to town")
	var deadline := Time.get_ticks_msec() + 3000
	var saw_empty_scene := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene == null:
			saw_empty_scene = true
		elif current_scene.scene_file_path == OVERWORLD_SCENE:
			break
	if not _expect(current_scene != null and current_scene.scene_file_path == OVERWORLD_SCENE,
			"the lab exit returns to Aurea"):
		return
	_expect(not saw_empty_scene, "the lab exit keeps the scene present through frame boundaries")
	_scene = current_scene
	_expect(_scene.player_tile == doorstep and _state.return_tile == doorstep
		and not _scene._collides(_scene.player_pos), "the player returns to the walkable lab doorstep")
	_expect(_scene.camera.get_screen_center_position().y >= _scene.player_pos.y - 1.0,
		"the outdoor camera is ready at the doorstep")
	_take_road_step(doorstep + Vector2i.DOWN)


func _wait_for_scene(path: String) -> bool:
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return true
	return false

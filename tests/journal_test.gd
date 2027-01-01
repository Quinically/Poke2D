extends SceneTree
## Field Journal tests: persistent owned-only record (incl. stored/evolved,
## legacy seeding), one-time prizes, and keyboard/mouse UI wiring.
## Run: XDG_DATA_HOME=$(mktemp -d) godot --headless --script res://tests/journal_test.gd
## Screenshot: XDG_DATA_HOME=$(mktemp -d) godot --script res://tests/journal_test.gd -- --journal-screenshot

const State := preload("res://state/game_state.gd")
const Journal := preload("res://overworld/field_journal.gd")
const SAVE_PATH := "user://save.json"
const TEST_SAVE_PATHS := [SAVE_PATH, SAVE_PATH + ".bak", SAVE_PATH + ".tmp"]

var _failures := 0
var _gs  # GameState autoload


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_gs = root.get_node_or_null("GameState")
	if _gs == null:
		printerr("JOURNAL FAIL: GameState autoload missing")
		quit(1)
		return
	for path: String in TEST_SAVE_PATHS:
		if FileAccess.file_exists(path):
			printerr("Run journal tests with an empty XDG_DATA_HOME to isolate the save files.")
			quit(1)
			return
	_test_legacy_seeding()
	_test_stored_and_evolved()
	_test_claim_once_and_save()
	await _test_ui()
	await _test_frontier_goal()
	if OS.get_cmdline_user_args().has("--journal-screenshot"):
		await _screenshot()
	_cleanup()
	if _failures == 0:
		print("JOURNAL PASS")
		quit(0)
	else:
		printerr("JOURNAL FAIL: %d failure(s)" % _failures)
		quit(1)


func _reset_autoload() -> void:
	_gs.party = []
	_gs.storage = []
	_gs.caught_species = []
	_gs.journal_species = []
	_gs.journal_claimed = []
	_gs.total_caught = 0
	_gs.potions = 0
	_gs.ball_counts = {"poke": 5, "great": 0, "ultra": 0, "master": 0}
	_gs.pending_wild = {}
	_gs.pending_trainer = {}


func _test_legacy_seeding() -> void:
	var legacy := {
		"party": [{"species": "Scorbunny", "level": 20, "moves": ["Tackle"]},
			{"species": "Corviknight", "level": 38, "moves": ["Peck"]}],
		"storage": [{"species": "Yamper", "level": 4, "moves": ["Tackle"]}],
		"caught_species": ["Scorbunny", "Rookidee"],
		"money": 600,
	}
	# No journal_species/journal_claimed keys: old save must still load.
	_expect(_write_save(JSON.stringify(legacy)), "legacy fixture written")
	var state := State.new()
	_expect(state.load_game(), "legacy save without journal keys loads")
	_expect(state.has_journal_species("Scorbunny"), "journal seeded from caught_species")
	_expect(state.has_journal_species("Rookidee"), "journal keeps pre-evolution caught species")
	_expect(state.has_journal_species("Corviknight"), "journal seeded from current evolved party form")
	_expect(state.has_journal_species("Corvisquire"), "journal records the intermediate evolution")
	_expect(state.has_journal_species("Yamper"), "journal seeded from legacy storage")
	_expect(not state.has_journal_species("Chewtle"), "unowned species is not recorded")
	_expect(state.journal_claimed.is_empty(), "legacy save defaults to no journal claims")
	_expect(not state.has_journal_species("Poochyena"), "seen-only (never caught) is not recorded")
	state.free()


func _test_stored_and_evolved() -> void:
	var state := State.new()
	state.add_starter("Sobble")
	_expect(state.has_journal_species("Sobble"), "starter is recorded")
	for i: int in range(5):
		state.add_caught({"species": "Zigzagoon", "level": 3, "moves": ["Tackle"]}, 1.0)
	state.add_caught({"species": "Chewtle", "level": 3, "moves": ["Tackle"]}, 1.0)
	_expect(state.party.size() == 6 and state.storage.size() == 1, "seventh catch overflows to storage")
	_expect(state.has_journal_species("Chewtle"), "stored catch is recorded in the journal")
	# Direct party evolution path:
	var evo := State.new()
	evo.add_caught({"species": "Rookidee", "level": 38, "moves": ["Peck"]}, 1.0)
	evo.check_evolutions()
	_expect(evo.party[0].species == "Corviknight", "Rookidee evolves twice at level 38")
	_expect(evo.has_journal_species("Rookidee") and evo.has_journal_species("Corvisquire")
		and evo.has_journal_species("Corviknight"), "journal keeps whole evolution line")
	evo.free()
	state.free()


func _test_claim_once_and_save() -> void:
	var state := State.new()
	state.add_starter("Grookey")
	_expect(state.claim_journal_prize("route1_complete_survey", 0, 2, 0), "first prize claim succeeds")
	_expect(int(state.ball_counts["great"]) == 2 and int(state.ball_counts["poke"]) == 5, "prize adds Great Balls only")
	_expect(not state.claim_journal_prize("route1_complete_survey", 0, 2, 0), "prize cannot be claimed twice")
	_expect(int(state.ball_counts["great"]) == 2, "rejected re-claim adds nothing")
	_expect(not state.claim_journal_prize("", 1, 0, 0) and state.potions == 0, "empty goal id pays nothing")
	_expect(state.claim_journal_prize("route1_first_steps", 2, 0, 0) and state.potions == 2, "potion prize pays out")
	_expect(state.save_game(), "journal state saves")
	state.journal_species = []
	state.journal_claimed = []
	state.potions = 99
	_expect(state.load_game(), "journal state reloads")
	_expect(state.has_journal_species("Grookey"), "recorded species survive save/load")
	_expect(state.has_journal_claim("route1_complete_survey") and state.has_journal_claim("route1_first_steps"),
		"claimed prizes survive save/load")
	_expect(state.potions == 2, "claimed potion prize is not re-granted on load")
	state.free()


func _test_ui() -> void:
	_reset_autoload()
	_gs.add_starter("Scorbunny")
	_gs.add_caught({"species": "Rookidee", "level": 4, "moves": ["Peck"]}, 1.0)
	_gs.add_caught({"species": "Yamper", "level": 4, "moves": ["Tackle"]}, 1.0)
	_gs.add_caught({"species": "Chewtle", "level": 4, "moves": ["Tackle"]}, 1.0)
	_gs.potions = 1
	var journal = Journal.new()
	root.add_child(journal)
	await process_frame
	await process_frame
	_expect(journal != null and not journal.is_queued_for_deletion(), "journal builds in tree")
	var panel := journal.get_node("JournalPanel") as Control
	_expect(root.get_visible_rect().encloses(panel.get_global_rect()), "journal panel fits the viewport")
	var scroll := journal.find_child("GoalScroll", true, false) as ScrollContainer
	var last_goal := _find_button(journal, "frontier_survey")
	_expect(last_goal != null and scroll.get_global_rect().encloses(last_goal.get_global_rect()),
		"all five goals including the frontier prize fit without scrolling")
	_expect(_find_button(journal, "Close") != null, "Esc/Close button exists")
	var first_button := _find_button(journal, "route1_first_steps")
	_expect(first_button != null and not first_button.disabled, "completed first-steps goal offers a claim")
	var complete_button := _find_button(journal, "route1_complete_survey")
	_expect(complete_button != null and not complete_button.disabled, "completed trio goal offers a claim")
	_expect(_find_button(journal, "aurea_commons") != null and _find_button(journal, "aurea_commons").disabled,
		"incomplete town goal is locked")

	# Mouse path: pressing the claim button grants the prize exactly once.
	var potions_before := int(_gs.potions)
	complete_button.pressed.emit()
	await process_frame
	_expect(GameState_is_claimed("route1_complete_survey"), "mouse claim records the prize")
	_expect(int(_gs.ball_counts.get("great", 0)) == 2, "mouse claim grants 2× Great Ball")
	_expect(int(_gs.potions) == potions_before, "trio prize grants no potions")
	_expect(not journal.claim_goal("route1_complete_survey"), "claiming again is rejected")
	_expect(int(_gs.ball_counts.get("great", 0)) == 2, "re-claiming a claimed prize pays nothing")
	var claimed_button := _find_button(journal, "route1_complete_survey")
	_expect(claimed_button != null and claimed_button.disabled, "claimed prize button is disabled after rebuild")

	# Keyboard path: arrows move focus, Enter/E/Z/Space activate via MenuNav.
	var rebuilt := _find_button(journal, "route1_first_steps")
	_expect(rebuilt != null and not rebuilt.disabled, "first-steps claim still available after rebuild")
	rebuilt.grab_focus()
	await process_frame
	await _key(journal, KEY_ENTER)
	await process_frame
	_expect(GameState_is_claimed("route1_first_steps"), "Enter claims the focused prize")
	_expect(int(_gs.potions) == potions_before + 2, "Enter claim grants 2× Potion")

	# Esc closes (parent relies on tree_exited to autosave/return to pause).
	var member_present := journal.is_inside_tree()
	_expect(member_present, "journal still open before Esc")
	# Check before the next frame: the instance may be freed by then.
	_key(journal, KEY_ESCAPE)
	_expect(journal.is_queued_for_deletion(), "Esc queue_free()s the journal")
	await process_frame
	_expect(not is_instance_valid(journal) or not journal.is_inside_tree(), "journal leaves the tree on close")


func _test_frontier_goal() -> void:
	_reset_autoload()
	_gs.add_starter("Grookey")
	var world := (load("res://overworld/overworld.tscn") as PackedScene).instantiate()
	root.add_child(world)
	world.set("walk_test_running", true)
	var current_tile := Vector2i(12, 13)
	world.set("player_tile", current_tile)
	world.call("_open_pause")
	var open_button := _find_button(world.get("pause_panel"), "Field Journal")
	open_button.grab_focus()
	open_button.pressed.emit()
	var journal: CanvasLayer
	for child: Node in world.get_children():
		if child is Journal:
			journal = child
			break
	_expect(journal != null, "Field Journal opens from the pause menu")
	if journal == null:
		world.queue_free()
		return
	var goal := Journal.goal_by_id("frontier_survey")
	for species: String in ["Wingull", "Wooloo"]:
		_gs.add_caught({"species": species, "level": 11, "moves": ["Tackle"]}, 1.0)
	_expect(journal.goal_progress(goal) == 2 and not journal.claim_goal("frontier_survey"),
		"frontier prize stays locked until all three species are recorded")
	_gs.add_caught({"species": "Mareanie", "level": 17, "moves": ["Peck"]}, 1.0)
	_expect(journal.claim_goal("frontier_survey"), "completed frontier survey grants a prize")
	_expect(int(_gs.ball_counts["ultra"]) == 2, "frontier prize grants 2 Ultra Balls")
	var restored := State.new()
	_expect(restored.load_game(), "claim autosaves while the journal is still open")
	_expect(restored.has_journal_claim("frontier_survey") and int(restored.ball_counts["ultra"]) == 2,
		"frontier claim and prize load together")
	_expect(restored.return_tile == current_tile, "the prize autosave records the player's current tile")
	_expect(not restored.claim_journal_prize("frontier_survey", 0, 0, 2),
		"reloading never grants the frontier prize a second time")
	restored.free()
	journal.queue_free()
	await process_frame
	world.queue_free()
	await process_frame


func GameState_is_claimed(goal_id: String) -> bool:
	return _gs.has_journal_claim(goal_id)


func _find_button(journal: Node, needle: String) -> Button:
	# Claim buttons are keyed by goal id in the journal; Close by its label.
	if needle.contains("_") and journal.get("_claim_buttons") is Dictionary:
		var map: Dictionary = journal.get("_claim_buttons")
		if map.has(needle):
			return map[needle] as Button
	for node: Node in journal.find_children("*", "BaseButton", true, false):
		var button := node as Button
		if button != null and button.text.contains(needle):
			return button
	return null


func _key(journal: Node, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	journal._input(event)
	var release := InputEventKey.new()
	release.keycode = keycode
	release.pressed = false
	journal._input(release)


func _screenshot() -> void:
	_reset_autoload()
	_gs.add_starter("Scorbunny")
	_gs.add_caught({"species": "Rookidee", "level": 4, "moves": ["Peck"]}, 1.0)
	_gs.add_caught({"species": "Yamper", "level": 4, "moves": ["Tackle"]}, 1.0)
	_gs.add_caught({"species": "Wingull", "level": 11, "moves": ["Water Gun"]}, 1.0)
	var world := (load("res://overworld/overworld.tscn") as PackedScene).instantiate()
	root.add_child(world)
	world.set("walk_test_running", true)
	var journal = Journal.new()
	root.add_child(journal)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		printerr("JOURNAL SHOT: empty frame (headless renderer?)")
		journal.queue_free()
		return
	var path := "/tmp/opencode/journal.png"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if image.save_png(path) == OK:
		print("JOURNAL SHOT ", path)
	else:
		printerr("JOURNAL SHOT: save failed")
	journal.queue_free()
	world.queue_free()
	await process_frame


func _write_save(contents: String) -> bool:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(contents)
	file.close()
	return written


func _cleanup() -> void:
	for path: String in TEST_SAVE_PATHS:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("JOURNAL FAIL: ", message)

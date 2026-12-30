extends SceneTree
## Runs after journey.gd exits, using its temporary save and the same server.

var state: Node

func _initialize() -> void:
	call_deferred("run")

func _process(_delta: float) -> bool:
	OS.delay_msec(5)
	return false

func fail_test(reason: String) -> void:
	push_error(reason)
	quit(1)

func run() -> void:
	state = root.get_node("GameState")
	if state.return_tile != Vector2i(3, 26) or state.party.size() != 2 or state.money != 2000 or state.potions != 1 or state.quest_stage != 3:
		fail_test("New game process did not resume the completed journey")
		return
	if state.party[1].species != "Scorbunny" or state.party[1].moves.slice(0, 3) != ["Tackle", "Growl", "Ember"]:
		fail_test("New game process did not resume with the learned starter moves")
		return
	if not state.set_lead(1):
		fail_test("Could not lead with the withdrawn starter")
		return

	# A seventh capture must keep its shiny flag, and the next battle must start.
	for i in 4:
		state.add_caught({"species": "Lotad", "level": 3, "moves": ["Astonish"]}, 1.0)
	state.pending_wild = {"species": "Ralts", "level": 4, "moves": ["Growl"], "shiny": true}
	state.ball_counts.master = 1
	state.party[1].hp_frac = 0.5
	change_scene_to_file("res://battle/battle.tscn")
	await scene_changed
	for i in 400:
		await create_timer(0.05).timeout
		if not current_scene.bag_button.disabled:
			break
	if current_scene.bag_button.disabled or not current_scene.enemy_sprite.texture.resource_path.contains("front-shiny/ralts"):
		fail_test("Missing shiny sprite or unavailable bag")
		return
	current_scene.fight_button.pressed.emit()
	var ember: Button = current_scene.move_buttons[2]
	if not ember.is_visible_in_tree() or ember.disabled or not ember.text.begins_with("Ember "):
		fail_test("Learned Ember did not carry over to the next battle")
		return
	current_scene.bag_button.pressed.emit()
	if not current_scene.bag_buttons[3].text.contains("100%") or current_scene.bag_buttons[2].visible:
		fail_test("Battle Bag should show guaranteed Master Ball odds and hide empty Ultra Balls")
		return
	current_scene.bag_buttons[4].pressed.emit()
	current_scene.bag_buttons[1].pressed.emit()
	for tick in 300:
		await create_timer(0.05).timeout
		if not current_scene.bag_button.disabled and state.potions == 0:
			break
	if state.potions != 0 or state.party[1].hp_frac != 1.0:
		fail_test("One potion should fully heal the injured reserve and spend one turn")
		return
	current_scene.bag_button.pressed.emit()
	if current_scene.bag_buttons[4].visible:
		fail_test("Consumed potion still shown")
		return
	current_scene.bag_buttons[3].pressed.emit()
	await scene_changed
	if state.party.size() != 6 or state.storage.size() != 1 or not state.storage[0].shiny or state.ball_counts.master != 0:
		fail_test("Seventh capture went to the wrong place")
		return
	if not state.load_game() or state.party.size() != 6 or state.storage.size() != 1 or not state.storage[0].shiny or state.ball_counts.master != 0:
		fail_test("Seventh capture did not save the shiny Pokémon and consumed Master Ball")
		return
	# A guaranteed loss with the sole usable member in a non-leading slot.
	for mon in state.party:
		mon.hp_frac = 0.0
	state.party[4].hp_frac = 0.05
	state.pending_trainer = {"id": "qa", "name": "Training", "team": [
		{"species": "Rookidee", "level": 50, "moves": ["Peck"]},
	]}
	change_scene_to_file("res://battle/battle.tscn")
	await scene_changed
	for i in 400:
		await create_timer(0.05).timeout
		if not current_scene.fight_button.disabled:
			break
	if current_scene.fight_button.disabled or current_scene.side_species.p1 != "Lotad":
		fail_test("Fainted members blocked the next battle")
		return
	current_scene.fight_button.pressed.emit()
	current_scene.move_buttons[0].pressed.emit()
	await scene_changed
	if current_scene.player_tile != Vector2i(8, 13) or state.money != 2000 or not state.party.all(func(mon): return mon.hp_frac == 1.0):
		fail_test("Defeat did not respawn with full HP and unchanged money")
		return
	if not state.load_game() or state.return_tile != Vector2i(8, 13) or state.money != 2000 or not state.party.all(func(mon): return mon.hp_frac == 1.0):
		fail_test("Defeat did not save the respawn tile, healed party, and money")
		return
	print("EDGE CASES PASS")
	quit()

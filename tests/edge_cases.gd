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
	if current_scene.bag_buttons[3].text != "Master Ball   ×1" or current_scene.bag_buttons[2].visible:
		fail_test("Battle Bag should show Master Ball stock and hide empty Ultra Balls")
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
	if not await _check_capture_pacing(current_scene):
		return
	await scene_changed
	if state.party.size() != 6 or state.storage.size() != 1 or not state.storage[0].shiny or state.ball_counts.master != 0:
		fail_test("Seventh capture went to the wrong place")
		return
	if not state.load_game() or state.party.size() != 6 or state.storage.size() != 1 or not state.storage[0].shiny or state.ball_counts.master != 0:
		fail_test("Seventh capture did not save the shiny Pokémon and consumed Master Ball")
		return
	# A guaranteed loss with the sole usable member in a non-leading slot.
	state.return_tile = Vector2i(8, 34)
	if not await _lose_battle({"id": "qa", "name": "Training", "team": [
		{"species": "Rookidee", "level": 50, "moves": ["Peck"]},
	]}, Vector2i(3, 26)):
		return

	state.has_first_badge = true
	var frontier: Script = load("res://overworld/frontier.gd")
	state.defeated_trainers.append_array([frontier.GATE_SCOUT, frontier.RIDGE_RANGER, frontier.LAKE_KEEPER])
	state.rest_at_healing_location(state.HEALING_WAYSTATION)
	if not state.save_game():
		fail_test("Could not save the waystation rest")
		return
	state.rest_at_healing_location()
	if not state.load_game() or state.last_healing_location != state.HEALING_WAYSTATION:
		fail_test("Reload did not restore the waystation checkpoint before the summit battle")
		return
	state.return_tile = Vector2i(24, 85)
	var summit: Dictionary = frontier.TRAINERS[frontier.SUMMIT_LEADER]
	var team: Array[Dictionary] = []
	for row: Array in summit.team:
		team.append(frontier._set_from_row(row))
	if not await _lose_battle({"id": frontier.SUMMIT_LEADER, "name": summit.name, "team": team,
			"gym": true, "reward": summit.reward}, Vector2i(26, 51)):
		return
	print("EDGE CASES PASS")
	quit()


func _check_capture_pacing(battle: Node) -> bool:
	var elapsed := 0.0
	var settled_at := -1.0
	var shake_starts: Array[float] = []
	var was_shaking := false
	while not battle.caught_received and elapsed < 10.0:
		await process_frame
		elapsed += battle.get_process_delta_time()
		if not battle.ball_sprite.visible or battle.enemy_sprite.visible:
			continue
		var at_rest: bool = is_zero_approx(battle.ball_sprite.rotation) and battle.ball_sprite.position == battle.BALL_REST
		if settled_at < 0.0 and at_rest and battle.dialogue_label.text == "…":
			settled_at = elapsed
		if settled_at >= 0.0 and not at_rest and not was_shaking:
			shake_starts.append(elapsed)
		was_shaking = not at_rest
	if (shake_starts.size() != 3 or settled_at < 0.0
			or shake_starts[0] - settled_at < 0.6
			or shake_starts[1] - shake_starts[0] < 0.8
			or shake_starts[2] - shake_starts[1] < 0.8
			or elapsed - shake_starts[2] < 0.8):
		fail_test("Capture should pause after settling, between all three shakes, and before the reveal")
		return false
	return true


func _lose_battle(trainer: Dictionary, respawn_tile: Vector2i) -> bool:
	var old_money: int = state.money
	for mon in state.party:
		mon.hp_frac = 0.0
	state.party[4].hp_frac = 0.05
	state.pending_trainer = trainer
	change_scene_to_file("res://battle/battle.tscn")
	await scene_changed
	for i in 400:
		await create_timer(0.05).timeout
		if not current_scene.fight_button.disabled:
			break
	if current_scene.fight_button.disabled or current_scene.side_species.p1 != "Lotad":
		fail_test("Fainted members blocked the next battle")
		return false
	for i in 400:
		if current_scene != null and current_scene.name == "Overworld":
			break
		if current_scene != null and not current_scene.fight_button.disabled:
			current_scene.fight_button.pressed.emit()
			current_scene.move_buttons[0].pressed.emit()
		await create_timer(0.05).timeout
	if (current_scene == null or current_scene.name != "Overworld"
			or current_scene.player_tile != respawn_tile or state.money != old_money
			or state.defeated_trainers.has(trainer.id)
			or not state.party.all(func(mon: Dictionary) -> bool: return mon.hp_frac == 1.0)):
		fail_test("Defeat did not respawn with full HP and unchanged money")
		return false
	state.return_tile = Vector2i.ZERO
	state.party[0].hp_frac = 0.5
	if (not state.load_game() or state.return_tile != respawn_tile or state.money != old_money
			or not state.party.all(func(mon: Dictionary) -> bool: return mon.hp_frac == 1.0)):
		fail_test("Defeat did not save the respawn tile, healed party, and money")
		return false
	return true

extends SceneTree
## Drive Godot input and scene changes with a disposable user directory.
const STARTING_MOVES := ["Tackle", "Growl"]

var state: Node
var failed := false

# Fixed-rate headless frames can run much faster than the HTTP server.
func _process(_delta: float) -> bool:
	if current_scene and current_scene.name == "Battle":
		OS.delay_msec(6)
	return false


func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error("JOURNEY FAIL: " + message)
		quit(1)

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func tap(code: Key) -> void:
	key(code, true)
	await physics_frame
	await physics_frame
	key(code, false)
	await physics_frame
	await physics_frame

func walk(code: Key, target: int) -> void:
	var horizontal := code == KEY_LEFT or code == KEY_RIGHT
	key(code, true)
	for frame in 600:
		await physics_frame
		var pos: Vector2 = current_scene.player_pos
		var inside := current_scene.name == "Interior"
		if inside:
			pos -= current_scene.ORIGIN
		var distance := absf(pos.x - target * 32 - 16 if horizontal else pos.y - target * 32 - 24)
		if distance < 2.0 or (not inside and (current_scene.encounter_pending or current_scene.shop_open)):
			key(code, false)
			await physics_frame
			return
		# A rendered window can release held inputs when it loses focus.
		if not Input.is_key_pressed(code):
			key(code, true)
	key(code, false)
	check(false, "Blocked walking to %d from %s" % [target, current_scene.player_tile])

func click(prefix: String) -> void:
	await process_frame
	await process_frame
	for button: Button in current_scene.find_children("*", "Button", true, false):
		if not button.is_visible_in_tree() or button.disabled or not button.text.begins_with(prefix):
			continue
		var point := button.get_global_rect().get_center()
		check(root.get_visible_rect().encloses(button.get_global_rect()), "Offscreen: " + prefix)
		for press in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = point
			event.pressed = press
			root.push_input(event, true)
			await process_frame
		return
	check(false, "No enabled button: " + prefix)

func rest() -> void:
	await tap(KEY_E)
	check(current_scene.rest_open, "healing animation starts")
	await create_timer(1.1).timeout
	await capture("rest")
	for frame in 180:
		if not current_scene.rest_open:
			return
		await physics_frame
	check(false, "healing animation did not end")


func talk() -> void:
	await tap(KEY_E)
	check(current_scene.dialogue_open, "Could not talk at %s" % current_scene.player_tile)
	await dismiss()

func dismiss() -> void:
	for i in 24:
		if not current_scene or current_scene.name != "Overworld" or not current_scene.dialogue_open:
			return
		await tap(KEY_E)
	check(false, "Dialogue stuck")

func capture(label: String) -> void:
	if DisplayServer.get_name() != "headless":
		# A minimized window can suppress automatic frame_post_draw signals.
		await process_frame
		RenderingServer.force_draw(false)
		var path := OS.get_environment("XDG_DATA_HOME") + "/" + label + ".png"
		check(root.get_texture().get_image().save_png(path) == OK, "Save " + label)

func start_grass_battle() -> void:
	seed(136)
	for attempt in 20:
		if current_scene.encounter_pending:
			break
		await walk(KEY_RIGHT if attempt % 2 == 0 else KEY_LEFT, 22 if attempt % 2 == 0 else 16)
	check(current_scene.encounter_pending and current_scene.grass_time >= 2.5, "grass timing")
	for frame in 80:
		if current_scene.offer_open:
			break
		await physics_frame
	check(current_scene.offer_open and state.pending_wild.is_empty(), "Preview wild encounter before committing")
	await capture("wild-offer")
	await tap(KEY_ENTER)
	if not current_scene or current_scene.name != "Battle":
		await scene_changed
	check(current_scene.name == "Battle", "wild scene")

func run() -> void:
	if OS.get_environment("POKE_QA_HOME") != OS.get_environment("XDG_DATA_HOME") or OS.get_environment("POKE_QA_HOME").is_empty() or FileAccess.file_exists("user://save.json"):
		push_error("Use a clean, isolated POKE_QA_HOME and XDG_DATA_HOME")
		quit(1)
		return
	state = root.get_node("GameState")
	change_scene_to_file("res://overworld/overworld.tscn")
	await scene_changed
	await walk(KEY_RIGHT, 10)
	await tap(KEY_UP)
	await talk()
	await capture("starter")
	await click("Scorbunny")
	await dismiss()
	check(state.party.size() == 1 and state.party[0].level == 5, "starter")
	check(state.party[0].moves == STARTING_MOVES, "Scorbunny should start with Tackle and Growl")
	check(state.load_game() and state.party.size() == 1 and state.party[0].moves == STARTING_MOVES
		and state.quest_stage == 2 and state.return_tile == current_scene.player_tile,
		"Starter selection did not save the new partner and quest stage")
	await tap(KEY_ESCAPE)
	await click("Save")
	check(state.load_game() and state.return_tile == current_scene.player_tile, "Reload did not restore the saved tile")
	await tap(KEY_ESCAPE)
	await walk(KEY_RIGHT, 16)
	await walk(KEY_UP, 10)
	await start_grass_battle()
	await battle(true, "wild")
	check(state.total_caught == 1 and state.party.size() == 2 and state.party[0].xp > 135, "catch and XP")
	check(state.load_game() and state.total_caught == 1 and state.party.size() == 2 and state.party[0].xp > 135,
		"The wild battle did not save the catch and XP")
	await walk(KEY_LEFT, 16)
	await start_grass_battle()
	await battle(false)
	check(state.party[0].level == 6 and state.party[0].moves == ["Tackle", "Growl", "Ember"],
		"Scorbunny did not learn Ember at level six")
	await walk(KEY_LEFT, 14)
	await walk(KEY_DOWN, 13)
	await walk(KEY_LEFT, 10)
	await tap(KEY_UP)
	await talk()
	check(state.money == 2000 and state.quest_stage == 3, "quest reward")
	await walk(KEY_DOWN, 20)
	await walk(KEY_RIGHT, 31)
	await walk(KEY_DOWN, 21)
	await walk(KEY_RIGHT, 38)
	await walk(KEY_DOWN, 27)
	await walk(KEY_LEFT, 32)
	await walk(KEY_UP, 26)
	check(current_scene.shop_open, "shop entrance")
	await capture("shop")
	await click("Potion")
	check(state.money == 1700 and state.potions == 1, "potion purchase")
	await click("Leave")
	await walk(KEY_DOWN, 28)
	await walk(KEY_LEFT, 29)
	await walk(KEY_UP, 27)
	await walk(KEY_LEFT, 8)
	await walk(KEY_UP, 26)
	await walk(KEY_LEFT, 3)
	await tap(KEY_UP)
	await rest()
	await walk(KEY_RIGHT, 8)
	await walk(KEY_DOWN, 35)
	await tap(KEY_RIGHT)
	await talk()
	check(current_scene.offer_open, "Lia waits for consent")
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(not current_scene.offer_open and state.pending_trainer.is_empty(), "Decline Lia with arrows")
	await talk()
	await capture("trainer-offer")
	await tap(KEY_RIGHT)
	await tap(KEY_LEFT)
	await tap(KEY_ENTER)
	if not current_scene or current_scene.name != "Battle":
		await scene_changed
	await battle(false, "trainer")
	check(state.has_usable_party() and state.money == 2000 and state.defeated_trainers.has("lia_route1"), "trainer payout and usable team")
	check(state.load_game() and state.money == 2000 and state.defeated_trainers.has("lia_route1"),
		"Lia's battle did not save the result and payout")
	check(state.party[0].level >= 6 and state.party[0].moves.slice(0, 3) == ["Tackle", "Growl", "Ember"],
		"Scorbunny did not learn Ember during the early battles")
	if current_scene.player_tile.y > 26:
		await walk(KEY_UP, 26)
	else:
		await walk(KEY_DOWN, 26)
	await walk(KEY_LEFT, 3)
	await tap(KEY_UP)
	await rest()
	for member in state.party:
		check(member.hp_frac == 1.0, "home healing")
	await tap(KEY_ESCAPE)
	await click("Party")
	await capture("party")
	await click("Learn moves")
	await click("Cancel")
	var learned_moves: Array = state.party[0].moves.duplicate()
	await click("Deposit")
	check(state.storage.size() == 1 and state.party.size() == 1 and state.storage[0].moves == learned_moves, "deposit")
	await click("Withdraw")
	check(state.storage.is_empty() and state.party.size() == 2 and state.party[1].moves == learned_moves, "withdraw")
	await tap(KEY_ESCAPE)
	check(state.load_game() and state.party.size() == 2 and state.party[1].moves == learned_moves,
		"Closing the PC did not save the withdrawn Pokémon and its moves")
	await click("Save")
	check(state.load_game() and state.total_caught == 1 and state.potions == 1, "persistent party and items")
	check(state.party[1].moves == learned_moves, "Save did not restore learned moves")
	change_scene_to_file("res://overworld/overworld.tscn")
	await scene_changed
	check(current_scene.player_tile == Vector2i(3, 26), "resume at home")
	await walk(KEY_RIGHT, 8)
	await walk(KEY_UP, 8)
	await tap(KEY_UP)
	await tap(KEY_E)
	if not current_scene or current_scene.name != "Interior":
		await scene_changed
	check(current_scene.name == "Interior", "Enter lab")
	await walk(KEY_LEFT, 3)
	await walk(KEY_UP, 3)
	await tap(KEY_UP)
	await tap(KEY_E)
	check(current_scene.terminal_open, "Use the visible lab PC")
	await tap(KEY_ESCAPE)
	check(not current_scene.terminal_open, "Close the lab PC")
	if not failed:
		if DisplayServer.get_name() != "headless":
			await root.get_node("GameAudio").stop_for_exit()
		print("JOURNEY PASS")
		quit()

func battle(catching: bool, screenshot := "") -> void:
	var checked_moves := false
	for tick in 3000:
		await create_timer(0.04).timeout
		if not current_scene:
			continue
		if current_scene.name == "Overworld":
			return
		if current_scene.interrupted:
			check(false, "Connection interrupted")
			return
		if current_scene.party_panel.visible:
			for member in current_scene.party_buttons:
				if member.visible and not member.disabled:
					await click(member.text)
					break
		elif not current_scene.fight_button.disabled:
			if not checked_moves or not catching:
				await click("FIGHT")
				check(not current_scene.dynamax_check.is_visible_in_tree(), "Dynamax available before receiving the band")
			if not checked_moves:
				if catching:
					var equipped: Array = []
					for move: Button in current_scene.move_buttons:
						if move.is_visible_in_tree():
							equipped.append(move.text.get_slice("   PP", 0))
					check(equipped == STARTING_MOVES, "The first battle did not show the two starter moves")
					await click("Back")
				if not screenshot.is_empty():
					await capture(screenshot)
				checked_moves = true
			if catching:
				await click("BAG")
				await capture("battle-bag")
				await click("Poké Ball")
			elif current_scene.move_buttons[2].visible and current_scene.move_buttons[2].text.begins_with("Ember"):
				await click("Ember")
			else:
				for move in current_scene.move_buttons:
					if move.visible and not move.disabled:
						await click(move.text)
						break
	check(false, "Battle stuck")

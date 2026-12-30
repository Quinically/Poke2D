extends SceneTree
## Exercise menu input and profile switching in a disposable Godot user folder.

const MENU := "res://overworld/start_menu.tscn"
var state: Node
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var home := OS.get_environment("POKE_QA_HOME")
	if home.is_empty() or home != OS.get_environment("XDG_DATA_HOME"):
		push_error("Use an isolated POKE_QA_HOME and XDG_DATA_HOME")
		quit(1)
		return
	state = root.get_node("GameState")
	if not state.list_profiles().is_empty():
		push_error("Start menu test requires a fresh save directory")
		quit(1)
		return
	change_scene_to_file(MENU)
	await scene_changed
	await _capture("welcome")
	_check(_focused("New Game"), "A fresh launch focuses New Game")
	await _tap(KEY_ENTER)
	_check(current_scene.name_input.has_focus(), "The name field gets keyboard focus")
	await _tap(KEY_ENTER)
	_check(current_scene.editing and not current_scene.feedback.text.is_empty(), "Blank names show feedback")
	await _tap(KEY_ESCAPE)
	_check(not current_scene.editing and state.list_profiles().is_empty(), "Cancelling creates no save")
	await _tap(KEY_ENTER)
	current_scene.name_input.text = "Alex"
	await _capture("create")
	await _tap(KEY_ENTER)
	if not _check(current_scene.name == "Overworld" and state.profile_name == "Alex", "Alex starts in town"):
		quit(1)
		return
	state.add_starter("Scorbunny")
	state.quest_stage = 2
	state.money = 745
	await _switch_player()
	await _tap(KEY_DOWN)
	_check(_focused("New Game"), "Down moves to New Game")
	await _tap(KEY_ENTER)
	current_scene.name_input.text = "alex"
	await _tap(KEY_ENTER)
	_check(current_scene.editing and not current_scene.feedback.text.is_empty(), "Duplicate names cannot replace a save")
	current_scene.name_input.text = "Mark"
	await _tap(KEY_ENTER)
	if not _check(current_scene.name == "Overworld" and state.profile_name == "Mark", "Mark starts in town"):
		quit(1)
		return
	_check(state.party.is_empty() and state.money == 0 and state.quest_stage == 0, "Mark has a fresh party and wallet")
	state.add_starter("Sobble")
	state.quest_stage = 2
	state.money = 48
	_check(state.autosave(), "Autosave for Mark")
	await _switch_player()
	await _capture("two-players")
	var saves: Array = state.list_profiles()
	_check(saves.size() == 2 and saves[0].name == "Alex" and saves[1].name == "Mark", "Slot order stays stable")
	await _tap(KEY_ENTER)
	_check(state.profile_name == "Alex" and state.money == 745 and state.party[0].species == "Scorbunny", "Load first slot")
	await _switch_player()
	await _tap(KEY_DOWN)
	await _tap(KEY_RIGHT)
	_check(_focused("Rename"), "Right opens the rename option for slot two")
	await _tap(KEY_ENTER)
	current_scene.name_input.text = "Marcus"
	await _tap(KEY_ENTER)
	_check(state.list_profiles()[1].name == "Marcus", "Rename preserves order")
	await _tap(KEY_ENTER)
	_check(state.profile_name == "Marcus" and state.money == 48 and state.party[0].species == "Sobble", "Mark's data survives a rename")
	_check(state.create_profile("Willow") and state.create_profile("Emery"), "Additional trainer slots")
	await _switch_player()
	await _capture("full-page")
	await _tap(KEY_UP)
	await _tap(KEY_ENTER)
	_check(current_scene.page == 1, "More trainers remain reachable with arrows")
	await _tap(KEY_ENTER)
	_check(state.profile_name == "Emery", "Load on a later page")
	if DisplayServer.get_name() != "headless":
		await root.get_node("GameAudio").stop_for_exit()
	if failures == 0:
		print("START MENU PASS")
	quit(0 if failures == 0 else 1)


func _switch_player() -> void:
	await _tap(KEY_ESCAPE)
	_check(current_scene.pause_panel.visible, "Esc opens the field menu")
	for i in 6:
		await _tap(KEY_DOWN)
	_check(_focused("Switch Player"), "Keyboard reaches Save & Switch Player")
	await _capture("switch")
	await _tap(KEY_ENTER)
	_check(current_scene.name == "StartMenu", "Switch returns to the start menu")


func _check(ok: bool, message: String) -> bool:
	if not ok:
		failures += 1
		push_error("Start menu test failed: " + message)
	return ok


func _capture(label: String) -> void:
	if DisplayServer.get_name() != "headless":
		await process_frame
		RenderingServer.force_draw(false)
		root.get_texture().get_image().save_png(OS.get_environment("POKE_QA_HOME") + "/" + label + ".png")


func _focused(part: String) -> bool:
	var focus := root.gui_get_focus_owner()
	return focus is Button and focus.text.contains(part)


func _tap(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await physics_frame
		await physics_frame
		await process_frame

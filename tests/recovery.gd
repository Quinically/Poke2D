extends SceneTree
## The test runner gives us the port of a stopped server.
func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var state := root.get_node("GameState")
	state.add_starter("Sobble")
	state.pending_wild = {"species": "Ralts", "level": 4, "moves": ["Growl"]}
	change_scene_to_file("res://battle/battle.tscn")
	await scene_changed
	for i in 160:
		await create_timer(0.1).timeout
		for popup: AcceptDialog in current_scene.find_children("*", "AcceptDialog", true, false):
			if not popup.visible:
				continue
			popup.get_ok_button().pressed.emit()
			await scene_changed
			if current_scene.name == "Overworld" and state.pending_wild.is_empty() and state.party.size() == 1 and state.ball_counts.poke == 5:
				print("RECOVERY PASS")
				quit()
				return
			break
	push_error("Cannot leave a disconnected battle")
	quit(1)

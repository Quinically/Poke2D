extends SceneTree
## Run with an empty, disposable XDG_DATA_HOME.

const State := preload("res://state/game_state.gd")
const Store := preload("res://state/profile_store.gd")

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var state := root.get_node("GameState") as State
	if (OS.get_environment("XDG_DATA_HOME").is_empty()
			or not state.list_profiles().is_empty()
			or DirAccess.dir_exists_absolute("user://profiles")):
		printerr("Use an empty, disposable XDG_DATA_HOME for profile tests.")
		quit(1)
		return

	var legacy := '{"party":[{"species":"Sobble","level":12}],"money":80,"total_caught":4}'
	var legacy_backup := '{"party":[],"money":52}'
	if not _expect(_write(State.SAVE_PATH, legacy) and _write(State.BACKUP_PATH, legacy_backup),
			"Legacy fixtures can be written"):
		quit(1)
		return
	var fresh_instance := State.new()
	root.add_child(fresh_instance)
	_expect(fresh_instance.party.is_empty() and fresh_instance.profile_name.is_empty(),
		"Startup leaves the legacy save unselected")
	var defaults := fresh_instance._save_data()
	fresh_instance.free()
	_expect(_profile(state, Store.LEGACY_ID) == {
		"id": "legacy", "name": "Trainer", "badges": 0, "caught": 4, "lead": "Sobble",
		"level": 12, "saved_at": FileAccess.get_modified_time(State.SAVE_PATH), "valid": true,
	}, "The legacy summary reads the save without activating it")

	_test_profiles(state, defaults)
	_expect(FileAccess.get_file_as_string(State.SAVE_PATH) == legacy
		and FileAccess.get_file_as_string(State.BACKUP_PATH) == legacy_backup,
		"Named profile operations leave both legacy files intact")
	_expect(state.rename_profile(Store.LEGACY_ID, " Veteran "), "The legacy profile can be renamed")
	_expect(FileAccess.get_file_as_string(State.SAVE_PATH) == legacy
		and FileAccess.get_file_as_string(State.BACKUP_PATH) == legacy_backup,
		"Renaming the legacy slot leaves its progress files intact")
	_expect(state.load_profile(Store.LEGACY_ID) and state.profile_name == "Veteran"
		and state.money == 80, "Selecting legacy resumes progress and reads its new name")
	state.money = 81
	_expect(state.save_game() and FileAccess.get_file_as_string(State.BACKUP_PATH) == legacy
		and state.load_game() and state.money == 81, "Saving legacy rotates its original backup")
	_expect(DirAccess.remove_absolute(State.SAVE_PATH) == OK, "Can simulate a missing legacy primary")
	_expect(_profile(state, Store.LEGACY_ID).valid and state.load_game() and state.money == 80,
		"A backup-only legacy slot stays visible and recoverable")
	print("Profile tests: %d failure(s)" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_profiles(state: State, defaults: Dictionary) -> void:
	_expect(not state.create_profile(" \t ") and not state.profile_error.is_empty(),
		"Blank names are rejected")
	_expect(not state.create_profile("12345678901234567"), "Names longer than 16 characters are rejected")
	_expect(not state.create_profile(" trainer "), "Legacy's name participates in duplicate checks")
	if not _expect(state.create_profile("  First  "), "Create a trimmed named profile"):
		return
	var first_id := _last_id(state)
	_expect(state.profile_name == "First" and state.profile_error.is_empty()
		and _profile(state, first_id).get("valid") == true
		and int(_profile(state, first_id).get("saved_at", 0)) > 0,
		"Creation immediately persists and activates a fresh profile")
	_expect(not state.create_profile("fIrSt"), "Case differences do not bypass duplicate checks")

	state.add_starter("Grookey")
	state.add_caught({"species": "Rookidee", "level": 8}, 1.0)
	state.defeated_trainers = ["tide_gym"]
	state.has_first_badge = true
	state.money = 88
	state.potions = 3
	state.ball_counts["great"] = 2
	state.journal_claimed = ["first_catch"]
	state.harvests = {"berry": 2}
	state.quest_stage = 3
	state.return_tile = Vector2i(23, 45)
	_expect(state.autosave(), "The active named profile receives autosaves")
	state.money = 99
	_expect(state.save_game(), "Saving again retains the previous named save as a backup")
	state.pending_wild = {"species": "Poochyena"}
	state.pending_trainer = {"name": "Trainer"}
	if not _expect(state.create_profile(" ../Other "), "Display names with path characters remain names"):
		return
	var second_id := _last_id(state)
	_expect(state._save_data() == defaults and state.pending_wild.is_empty()
		and state.pending_trainer.is_empty(), "Creation clears persistent progress and pending battles")
	_expect(state.list_profiles().map(func(profile: Dictionary) -> String: return profile["id"])
		== [Store.LEGACY_ID, first_id, second_id], "Legacy comes first, then profiles in creation order")
	var preview := _profile(state, first_id)
	_expect(preview.get("badges") == 2 and preview.get("caught") == 1
		and preview.get("lead") == "Grookey" and preview.get("level") == 5,
		"The profile summary shows badges, catches, and lead from disk")
	_expect(not state.rename_profile(second_id, "FIRST"), "Rename checks duplicates across slots")
	_expect(state.rename_profile(second_id, "1234567890123456")
		and state.profile_name == "1234567890123456", "An active rename accepts 16 characters and updates the display name")
	_expect(state.rename_profile(first_id, "fIRST") and state.profile_name == "1234567890123456",
		"Case-only renames work and inactive renames preserve the selected name")
	_expect(not state.load_profile("../save.json") and not state.rename_profile("../save.json", "Escape"),
		"Unknown IDs cannot target files")

	state.pending_wild = {"species": "Poochyena"}
	_expect(state.load_profile(first_id) and state.profile_name == "fIRST" and state.money == 99
		and state.potions == 3 and state.pending_wild.is_empty(), "Named loads restore progress and clear transient state")
	_expect(state.load_profile(second_id) and state._save_data() == defaults,
		"Switching back restores the second profile's isolated defaults")
	_test_recovery(state, first_id, second_id)


func _test_recovery(state: State, first_id: String, second_id: String) -> void:
	var first_path := Store.save_path(first_id)
	var first_backup := first_path + ".bak"
	var second_path := Store.save_path(second_id)
	var second_backup := second_path + ".bak"
	_expect(_write(first_path, "corrupt"), "Can simulate a corrupted named primary")
	_expect(_profile(state, first_id).get("valid") == true and state.load_profile(first_id)
		and state.money == 88, "A corrupt primary falls back to its own backup")
	var backup := FileAccess.get_file_as_string(first_backup)
	state.money = 100
	_expect(state.save_game() and FileAccess.get_file_as_string(first_backup) == backup,
		"Saving after recovery keeps the good backup")
	_expect(state.load_profile(second_id), "The other profile loads independently")
	_expect(_write(first_path, "corrupt") and _write(first_backup, '{"party":{}}'),
		"Can simulate corruption in both copies")
	state.money = 44
	state.pending_trainer = {"name": "Unsettled"}
	_expect(_profile(state, first_id).get("valid") == false and not state.load_profile(first_id)
		and state.money == 44 and state.profile_name == "1234567890123456"
		and state.pending_trainer.has("name"), "An unreadable profile preserves the active state")
	var second_save := FileAccess.get_file_as_string(second_path)
	_expect(DirAccess.make_dir_absolute(second_backup) == OK, "Can simulate backup write failure")
	_expect(not state.save_game() and FileAccess.get_file_as_string(second_path) == second_save,
		"A failed save keeps the previous primary intact")
	_expect(DirAccess.remove_absolute(second_backup) == OK, "Can remove the backup obstacle")
	_expect(_write("user://profiles/3", "blocked"), "Can simulate a profile creation failure")
	_expect(not state.create_profile("Blocked") and state.money == 44
		and state.profile_name == "1234567890123456" and state.list_profiles().size() == 3,
		"Failed creation leaves the previous active state and lists no partial profile")
	_expect(state.save_game() and state.load_game() and state.money == 44,
		"After failed operations, the original active profile can still save")


func _last_id(state: State) -> String:
	var profiles := state.list_profiles()
	return profiles.back().get("id", "") if not profiles.is_empty() else ""


func _profile(state: State, id: String) -> Dictionary:
	for profile: Dictionary in state.list_profiles():
		if profile["id"] == id:
			return profile
	return {}


func _write(path: String, contents: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(contents)
	file.close()
	return written


func _expect(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		printerr(message)
	return condition

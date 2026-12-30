extends RefCounted
## Filesystem layout for named profiles and the original single save.

const LEGACY_ID := "legacy"
const LEGACY_SAVE_PATH := "user://save.json"
const DEFAULT_NAME := "Trainer"
const MAX_NAME_LENGTH := 16
const _LEGACY_NAME_PATH := "user://legacy_profile.json"
const _PROFILES_PATH := "user://profiles"
const _SAVE_FILENAME := "save.json"
const _NAME_FILENAME := "profile.json"
const _MAX_ID := 999_999_999


static func ids() -> Array[String]:
	var result: Array[String] = []
	if FileAccess.file_exists(LEGACY_SAVE_PATH) or FileAccess.file_exists(LEGACY_SAVE_PATH + ".bak"):
		result.append(LEGACY_ID)
	for number: int in _profile_numbers():
		result.append(str(number))
	return result


static func save_path(id: String) -> String:
	if id == LEGACY_ID:
		return LEGACY_SAVE_PATH
	return _PROFILES_PATH.path_join(id).path_join(_SAVE_FILENAME)


static func display_name(id: String) -> String:
	var data: Variant = read_json(_name_path(id))
	if data is Dictionary and data.get("name") is String:
		var saved_name: String = data["name"].strip_edges()
		if not saved_name.is_empty() and saved_name.length() <= MAX_NAME_LENGTH:
			return saved_name
	return DEFAULT_NAME if id == LEGACY_ID else "Player %s" % id


static func create(profile_name: String, data: Dictionary) -> String:
	var numbers := _profile_numbers()
	var previous := 0 if numbers.is_empty() else numbers[-1]
	if previous >= _MAX_ID or DirAccess.make_dir_recursive_absolute(_PROFILES_PATH) != OK:
		return ""
	var id := str(previous + 1)
	var path := _PROFILES_PATH.path_join(id)
	# Publish the name and the first save together.
	var staging := _temporary_path(path)
	if DirAccess.make_dir_absolute(staging) != OK:
		return ""
	var staged_save := staging.path_join(_SAVE_FILENAME)
	var staged_name := staging.path_join(_NAME_FILENAME)
	if (_write_json(staged_save, data)
			and _write_json(staged_name, {"name": profile_name})
			and DirAccess.rename_absolute(staging, path) == OK):
		return id
	DirAccess.remove_absolute(staged_save)
	DirAccess.remove_absolute(staged_name)
	DirAccess.remove_absolute(staging)
	return ""


static func rename_profile(id: String, profile_name: String) -> bool:
	var path := _name_path(id)
	var staging := _temporary_path(path)
	if _write_json(staging, {"name": profile_name}) and DirAccess.rename_absolute(staging, path) == OK:
		return true
	DirAccess.remove_absolute(staging)
	return false


static func write_save(path: String, data: Dictionary, primary_is_valid: bool) -> bool:
	var staging := _temporary_path(path)
	if not _write_json(staging, data):
		DirAccess.remove_absolute(staging)
		return false
	# A corrupt primary must never replace a recoverable backup.
	if primary_is_valid:
		var backup := path + ".bak"
		var staged_backup := _temporary_path(backup)
		if (DirAccess.copy_absolute(path, staged_backup) != OK
				or DirAccess.rename_absolute(staged_backup, backup) != OK):
			DirAccess.remove_absolute(staged_backup)
			DirAccess.remove_absolute(staging)
			return false
	if DirAccess.rename_absolute(staging, path) != OK:
		DirAccess.remove_absolute(staging)
		return false
	return true


static func read_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var json := JSON.new()
	var error := json.parse(file.get_as_text())
	file.close()
	return json.data if error == OK else null


static func _profile_numbers() -> Array[int]:
	var result: Array[int] = []
	var directory := DirAccess.open(_PROFILES_PATH)
	if directory == null:
		return result
	for folder: String in directory.get_directories():
		if not folder.is_valid_int():
			continue
		var number := int(folder)
		if number > 0 and number <= _MAX_ID and folder == str(number):
			result.append(number)
	result.sort()
	return result


static func _name_path(id: String) -> String:
	if id == LEGACY_ID:
		return _LEGACY_NAME_PATH
	return _PROFILES_PATH.path_join(id).path_join(_NAME_FILENAME)


static func _temporary_path(path: String) -> String:
	return "%s.tmp.%d.%d" % [path, OS.get_process_id(), Time.get_ticks_usec()]


static func _write_json(path: String, data: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(JSON.stringify(data, "", true, true))
	file.flush()
	written = written and file.get_error() == OK
	file.close()
	return written

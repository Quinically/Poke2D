extends SceneTree
## XDG_DATA_HOME=$(mktemp -d) godot --headless --script res://tests/economy_test.gd

const Catalog := preload("res://state/item_catalog.gd")
const SAVE_PATH := "user://save.json"

var _state: Node
var _field: Node
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if OS.get_environment("XDG_DATA_HOME").is_empty() or FileAccess.file_exists(SAVE_PATH) or FileAccess.file_exists(SAVE_PATH + ".bak"):
		printerr("Run economy tests with an empty XDG_DATA_HOME.")
		quit(1)
		return
	_state = root.get_node("GameState")
	_state.add_starter("Scorbunny")
	_state.add_starter("Grookey")
	_state.money = 2500
	change_scene_to_file("res://overworld/overworld.tscn")
	await scene_changed
	_field = current_scene
	await _test_mart()
	await _test_bag()
	_test_save_reload()
	if _failures == 0:
		print("ECONOMY PASS")
	quit(0 if _failures == 0 else 1)


func _test_mart() -> void:
	_field._gather_berries(_field.BERRY_BUSHES[0])
	_field._advance_dialogue()
	_expect(_state.item_count("berry") == 1 and _state.money == 2500, "Harvest adds a berry without changing the wallet")

	_field._open_shop()
	await process_frame
	for item_id: String in Catalog.SHOP_ITEMS:
		_expect(_has_icon(item_id), "Buy lists %s with an icon" % Catalog.title(item_id))
	_expect(_row("berry") == null, "The Mart buys berries")
	_expect(root.gui_get_focus_owner() == _row("potion"), "Buy begins on Potion")
	await _click(_row("potion"))
	_expect(_state.money == 2200 and _state.potions == 1, "Potion purchase still costs ₽300")
	await _click(_row("super_potion"))
	_expect(_state.money == 1500 and _state.item_count("super_potion") == 1, "Super Potion purchase updates the wallet and Bag")
	await _click(_row("revive"))
	_expect(_state.money == 0 and _state.item_count("revive") == 1, "Revive purchase updates the wallet and Bag")
	_expect(_row("potion").disabled and not _state.buy_item("potion"), "An unaffordable item stays disabled")

	await _tap(KEY_TAB)
	_expect(_has_icon("berry") and _row("master") == null, "Sell shows stocked items with icons")
	await _click(_row("berry"))
	_expect(_state.money == 150 and _state.berries == 0 and _row("berry") == null, "Selling one berry pays ₽150 and removes the empty row")
	_expect(not _state.sell_item("berry") and _state.money == 150, "An empty item count cannot be sold")
	await _tap(KEY_ESCAPE)
	_expect(not _field.shop_open and not _field.shop_panel.visible, "Escape closes the shop")


func _test_bag() -> void:
	_field._gather_berries(_field.BERRY_BUSHES[1])
	_field._advance_dialogue()
	_state.add_item("great")
	_state.add_item("master")
	_state.party[0].level = 50
	_state.party[0].hp_frac = 20.0 / 126.0
	_state.party[1].hp_frac = 0.0
	_field._open_pause()
	await _click(_field.pause_bag_button)
	for item_id: String in ["potion", "super_potion", "revive", "poke", "great", "master", "berry"]:
		_expect(_has_icon(item_id), "Bag lists %s with an icon" % Catalog.title(item_id))
	_expect(_row("ultra") == null, "The Bag hides a ball with zero stock")

	# Revive cannot be spent on an injured but conscious Pokémon.
	_expect(not _state.use_medicine("revive", 0) and _state.revives == 1, "An invalid Revive target leaves inventory intact")
	await _click(_row("super_potion"))
	_expect(_focus_starts_with("Scorbunny"), "Super Potion selects a damaged conscious Pokémon")
	await _tap(KEY_ENTER)
	_expect(is_equal_approx(_state.party[0].hp_frac, 80.0 / 126.0) and _row("super_potion") == null, "Super Potion heals exactly 60 HP and consumes one item")
	await _click(_row("revive"))
	_expect(_focus_starts_with("Grookey"), "Revive selects a fainted Pokémon")
	await _tap(KEY_ENTER)
	_expect(_state.party[1].hp_frac > 0.0 and _state.party[1].hp_frac <= 0.5 and _row("revive") == null, "Revive restores half HP and consumes one item")
	_expect(Catalog.healed_hp("revive", 0, 31) == 15, "Revive rounds half of an odd maximum HP down")
	await _tap(KEY_ESCAPE)
	_expect(_field.pause_panel.visible and root.gui_get_focus_owner() == _field.pause_bag_button, "Closing Bag returns focus to the pause menu")


func _test_save_reload() -> void:
	_expect(_state.load_game() and _state.money == 150 and _state.berries == 1 and _state.revives == 0, "Existing item transactions autosave")
	_state.add_item("super_potion", 2)
	_state.add_item("revive", 3)
	_expect(_state.save_game(), "New item counts can be saved")
	_state.super_potions = 0
	_state.revives = 0
	_state.berries = 0
	_expect(_state.load_game() and _state.super_potions == 2 and _state.revives == 3 and _state.berries == 1, "Reload restores Super Potion, Revive, and berry counters")
	var old_save := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if not _expect(old_save != null, "Can write a legacy fixture"):
		return
	old_save.store_string(JSON.stringify({
		"version": 2, "party": _state.party, "money": 425, "potions": 4, "ball_counts": {"poke": 8},
	}))
	old_save.close()
	_expect(_state.load_game() and _state.money == 425 and _state.potions == 4 and _state.item_count("poke") == 8, "Legacy saves retain wallet, Potions, and balls")
	_expect(_state.super_potions == 0 and _state.revives == 0 and _state.berries == 0, "Legacy saves default the new item counts to zero")


func _row(item_id: String) -> Button:
	return _field.shop_panel.find_child(item_id, true, false) as Button


func _has_icon(item_id: String) -> bool:
	var button := _row(item_id)
	return button != null and button.icon != null and button.is_visible_in_tree()


func _focus_starts_with(prefix: String) -> bool:
	var button := root.gui_get_focus_owner() as Button
	return button != null and button.text.begins_with(prefix)


func _click(button: Button) -> void:
	await process_frame
	if not _expect(button != null and not button.disabled, "Mouse target is available"):
		return
	var rect := button.get_global_rect()
	_expect(root.get_visible_rect().encloses(rect), "Mouse target fits the viewport")
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = rect.get_center()
		event.pressed = down
		root.push_input(event, true)
		await process_frame


func _tap(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await physics_frame
	await process_frame


func _expect(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		printerr("ECONOMY FAIL: ", message)
	return condition

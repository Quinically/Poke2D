extends "res://battle/battle.gd"

var choice: Dictionary = {}


func _ready() -> void:
	_build_scene()


func _send_choice(selection: Dictionary) -> void:
	choice = selection
	pending_request = {}
	_hide_menu()
	_set_main_menu_enabled(false)

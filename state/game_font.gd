extends Node
## The project theme reaches menus in every CanvasLayer, including battles.
const SETTINGS := "user://display.cfg"
const LOCAL_FONT := "user://Minecraft.ttf"
const PIXEL := preload("res://assets/fonts/Jersey10-Regular.ttf")

var choices: Array[String] = ["Pixel", "Classic"]
var selected := "Pixel"
var _local: FontFile


func _ready() -> void:
	if FileAccess.file_exists(LOCAL_FONT):
		_local = FontFile.new()
		if _local.load_dynamic_font(LOCAL_FONT) == OK:
			choices.append("Minecraft")
	var config := ConfigFile.new()
	if config.load(SETTINGS) == OK:
		var value = config.get_value("display", "font", selected)
		if value in choices:
			selected = value
	_apply()


func cycle() -> void:
	selected = choices[(choices.find(selected) + 1) % choices.size()]
	_apply()
	var config := ConfigFile.new()
	config.set_value("display", "font", selected)
	if config.save(SETTINGS) != OK:
		push_warning("Unable to save the font preference.")


func _apply() -> void:
	var theme := ThemeDB.get_project_theme()
	if selected == "Classic":
		theme.default_font = null
		return
	var face := FontVariation.new()
	face.base_font = _local if selected == "Minecraft" else PIXEL
	if selected == "Pixel":
		face.variation_transform = Transform2D.IDENTITY.scaled(Vector2(1.12, 1.18))
	face.fallbacks = [ThemeDB.fallback_font]
	theme.default_font = face

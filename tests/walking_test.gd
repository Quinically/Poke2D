extends SceneTree
## Run with XDG_DATA_HOME pointing to an empty temporary directory.

const WalkingPose := preload("res://overworld/walking_pose.gd")

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if FileAccess.file_exists("user://save.json"):
		push_error("Use an empty XDG_DATA_HOME for the walking test.")
		quit(1)
		return
	var state: Variant = root.get_node("GameState")
	state.add_starter("Scorbunny")
	state.quest_stage = 3
	state.return_tile = Vector2i(9, 20)
	state.add_caught({"species": "Grookey", "level": 5, "shiny": true}, 1.0)
	change_scene_to_file("res://overworld/overworld.tscn")
	await scene_changed
	var field: Variant = current_scene
	field.walk_test_running = true
	field._update_actor_motion()
	var follower: Variant = field._companion
	var start: Vector2 = field.player_pos
	_check(not follower.visible and follower.species == "Scorbunny", "lead waits for a safe path after entry")
	for i: int in range(30):
		field._free_step(Vector2.RIGHT, 1.0 / 60.0)
		field._update_actor_motion()
	_check(follower.visible and follower.facing == Vector2i.RIGHT, "lead follows while walking east")
	_check(is_equal_approx(follower.position.distance_to(field.player_pos), 36.0), "lead maintains trail spacing")
	_check(follower.texture() != null, "lead loads an existing field sprite")

	var corner: Vector2 = field.player_pos
	for i: int in range(9):
		field._free_step(Vector2.UP, 1.0 / 60.0)
		field._update_actor_motion()
	_check(is_equal_approx(follower.position.y, corner.y) and follower.position.x < corner.x,
		"lead follows the recorded corner instead of cutting diagonally")

	_check(state.set_lead(1), "party can switch its lead")
	field._update_actor_motion()
	var sprite := follower.texture() as AtlasTexture
	_check(follower.species == "Grookey" and follower.shiny, "lead change updates the field immediately")
	_check(sprite != null and sprite.atlas.resource_path.contains("frontShiny/grookey.png"),
		"shiny sprite is used for the new lead")
	_check(state.deposit(0), "PC can deposit the current lead")
	field._update_actor_motion()
	_check(follower.species == "Scorbunny", "PC deposit updates the displayed lead")

	field.player_pos = start + Vector2(60, 120)
	field._update_actor_motion()
	_check(not follower.visible, "teleport clears the lead's old path")
	field.player_pos += Vector2(40, 0)
	field._update_actor_motion()
	_check(follower.visible, "lead reappears after building a new path")
	field.player_pos -= Vector2(20, 0)
	field._update_actor_motion()
	_check(not follower.visible, "lead hides when a reversal brings the two actors together")

	for facing: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var idle := WalkingPose.texture(facing, 0.0, false, false)
		var left_step := WalkingPose.texture(facing, 0.0, true, false)
		var right_step := WalkingPose.texture(facing, 0.5, true, false)
		var run_step := WalkingPose.texture(facing, 0.0, true, true)
		_check(idle.get_image().get_data() != left_step.get_image().get_data(), "walk visibly animates")
		_check(left_step.get_image().get_data() != right_step.get_image().get_data(), "legs alternate")
		_check(left_step.get_image().get_data() != run_step.get_image().get_data(), "running uses a longer stride")

	var grass_layers: Array[Dictionary] = []
	var grass_feet: Vector2 = field._tile_to_feet(Vector2i(19, 9)) - Vector2(0, 6)
	field._field_grass.append_foreground(grass_layers, grass_feet, 700, 100)
	_check(not grass_layers.is_empty(), "nearby grass contributes a depth-sorted foreground")
	for grass: Dictionary in grass_layers:
		var tree := {"y": grass["y"] + 4.0, "rect": grass["rect"]}
		_check(field._drawable_is_behind(grass, tree), "deeper scene object covers rustling")
		_check(not grass.get("occluder", true), "grass does not trigger a silhouette outline")

	if _failures == 0:
		print("WALKING PASS")
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)

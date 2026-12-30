extends RefCounted
## Distance-driven footfalls shared by the field and the gym.

const DIRECTIONS := ["down", "left", "side", "up"]
const FRAME_COUNT := 4
const FEET_Y := 50

static var _poses: Dictionary[Vector2i, Texture2D] = {}


static func texture(facing: Vector2i, phase: float, moving: bool, running: bool) -> Texture2D:
	var direction := 0
	if facing.x != 0:
		direction = 1 if facing.x < 0 else 2
	elif facing.y < 0:
		direction = 3
	var frame := mini(FRAME_COUNT - 1, floori(fposmod(phase, 1.0) * FRAME_COUNT))
	var index := frame + (FRAME_COUNT if running else 0) if moving else -1
	var key := Vector2i(direction, index)
	if not _poses.has(key):
		_poses[key] = _build_pose(direction, index)
	return _poses[key]


static func rect(feet: Vector2, pose: Texture2D) -> Rect2:
	var size := pose.get_size()
	return Rect2(feet.round() - Vector2(size.x * 0.5, FEET_Y), size)


static func _build_pose(direction: int, index: int) -> Texture2D:
	var source: Texture2D = load("res://assets/overworld/player_%s_0.png" % DIRECTIONS[direction])
	var body := source.get_image()
	body.convert(Image.FORMAT_RGBA8)
	var pose := Image.create_empty(38, FEET_Y, false, Image.FORMAT_RGBA8)
	if index < 0:
		pose.blit_rect(body, Rect2i(0, 0, 32, 48), Vector2i(3, 2))
		return ImageTexture.create_from_image(pose)

	var step := index % FRAME_COUNT
	var running := index >= FRAME_COUNT
	var passing := step % 2 == 1
	var side_view := direction in [1, 2]
	var forward := -1 if direction == 1 else 1
	var lean := forward if side_view and running else 0
	var lift := (2 if running else 1) if passing else 0
	var hips := Vector2i(3, 2 - lift)
	var legs_y := 43
	pose.blit_rect(body, Rect2i(0, 0, 32, 29), hips + Vector2i(lean, 0))
	pose.blit_rect(body, Rect2i(0, 29, 32, legs_y - 29), hips + Vector2i(0, 29))

	if side_view:
		var boot: Texture2D = load("res://assets/overworld/player_down_0.png")
		var boot_image := boot.get_image()
		boot_image.convert(Image.FORMAT_RGBA8)
		var stride := (5 if running else 3) if not passing else 1
		var near_leg := forward * stride * (1 if step < 2 else -1)
		var middle := 19 if direction == 2 else 13
		var far_boot := boot_image.get_region(Rect2i(5, 43, 10, 5))
		far_boot.adjust_bcs(0.74, 1.0, 0.84)
		pose.blend_rect(far_boot, Rect2i(0, 0, 10, 5), Vector2i(middle - near_leg - 2, 44 + lift))
		pose.blend_rect(boot_image, Rect2i(16, 43, 11, 5), Vector2i(middle + near_leg - 2, 45 - lift))
	else:
		var leading_left := step < 2
		var split := 16
		var hop := (3 if running else 2) if not passing else 0
		var left := Rect2i(0, legs_y, split, 48 - legs_y)
		var right := Rect2i(split, legs_y, 32 - split, 48 - legs_y)
		pose.blend_rect(body, left, Vector2i(3, 45 - (0 if leading_left else hop) - lift))
		pose.blend_rect(body, right, Vector2i(3 + split, 45 - (hop if leading_left else 0) - lift))
	return ImageTexture.create_from_image(pose)

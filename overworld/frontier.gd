extends RefCounted
## Geography, encounters and progression beyond the Route 1 estuary gate.

const START_ROW := 40
const HEIGHTS_ROW := 63
const ROWS := 94
const ESTUARY_GATE := Vector2i(8, 40)
const ESTUARY_SIGN := Vector2i(9, 38)
const CROSSING_ROW := 62
const SUMMIT_ROW := 80
const WAYSTATION := Rect2i(25, 47, 5, 4)
const WAYSTATION_DOOR := Vector2i(26, 50)
const CACHE := Vector2i(15, 57)
const CACHE_KEY := "willowmere.lookout_cache"
const CROSSING_SIGN := Vector2i(32, 59)
const HEIGHTS_SIGN := Vector2i(24, 66)
const SUMMIT_SIGN := Vector2i(26, 79)
const TOWN_LIFT := Vector2i(7, 38)
const SUMMIT_LIFT := Vector2i(20, 84)
const TOWN_LANDING := Vector2i(8, 38)
const SUMMIT_LANDING := Vector2i(21, 84)
const GATE_SCOUT := "willowmere_scout"
const RIDGE_RANGER := "tidewatch_ranger"
const LAKE_KEEPER := "tidewatch_keeper"
const SUMMIT_LEADER := "tide_gym"
const SCOUT_TILE := Vector2i(20, 49)
const RANGER_TILE := Vector2i(22, 69)
const KEEPER_TILE := Vector2i(35, 74)
const LEADER_TILE := Vector2i(24, 84)
const TRAINER_TILES := {
	SCOUT_TILE: GATE_SCOUT, RANGER_TILE: RIDGE_RANGER,
	KEEPER_TILE: LAKE_KEEPER, LEADER_TILE: SUMMIT_LEADER,
}
const SIGNS := [ESTUARY_SIGN, CROSSING_SIGN, HEIGHTS_SIGN, SUMMIT_SIGN]
const LIFT_TILES := [TOWN_LIFT, SUMMIT_LIFT]
const Portraits := preload("res://overworld/trail_portraits.gd")
const Survey := preload("res://overworld/survey.gd")
const SummitCup := preload("res://overworld/summit_cup.gd")

const WILLOWMERE_WILD := [
	["Wingull", 11, "Keen Eye", ["Water Gun", "Quick Attack", "Supersonic"], 25],
	["Wooloo", 11, "Fluffy", ["Tackle", "Defense Curl", "Growl"], 21],
	["Chewtle", 10, "Strong Jaw", ["Water Gun", "Bite"], 17],
	["Lotad", 10, "Swift Swim", ["Water Gun", "Absorb", "Mist"], 14],
	["Beautifly", 11, "Swarm", ["Gust", "Bug Bite", "Harden"], 10],
	["Yamper", 12, "Ball Fetch", ["Tackle", "Nuzzle", "Bite"], 6],
	["Lombre", 13, "Swift Swim", ["Water Gun", "Mega Drain", "Astonish"], 7],
]
const HEIGHTS_WILD := [
	["Nuzleaf", 15, "Chlorophyll", ["Razor Leaf", "Rollout", "Growth"], 22],
	["Corvisquire", 17, "Keen Eye", ["Pluck", "Fury Attack", "Hone Claws"], 20],
	["Mareanie", 17, "Merciless", ["Venoshock", "Bite", "Peck"], 18],
	["Kirlia", 16, "Synchronize", ["Confusion", "Draining Kiss", "Growl"], 15],
	["Linoone", 16, "Pickup", ["Headbutt", "Pin Missile", "Baby-Doll Eyes"], 10],
	["Mightyena", 18, "Intimidate", ["Bite", "Mud-Slap", "Howl"], 10],
	["Drednaw", 19, "Strong Jaw", ["Razor Shell", "Rock Tomb", "Bite"], 5],
]
const TRAINERS := {
	GATE_SCOUT: {
		"name": "Reed Scout Iona", "reward": 520,
		"intro": "I watch the channel crossing. Show me you can handle the stronger Pokémon across the water.",
		"clear": "The boardwalk is open. Rest at the waystation before you climb to Tidewatch Heights.",
		"team": [
			["Chewtle", 11, "Strong Jaw", ["Water Gun", "Bite", "Tackle"]],
			["Beautifly", 12, "Swarm", ["Gust", "Bug Bite", "Absorb"]],
		],
	},
	RIDGE_RANGER: {
		"name": "Ridge Ranger Orrin", "reward": 720,
		"intro": "I keep the ridge trail. Beat my team and I'll vouch for you up at the summit.",
		"clear": "You have my mark. If you still need Ada's, follow the lakeside path east.",
		"team": [
			["Nuzleaf", 14, "Chlorophyll", ["Razor Leaf", "Rollout", "Growth"]],
			["Corvisquire", 16, "Keen Eye", ["Pluck", "Fury Attack", "Hone Claws"]],
		],
	},
	LAKE_KEEPER: {
		"name": "Lake Keeper Ada", "reward": 760,
		"intro": "The summit is calmer than this lake looks. Show me you can keep your head in a battle.",
		"clear": "Take my mark to the summit stairs. Leader Maris will be waiting beyond them.",
		"team": [
			["Kirlia", 16, "Trace", ["Confusion", "Draining Kiss", "Growl"]],
			["Mightyena", 17, "Intimidate", ["Bite", "Mud-Slap", "Howl"]],
		],
	},
	SUMMIT_LEADER: {
		"name": "Leader Maris", "reward": 1400,
		"intro": "Iona opened the channel for you. Orrin and Ada marked you fit for the climb. Now battle me for the Tide Badge.",
		"clear": "You've earned the Tide Badge. The lift on the west side of the terrace takes you straight back to Route 1.",
		"team": [
			["Lombre", 17, "Rain Dish", ["Mega Drain", "Water Gun", "Fake Out"]],
			["Drizzile", 19, "Torrent", ["Water Pulse", "Bind", "Tearful Look"]],
			["Drednaw", 20, "Strong Jaw", ["Razor Shell", "Rock Tomb", "Bite"]],
		],
	},
}

const CHANNELS := [
	# The west and east arms make a sheltered island for the Willowmere trail.
	Rect2i(1, 40, 46, 1), Rect2i(1, 41, 7, 3), Rect2i(9, 41, 30, 2),
	Rect2i(1, 44, 5, 3), Rect2i(1, 47, 8, 3), Rect2i(1, 50, 12, 5),
	Rect2i(1, 55, 10, 3), Rect2i(1, 58, 6, 3), Rect2i(1, 61, 4, 1),
	Rect2i(37, 43, 10, 5), Rect2i(35, 44, 12, 3), Rect2i(39, 48, 8, 5),
	Rect2i(37, 53, 10, 7), Rect2i(34, 59, 13, 2), Rect2i(1, 62, 46, 2),
	Rect2i(1, 63, 13, 3), Rect2i(1, 66, 16, 3), Rect2i(1, 69, 14, 3),
	Rect2i(1, 72, 12, 3), Rect2i(1, 75, 9, 5), Rect2i(1, 81, 10, 5),
	Rect2i(38, 64, 9, 3), Rect2i(41, 67, 6, 3),
	Rect2i(32, 75, 15, 4), Rect2i(35, 79, 12, 4), Rect2i(33, 83, 14, 3),
	Rect2i(1, 87, 46, 6), Rect2i(1, 86, 12, 1), Rect2i(33, 86, 14, 1),
]
const MAIN_TRAIL := [
	Rect2i(8, 42, 1, 4), Rect2i(8, 45, 12, 1), Rect2i(19, 45, 1, 7),
	Rect2i(19, 51, 12, 1), Rect2i(30, 51, 1, 8), Rect2i(30, 58, 4, 1),
	Rect2i(33, 58, 1, 5),
]
const RIDGE_TRAIL := [
	Rect2i(33, 64, 1, 4), Rect2i(23, 67, 11, 1), Rect2i(23, 67, 1, 6),
	Rect2i(19, 72, 16, 1), Rect2i(34, 72, 1, 3), Rect2i(19, 72, 1, 8),
	Rect2i(19, 79, 6, 1), Rect2i(24, 79, 1, 3),
]
const LAND_GRASS := [
	Rect2i(11, 46, 7, 4), Rect2i(13, 50, 5, 3), Rect2i(21, 44, 11, 2),
	Rect2i(21, 46, 4, 4), Rect2i(30, 45, 5, 5), Rect2i(14, 54, 5, 2),
	Rect2i(20, 55, 8, 4), Rect2i(19, 58, 6, 3), Rect2i(25, 59, 5, 2), Rect2i(31, 53, 5, 4),
	Rect2i(18, 64, 9, 3), Rect2i(36, 68, 5, 3), Rect2i(25, 68, 6, 4),
	Rect2i(14, 70, 7, 2), Rect2i(20, 73, 6, 4), Rect2i(25, 76, 5, 3), Rect2i(15, 76, 3, 3),
	Rect2i(12, 82, 3, 4), Rect2i(32, 81, 3, 2),
]
const TREES := [
	Vector2i(11, 44), Vector2i(17, 44), Vector2i(25, 43), Vector2i(31, 43),
	Vector2i(7, 47), Vector2i(10, 49), Vector2i(14, 48), Vector2i(16, 51),
	Vector2i(21, 44), Vector2i(22, 48), Vector2i(24, 50), Vector2i(37, 48),
	Vector2i(34, 51), Vector2i(17, 55), Vector2i(13, 56), Vector2i(21, 58),
	Vector2i(24, 54), Vector2i(26, 58), Vector2i(28, 60), Vector2i(28, 58),
	Vector2i(11, 60), Vector2i(15, 60), Vector2i(17, 61), Vector2i(22, 61),
	Vector2i(15, 65), Vector2i(17, 67), Vector2i(21, 65), Vector2i(26, 66),
	Vector2i(29, 64), Vector2i(36, 65), Vector2i(38, 71), Vector2i(16, 71),
	Vector2i(15, 73), Vector2i(28, 70), Vector2i(31, 70), Vector2i(17, 77),
	Vector2i(25, 75), Vector2i(29, 77), Vector2i(13, 79), Vector2i(31, 78),
	Vector2i(14, 84), Vector2i(31, 84),
]
const ROCKS := [
	Vector2i(7, 45), Vector2i(9, 46), Vector2i(12, 46), Vector2i(18, 43),
	Vector2i(23, 45), Vector2i(33, 44), Vector2i(34, 48), Vector2i(13, 54),
	Vector2i(12, 55), Vector2i(16, 58), Vector2i(23, 59), Vector2i(29, 56),
	Vector2i(35, 54), Vector2i(36, 58), Vector2i(9, 59), Vector2i(16, 59),
	Vector2i(16, 64), Vector2i(22, 64), Vector2i(25, 65), Vector2i(37, 65),
	Vector2i(35, 68), Vector2i(36, 69), Vector2i(17, 69), Vector2i(18, 70),
	Vector2i(30, 71), Vector2i(32, 71), Vector2i(38, 73), Vector2i(39, 74),
	Vector2i(14, 73), Vector2i(12, 76), Vector2i(16, 78), Vector2i(27, 76),
	Vector2i(30, 78), Vector2i(13, 82), Vector2i(15, 84), Vector2i(30, 86),
	Vector2i(34, 82), Vector2i(13, 86), Vector2i(28, 86),
]
const FLOWERS := [
	Vector2i(10, 44), Vector2i(13, 44), Vector2i(15, 43), Vector2i(18, 45),
	Vector2i(19, 44), Vector2i(20, 46), Vector2i(11, 50), Vector2i(12, 50),
	Vector2i(18, 52), Vector2i(20, 53), Vector2i(21, 53), Vector2i(26, 52),
	Vector2i(27, 52), Vector2i(28, 52), Vector2i(14, 56), Vector2i(16, 57),
	Vector2i(22, 60), Vector2i(26, 61), Vector2i(32, 59), Vector2i(34, 58),
	Vector2i(20, 66), Vector2i(21, 66), Vector2i(24, 68), Vector2i(24, 69),
	Vector2i(17, 73), Vector2i(18, 72), Vector2i(31, 73), Vector2i(34, 73),
	Vector2i(21, 78), Vector2i(22, 78), Vector2i(28, 78), Vector2i(30, 79),
	Vector2i(17, 82), Vector2i(17, 85), Vector2i(29, 82), Vector2i(29, 85),
]


static func build(tiles: Array, cols: int) -> void:
	for area: Rect2i in CHANNELS:
		_paint(tiles, area, "w")
	# Sandy banks follow the actual shoreline, including its concave bends.
	for y: int in range(START_ROW + 1, ROWS - 1):
		for x: int in range(1, cols - 1):
			if tiles[y][x] == "." and (
				tiles[y][x - 1] == "w" or tiles[y][x + 1] == "w"
				or tiles[y - 1][x] == "w" or tiles[y + 1][x] == "w"
			):
				tiles[y][x] = "s" if y < HEIGHTS_ROW else "c"
	for area: Rect2i in LAND_GRASS:
		_paint(tiles, area, "g")
	for spot: Vector2i in TREES:
		tiles[spot.y][spot.x] = "T"
	for spot: Vector2i in ROCKS:
		tiles[spot.y][spot.x] = "r"
	for spot: Vector2i in FLOWERS:
		tiles[spot.y][spot.x] = ","
	for y: int in range(START_ROW, ROWS):
		tiles[y][0] = "T"
		tiles[y][cols - 1] = "T"
	for x: int in range(cols):
		tiles[ROWS - 1][x] = "T"
	for area: Rect2i in MAIN_TRAIL:
		_paint(tiles, area, "p")
	for area: Rect2i in RIDGE_TRAIL:
		_paint(tiles, area, "t")
	_paint(tiles, Rect2i(8, 40, 1, 2), "b")
	_paint(tiles, Rect2i(32, CROSSING_ROW, 3, 2), "b")
	# The lookout spur bends around the cache to reach the tram landing.
	_paint(tiles, Rect2i(14, 56, 3, 1), "p")
	_paint(tiles, Rect2i(14, 57, 1, 1), "p")
	_paint(tiles, Rect2i(16, 57, 4, 1), "p")
	_paint(tiles, Rect2i(19, 52, 1, 5), "p")
	# A cut through the headland is the sole entrance to the summit terrace.
	_paint(tiles, Rect2i(1, SUMMIT_ROW, 10, 1), "w")
	_paint(tiles, Rect2i(11, SUMMIT_ROW, 24, 1), "#")
	_paint(tiles, Rect2i(23, SUMMIT_ROW, 3, 1), "t")
	_paint(tiles, Rect2i(18, 82, 13, 4), "a")
	_paint(tiles, Rect2i(20, 81, 9, 6), "a")
	for spot: Vector2i in TRAINER_TILES:
		tiles[spot.y][spot.x] = "." if spot.y < HEIGHTS_ROW else "c"
	tiles[LEADER_TILE.y][LEADER_TILE.x] = "a"


static func blocks(tile: Vector2i) -> bool:
	if tile == ESTUARY_GATE:
		return not GameState.has_first_badge
	if tile.y == CROSSING_ROW and tile.x >= 32 and tile.x <= 34:
		return not GameState.defeated_trainers.has(GATE_SCOUT)
	if tile.y == SUMMIT_ROW and tile.x >= 23 and tile.x <= 25:
		return not _has_ridge_marks()
	return (
		tile in SIGNS or tile in LIFT_TILES or TRAINER_TILES.has(tile)
		or tile == CACHE or WAYSTATION.has_point(tile) or Survey.has_prop(tile)
		or tile == SummitCup.TILE
	)


static func location(tile: Vector2i) -> String:
	if tile.y >= SUMMIT_ROW + 1:
		return "Tidewatch Summit"
	if tile.y >= HEIGHTS_ROW:
		return "Tidewatch Heights"
	if tile.y >= START_ROW:
		return "Willowmere"
	return "Route 1" if tile.y >= 30 else "Aurea Town"


static func objective() -> String:
	var defeated: Array = GameState.defeated_trainers
	if SUMMIT_LEADER in defeated:
		return "Tide Badge earned! Try the Summit Cup beside Maris, or take the lift back and follow Willowmere's sightings."
	if GATE_SCOUT not in defeated:
		return "Follow Route 1 south into Willowmere and challenge Reed Scout Iona by the trail."
	if RIDGE_RANGER not in defeated and LAKE_KEEPER not in defeated:
		return "Rest at Willowmere Waystation, then cross into Tidewatch Heights and find Orrin and Ada."
	if RIDGE_RANGER not in defeated:
		return "Find Ridge Ranger Orrin by the west trail in Tidewatch Heights."
	if LAKE_KEEPER not in defeated:
		return "Find Lake Keeper Ada on the east lakeside path in Tidewatch Heights."
	return "Climb the summit stairs and challenge Leader Maris for the Tide Badge."


static func interaction_hint(target: Vector2i) -> String:
	if target == WAYSTATION_DOOR:
		return "E  Rest at the waystation"
	if target in LIFT_TILES:
		return "E  Take the summit lift" if SUMMIT_LEADER in GameState.defeated_trainers else "E  Check the summit lift"
	if target == SummitCup.TILE:
		return "E  Enter the Summit Cup" if SummitCup.is_open() else "E  Read the Summit Cup board"
	if target == CACHE:
		return "E  Check the lookout cache"
	if TRAINER_TILES.has(target):
		var id: String = TRAINER_TILES[target]
		var trainer: Dictionary = TRAINERS[id]
		return "E  Talk to %s" % String(trainer["name"])
	if target in SIGNS:
		return "E  Read sign"
	if blocks(target) and (
		target == ESTUARY_GATE or target.y == CROSSING_ROW or target.y == SUMMIT_ROW
	):
		return "E  Check trail gate"
	return Survey.interaction_hint(target)


static func interact(field: Variant, target: Vector2i) -> bool:
	if TRAINER_TILES.has(target):
		_talk_trainer(field, String(TRAINER_TILES[target]))
	elif target == WAYSTATION_DOOR:
		field._rest_at_home(GameState.HEALING_WAYSTATION)
	elif target in LIFT_TILES:
		_use_lift(field, target)
	elif target == SummitCup.TILE:
		field._confirm()
		SummitCup.interact(field)
	elif target == CACHE:
		_open_cache(field)
	elif target == ESTUARY_SIGN or (target == ESTUARY_GATE and blocks(target)):
		field._show_dialogue([_sign(
			"Willowmere lies across this bridge. Follow the dry trail to the waystation and its survey noticeboard."
			if GameState.has_first_badge
			else "This bridge leads to Willowmere. Show a Grove Badge to cross."
		)])
	elif target == CROSSING_SIGN or (target.y == CROSSING_ROW and target.x in [32, 33, 34] and blocks(target)):
		field._show_dialogue([_sign(
			"Tidewatch Heights lies across the boardwalk. The waystation is back by the fork."
			if GATE_SCOUT in GameState.defeated_trainers
			else "Reed Scout Iona opens this boardwalk. Look for her on the trail north of Willowmere Waystation."
		)])
	elif target == HEIGHTS_SIGN:
		field._show_dialogue([_sign("Tidewatch Heights. West trail to Ranger Orrin and the summit stairs. East lakeside path to Keeper Ada.")])
	elif target == SUMMIT_SIGN or (target.y == SUMMIT_ROW and target.x in [23, 24, 25] and blocks(target)):
		field._show_dialogue([_sign(
			"The summit path is open. Leader Maris awaits at the Tidewatch terrace."
			if _has_ridge_marks()
			else "To climb the summit steps, earn a mark from Ridge Ranger Orrin and Lake Keeper Ada."
		)])
	else:
		return Survey.interact(field, target, _travel_to)
	return true


static func roll_wild(tile: Vector2i) -> Dictionary:
	if tile.y < HEIGHTS_ROW:
		var gathering := Survey.roll_gathering()
		if not gathering.is_empty():
			return gathering
	var slots: Array = WILLOWMERE_WILD if tile.y < HEIGHTS_ROW else HEIGHTS_WILD
	var roll := randi_range(1, 100)
	for slot: Array in slots:
		roll -= int(slot[4])
		if roll <= 0:
			var mon := _set_from_row(slot)
			var natures := ["Hardy", "Jolly", "Adamant", "Timid", "Modest", "Calm"]
			mon["shiny"] = randi_range(1, 400) == 1
			mon["nature"] = natures[randi_range(0, natures.size() - 1)]
			return mon
	return {}


static func minimap_color(tile: Vector2i, ch: String, normal: Color) -> Color:
	if Survey.has_prop(tile):
		return Survey.minimap_color(tile)
	if tile == SummitCup.TILE:
		return SummitCup.minimap_color()
	if TRAINER_TILES.has(tile):
		return Color("efa754") if not GameState.defeated_trainers.has(TRAINER_TILES[tile]) else Color("f5e190")
	if tile in LIFT_TILES:
		return Color("b0d6ee") if SUMMIT_LEADER in GameState.defeated_trainers else Color("758a89")
	if WAYSTATION.has_point(tile):
		return Color("f6ba70")
	if tile.y < START_ROW:
		return normal
	match ch:
		"b":
			return Color("734938") if blocks(tile) else Color("efcf85")
		"t":
			return Color("734938") if blocks(tile) else Color("cbd3bb")
		"c":
			return Color("a6b5a7")
		"a":
			return Color("e4c892")
		"#":
			return Color("536663")
		"w":
			return Color("3b7297") if tile.y >= HEIGHTS_ROW else Color("398481")
		_:
			return normal if tile.y < HEIGHTS_ROW else normal.lerp(Color("b7a9a0"), 0.26)


static func tree_tint(tile: Vector2i) -> Color:
	if tile.y >= HEIGHTS_ROW:
		return Color("c4d6df")
	if tile.y >= START_ROW:
		return Color("d0ebc3")
	return Color.WHITE


static func draw_ground(canvas: Node2D, tiles: Array, columns: Array, rows: Array, tile_size: int) -> void:
	var seconds := Time.get_ticks_msec() * 0.001
	for y: int in rows:
		if y < START_ROW:
			continue
		for x: int in columns:
			var tile := Vector2i(x, y)
			var origin := Vector2(tile * tile_size)
			var bounds := Rect2(origin, Vector2.ONE * tile_size)
			var ch: String = tiles[y][x]
			var fleck := posmod(x * 27 + y * 53 + x * y * 3, 29)
			match ch:
				"b":
					_draw_bridge(canvas, bounds)
				"c", "t", "a":
					_draw_stone(canvas, bounds, ch, fleck)
				"#":
					_draw_cliff(canvas, bounds, fleck)
				"w":
					_draw_water(canvas, tiles, tile, bounds, fleck, seconds)
				_:
					var tint := Color("2d634925") if y < HEIGHTS_ROW else Color("68797451")
					canvas.draw_rect(bounds, tint)
			if y == SUMMIT_ROW and ch == "t":
				for stair: int in range(3):
					var lip := origin + Vector2(0, 4 + stair * 10)
					canvas.draw_rect(Rect2(lip, Vector2(32, 2)), Color("b7c3bb"))
					canvas.draw_rect(Rect2(lip + Vector2(0, 2), Vector2(32, 2)), Color("65776e"))
	if SUMMIT_ROW in rows or SUMMIT_ROW + 4 in rows:
		_draw_terrace(canvas, tile_size)
	for lift: Vector2i in LIFT_TILES:
		if lift.y in rows and lift.x in columns:
			_draw_lift_pad(canvas, Vector2(lift * tile_size))


static func append_drawables(
	field: Variant, drawables: Array, area: Rect2, npc_frame: int, npc_bob: float,
) -> void:
	Survey.append_drawables(field, drawables, area)
	SummitCup.append_drawables(field, drawables, area)
	for spot: Vector2i in SIGNS:
		_append_prop(field, drawables, spot, "sign")
	for spot: Vector2i in LIFT_TILES:
		_append_prop(field, drawables, spot, "fence", Color("ffd994"))
	for spot: Vector2i in [ESTUARY_GATE, Vector2i(32, CROSSING_ROW), Vector2i(33, CROSSING_ROW),
			Vector2i(34, CROSSING_ROW), Vector2i(23, SUMMIT_ROW), Vector2i(24, SUMMIT_ROW), Vector2i(25, SUMMIT_ROW)]:
		if blocks(spot):
			_append_prop(field, drawables, spot, "fence", Color("f6c989"))
	var station_pos := Vector2(WAYSTATION.position * 32)
	if area.intersects(Rect2(station_pos, Vector2(176, 144))):
		drawables.append({
			"y": station_pos.y + 125.0, "tex": field.tex["house"], "building": "station",
			"rect": Rect2(station_pos.x - 8.0, station_pos.y - 15.0, 176, 144),
			"shadow": {"rx": 60.0, "ry": 10.0}, "modulate": Color("d3edee"),
			"depth_priority": -1,
		})
	for spot: Vector2i in TRAINER_TILES:
		var feet: Vector2 = field._tile_to_feet(spot)
		var rect := Rect2(feet.x - 16, feet.y - 48 + npc_bob, 32, 48)
		if not area.intersects(rect):
			continue
		var id: String = TRAINER_TILES[spot]
		drawables.append({
			"y": feet.y, "tex": Portraits.texture(id, npc_frame),
			"rect": rect, "shadow": {"rx": 10.0, "ry": 3.0},
			"occluder": false, "depth_priority": 1,
		})
	_append_prop(field, drawables, CACHE, "rock", Color("ffe2ae"))
	if not GameState.harvests.has(CACHE_KEY):
		var feet: Vector2 = field._tile_to_feet(CACHE)
		drawables.append({
			"y": feet.y + 2.0, "tex": preload("res://assets/balls/great.png"),
			"rect": Rect2(feet.x - 8, feet.y - 27 + npc_bob, 16, 16),
			"occluder": false,
		})


static func _paint(tiles: Array, area: Rect2i, ch: String) -> void:
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			tiles[y][x] = ch


static func _has_ridge_marks() -> bool:
	var defeated: Array = GameState.defeated_trainers
	return RIDGE_RANGER in defeated and LAKE_KEEPER in defeated


static func _set_from_row(row: Array) -> Dictionary:
	return {
		"name": row[0], "species": row[0], "level": row[1], "ability": row[2],
		"moves": row[3].duplicate(), "nature": "Hardy", "evs": {},
	}


static func _talk_trainer(field: Variant, id: String) -> void:
	var trainer: Dictionary = TRAINERS[id]
	var name: String = trainer["name"]
	if id in GameState.defeated_trainers:
		field._show_dialogue([{"speaker": id, "text": trainer["clear"]}])
		return
	if not GameState.has_usable_party():
		field._show_dialogue([{"speaker": id, "text": "Rest at Willowmere Waystation before we battle."}])
		return
	var team: Array[Dictionary] = []
	for row: Array in trainer["team"]:
		team.append(_set_from_row(row))
	var pending := {
		"id": id, "name": name, "team": team, "reward": trainer["reward"],
		"gym": id == SUMMIT_LEADER,
	}
	field._show_dialogue([{"speaker": id, "text": trainer["intro"]}], field._offer_battle.bind(pending))


static func _sign(message: String) -> Dictionary:
	return {"speaker": "sign", "text": message}


static func _use_lift(field: Variant, target: Vector2i) -> void:
	if SUMMIT_LEADER not in GameState.defeated_trainers:
		field._show_dialogue([_sign("Tidewatch Lift. The lift keeper opens this shortcut once you hold the Tide Badge.")])
		return
	var arrival := TOWN_LANDING if target == SUMMIT_LIFT else SUMMIT_LANDING
	var destination := "Route 1" if target == SUMMIT_LIFT else "Tidewatch Summit"
	_travel_to(field, arrival, Vector2i.LEFT, "Tidewatch lift", "The lift brings you to %s." % destination)


static func _travel_to(
	field: Variant, arrival: Vector2i, direction: Vector2i, save_reason: String, message: String,
) -> void:
	field.player_tile = arrival
	field.player_pos = field._tile_to_feet(arrival)
	field.camera.position = field.player_pos
	field.camera.reset_smoothing()
	field.camera.force_update_scroll()
	field.facing_dir = direction
	field.grass_time = 0.0
	field.grass_out_time = 0.0
	field._update_minimap()
	field._confirm()
	field._autosave(save_reason)
	field._show_dialogue([message])


static func _open_cache(field: Variant) -> void:
	if GameState.harvests.has(CACHE_KEY):
		field._show_dialogue(["The lookout cache is empty. Beyond the reeds you can see Tidewatch Heights."])
		return
	GameState.harvests[CACHE_KEY] = GameState.battles_completed
	GameState.ball_counts["great"] = int(GameState.ball_counts["great"]) + 2
	GameState.potions += 1
	field._confirm()
	field._autosave("Willowmere lookout cache")
	field._show_dialogue(["You found 2 Great Balls and a Potion in the lookout cache."])


static func _append_prop(field: Variant, drawables: Array, tile: Vector2i, key: String, tint := Color.WHITE) -> void:
	var feet: Vector2 = field._tile_to_feet(tile)
	drawables.append({
		"y": feet.y, "tex": field.tex[key],
		"rect": Rect2(feet.x - 16, feet.y - 30, 32, 32),
		"shadow": {"rx": 12.0, "ry": 3.0}, "modulate": tint,
	})


static func _draw_bridge(canvas: Node2D, bounds: Rect2) -> void:
	var origin := bounds.position
	canvas.draw_rect(bounds, Color("936245"))
	for slat: int in range(4):
		var board := origin + Vector2(3, slat * 8 + 1)
		var tint := Color("b68b5d") if slat % 2 == 0 else Color("c49a66")
		canvas.draw_rect(Rect2(board, Vector2(26, 6)), tint)
		canvas.draw_rect(Rect2(board + Vector2(1, 0), Vector2(24, 1)), Color("d9ae74"))
		canvas.draw_rect(Rect2(board + Vector2(5 + slat * 3, 3), Vector2(5, 1)), Color("9b724b"))
	for side: int in [0, 29]:
		canvas.draw_rect(Rect2(origin + Vector2(side, 0), Vector2(3, 32)), Color("614b3c"))
		canvas.draw_rect(Rect2(origin + Vector2(side, 6), Vector2(3, 5)), Color("e2ba7e"))
		canvas.draw_rect(Rect2(origin + Vector2(side, 23), Vector2(3, 5)), Color("e2ba7e"))


static func _draw_stone(canvas: Node2D, bounds: Rect2, kind: String, fleck: int) -> void:
	var origin := bounds.position
	if kind == "a":
		canvas.draw_rect(bounds, Color("69827a"))
		canvas.draw_rect(Rect2(origin + Vector2(1, 1), Vector2(30, 29)), Color("99aaa0"))
		canvas.draw_rect(Rect2(origin + Vector2(2, 2), Vector2(28, 2)), Color("b6c3b4"))
		canvas.draw_rect(Rect2(origin + Vector2(2, 29), Vector2(28, 2)), Color("778f83"))
	elif kind == "t":
		canvas.draw_rect(bounds, Color("8e9e86"))
		canvas.draw_rect(Rect2(origin + Vector2(2, 0), Vector2(28, 32)), Color("a8b69e"))
	else:
		canvas.draw_rect(bounds, Color("a3b0a66c"))
		canvas.draw_rect(Rect2(origin + Vector2(3, 5), Vector2(25, 22)), Color("a4b3ab74"))
	canvas.draw_rect(Rect2(origin + Vector2(4 + fleck % 12, 10 + fleck % 9), Vector2(3 + fleck % 6, 2)), Color("566d625a"))
	canvas.draw_rect(Rect2(origin + Vector2(19, 22), Vector2(4, 1)), Color("e0dfb5aa"))


static func _draw_cliff(canvas: Node2D, bounds: Rect2, fleck: int) -> void:
	var origin := bounds.position
	canvas.draw_rect(bounds, Color("5e716c"))
	canvas.draw_rect(Rect2(origin, Vector2(32, 5)), Color("aab7a1"))
	canvas.draw_rect(Rect2(origin + Vector2(0, 5), Vector2(32, 3)), Color("788d81"))
	canvas.draw_rect(Rect2(origin + Vector2(0, 27), Vector2(32, 5)), Color("445954"))
	var offset := fleck % 11
	canvas.draw_rect(Rect2(origin + Vector2(5 + offset, 9), Vector2(2, 9)), Color("4c625a"))
	canvas.draw_rect(Rect2(origin + Vector2(1 + offset, 18), Vector2(9, 2)), Color("425951"))
	canvas.draw_rect(Rect2(origin + Vector2(22, 11 + offset), Vector2(7, 2)), Color("72877e"))


static func _draw_water(
	canvas: Node2D, tiles: Array, tile: Vector2i, bounds: Rect2, fleck: int, seconds: float,
) -> void:
	var tidal := tile.y >= HEIGHTS_ROW
	var tint := Color("24496163") if tidal else Color("0c68686a")
	canvas.draw_rect(bounds, tint)
	var origin := bounds.position
	if tiles[tile.y][tile.x - 1] in ["s", "c", "t", "r"]:
		_draw_water_margin(canvas, origin + Vector2(5, 11 + fleck % 6), true, tidal, fleck, seconds)
	if tiles[tile.y][tile.x + 1] in ["s", "c", "t", "r"]:
		_draw_water_margin(canvas, origin + Vector2(27, 17 + fleck % 6), true, tidal, fleck + 2, seconds)
	if tiles[tile.y - 1][tile.x] in ["s", "c", "t", "r"]:
		_draw_water_margin(canvas, origin + Vector2(9 + fleck % 9, 6), false, tidal, fleck + 4, seconds)
	if tiles[tile.y + 1][tile.x] in ["s", "c", "t", "r"]:
		_draw_water_margin(canvas, origin + Vector2(13 + fleck % 7, 27), false, tidal, fleck + 7, seconds)
	if fleck < 9:
		var drift := roundf(sin(seconds * 1.4 + tile.x * 0.7 + tile.y) * (3 if tidal else 1.5))
		var ripple := origin + Vector2(fleck * 2 + 3 + drift, 7 + fleck * 2)
		var glint := Color("c7f7e65c") if tidal else Color("ade4b554")
		canvas.draw_rect(Rect2(ripple, Vector2(8 + fleck, 1)), glint)
		canvas.draw_rect(Rect2(ripple + Vector2(3, 3), Vector2(4, 1)), Color("97e2db4f"))


static func _draw_water_margin(
	canvas: Node2D, at: Vector2, vertical: bool, tidal: bool, fleck: int, seconds: float,
) -> void:
	if tidal:
		var swell := roundf(sin(seconds * 2.4 + fleck * 0.4) * 3)
		var axis := Vector2.DOWN if vertical else Vector2.RIGHT
		var across := Vector2.RIGHT if vertical else Vector2.DOWN
		var foam := Color("bde5e3a6")
		canvas.draw_line(at - axis * 6 + across * swell, at + axis * 3 + across * swell, foam, 2.0)
		canvas.draw_line(at + axis * 5 + across * (swell + 2), at + axis * 9 + across * (swell + 2), foam, 1.0)
	elif fleck % 4 == 1:
		# A few clusters in ankle-deep water keep the grass on shore readable.
		var sway := roundf(sin(seconds * 1.7 + fleck) * 2)
		for reed: int in range(3):
			var base := at + Vector2(reed * 4 - 4, reed % 2 * 2)
			var tip := base + Vector2(sway + reed - 1, -9 - reed % 2 * 4)
			canvas.draw_line(base, tip, Color("4d7545"), 2.0)
			canvas.draw_line(base + Vector2(0, -3), base + Vector2(-3, -7), Color("72974f"), 1.0)
			canvas.draw_rect(Rect2(tip - Vector2(1, 4), Vector2(3, 6)), Color("694e37"))
			canvas.draw_rect(Rect2(tip - Vector2(0, 4), Vector2(1, 4)), Color("a47b4c"))


static func _draw_terrace(canvas: Node2D, tile_size: int) -> void:
	var center := Vector2(24.5, 84.4) * tile_size
	var ring := PackedVector2Array([
		center + Vector2(-76, -28), center + Vector2(-48, -52), center + Vector2(48, -52),
		center + Vector2(76, -28), center + Vector2(76, 19), center + Vector2(48, 44),
		center + Vector2(-48, 44), center + Vector2(-76, 19), center + Vector2(-76, -28),
	])
	canvas.draw_polyline(ring, Color("465e62"), 5.0)
	canvas.draw_polyline(ring, Color("d3bf87"), 2.0)
	for offset: Vector2 in [Vector2(-76, -28), Vector2(76, -28), Vector2(76, 19), Vector2(-76, 19)]:
		canvas.draw_rect(Rect2(center + offset - Vector2(3, 3), Vector2(6, 6)), Color("e9d696"))
	for row: int in range(3):
		var wave: Vector2 = center + Vector2(-21, 10 + row * 5)
		canvas.draw_polyline(PackedVector2Array([
			wave, wave + Vector2(9, -3), wave + Vector2(20, 1),
			wave + Vector2(31, -3), wave + Vector2(42, 0),
		]), Color("d8e2d1"), 2.0)


static func _draw_lift_pad(canvas: Node2D, origin: Vector2) -> void:
	canvas.draw_rect(Rect2(origin + Vector2(2, 15), Vector2(28, 15)), Color("425a56"))
	canvas.draw_rect(Rect2(origin + Vector2(4, 16), Vector2(24, 11)), Color("83958e"))
	canvas.draw_rect(Rect2(origin + Vector2(4, 26), Vector2(24, 2)), Color("c3c4a0"))
	var active := SUMMIT_LEADER in GameState.defeated_trainers
	var lamp := Color("f1e397") if active else Color("c67e65")
	for side: int in [3, 24]:
		var post := origin + Vector2(side, 12)
		canvas.draw_rect(Rect2(post, Vector2(5, 13)), Color("667a70"))
		canvas.draw_rect(Rect2(post + Vector2(1, 0), Vector2(3, 3)), lamp)

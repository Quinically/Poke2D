extends RefCounted
## Willowmere field reports and the waystation's lookout tram.

const BOARD := Vector2i(25, 52)
const TRAM_STATION := Vector2i(29, 52)
const TRAM_LOOKOUT := Vector2i(14, 58)
const TRAM_TILES := [TRAM_STATION, TRAM_LOOKOUT]
const STATION_LANDING := Vector2i(29, 51)
const LOOKOUT_LANDING := Vector2i(14, 57)

const SITES := [Vector2i(12, 44), Vector2i(17, 58), Vector2i(34, 57)]
const SITE_NAMES := ["Reedbank", "Lookout", "Boardwalk Bend"]
const DIRECTIONS := [
	"Find Reedbank just north of the entry trail, west of Iona.",
	"For the Lookout, take the south spur off Iona's trail, then head west to the cache.",
	"Follow the trail southeast from the waystation to Boardwalk Bend. The post is just north of the bend.",
]
const NOTES := [
	"Wingull feathers are caught in the reeds above the high-water line.",
	"Pairs of small hoofprints lead toward the lookout. Wooloo grazed here.",
	"A set of Chewtle tracks runs from the mud into the channel.",
]
const SIGHTINGS := [
	"Wingull at Reedbank",
	"Wooloo at the Lookout",
	"Chewtle at Boardwalk Bend",
]
const SIGHTING_NOTES := [
	"A Wingull glides low over the reeds, then banks into the wind.",
	"A Wooloo noses through short grass below the lookout ledge.",
	"A Chewtle surfaces by the bend and perches on a sun-warmed stone.",
]
const OBSERVATIONS_KEY := "willowmere.survey.observations"
const FILED_KEY := "willowmere.survey.filed"
const ROTATION_KEY := "willowmere.survey.rotation"
const SIGHTING_KEY := "willowmere.survey.sighting"

const INK := Color("263d3c")
const WOOD := Color("835842")
const CREAM := Color("fff0c0")
const TEAL := Color("61d9c6")
const GOLD := Color("ffe17d")
const FADED := Color("98b4a4")
const POST_ART := [
	"......xx........",
	"......xaaaax....",
	"......xaaaaax...",
	"......xaaax.....",
	"..xxxxxxxxxxxx..",
	".xaaaaaaaaaaaax.",
	".xaaaaaaaaaaaax.",
	".xaaaxxxxxaaaax.",
	".xaaxccxccxaaax.",
	".xaaaxxxxxaaaax.",
	".xaaaaaaaaaaaax.",
	"..xxxxxxxxxxxx..",
	"......xwwx......",
	"......xwwx......",
	"......xwwx......",
	"....xxwwwwxx....",
]
const BOARD_ART := [
	"....xxxxxxxx....",
	"...xaaaaaaaaax..",
	"..xaaaaaaaaaaax.",
	".xxxxxxxxxxxxxxx",
	".xwcccccccccwwx.",
	".xwcccccccccwwx.",
	".xwcxxxccxcxwwx.",
	".xwccccccccwwx..",
	".xwcxxxxccwwwwx.",
	".xwccccccccwwwx.",
	".xwccxxccccwwwx.",
	".xwwwwwwwwwwwwx.",
	"..xxxxxxxxxxxx..",
	"...xwx....xwx...",
	"...xwx....xwx...",
	"...xxx....xxx...",
]
const TRAM_ART := [
	"..xxxx....xxxx..",
	"..xaax....xaax..",
	"..xwxxxxxxxxwx..",
	"..xwwwwwwwwwwx..",
	"..xwxxxxxxwwx...",
	"..xxxaaaaxwwx...",
	"..xaxaccaxwwx...",
	"..xaxaccaxwwx...",
	"..xaxaaaaxwwx...",
	"..xxxaaaaxxxx...",
	".xaaaaaaaaaaaax.",
	"xwwwwwwwwwwwwwwx",
	"xwxxxxxxxxxxxxwx",
	".xaax......xaax.",
	".xxxx......xxxx.",
	"................",
]

static var _textures: Dictionary = {}


static func has_prop(tile: Vector2i) -> bool:
	return tile == BOARD or tile in SITES or tile in TRAM_TILES


static func has_filed() -> bool:
	return GameState.harvests.has(FILED_KEY)


static func interaction_hint(tile: Vector2i) -> String:
	if tile == BOARD:
		return "E  Read the survey noticeboard"
	if tile in TRAM_TILES:
		if has_filed():
			return "E  Ride to the lookout" if tile == TRAM_STATION else "E  Ride to the waystation"
		return "E  Check the lookout tram"
	var site: int = SITES.find(tile)
	return "E  Observe at %s" % SITE_NAMES[site] if site >= 0 else ""


static func interact(field: Variant, tile: Vector2i, travel: Callable) -> bool:
	if tile == BOARD:
		_read_board(field)
	elif tile in TRAM_TILES:
		if not has_filed():
			field._show_dialogue(["Lookout tram closed. File the first survey at the waystation noticeboard to open it."])
		elif tile == TRAM_STATION:
			travel.call(field, LOOKOUT_LANDING, Vector2i.DOWN, "Willowmere lookout tram", "The tram brings you to the lookout.")
		else:
			travel.call(field, STATION_LANDING, Vector2i.DOWN, "Willowmere lookout tram", "The tram brings you to the waystation.")
	elif tile in SITES:
		_observe(field, SITES.find(tile))
	else:
		return false
	return true


static func minimap_color(tile: Vector2i) -> Color:
	if tile == BOARD:
		return GOLD if _report_ready() else CREAM
	if tile in TRAM_TILES:
		return TEAL if has_filed() else FADED
	return _post_color(SITES.find(tile))


static func append_drawables(field: Variant, drawables: Array, area: Rect2) -> void:
	_append_prop(field, drawables, area, BOARD, &"board", BOARD_ART, minimap_color(BOARD))
	for tile: Vector2i in SITES:
		_append_prop(field, drawables, area, tile, &"post", POST_ART, minimap_color(tile))
	for tile: Vector2i in TRAM_TILES:
		_append_prop(field, drawables, area, tile, &"tram", TRAM_ART, minimap_color(tile))


static func _read_board(field: Variant) -> void:
	if has_filed():
		var lines: Array[String] = []
		if GameState.harvests.has(SIGHTING_KEY):
			GameState.harvests.erase(SIGHTING_KEY)
			GameState.harvests[ROTATION_KEY] = (_active_site() + 1) % SITES.size()
			GameState.potions += 1
			_save_progress(field)
			lines.append("Sighting filed. You received a Potion!")
		var site := _active_site()
		lines.append("Look for %s. Observe at the gold post, then report here for a Potion." % SIGHTINGS[site])
		lines.append(DIRECTIONS[site])
		lines.append("The lookout tram runs both ways. Use the teal platform just south of the waystation trail or beside the lookout cache.")
		field._show_dialogue(lines)
		return
	if _report_ready():
		GameState.harvests[FILED_KEY] = 1
		GameState.ball_counts["great"] = int(GameState.ball_counts["great"]) + 1
		_save_progress(field)
		field._show_dialogue([
			"Willowmere survey filed! You received a Great Ball and opened the lookout tram.",
			"Use the teal platforms just south of the waystation trail and beside the lookout cache to ride either way.",
			"A new sighting is available. Read this board again for the lead.",
		])
		return
	var directions: Array[String] = []
	for site: int in SITES.size():
		if not _is_observed(site):
			directions.append(DIRECTIONS[site])
	var lines: Array[String] = [
		"Willowmere Survey · %d/%d logged. Press E at each teal flag to observe, then report here for a Great Ball and tram access." % [
			SITES.size() - directions.size(), SITES.size(),
		],
	]
	lines.append_array(directions)
	field._show_dialogue(lines)


static func _observe(field: Variant, site: int) -> void:
	if has_filed():
		if site != _active_site():
			field._show_dialogue([NOTES[site], "Check the waystation board for the current sighting."])
		elif GameState.harvests.has(SIGHTING_KEY):
			field._show_dialogue(["Sighting already logged. Report to the waystation noticeboard."])
		else:
			GameState.harvests[SIGHTING_KEY] = 1
			_save_progress(field)
			field._show_dialogue([SIGHTING_NOTES[site], "Sighting logged. Report to the waystation noticeboard."])
		return
	if _is_observed(site):
		field._show_dialogue(["%s already logged. Check the waystation noticeboard for the remaining posts." % SITE_NAMES[site]])
		return
	var observed := int(GameState.harvests.get(OBSERVATIONS_KEY, 0))
	GameState.harvests[OBSERVATIONS_KEY] = observed | (1 << site)
	_save_progress(field)
	var instruction := "Report to the waystation noticeboard." if _report_ready() else "The waystation noticeboard lists the other posts."
	field._show_dialogue([NOTES[site], "%s observation logged. %s" % [SITE_NAMES[site], instruction]])


static func _is_observed(site: int) -> bool:
	return (int(GameState.harvests.get(OBSERVATIONS_KEY, 0)) & (1 << site)) != 0


static func _report_ready() -> bool:
	if has_filed():
		return GameState.harvests.has(SIGHTING_KEY)
	var required := (1 << SITES.size()) - 1
	return (int(GameState.harvests.get(OBSERVATIONS_KEY, 0)) & required) == required


static func _active_site() -> int:
	return int(GameState.harvests.get(ROTATION_KEY, 0)) % SITES.size()


static func _post_color(site: int) -> Color:
	if has_filed():
		return GOLD if site == _active_site() and not GameState.harvests.has(SIGHTING_KEY) else FADED
	return FADED if _is_observed(site) else TEAL


static func _save_progress(field: Variant) -> void:
	field._update_minimap()
	field._confirm()
	field._autosave("Willowmere survey")


static func _append_prop(
	field: Variant, drawables: Array, area: Rect2, tile: Vector2i, kind: StringName, art: Array, accent: Color,
) -> void:
	var feet: Vector2 = field._tile_to_feet(tile)
	var rect := Rect2(feet - Vector2(16, 30), Vector2(32, 32))
	if area.intersects(rect):
		drawables.append({
			"y": feet.y, "tex": _texture(kind, art, accent), "rect": rect,
			"shadow": {"rx": 12.0, "ry": 3.0}, "occluder": false,
		})


static func _texture(kind: StringName, art: Array, accent: Color) -> Texture2D:
	var key := "%s:%s" % [kind, accent.to_html()]
	if not _textures.has(key):
		var image := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		var palette := {"x": INK, "w": WOOD, "c": CREAM, "a": accent}
		for y: int in art.size():
			var row: String = art[y]
			for x: int in row.length():
				if row[x] != ".":
					image.set_pixel(x, y, palette[row[x]])
		_textures[key] = ImageTexture.create_from_image(image)
	return _textures[key]

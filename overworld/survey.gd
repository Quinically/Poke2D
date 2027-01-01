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

const APPROACHED_KEY := "willowmere.survey.approached"
const REPORTS_KEY := "willowmere.survey.reports"
const GATHERING_READY_KEY := "willowmere.gathering.ready"
const GATHERING_LEFT_KEY := "willowmere.gathering.left"
const GATHERING_SPECIES_KEY := "willowmere.gathering.species"
const REPORTS_PER_GATHERING := 3
const GATHERING_ENCOUNTERS := 5
const GATHERING_CHANCE := 65
const GATHERING_SHINY_ODDS := 100
const GATHERING_LEVEL := 12
# The partners you did not pick come first. Saves hold an index into this list,
# so only add to the end.
const GATHERING_SPECIES := ["Scorbunny", "Grookey", "Sobble", "Ralts", "Rookidee", "Mareanie"]
const SIGHTED := [
	{"species": "Wingull", "level": 14, "ability": "Keen Eye", "moves": ["Water Gun", "Quick Attack", "Supersonic"]},
	{"species": "Wooloo", "level": 14, "ability": "Fluffy", "moves": ["Tackle", "Defense Curl", "Growl"]},
	{"species": "Chewtle", "level": 14, "ability": "Strong Jaw", "moves": ["Water Gun", "Bite", "Tackle"]},
]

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
			GameState.harvests.erase(APPROACHED_KEY)
			var reports := int(GameState.harvests.get(REPORTS_KEY, 0)) + 1
			GameState.harvests[REPORTS_KEY] = reports
			if reports % REPORTS_PER_GATHERING == 0:
				GameState.harvests[GATHERING_READY_KEY] = 1
			_save_progress(field)
			lines.append("Sighting filed. You received a Potion!")
		if GameState.harvests.has(GATHERING_READY_KEY):
			lines.append("Your reports point to a rare gathering. Two groups are moving through Willowmere, and you have time to follow one.")
			field._show_dialogue(lines, _choose_gathering.bind(field))
			return
		var left := int(GameState.harvests.get(GATHERING_LEFT_KEY, 0))
		if left > 0:
			lines.append("%s are gathering in Willowmere's tall grass for %d more encounters." % [_gathering_species(), left])
		var site := _active_site()
		lines.append("Look for %s. Watch or approach it at the gold post, then report here for a Potion." % SIGHTINGS[site])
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
		elif GameState.harvests.has(APPROACHED_KEY):
			_log_sighting(field, "The %s has moved on. You sketch the tracks it left." % SIGHTED[site]["species"])
		elif not GameState.has_usable_party():
			_log_sighting(field, SIGHTING_NOTES[site])
		else:
			field._show_dialogue([SIGHTING_NOTES[site]], _offer_sighting.bind(field, site))
		return
	if _is_observed(site):
		field._show_dialogue(["%s already logged. Check the waystation noticeboard for the remaining posts." % SITE_NAMES[site]])
		return
	var observed := int(GameState.harvests.get(OBSERVATIONS_KEY, 0))
	GameState.harvests[OBSERVATIONS_KEY] = observed | (1 << site)
	_save_progress(field)
	var instruction := "Report to the waystation noticeboard." if _report_ready() else "The waystation noticeboard lists the other posts."
	field._show_dialogue([NOTES[site], "%s observation logged. %s" % [SITE_NAMES[site], instruction]])


## Watching is free. Approaching starts one guaranteed encounter per sighting,
## and the sighting can still be logged after any result.
static func _offer_sighting(field: Variant, site: int) -> void:
	var wild: Dictionary = SIGHTED[site].duplicate(true)
	wild.merge({"name": wild["species"], "nature": _nature(), "evs": {}, "shiny": randi_range(1, 400) == 1})
	wild["moves"] = GameState.MoveTutor.encounter_moves(wild, GameState.progression)
	field._offer_battle(wild, true, {
		"heading": "FIELD SIGHTING", "question": "It hasn't noticed you yet.",
		"accept": "Approach", "decline": "Watch quietly", "cancellable": true,
		"accepted": func() -> void: GameState.harvests[APPROACHED_KEY] = 1,
		"declined": _log_sighting.bind(field, "You watch until it wanders off."),
	})


static func _log_sighting(field: Variant, note: String) -> void:
	GameState.harvests[SIGHTING_KEY] = 1
	_save_progress(field)
	field._show_dialogue([note, "Sighting logged. Report to the waystation noticeboard."])


static func gathering_options() -> Array[String]:
	var options: Array[String] = []
	for wanted_new: bool in [true, false]:
		for species: String in GATHERING_SPECIES:
			if options.size() < 2 and species not in options and GameState.has_journal_species(species) != wanted_new:
				options.append(species)
	return options


static func _choose_gathering(field: Variant) -> void:
	var options := gathering_options()
	var team: Array[Dictionary] = []
	for species: String in options:
		team.append({"species": species, "level": GATHERING_LEVEL})
	field._offer_battle({"name": "", "team": team}, false, {
		"heading": "RARE GATHERING", "title": "Which group will you follow?",
		"question": "It stays for %d encounters in Willowmere grass." % GATHERING_ENCOUNTERS,
		"accept": options[0], "decline": options[1], "cancellable": true, "no_battle": true,
		"accepted": _start_gathering.bind(field, options[0]),
		"declined": _start_gathering.bind(field, options[1]),
	})


static func _start_gathering(field: Variant, species: String) -> void:
	GameState.harvests.erase(GATHERING_READY_KEY)
	GameState.harvests[GATHERING_SPECIES_KEY] = GATHERING_SPECIES.find(species)
	GameState.harvests[GATHERING_LEFT_KEY] = GATHERING_ENCOUNTERS
	_save_progress(field)
	field._show_dialogue(["%s are gathering in Willowmere's tall grass! Look for them over the next %d encounters. Shiny ones turn up more often than usual." % [species, GATHERING_ENCOUNTERS]])


## Called for each Willowmere grass encounter. Empty means use the usual table.
static func roll_gathering() -> Dictionary:
	var left := int(GameState.harvests.get(GATHERING_LEFT_KEY, 0))
	if left <= 0:
		return {}
	GameState.harvests[GATHERING_LEFT_KEY] = left - 1
	# The last encounter always delivers, so following a group is never wasted.
	if left > 1 and randi_range(1, 100) > GATHERING_CHANCE:
		return {}
	var species := _gathering_species()
	return {
		"name": species, "species": species, "level": GATHERING_LEVEL + randi_range(0, 2),
		"ability": GameState.progression[species]["abilities"][0], "moves": [],
		"nature": _nature(), "evs": {}, "shiny": randi_range(1, GATHERING_SHINY_ODDS) == 1,
	}


static func _gathering_species() -> String:
	return GATHERING_SPECIES[clampi(int(GameState.harvests.get(GATHERING_SPECIES_KEY, 0)), 0, GATHERING_SPECIES.size() - 1)]


static func _nature() -> String:
	return ["Hardy", "Jolly", "Adamant", "Timid", "Modest", "Calm"].pick_random()


static func _is_observed(site: int) -> bool:
	return (int(GameState.harvests.get(OBSERVATIONS_KEY, 0)) & (1 << site)) != 0


static func _report_ready() -> bool:
	if has_filed():
		return GameState.harvests.has(SIGHTING_KEY) or GameState.harvests.has(GATHERING_READY_KEY)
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

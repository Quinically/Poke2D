extends RefCounted
## Shared display and rules for field and battle items.

const SHOP_ITEMS: Array[String] = ["potion", "poke", "super_potion", "revive", "great", "ultra", "master", "water_stone", "leaf_stone"]
const STONES: Array[String] = ["water_stone", "leaf_stone", "dawn_stone"]
const BALLS: Array[String] = ["poke", "great", "ultra", "master"]
const INVENTORY_ITEMS: Array[String] = ["potion", "super_potion", "revive", "poke", "great", "ultra", "master", "berry", "water_stone", "leaf_stone", "dawn_stone"]
const MEDICINE_HP := {"potion": 20, "super_potion": 60}
const ITEMS := {
	"potion": {
		"title": "Potion", "price": 300, "description": "Restores 20 HP to a Pokémon that hasn't fainted.",
	},
	"super_potion": {
		"title": "Super Potion", "price": 700, "description": "Restores 60 HP to a Pokémon that hasn't fainted.",
	},
	"revive": {
		"title": "Revive", "price": 1500, "description": "Revives a fainted Pokémon with half of its maximum HP.",
	},
	"poke": {
		"title": "Poké Ball", "price": 200, "description": "A standard ball for catching wild Pokémon.",
	},
	"great": {
		"title": "Great Ball", "price": 600, "description": "Catches wild Pokémon more reliably than a Poké Ball.",
	},
	"ultra": {
		"title": "Ultra Ball", "price": 1200, "description": "Catches wild Pokémon more reliably than a Great Ball.",
	},
	"master": {
		"title": "Master Ball", "price": 99999, "description": "Always catches the wild Pokémon it hits.",
	},
	"water_stone": {
		"title": "Water Stone", "price": 3000, "description": "A clear blue stone. Evolves Lombre into Ludicolo.",
	},
	"leaf_stone": {
		"title": "Leaf Stone", "price": 3000, "description": "A stone with a leaf inside. Evolves Nuzleaf into Shiftry.",
	},
	"dawn_stone": {
		"title": "Dawn Stone", "price": 0, "sale_price": 1500, "description": "It sparkles like an eye. Evolves Kirlia into Gallade. A Summit Cup prize.",
	},
	"berry": {
		"title": "Ripe Berry", "price": 0, "sale_price": 150, "description": "A berry picked from an Aurea Town bush. Sell it at the Mart.",
	},
}
const BOTTLE_PIXELS: Array[String] = [
	"................",
	".......oooo.....",
	"......ohssso....",
	"......osssso....",
	"......ooooo.....",
	"......owdo......",
	".....owwwdo.....",
	"....obbbdddo....",
	"...ohhwwsdddo...",
	"...ohwsssssdo...",
	"...obsssssddo...",
	"...obsssssddo...",
	"...obbbdddddo...",
	"....obdddddo....",
	".....oooooo.....",
	"................",
]
const REVIVE_PIXELS: Array[String] = [
	"................",
	".......oo.......",
	"......ohwo......",
	".....ohwsdo.....",
	"....ohwwssdo....",
	"...ohwwsssddo...",
	"..ohwwsssssddo..",
	".ooowsssddddooo.",
	"..odowsdddoddo..",
	"...odobddoddo...",
	"....odoboddo....",
	".....ododdo.....",
	"......oddo......",
	".......oo.......",
	"................",
	"................",
]
const STONE_PIXELS: Array[String] = [
	"................",
	"................",
	"......oooo......",
	"....oohhwwoo....",
	"...ohhwwsssdo...",
	"..ohhwwbsssddo..",
	"..ohwwsbbssddo..",
	".ohwwssbhbsssdo.",
	".owwsssbhbssddo.",
	".owwssbbhbsdddo.",
	"..owssbbbssddo..",
	"..odsssbssdddo..",
	"...oddsssdddo...",
	"....oodddooo....",
	"......ooo.......",
	"................",
]
const BERRY_PIXELS: Array[String] = [
	"................",
	"............o...",
	".........oooso..",
	"........obssso..",
	"....oo.obssdo...",
	"...oddocddoo....",
	"....oddodoo.....",
	"...oobbboo......",
	"..ohwwwwsdo.....",
	".ohwwssssddo....",
	".ohwsssssddo....",
	".owwsssssddo....",
	"..owsssdddo.....",
	"...obddddo......",
	"....ooooo.......",
	"................",
]

static var _icons: Dictionary[String, Texture2D] = {}


static func title(item_id: String) -> String:
	return ITEMS.get(item_id, {}).get("title", "")


static func description(item_id: String) -> String:
	return ITEMS.get(item_id, {}).get("description", "")


static func buy_price(item_id: String) -> int:
	return ITEMS.get(item_id, {}).get("price", 0)


static func sale_price(item_id: String) -> int:
	return ITEMS.get(item_id, {}).get("sale_price", floori(buy_price(item_id) / 2.0))


static func is_medicine(item_id: String) -> bool:
	return MEDICINE_HP.has(item_id) or item_id == "revive"


static func is_stone(item_id: String) -> bool:
	return STONES.has(item_id)


static func healed_hp(item_id: String, hp: int, max_hp: int) -> int:
	if max_hp <= 0 or hp < 0 or hp >= max_hp:
		return hp
	if item_id == "revive":
		return maxi(1, floori(max_hp / 2.0)) if hp == 0 else hp
	if hp == 0:
		return hp
	return mini(max_hp, hp + int(MEDICINE_HP.get(item_id, 0)))


static func icon(item_id: String) -> Texture2D:
	if _icons.has(item_id):
		return _icons[item_id]
	var texture: Texture2D
	match item_id:
		"potion":
			texture = _pixel_icon(BOTTLE_PIXELS, "fbebff", "e8b5f2", "a764bd", "b785d2", "633d8a")
		"super_potion":
			texture = _pixel_icon(BOTTLE_PIXELS, "fdfff3", "a7f8e8", "32b4b2", "65ced1", "266f88")
		"revive":
			texture = _pixel_icon(REVIVE_PIXELS, "ffffda", "fff397", "fbc644", "ffc465", "bd712f")
		"water_stone":
			texture = _pixel_icon(STONE_PIXELS, "eafcff", "9ddcf5", "4b9fe0", "d9f6ff", "2a5fae")
		"leaf_stone":
			texture = _pixel_icon(STONE_PIXELS, "f6ffdf", "c5e58e", "78b856", "f2c955", "3f7a45")
		"dawn_stone":
			texture = _pixel_icon(STONE_PIXELS, "ffffff", "c8f3e4", "74cdb9", "ffe58a", "3d8a86")
		"berry":
			texture = _pixel_icon(BERRY_PIXELS, "ffd6c6", "ffa791", "dc5a60", "386a51", "a33659", true)
		_:
			if BALLS.has(item_id):
				texture = load("res://assets/balls/%s.png" % item_id)
	if texture != null:
		_icons[item_id] = texture
	return texture


static func _pixel_icon(
	pixels: Array[String], highlight: String, light: String,
	mid: String, accent: String, shadow: String, berry := false
) -> Texture2D:
	var colors: Dictionary[String, Color] = {
		"o": Color("262c46"), "h": Color(highlight), "w": Color(light),
		"s": Color(mid), "b": Color(accent), "d": Color(shadow), "c": Color("875a43"),
	}
	var image := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	for y: int in pixels.size():
		var row: String = pixels[y]
		for x: int in row.length():
			var pixel: String = row[x]
			if pixel == ".":
				continue
			var color: Color = colors[pixel]
			if berry and y < 7 and pixel in ["s", "d"]:
				color = Color("85b950") if pixel == "s" else Color("517744")
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)

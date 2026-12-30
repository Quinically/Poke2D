extends RefCounted
## A party companion uses the player's traveled path, including wall slides.

const PartyPanel := preload("res://overworld/party_panel.gd")
const TRAIL_LENGTH := 36.0
const EXTRA_LEASH := 24.0
const STRIDE_LENGTH := 104.0
const TELEPORT_DISTANCE := 48.0
const MIN_SEPARATION := 22.0

var position := Vector2.ZERO
var visible := false
var facing := Vector2i.DOWN
var stride := 0.0
var walking := false
var species := ""
var shiny := false

var _trail: Array[Vector2] = []
var _extra_gap := 0.0
var _textures: Dictionary[String, Texture2D] = {}


func update(party: Array, player: Vector2, player_walking: bool) -> void:
	species = ""
	shiny = false
	for member: Dictionary in party:
		if float(member.get("hp_frac", 1.0)) > 0.0:
			species = String(member.get("species", ""))
			shiny = bool(member.get("shiny", false))
			break
	if _trail.is_empty() or _trail[-1].distance_squared_to(player) > TELEPORT_DISTANCE * TELEPORT_DISTANCE:
		reset(player)
	if species.is_empty():
		reset(player)
		return
	var player_step := _trail[-1].distance_to(player)
	if player_step > 0.1:
		_trail.append(player)
		if visible:
			# Ease into the follow with a longer leash that stays bounded on long walks.
			_extra_gap = lerpf(_extra_gap, EXTRA_LEASH, 1.0 - exp(-player_step / 34.0))

	var remaining := TRAIL_LENGTH + _extra_gap
	for i: int in range(_trail.size() - 1, 0, -1):
		var segment := _trail[i - 1] - _trail[i]
		var length := segment.length()
		if length >= remaining:
			var target := _trail[i] + segment * (remaining / length)
			var travel := target - position
			if not visible or travel.length_squared() > 0.0001:
				facing = _cardinal(-segment)
			if visible:
				stride = fposmod(stride + travel.length() / STRIDE_LENGTH, 1.0)
			position = target
			visible = player.distance_squared_to(position) >= MIN_SEPARATION * MIN_SEPARATION
			walking = visible and player_walking
			if i > 1:
				_trail = _trail.slice(i - 1)
			return
		remaining -= length
	visible = false
	walking = false


func reset(player: Vector2) -> void:
	_trail.assign([player])
	_extra_gap = 0.0
	position = player
	visible = false
	walking = false
	stride = 0.0


func texture() -> Texture2D:
	if not visible:
		return null
	var back := facing.y < 0
	var key := species + ("_shiny" if shiny else "") + ("_back" if back else "")
	if not _textures.has(key):
		var path := PartyPanel.sprite_path(species, shiny, back)
		var sprite: Texture2D = load(path) if ResourceLoader.exists(path) else null
		if not sprite and back:
			path = PartyPanel.sprite_path(species, shiny)
			sprite = load(path) if ResourceLoader.exists(path) else null
		var trimmed: Texture2D
		if sprite:
			var atlas := AtlasTexture.new()
			atlas.atlas = sprite
			atlas.region = Rect2(sprite.get_image().get_used_rect())
			atlas.filter_clip = true
			trimmed = atlas
		_textures[key] = trimmed
	return _textures[key]


func _cardinal(direction: Vector2) -> Vector2i:
	if absf(direction.x) > absf(direction.y):
		return Vector2i.RIGHT if direction.x > 0.0 else Vector2i.LEFT
	return Vector2i.DOWN if direction.y > 0.0 else Vector2i.UP

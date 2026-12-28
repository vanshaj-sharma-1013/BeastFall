extends Control
## The ground close around the player, seen from above with north up, and what is on it: animals, packs
## and other hunters. Things only show once they are within the range in data/world_rules.json.

const GameData := preload("res://systems/game_data.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const AVATARS := "res://ui/avatars/%s.png"
const REFRESH_S := 0.2
## Animals of one kind this close together are one group with one name.
const GROUP_M := 45.0
const ANIMAL := Color("#ffb03b")
const LEADER := Color("#ff4d3d")
const HUNTER := Color("#6fc6ff")
const GOLD := Color("#d6a456")

## func() -> {"at": Vector3, "yaw": float, "things": [{"at", "name", "kind", "face"}]}. "kind" is "animal",
## "leader" or "hunter", "face" a warrior id for the picture of a leader.
var look := Callable()
var world_size_m := ChunkStreamer.WORLD_SIZE_KM * 1000.0

var _ground := AtlasTexture.new()
var _picture := TextureRect.new()
var _view: Dictionary = {}
var _wait := 0.0


static func range_m() -> float:
	return float(GameData.world().wildlife.map_range_m)


## What is close enough to show, with its place on the map from -1 to 1.
static func within_range(at: Vector3, things: Array) -> Array:
	var shown := []
	for thing: Dictionary in things:
		var offset := Vector2(thing.at.x - at.x, thing.at.z - at.z) / range_m()
		if offset.length() <= 1.0:
			shown.append(thing.merged({"place": offset}))
	return shown


## One name for each group: [{"text", "place"}].
static func names(shown: Array) -> Array:
	var groups: Array[Dictionary] = []
	for thing: Dictionary in shown:
		var found := {}
		for group in groups:
			if thing.kind != "hunter" and group.kind != "hunter" and group.name == thing.name \
					and group.places.any(func(place: Vector2) -> bool: return place.distance_to(thing.place) * range_m() < GROUP_M):
				found = group
				break
		if found.is_empty():
			found = {"name": thing.name, "kind": thing.kind, "leader": "", "places": []}
			groups.append(found)
		found.places.append(thing.place)
		if thing.kind == "leader":
			found.leader = thing.title
	return groups.map(func(group: Dictionary) -> Dictionary:
		var middle := Vector2.ZERO
		for place: Vector2 in group.places:
			middle += place / group.places.size()
		var text: String = group.name
		if group.leader != "":
			text = "%s pack" % group.leader
		elif group.places.size() > 1:
			text += " x%d" % group.places.size()
		return {"text": text, "place": middle, "lowest": group.places.reduce(func(most: float, place: Vector2) -> float: return maxf(most, place.y), -1.0)})


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if ResourceLoader.exists(ChunkStreamer.GROUND_COLOR_PATH):
		_ground.atlas = load(ChunkStreamer.GROUND_COLOR_PATH)
	var solid := Shader.new() # The picture's alpha holds lava and shore foam, not see-through.
	solid.code = "shader_type canvas_item;\nvoid fragment() { COLOR = vec4(texture(TEXTURE, UV).rgb * 0.8, 1.0); }"
	_picture.material = ShaderMaterial.new()
	_picture.material.shader = solid
	_picture.texture = _ground
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.show_behind_parent = true
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_picture)


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0 and look.is_valid():
		_wait = REFRESH_S
		_view = look.call()
		queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var side := size.x
	var middle := Vector2(side, side) * 0.5
	var area := Rect2(Vector2.ZERO, Vector2(side, side))
	if _view.is_empty():
		return
	_picture.size = area.size
	if _ground.atlas != null:
		var texels := _ground.atlas.get_size() / world_size_m
		var center := Vector2(_view.at.x + world_size_m * 0.5, _view.at.z + world_size_m * 0.5) * texels
		var half := texels * range_m()
		_ground.region = Rect2(center - half, half * 2.0)
	draw_arc(middle, side * 0.25, 0, TAU, 48, Color(1, 1, 1, 0.25), 1.5, true)
	draw_arc(middle, side * 0.5 - 2.0, 0, TAU, 64, Color(GOLD, 0.6), 2.0, true)
	var shown := within_range(_view.at, _view.things)
	for thing: Dictionary in shown:
		var spot: Vector2 = middle + thing.place * side * 0.5
		if thing.kind == "leader":
			draw_circle(spot, 17.0, LEADER)
			var picture := AVATARS % thing.face
			if ResourceLoader.exists(picture):
				draw_texture_rect(load(picture), Rect2(spot - Vector2(14, 14), Vector2(28, 28)), false)
		else:
			draw_circle(spot, 7.0, Color.BLACK)
			draw_circle(spot, 5.5, ANIMAL if thing.kind == "animal" else HUNTER)
	var facing := Vector2.UP.rotated(-_view.yaw)
	var arrow := PackedVector2Array([middle + facing * 13.0, middle + facing.rotated(2.5) * 11.0, middle - facing * 4.0, middle + facing.rotated(-2.5) * 11.0])
	draw_colored_polygon(arrow, Color(1, 0.9, 0.3))
	for entry: Dictionary in names(shown):
		var width := font.get_string_size(entry.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var at := Vector2(middle.x + entry.place.x * side * 0.5 - width * 0.5, middle.y + entry.lowest * side * 0.5 + 30.0)
		at = at.clamp(Vector2(4, 16), Vector2(maxf(4.0, side - width - 4.0), side - 6.0))
		draw_string_outline(font, at, entry.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 6, Color.BLACK)
		draw_string(font, at, entry.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	draw_rect(area, GOLD, false, 2.0)
	var note := "Within %d m of you" % roundi(range_m()) if not shown.is_empty() else "Nothing within %d m" % roundi(range_m())
	draw_string(font, Vector2(0, side + 20.0), note, HORIZONTAL_ALIGNMENT_CENTER, side, 15)

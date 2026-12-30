extends Control
## The ground close around the player, seen from above with north up, and what is on it: animals, packs
## and other hunters. Things only show once they are within the range in data/world_rules.json.

## Another player on it was tapped.
signal picked(id: int)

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
## The ground is painted this many dots wide.
const DOTS := 84
const GRASS := Color(0.42, 0.62, 0.20)
const SAND := Color(0.88, 0.73, 0.47)
const SNOW := Color(0.92, 0.95, 0.99)
const ICE := Color(0.62, 0.84, 0.93)
const WATER := Color(0.20, 0.52, 0.62)
const LAVA := Color(1.0, 0.45, 0.10)
const TRAIL := Color(0.62, 0.49, 0.32)
const DIRT := {"jungle": Color(0.52, 0.45, 0.33), "mountains": Color(0.56, 0.54, 0.51), "snow": Color(0.55, 0.57, 0.62), "lava_ash": Color(0.27, 0.25, 0.25), "desert": Color(0.78, 0.60, 0.40)}
const TREE := Color(0.10, 0.27, 0.10)
const STONE := Color(0.36, 0.35, 0.34)

const TAP_REACH := 34.0

## func() -> {"at": Vector3, "yaw": float, "things": [{"at", "name", "kind", "face"}]}. "kind" is "animal",
## "leader" or "hunter", "face" a warrior id for the picture of a leader. Hunters also have an "id".
var look := Callable()
var sampler: ChunkStreamer.Sampler
## func(at: Vector3, range_m: float) -> the trunks and boulders there, see world/obstacles.gd.
var solids_around := Callable()

var _picture := TextureRect.new()
var _task := -1
var _painted: Image
var _view: Dictionary = {}
var _wait := 0.0
## Pictures that are on the map. A picture nobody holds on to turns into a white square.
var _faces: Dictionary = {}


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
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.show_behind_parent = true
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_picture)


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Paints the ground around the player on another thread. Nobody walks while the map is open, so once is enough.
func _start_painting() -> void:
	if sampler == null or _task != -1 or _picture.texture != null:
		return
	var solids: Array = solids_around.call(_view.at, range_m()) if solids_around.is_valid() else []
	_task = WorkerThreadPool.add_task(func() -> void: _painted = paint(sampler, _view.at, range_m(), solids), false, "Map around the player")


func _process(delta: float) -> void:
	if _task != -1 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_picture.texture = ImageTexture.create_from_image(_painted)
	_wait -= delta
	if _wait <= 0.0 and look.is_valid():
		_wait = REFRESH_S
		_view = look.call()
		_start_painting()
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventScreenTouch or event.pressed or event.canceled or _view.is_empty():
		return
	var best := -1
	var nearest := TAP_REACH
	for thing: Dictionary in within_range(_view.at, _view.things):
		var distance: float = event.position.distance_to(Vector2.ONE * size.x * 0.5 + thing.place * size.x * 0.5)
		if thing.kind == "hunter" and distance < nearest:
			nearest = distance
			best = thing.id
	if best != -1:
		picked.emit(best)


func _draw() -> void:
	var font := get_theme_default_font()
	var side := size.x
	var middle := Vector2(side, side) * 0.5
	var area := Rect2(Vector2.ZERO, Vector2(side, side))
	if _view.is_empty():
		return
	_picture.size = area.size
	draw_arc(middle, side * 0.25, 0, TAU, 48, Color(1, 1, 1, 0.25), 1.5, true)
	draw_arc(middle, side * 0.5 - 2.0, 0, TAU, 64, Color(GOLD, 0.6), 2.0, true)
	var shown := within_range(_view.at, _view.things)
	for thing: Dictionary in shown:
		var spot: Vector2 = middle + thing.place * side * 0.5
		if thing.kind == "leader":
			draw_circle(spot, 17.0, LEADER)
			var picture := AVATARS % thing.face
			if not _faces.has(picture) and ResourceLoader.exists(picture):
				_faces[picture] = load(picture)
			if _faces.has(picture):
				draw_texture_rect(_faces[picture], Rect2(spot - Vector2(14, 14), Vector2(28, 28)), false)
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


# --- Worker thread ------------------------------------------------------------

## The ground within `reach` metres, seen from above: grass, sand, snow, water, lava, trails, trees and boulders.
static func paint(ground: ChunkStreamer.Sampler, at: Vector3, reach: float, solids: Array) -> Image:
	var picture := Image.create_empty(DOTS, DOTS, false, Image.FORMAT_RGB8)
	var step := reach * 2.0 / DOTS
	var above := PackedFloat32Array()
	above.resize(DOTS)
	for row in DOTS:
		var z := at.z - reach + (row + 0.5) * step
		var before := ground.raw_height(at.x - reach - 0.5 * step, z)
		for column in DOTS:
			var x := at.x - reach + (column + 0.5) * step
			var height := ground.raw_height(x, z)
			var slope := height - before + (height - above[column] if row > 0 else height - before)
			before = height
			above[column] = height
			picture.set_pixel(column, row, _color_at(ground, x, z, height) * clampf(0.84 + slope / step * 0.45, 0.45, 1.05))
	for solid: Dictionary in solids:
		var spot := (Vector2(solid.at.x - at.x, solid.at.y - at.z) / reach * 0.5 + Vector2(0.5, 0.5)) * DOTS
		var wide := clampi(roundi((float(solid.reach) + (2.0 if solid.hull.is_empty() else 0.0)) * 2.0 / step), 1, 5)
		picture.fill_rect(Rect2i(Vector2i((spot - Vector2.ONE * wide * 0.5).round()), Vector2i(wide, wide)), TREE if solid.hull.is_empty() else STONE)
	return picture


static func _color_at(ground: ChunkStreamer.Sampler, x: float, z: float, height: float) -> Color:
	if height < ground.sea_y:
		return WATER.darkened(clampf((ground.sea_y - height) * 0.12, 0.0, 0.6))
	var w := ground.weights_at(x, z)
	var total := w.r + w.g + w.b + w.a
	if total < 0.5:
		return LAVA
	var color := GRASS * w.r + SAND * w.g + SNOW * w.b + (DIRT[ground.biome_at(x, z)] as Color) * w.a
	if total < 0.9: # Ice is snow at six tenths.
		color = color.lerp(ICE, clampf((1.0 - total) * 2.5, 0.0, 1.0))
	var open := ground.clearings.around(x, z)
	if not open.is_empty() and ground.clearings.wear(open, x, z) > ground.clearings.EDGE_M - 0.8:
		color = TRAIL
	return color

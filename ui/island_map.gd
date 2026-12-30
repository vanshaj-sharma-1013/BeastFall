extends Control
## The whole island from above. Two fingers or the wheel zoom, one finger moves it around. Regions that are
## still closed are dark. Camps, gates, the other hunters and the player are marked on it.

## A mark was tapped, or the land between the marks: then "kind" is "region".
signal picked(kind: String, id: Variant)
## The place that was tapped, 0..1 across the map.
signal pointed(uv: Vector2)

const GameData := preload("res://systems/game_data.gd")
const Messages := preload("res://ui/messages.gd")
const MAP_SHADER := preload("res://ui/fog_map.gdshader")
const PICTURE := "res://ui/art/island.png"
const REGIONS := "res://ui/art/island_regions.png"
const AVATARS := "res://ui/avatars/%s.png"
## The part of the picture with the island on it.
const ISLAND := Rect2(0.075, 0.05, 0.85, 0.90)
const MOST_ZOOM := 16.0
const BUTTON_STEP := 1.8
const WHEEL_STEP := 1.2
## A finger that slid this far was not a tap, and one this close to a mark still means it.
const TAP_SLIDE := 12.0
const TAP_REACH := 30.0
## From these zooms on, the trails and the names of gates show.
const TRAILS_FROM := 2.0
const NAMES_FROM := 4.0
const TEXT := 15
const LINE := 17.0
const ME := Color(1.0, 0.9, 0.3)
const HUNTER := Color("#6fc6ff")
const TRAIL := Color(0.30, 0.20, 0.10, 0.8)
const PLATE := Color(0.06, 0.06, 0.07, 0.82)
## The sea at the edge of the picture. It goes on beside it.
const SEA := Color8(5, 26, 52)

## What is marked: {"kind" ("camp", "gate" or "hunter"), "id", "at" (0..1), "name"} and, if wanted, "color",
## "icon" (a drawing), "face" (a warrior's id) and "is_open".
var marks: Array[Dictionary] = []:
	set(value):
		marks = value
		_top.queue_redraw()
## Where the player is (0..1), and which way they look. Negative when they are nowhere.
var me := Vector2(-1.0, -1.0)
var me_yaw := 0.0
var zoom := 1.0
## What is in the middle of the view.
var middle := Vector2(0.5, 0.5)

var _picture := ColorRect.new()
var _material := ShaderMaterial.new()
var _top := Control.new()
var _open: Array = []
var _trails: Array[PackedVector2Array] = []
var _textures: Dictionary = {} # Kept while they are drawn.
var _regions: Image
var _fingers: Dictionary = {}
var _slid := 0.0


func _ready() -> void:
	clip_contents = true
	Input.emulate_touch_from_mouse = true # So a mouse works on a PC.
	_material.shader = MAP_SHADER
	_material.set_shader_parameter("island", load(PICTURE))
	var regions: Texture2D = load(REGIONS)
	_regions = regions.get_image()
	_material.set_shader_parameter("regions", regions)
	_picture.material = _material
	var sea := ColorRect.new()
	sea.color = SEA
	for layer: Control in [sea, _picture, _top]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(layer)
	for layer: Control in [sea, _top]:
		layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_top.draw.connect(_draw_marks)
	for trail: Array in GameData.table("trails").trails:
		var line := PackedVector2Array()
		for point: Array in trail:
			line.append(Vector2(point[0], point[1]))
		_trails.append(line)
	var buttons := VBoxContainer.new()
	for entry: Array in [["plus", func() -> void: zoom_at(size * 0.5, BUTTON_STEP)], ["minus", func() -> void: zoom_at(size * 0.5, 1.0 / BUTTON_STEP)], ["me", look_at_me]]:
		var button := Messages.button("", entry[1])
		button.name = entry[0].capitalize()
		button.icon = Messages.icon(entry[0])
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size = Vector2(50, 50)
		buttons.add_child(button)
	add_child(buttons)
	buttons.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 10)
	buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	buttons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	resized.connect(_layout)
	_layout()


## Lights up the regions that are open to the player.
func show_regions(open: Array) -> void:
	_open = open
	_material.set_shader_parameter("unlocked", PackedFloat32Array(GameData.world().region_order.map(func(region: String) -> float: return 1.0 if region in open else 0.0)))
	_top.queue_redraw()


func region_at(uv: Vector2) -> String:
	if _regions == null or not Rect2(0, 0, 1, 1).has_point(uv):
		return ""
	var pixel := _regions.get_pixelv(Vector2i(uv * Vector2(_regions.get_size())))
	return GameData.world().region_order[clampi(roundi(pixel.r * 255.0 / 32.0), 0, 4)] if pixel.g > 0.5 else ""


# --- What is in view ------------------------------------------------------------

## Edge length of the whole map on the screen.
func _side() -> float:
	return minf(size.x / ISLAND.size.x, size.y / ISLAND.size.y) * zoom


func place_of(uv: Vector2) -> Vector2:
	return size * 0.5 + (uv - middle) * _side()


func uv_at(place: Vector2) -> Vector2:
	return middle + (place - size * 0.5) / maxf(1.0, _side())


## Zooms so that whatever is at `place` stays there.
func zoom_at(place: Vector2, ratio: float) -> void:
	var before := uv_at(place)
	zoom = clampf(zoom * ratio, 1.0, MOST_ZOOM)
	middle += before - uv_at(place)
	_layout()


func look_at_me() -> void:
	if me.x >= 0.0:
		look_at(me, maxf(zoom, 6.0))


func look_at(uv: Vector2, new_zoom: float) -> void:
	zoom = clampf(new_zoom, 1.0, MOST_ZOOM)
	middle = uv
	_layout()


func _layout() -> void:
	# The view never leaves the island.
	var half := size * 0.5 / maxf(1.0, _side())
	for axis in 2:
		var from: float = ISLAND.position[axis] + half[axis]
		var to: float = ISLAND.end[axis] - half[axis]
		middle[axis] = (from + to) * 0.5 if from >= to else clampf(middle[axis], from, to)
	_picture.position = place_of(Vector2.ZERO)
	_picture.size = Vector2.ONE * _side()
	_material.set_shader_parameter("line", 2.0 / maxf(1.0, _side()))
	_top.queue_redraw()


# --- Fingers --------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		zoom_at(event.position, WHEEL_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / WHEEL_STEP)
	elif event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if _fingers.is_empty():
				_slid = 0.0
			_fingers[event.index] = event.position
		elif _fingers.has(event.index):
			if _fingers.size() == 1 and _slid < TAP_SLIDE and not event.canceled:
				tap(event.position)
			_fingers.erase(event.index)
		accept_event()
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		_slid += event.relative.length()
		if _fingers.size() == 1:
			_fingers[event.index] = event.position
			if _slid >= TAP_SLIDE:
				middle -= event.relative / maxf(1.0, _side())
				_layout()
		else:
			_slid = TAP_SLIDE # Two fingers never tap.
			var two: Array = _fingers.keys().slice(0, 2)
			var before: Vector2 = (_fingers[two[0]] + _fingers[two[1]]) * 0.5
			var gap: float = _fingers[two[0]].distance_to(_fingers[two[1]])
			_fingers[event.index] = event.position
			var after: Vector2 = (_fingers[two[0]] + _fingers[two[1]]) * 0.5
			middle -= (after - before) / maxf(1.0, _side())
			zoom_at(after, clampf(_fingers[two[0]].distance_to(_fingers[two[1]]) / maxf(gap, 20.0), 0.5, 2.0))
		accept_event()


## Whatever is marked closest to the finger, or the region under it.
func tap(place: Vector2) -> void:
	pointed.emit(uv_at(place))
	var best := {}
	var nearest := TAP_REACH
	for mark in marks:
		# People may stand right on a camp or at a gate. They come first.
		var distance := place_of(mark.at).distance_to(place) - (8.0 if mark.kind == "hunter" else 0.0)
		if distance < nearest:
			nearest = distance
			best = mark
	if not best.is_empty():
		picked.emit(best.kind, best.id)
	elif not region_at(uv_at(place)).is_empty():
		picked.emit("region", region_at(uv_at(place)))


# --- Marks ----------------------------------------------------------------------

func _texture(path: String) -> Texture2D:
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path]


func _draw_marks() -> void:
	var font := get_theme_default_font()
	var area := Rect2(Vector2.ZERO, size).grow(40.0)
	if zoom >= TRAILS_FROM:
		var side := _side()
		_top.draw_set_transform(place_of(Vector2.ZERO), 0.0, Vector2(side, side))
		for trail in _trails:
			if region_at(trail[0]) in _open:
				_top.draw_polyline(trail, TRAIL, 2.5 / side)
		_top.draw_set_transform(Vector2.ZERO)
	var names: Array[Dictionary] = []
	for kind: String in ["gate", "camp", "hunter"]:
		for mark in marks:
			var at := place_of(mark.at)
			if mark.kind != kind or not area.has_point(at):
				continue
			var below := 0.0
			match kind:
				"gate":
					var tall := 22.0 if zoom < NAMES_FROM else 30.0
					_top.draw_circle(at, tall * 0.72, PLATE)
					_top.draw_texture_rect(_texture(Messages.ICONS % "gate"), Rect2(at - Vector2.ONE * tall * 0.5, Vector2.ONE * tall), false, mark.color)
					below = tall * 0.72 if zoom >= NAMES_FROM else 0.0
				"camp":
					_top.draw_circle(at, 17.0, PLATE)
					_top.draw_arc(at, 17.0, 0, TAU, 28, Color("#d6a456") if mark.is_open else Color(0.5, 0.5, 0.5), 2.0, true)
					_top.draw_texture_rect(_texture(Messages.ICONS % ("camp" if mark.is_open else "lock")), Rect2(at - Vector2(11, 11), Vector2(22, 22)), false)
					below = 17.0
				"hunter":
					_top.draw_circle(at, 17.0, HUNTER)
					var face := _texture(AVATARS % mark.get("face", ""))
					if face != null:
						_top.draw_texture_rect(face, Rect2(at - Vector2(14, 14), Vector2(28, 28)), false)
					below = 17.0
			if below > 0.0:
				names.append({"at": at + Vector2(0, below + 15.0), "text": mark.name, "color": HUNTER if kind == "hunter" else Color.WHITE})
	if me.x >= 0.0:
		var at := place_of(me)
		var ahead := Vector2.UP.rotated(-me_yaw)
		var arrow := PackedVector2Array([at + ahead * 17.0, at + ahead.rotated(2.5) * 14.0, at - ahead * 5.0, at + ahead.rotated(-2.5) * 14.0])
		var edge := PackedVector2Array([at + ahead * 21.0, at + ahead.rotated(2.5) * 18.0, at - ahead * 7.0, at + ahead.rotated(-2.5) * 18.0])
		_top.draw_colored_polygon(edge, Color(0, 0, 0, 0.85))
		_top.draw_colored_polygon(arrow, ME)
	_write_names(font, names)


## Names of people come first, then camps, then gates. A name that would cover another one is left out.
func _write_names(font: Font, names: Array[Dictionary]) -> void:
	names.reverse()
	var taken: Array[Rect2] = []
	for entry in names:
		var lines: PackedStringArray = entry.text.split("\n")
		var wide := 0.0
		for line in lines:
			wide = maxf(wide, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x)
		var place := Rect2(entry.at.x - wide * 0.5, entry.at.y - TEXT, wide, lines.size() * LINE)
		if taken.any(place.intersects):
			continue
		taken.append(place)
		var at: Vector2 = entry.at
		for line in lines:
			var start := at - Vector2(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT).x * 0.5, 0.0)
			_top.draw_string_outline(font, start, line, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT, 6, Color(0, 0, 0, 0.85))
			_top.draw_string(font, start, line, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT, entry.color)
			at.y += LINE

extends Control
## A painted picture that fills a screen of any shape without being stretched, and that lives a little:
## fires flicker and sparks rise. It can also draw the gold frame around the screen.

const GLOW := preload("res://ui/art/glow.png")
const CORNER := preload("res://ui/art/frame_corner.png")
const MIDDLE := preload("res://ui/art/frame_middle.png")
const GOLD := Color("#c8954a")
const FIRE := Color(1.0, 0.56, 0.2)
## The frame was cut out of a picture this high, in which its lines run this far from the edge.
const FRAME_PICTURE_HEIGHT := 941.0
const FRAME_LINE := 21.0

@export var picture: Texture2D:
	set(value):
		picture = value
		queue_redraw()
## The fires in the picture: x, y and size, in the picture's own pixels.
@export var fires := PackedVector3Array()
## 0 shows the picture as it is, 1 makes it black. For screens with a lot to read on them.
@export_range(0.0, 1.0) var shade := 0.0
@export var framed := false
@export var sparks := true

var _lights := Control.new()
var _sparks: CPUParticles2D
var _frame: Control
var _clock := randf() * 10.0


func _ready() -> void:
	var bright := CanvasItemMaterial.new()
	bright.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_lights.material = bright
	_lights.draw.connect(_draw_fires)
	_cover_with(_lights)
	if sparks:
		_sparks = _make_sparks(bright)
		add_child(_sparks)
	if framed:
		_frame = Control.new()
		_frame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_frame.draw.connect(_draw_frame)
		_cover_with(_frame)
	resized.connect(_fit)
	_fit()


## Where a spot in the picture is on the screen.
func at(spot: Vector2) -> Vector2:
	return size * 0.5 + (spot - picture.get_size() * 0.5) * picture_scale()


func picture_scale() -> float:
	return maxf(size.x / picture.get_width(), size.y / picture.get_height())


func _process(delta: float) -> void:
	_clock += delta
	if not fires.is_empty() and is_visible_in_tree():
		_lights.queue_redraw()


func _cover_with(layer: Control) -> void:
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(layer)


func _fit() -> void:
	queue_redraw()
	_lights.queue_redraw()
	if _frame != null:
		_frame.queue_redraw()
	if _sparks != null:
		_sparks.position = Vector2(size.x * 0.5, size.y * 0.86)
		_sparks.emission_rect_extents = Vector2(size.x * 0.5, size.y * 0.16)


func _draw() -> void:
	if picture != null:
		var shown := size / picture_scale()
		draw_texture_rect_region(picture, Rect2(Vector2.ZERO, size), Rect2((picture.get_size() - shown) * 0.5, shown))
	if shade > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.03, 0.04, shade))


func _draw_fires() -> void:
	if picture == null:
		return
	for i in fires.size():
		var beat := 0.5 + 0.28 * sin(_clock * 7.1 + i * 2.3) * sin(_clock * 3.3 + i) + 0.12 * sin(_clock * 13.0 + i * 5.0)
		var reach := Vector2.ONE * fires[i].z * picture_scale() * (0.92 + 0.16 * beat)
		var middle := at(Vector2(fires[i].x, fires[i].y))
		_lights.draw_texture_rect(GLOW, Rect2(middle - reach, reach * 2.0), false, Color(FIRE, beat * 0.62))


func _draw_frame() -> void:
	var by := size.y / FRAME_PICTURE_HEIGHT
	var line := FRAME_LINE * by
	var corner := CORNER.get_size() * by
	var middle := MIDDLE.get_size() * by
	for bottom: bool in [false, true]:
		var y := size.y - line if bottom else line
		_frame.draw_line(Vector2(0, y), Vector2(size.x, y), GOLD, 2.0)
		# The pieces are the top right corner and the top middle. A negative size mirrors them.
		var up := -1.0 if bottom else 1.0
		var top := size.y - 2.0 * by - corner.y if bottom else 2.0 * by
		_frame.draw_texture_rect(CORNER, Rect2(size.x - corner.x, top, corner.x, corner.y * up), false)
		_frame.draw_texture_rect(CORNER, Rect2(0, top, -corner.x, corner.y * up), false)
		_frame.draw_texture_rect(MIDDLE, Rect2((size.x - middle.x) * 0.5, size.y - middle.y if bottom else 0.0, middle.x, middle.y * up), false)


func _make_sparks(bright: CanvasItemMaterial) -> CPUParticles2D:
	var node := CPUParticles2D.new()
	node.material = bright
	node.texture = GLOW
	node.amount = 34
	node.lifetime = 7.0
	node.preprocess = 7.0
	node.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	node.direction = Vector2(0.25, -1.0)
	node.spread = 24.0
	node.gravity = Vector2(5.0, -7.0)
	node.initial_velocity_min = 14.0
	node.initial_velocity_max = 46.0
	node.scale_amount_min = 0.05
	node.scale_amount_max = 0.17
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.15, 0.6, 1.0])
	fade.colors = PackedColorArray([Color(1, 0.7, 0.3, 0), Color(1, 0.75, 0.38, 1), Color(1, 0.5, 0.18, 0.8), Color(0.9, 0.3, 0.1, 0)])
	node.color_ramp = fade
	return node

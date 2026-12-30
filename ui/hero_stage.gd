extends Control
## A warrior in 3D, standing on the painted platform of the lobby. Drag to turn it around, tap it to see
## one of its moves.

const Backdrop := preload("res://ui/backdrop.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")
const GLOW := preload("res://ui/art/glow.png")
## Where the warrior's feet are in the picture, and how high a warrior of 1.9 m would be there, in its pixels.
const FEET := Vector2(836, 690)
const BODY := 490.0
const BODY_M := 1.9
## What the camera sees around the warrior, in metres, so that big moves stay in the picture.
const VIEW_M := Vector2(3.4, 3.0)
const VIEW_ANGLE := 26.0
## Warriors stand turned a little to the side, which shows more of them than straight on.
const TURNED := 0.3
## Sharp enough on every phone, and no more work than a small phone can do.
const MOST_PIXELS := 1000.0
const TAP_SLIDE := 12.0

@export var backdrop: Backdrop

var warrior_id := ""

var _view := SubViewport.new()
var _camera := Camera3D.new()
var _turntable := Node3D.new()
var _warrior: Warrior
var _picture := TextureRect.new()
var _ring := Control.new()
var _slid := 0.0
var _clock := 0.0


func _ready() -> void:
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_4X
	add_child(_view)
	_view.add_child(_make_light())
	for sun: Array in [[Vector3(-34, -24, 0), Color(1.0, 0.96, 0.9), 1.25], [Vector3(-14, 152, 0), Color(1.0, 0.64, 0.32), 0.9], [Vector3(-18, -150, 0), Color(0.55, 0.7, 1.0), 0.9]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = sun[0]
		light.light_color = sun[1]
		light.light_energy = sun[2]
		_view.add_child(light)
	_camera.fov = VIEW_ANGLE
	var away := VIEW_M.y * 0.5 / tan(deg_to_rad(VIEW_ANGLE * 0.5))
	_view.add_child(_camera)
	_camera.look_at_from_position(Vector3(0, 1.9, away), Vector3(0, 1.12, 0))
	_view.add_child(_turntable)

	var bright := CanvasItemMaterial.new()
	bright.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_ring.material = bright
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ring.draw.connect(_draw_ring)
	add_child(_ring)
	var clear := CanvasItemMaterial.new() # The viewport's soft edges are already mixed with its see-through ground.
	clear.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	_picture.material = clear
	_picture.texture = _view.get_texture()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_picture)
	resized.connect(_place)
	visibility_changed.connect(_rest)
	_place()


func show_warrior(id: String, level: int) -> void:
	if _warrior == null:
		_warrior = WARRIOR_SCENE.instantiate()
		_warrior.warrior_id = id
		_warrior.level = level
		_warrior.showcase = true # Stands with its own posture and small movements.
		_warrior.can_stand_at = func(_at: Vector3) -> bool: return false # It stays on its spot whatever it does.
		_turntable.add_child(_warrior)
	elif id != warrior_id:
		_warrior.setup(id, level, 1.0)
	else:
		return
	warrior_id = id
	_turntable.rotation.y = TURNED
	_warrior.enter()


## The whole picture of the warrior on the screen.
func area() -> Rect2:
	return Rect2(_picture.position, _picture.size)


func _process(delta: float) -> void:
	_clock += delta
	if is_visible_in_tree():
		_ring.queue_redraw()


## Draws nothing in 3D while a menu covers the lobby.
func _rest() -> void:
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if is_visible_in_tree() else SubViewport.UPDATE_DISABLED


func _place() -> void:
	var per_metre := BODY / BODY_M * backdrop.picture_scale()
	var shown := VIEW_M * per_metre
	var sharp := minf(get_viewport().get_screen_transform().get_scale().y, MOST_PIXELS / shown.y)
	_view.size = Vector2i(shown * sharp)
	_picture.size = shown
	_picture.position = backdrop.at(FEET) - _camera.unproject_position(Vector3.ZERO) / Vector2(_view.size) * shown
	queue_redraw()


## A soft shadow, so the feet touch the floor.
func _draw() -> void:
	var reach := Vector2(230, 46) * backdrop.picture_scale()
	draw_texture_rect(GLOW, Rect2(backdrop.at(FEET) - reach, reach * 2.0), false, Color(0, 0, 0, 0.85))
	draw_texture_rect(GLOW, Rect2(backdrop.at(FEET) - reach * 0.6, reach * 1.2), false, Color(0, 0, 0, 0.7))


## The platform glows softly around the warrior.
func _draw_ring() -> void:
	var beat := 0.5 + 0.5 * sin(_clock * 1.6)
	var reach := Vector2(430, 96) * backdrop.picture_scale() * (0.96 + 0.08 * beat)
	_ring.draw_texture_rect(GLOW, Rect2(backdrop.at(FEET) - reach, reach * 2.0), false, Color(1.0, 0.68, 0.28, 0.16 + 0.12 * beat))


func _has_point(point: Vector2) -> bool:
	return area().grow_individual(-area().size.x * 0.18, -area().size.y * 0.1, -area().size.x * 0.18, 0).has_point(point)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_slid += event.relative.length()
		if _slid > TAP_SLIDE:
			_turntable.rotation.y += event.relative.x * 0.011
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_slid = 0.0
		elif _slid <= TAP_SLIDE:
			_show_move()


func _show_move() -> void:
	if _warrior == null:
		return
	var attack := CombatMath.attack_for(_warrior.category, randi_range(1, 3))
	var clip: Variant = attack.animation
	_warrior.play_combat(clip.pick_random() if clip is Array else clip, float(attack.get("impact_s", attack.get("windup_s", 0.0))))


static func _make_light() -> WorldEnvironment:
	var node := WorldEnvironment.new()
	node.environment = Environment.new()
	node.environment.background_mode = Environment.BG_CLEAR_COLOR
	node.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	node.environment.ambient_light_color = Color(0.62, 0.7, 0.85)
	node.environment.ambient_light_energy = 0.7
	return node

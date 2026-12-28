extends Control
## Exploration HUD with multi-touch controls. Action pads read raw touches because Godot's
## Button only follows the first finger, which is usually on the movement stick.

signal action_pressed(action: String)
signal menu_requested(menu: String)
signal look_dragged(relative: Vector2)
signal prompt_answered(accepted: bool)

const Messages := preload("res://ui/messages.gd")
const SquadList := preload("res://ui/squad_list.gd")
const Question := preload("res://ui/question.gd")
const PAD := preload("res://ui/art/pad.svg")
const PAD_PRESSED := preload("res://ui/art/pad_pressed.svg")
const STICK := preload("res://ui/art/stick.svg")
const KNOB := preload("res://ui/art/knob.svg")
const STICK_RADIUS := 80.0
const PAD_RADIUS := 46.0
## A hurried thumb often lands just beside a button. The nearest button within this distance counts.
const PAD_TOUCH_RADIUS := 60.0
## The stick starts anywhere in this area of the bottom-left corner. Everywhere else, dragging looks around.
const STICK_AREA := Vector2(340, 330)
## A finger that pressed a button turns the view only after sliding this far.
const PAD_SLIDE := 26.0
## action -> [label, offset from the bottom-right corner]. Slot 1's label follows the warrior's type.
## The drawing on each button is ui/art/icons/<action>.svg.
const PADS := {
	"slot1": ["Attack", Vector2(-100, -100)],
	"stomp": ["Stomp", Vector2(-215, -70)],
	"skill": ["Skill", Vector2(-310, -215)],
	"jump": ["Jump", Vector2(-205, -185)],
	"dodge": ["Dodge", Vector2(-90, -215)],
	"sprint": ["Sprint", Vector2(-320, -95)],
	"eat": ["Eat", Vector2(-420, -75)],
}

var stick := Vector2.ZERO
var sprint_held := false

var _labels: Dictionary = {}
var _icons: Dictionary = {}
var _cooldowns: Dictionary = {} # action -> 0..1 of the cooldown left

var _stick_finger := -1
var _stick_origin := Vector2.ZERO
var _look_fingers: Dictionary = {} # finger -> how far it must still slide before the view turns
var _pad_fingers: Dictionary = {}
var _warrior := ""
var _card_fingers: Dictionary = {} # finger -> warrior whose card it is on
var _squad := SquadList.new()
var _portrait := TextureRect.new()
var _portrait_letter := Messages.label("") # For warriors that have no picture yet.
var _status := Messages.label("")
var _compass := Messages.label("")
var _log := Messages.label("")
var _log_left := 0.0
var _hp := ProgressBar.new()
var _stamina := ProgressBar.new()
var _stamina_fill := StyleBoxFlat.new()
var _prompt := Question.new()
var _invites: Label # The number on the Friends button.


func _ready() -> void:
	theme = preload("res://ui/theme.tres")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for action: String in PADS:
		_icons[action] = Messages.icon(action)
	Input.emulate_touch_from_mouse = true # Lets the pads work with a mouse on PC.

	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS # Keeps the small avatars smooth.

	var corner := HBoxContainer.new()
	corner.position = Vector2(18, 12)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	corner.add_theme_constant_override("separation", 12)
	add_child(corner)
	add_child(_squad)
	var frame := PanelContainer.new()
	frame.theme_type_variation = &"Portrait"
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait.custom_minimum_size = Vector2(76, 76)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_letter.theme_type_variation = &"TitleLabel"
	_portrait_letter.add_theme_font_size_override("font_size", 44)
	frame.add_child(_portrait)
	frame.add_child(_portrait_letter)
	corner.add_child(frame)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	corner.add_child(column)
	column.add_child(_status)
	for bar: Array in [[_hp, Color("#b8443a"), 20], [_stamina, Color("#4f9a56"), 12]]:
		var node: ProgressBar = bar[0]
		var fill := _stamina_fill if node == _stamina else StyleBoxFlat.new()
		fill.bg_color = bar[1]
		fill.border_color = Color(1, 1, 1, 0.35)
		fill.border_width_top = 3
		fill.border_blend = true
		fill.set_corner_radius_all(3)
		node.add_theme_stylebox_override("fill", fill)
		node.custom_minimum_size = Vector2(280, bar[2])
		node.max_value = 1.0
		node.step = 0.001
		node.show_percentage = false
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(node)
	column.add_child(_compass)
	column.add_child(_log)

	var menu := HBoxContainer.new()
	add_child(menu)
	# The name on the button, and the menu it opens. The drawing is ui/art/icons/<menu>.svg.
	for entry: Array in [["Lobby", "lobby"], ["Friends", "friends"], ["Map", "map"], ["Squad", "squad"], ["Camp", "camp"], ["Graphics", "graphics"]]:
		var button := Messages.menu_button(entry[0], entry[1], menu_requested.emit.bind(entry[1]))
		menu.add_child(button)
		if entry[1] == "friends":
			_invites = Messages.count_on(button)
	menu.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	menu.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	_prompt.answered.connect(prompt_answered.emit)
	add_child(_prompt)
	visibility_changed.connect(_release_all)
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	_log_left -= delta
	if _log_left <= 0.0:
		_log.text = ""


func show_status(profile: Dictionary, warrior_name: String, hp: float, stamina: float, winded := false) -> void:
	_status.text = "%s   Lv %d   %d coins   %d meat\n%s" % [profile.display_name, profile.level, profile.coins, profile.meat, warrior_name]
	_hp.value = hp
	_stamina.value = stamina
	_stamina_fill.bg_color = Color("#d08a35") if winded else Color("#4f9a56")


## The squad's cards, and the face of the warrior on the field beside its health. See squad_list.gd.
func show_squad(current: Dictionary, members: Array[Dictionary]) -> void:
	_squad.show_members(members)
	if current.id != _warrior:
		_warrior = current.id
		_portrait.texture = _squad.face(_warrior)
		_portrait_letter.text = "" if _portrait.texture else str(current.display_name).left(1)


func set_pad_label(action: String, text: String) -> void:
	_labels[action] = text
	queue_redraw()


## Darkens pads that are cooling down. `ratios` maps actions to the share of cooldown left.
func show_cooldowns(ratios: Dictionary) -> void:
	if ratios != _cooldowns:
		_cooldowns = ratios.duplicate()
		queue_redraw()


func show_compass(text: String) -> void:
	_compass.text = text


func notify(text: String) -> void:
	_log.text = text
	_log_left = 4.0


## How many invites wait for an answer.
func show_invites(count: int) -> void:
	Messages.set_count(_invites, count)


## See Question.ask().
func show_prompt(text: String, accept := "", dismiss := "Dismiss") -> void:
	_prompt.ask(text, accept, dismiss)


func hide_prompt() -> void:
	_prompt.hide()


func _pad_center(action: String) -> Vector2:
	return size + PADS[action][1]


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var position_ := (make_input_local(event) as InputEventScreenTouch).position
		if event.pressed and not event.canceled:
			_touch_down(event.index, position_)
		else:
			_touch_up(event.index, not event.canceled)
	elif event is InputEventScreenDrag:
		var local := make_input_local(event) as InputEventScreenDrag
		if event.index == _stick_finger:
			stick = ((local.position - _stick_origin) / STICK_RADIUS).limit_length()
			queue_redraw()
		elif _look_fingers.has(event.index):
			if _look_fingers[event.index] > 0.0:
				_look_fingers[event.index] -= local.relative.length()
				if _look_fingers[event.index] <= 0.0:
					_card_fingers.erase(event.index) # Looking around, not picking a warrior.
			else:
				look_dragged.emit(local.relative)


func _touch_down(finger: int, at: Vector2) -> void:
	_touch_up(finger) # In case the phone never told us it was lifted.
	var action := _pad_at(at)
	if not action.is_empty():
		_pad_fingers[finger] = action
		_look_fingers[finger] = PAD_SLIDE
		if action == "sprint":
			sprint_held = true
		else:
			action_pressed.emit(action)
	elif not _squad.member_at(at).is_empty():
		_card_fingers[finger] = _squad.member_at(at)
		_look_fingers[finger] = PAD_SLIDE
	elif _stick_finger == -1 and at.x < STICK_AREA.x and at.y > size.y - STICK_AREA.y:
		_stick_finger = finger
		_stick_origin = at
	else:
		_look_fingers[finger] = 0.0
	queue_redraw()


func _pad_at(at: Vector2) -> String:
	var best := ""
	var nearest := PAD_TOUCH_RADIUS
	for action: String in PADS:
		var distance := at.distance_to(_pad_center(action))
		if distance <= nearest:
			best = action
			nearest = distance
	return best


## A card counts when the finger lifts again without sliding, so looking around never swaps by accident.
func _touch_up(finger: int, tapped := false) -> void:
	if tapped and _card_fingers.has(finger):
		action_pressed.emit("swap:" + _card_fingers[finger])
	_card_fingers.erase(finger)
	if _pad_fingers.get(finger, "") == "sprint":
		sprint_held = false
	_pad_fingers.erase(finger)
	if finger == _stick_finger:
		_stick_finger = -1
		stick = Vector2.ZERO
	_look_fingers.erase(finger)
	queue_redraw()


func _release_all() -> void:
	_pad_fingers.clear()
	_card_fingers.clear()
	_stick_finger = -1
	_look_fingers.clear()
	stick = Vector2.ZERO
	sprint_held = false
	queue_redraw()


## A call or a notification can take the fingers away without a word.
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_release_all()


func _draw() -> void:
	var font := get_theme_default_font()
	for action: String in PADS:
		var center := _pad_center(action)
		var held: bool = action in _pad_fingers.values()
		draw_texture_rect(PAD_PRESSED if held else PAD, Rect2(center - Vector2.ONE * PAD_RADIUS, Vector2.ONE * PAD_RADIUS * 2.0), false)
		var cooling: float = _cooldowns.get(action, 0.0)
		if cooling > 0.0:
			var points := PackedVector2Array([center])
			for i in 25:
				points.append(center + Vector2.UP.rotated(TAU * cooling * i / 24.0) * (PAD_RADIUS - 5.0))
			draw_colored_polygon(points, Color(0, 0, 0, 0.6))
		var tint := Color(1, 1, 1, 1.0 if cooling <= 0.0 else 0.5)
		var ink := Color(0.16, 0.1, 0.03) if held else tint # Dark on the lit gold.
		draw_texture_rect(_icons[action], Rect2(center - Vector2(17, 27), Vector2(34, 34)), false, ink)
		var label: String = _labels.get(action, PADS[action][0])
		draw_string_outline(font, center + Vector2(-PAD_RADIUS, 24), label, HORIZONTAL_ALIGNMENT_CENTER, PAD_RADIUS * 2, 13, 4, Color(0, 0, 0, 0.0 if held else 0.7))
		draw_string(font, center + Vector2(-PAD_RADIUS, 24), label, HORIZONTAL_ALIGNMENT_CENTER, PAD_RADIUS * 2, 13, ink)
	var origin := _stick_origin if _stick_finger != -1 else Vector2(130, size.y - 120)
	draw_texture_rect(STICK, Rect2(origin - Vector2.ONE * STICK_RADIUS, Vector2.ONE * STICK_RADIUS * 2.0), false) # Dark, so it also shows on snow.
	draw_texture_rect(KNOB, Rect2(origin + stick * STICK_RADIUS - Vector2(32, 32), Vector2(64, 64)), false, Color(1, 1, 1, 0.9))

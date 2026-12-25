extends Control
## Exploration HUD with multi-touch controls. Action pads read raw touches because Godot's
## Button only follows the first finger, which is usually on the movement stick.

signal action_pressed(action: String)
signal menu_requested(menu: String)
signal look_dragged(relative: Vector2)
signal prompt_answered(accepted: bool)

const Messages := preload("res://ui/messages.gd")
const STICK_RADIUS := 80.0
const PAD_RADIUS := 46.0
## action -> [label, offset from the bottom-right corner]. Slot 1's label follows the warrior's type.
const PADS := {
	"slot1": ["Attack", Vector2(-100, -100)],
	"stomp": ["Stomp", Vector2(-215, -70)],
	"skill": ["Skill", Vector2(-95, -330)],
	"jump": ["Jump", Vector2(-205, -185)],
	"dodge": ["Dodge", Vector2(-90, -215)],
	"sprint": ["Sprint", Vector2(-320, -95)],
	"swap": ["Swap", Vector2(-310, -215)],
	"eat": ["Eat", Vector2(-420, -75)],
}

var stick := Vector2.ZERO
var sprint_held := false

var _labels: Dictionary = {}
var _cooldowns: Dictionary = {} # action -> 0..1 of the cooldown left

var _stick_finger := -1
var _stick_origin := Vector2.ZERO
var _look_finger := -1
var _pad_fingers: Dictionary = {}
var _status := Messages.label("")
var _compass := Messages.label("")
var _log := Messages.label("")
var _log_left := 0.0
var _hp := ProgressBar.new()
var _stamina := ProgressBar.new()
var _prompt := PanelContainer.new()
var _prompt_text := Messages.label("")
var _accept := Messages.button("", prompt_answered.emit.bind(true))


func _ready() -> void:
	theme = preload("res://ui/theme.tres")
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	Input.emulate_touch_from_mouse = true # Lets the pads work with a mouse on PC.

	var column := VBoxContainer.new()
	column.position = Vector2(18, 12)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(column)
	column.add_child(_status)
	for bar: Array in [[_hp, Color("#b8443a"), 20], [_stamina, Color("#4f9a56"), 12]]:
		var node: ProgressBar = bar[0]
		var fill := StyleBoxFlat.new()
		fill.bg_color = bar[1]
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
	for entry: Array in [["Map", "map"], ["Squad", "squad"], ["Camp", "camp"], ["Graphics", "graphics"]]:
		menu.add_child(Messages.button(entry[0], menu_requested.emit.bind(entry[1])))
	menu.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 14)
	menu.grow_horizontal = Control.GROW_DIRECTION_BEGIN

	var prompt_column := VBoxContainer.new()
	prompt_column.add_child(_prompt_text)
	Messages.row(prompt_column, [_accept, Messages.button("Dismiss", prompt_answered.emit.bind(false))])
	_prompt.add_child(prompt_column)
	add_child(_prompt)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 80)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.hide()
	visibility_changed.connect(_release_all)
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	_log_left -= delta
	if _log_left <= 0.0:
		_log.text = ""


func show_status(profile: Dictionary, warrior_name: String, hp: float, stamina: float) -> void:
	_status.text = "%s   Lv %d   %d coins   %d meat\n%s" % [profile.display_name, profile.level, profile.coins, profile.meat, warrior_name]
	_hp.value = hp
	_stamina.value = stamina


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


## An empty accept label shows a message that can only be dismissed.
func show_prompt(text: String, accept := "") -> void:
	_prompt_text.text = text
	_accept.text = accept
	_accept.visible = not accept.is_empty()
	_prompt.show()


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
			_touch_up(event.index)
	elif event is InputEventScreenDrag:
		var local := make_input_local(event) as InputEventScreenDrag
		if event.index == _stick_finger:
			stick = ((local.position - _stick_origin) / STICK_RADIUS).limit_length()
			queue_redraw()
		elif event.index == _look_finger:
			look_dragged.emit(local.relative)


func _touch_down(finger: int, at: Vector2) -> void:
	for action: String in PADS:
		if at.distance_to(_pad_center(action)) <= PAD_RADIUS:
			_pad_fingers[finger] = action
			if action == "sprint":
				sprint_held = true
			else:
				action_pressed.emit(action)
			queue_redraw()
			return
	if at.y < size.y * 0.35:
		return # Menus and prompts live up here.
	if at.x < size.x * 0.45 and _stick_finger == -1:
		_stick_finger = finger
		_stick_origin = at
		queue_redraw()
	elif _look_finger == -1:
		_look_finger = finger


func _touch_up(finger: int) -> void:
	if _pad_fingers.get(finger, "") == "sprint":
		sprint_held = false
	_pad_fingers.erase(finger)
	if finger == _stick_finger:
		_stick_finger = -1
		stick = Vector2.ZERO
	if finger == _look_finger:
		_look_finger = -1
	queue_redraw()


func _release_all() -> void:
	_pad_fingers.clear()
	_stick_finger = -1
	_look_finger = -1
	stick = Vector2.ZERO
	sprint_held = false


func _draw() -> void:
	var font := get_theme_default_font()
	for action: String in PADS:
		var center := _pad_center(action)
		var held: bool = action in _pad_fingers.values()
		draw_circle(center, PAD_RADIUS, Color(0, 0, 0, 0.6 if held else 0.38))
		var cooling: float = _cooldowns.get(action, 0.0)
		if cooling > 0.0:
			var points := PackedVector2Array([center])
			for i in 25:
				points.append(center + Vector2.UP.rotated(TAU * cooling * i / 24.0) * PAD_RADIUS)
			draw_colored_polygon(points, Color(0, 0, 0, 0.55))
		draw_arc(center, PAD_RADIUS, 0, TAU, 32, Color(1, 1, 1, 0.55 if cooling <= 0.0 else 0.25), 2.0, true)
		draw_string(font, center + Vector2(-PAD_RADIUS, 5), _labels.get(action, PADS[action][0]), HORIZONTAL_ALIGNMENT_CENTER, PAD_RADIUS * 2, 16)
	var origin := _stick_origin if _stick_finger != -1 else Vector2(130, size.y - 120)
	draw_circle(origin, STICK_RADIUS, Color(0, 0, 0, 0.22)) # Dark, so it also shows on snow.
	draw_arc(origin, STICK_RADIUS, 0, TAU, 40, Color(1, 1, 1, 0.55), 3.0, true)
	draw_circle(origin + stick * STICK_RADIUS, 30, Color(1, 1, 1, 0.55))

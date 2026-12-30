extends PanelContainer
## Who or what was tapped, and what the player can do about it: another player, a gate, a region.

signal closed
## A button was pressed. Its action runs right after this.
signal acted(action: Dictionary)

const Messages := preload("res://ui/messages.gd")

var about: Dictionary = {}
## It sits in the middle of the screen, instead of at the top left of its place.
var is_in_middle := false

var _column := VBoxContainer.new()


func _ready() -> void:
	_column.add_theme_constant_override("separation", 10)
	add_child(_column)
	minimum_size_changed.connect(_fit, CONNECT_DEFERRED)
	hide()


func _fit() -> void:
	reset_size()
	if is_in_middle:
		position = (get_parent_area_size() - size) * 0.5


## `what`: {"title", "text", "face" (a warrior's id, or left out), "color" (of the title), "actions"}.
## An action: {"text", "act" (Callable)} and, if wanted, "enabled", "gold" (the main button) and "sure"
## (it has to be tapped twice).
func open(what: Dictionary) -> void:
	about = what
	Messages.clear(_column)
	var head: Array = []
	if what.has("face"):
		head.append(Messages.portrait(what.title, what.face, 64.0))
	var title := Messages.label(what.title, true)
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override("font_size", 25)
	if what.has("color"):
		title.add_theme_color_override("font_color", what.color)
	head.append(title)
	var close := Messages.button("", _close)
	close.icon = Messages.icon("close")
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.custom_minimum_size = Vector2(48, 48)
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.append(close)
	Messages.row(_column, head)
	var text := Messages.label(what.text, true)
	text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	text.add_theme_font_size_override("font_size", 16)
	_column.add_child(text)
	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 10)
	buttons.add_theme_constant_override("v_separation", 10)
	for action: Dictionary in what.get("actions", []):
		var button := Messages.button(action.text, func() -> void: pass, action.get("enabled", true))
		if action.get("gold", false):
			button.theme_type_variation = &"GoldButton"
			button.custom_minimum_size = Vector2(150, 54)
		button.pressed.connect(_press.bind(action, button))
		buttons.add_child(button)
	_column.add_child(buttons)
	# Texts only know how many lines they take once they have their width.
	text.size.x = custom_minimum_size.x - get_theme_stylebox("panel").get_minimum_size().x
	title.size.x = text.size.x - 60.0 - (76.0 if what.has("face") else 0.0)
	show()
	_fit()


func _press(action: Dictionary, button: Button) -> void:
	if action.get("sure", false) and button.text != "Sure?":
		button.text = "Sure?"
		return
	acted.emit(action)
	action.act.call()


func _close() -> void:
	hide()
	closed.emit()

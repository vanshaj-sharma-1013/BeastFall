extends PanelContainer
## A question near the top of the screen, with one or two buttons.

signal answered(accepted: bool)

const Messages := preload("res://ui/messages.gd")

var _text := Messages.label("")
var _accept := Messages.button("", answered.emit.bind(true))
var _dismiss := Messages.button("", answered.emit.bind(false))


func _ready() -> void:
	var column := VBoxContainer.new()
	column.add_child(_text)
	Messages.row(column, [_accept, _dismiss])
	add_child(column)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 80)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	hide()


## An empty accept label shows a message that can only be dismissed.
func ask(text: String, accept := "", dismiss := "Dismiss") -> void:
	_text.text = text
	_accept.text = accept
	_dismiss.text = dismiss
	_accept.visible = not accept.is_empty()
	show()

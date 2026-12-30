extends PanelContainer
## Whom the player is fighting, at the top of the screen: a name, their health, how many warriors they
## have left, and a way out.

## The player wants out. It takes two taps.
signal left

const Messages := preload("res://ui/messages.gd")
const SURE_S := 3.0
const BAR := Color("#b8443a")

var _name := Messages.label("")
var _note := Messages.label("")
var _bar := ProgressBar.new()
var _pips := Control.new()
var _out := Messages.button("", _press)
var _out_text := ""
var _doubt := 0.0
var _standing := 0
var _size := 0


func _ready() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	_name.theme_type_variation = &"TitleLabel"
	_name.add_theme_font_size_override("font_size", 20)
	_name.clip_text = true
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note.add_theme_font_size_override("font_size", 16)
	Messages.row(column, [_name, _note])
	var fill := StyleBoxFlat.new()
	fill.bg_color = BAR
	fill.set_corner_radius_all(3)
	_bar.add_theme_stylebox_override("fill", fill)
	_bar.custom_minimum_size = Vector2(300, 16)
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.show_percentage = false
	column.add_child(_bar)
	_pips.custom_minimum_size = Vector2(120, 20)
	_pips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pips.draw.connect(_draw_pips)
	_out.custom_minimum_size = Vector2(110, 44)
	Messages.row(column, [_pips, _out])
	add_child(column)
	for node: Control in [self, column, _name, _note, _bar, _pips]:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 64)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	hide()


func _process(delta: float) -> void:
	_doubt -= delta
	_out.text = "Sure?" if _doubt > 0.0 else _out_text


## `out` is the text on the button, such as "Give up".
func show_rival(called: String, hp: float, standing: int, size_: int, note: String, out: String) -> void:
	_name.text = called
	_note.text = note
	_bar.value = hp
	_out_text = out
	if standing != _standing or size_ != _size:
		_standing = standing
		_size = size_
		_pips.queue_redraw()
	show()


func _press() -> void:
	if _doubt > 0.0:
		_doubt = 0.0
		left.emit()
	else:
		_doubt = SURE_S


## One dot for each warrior: gold while it can fight.
func _draw_pips() -> void:
	for i in _size:
		var at := Vector2(9.0 + i * 20.0, _pips.size.y * 0.5)
		_pips.draw_circle(at, 7.5, Color.BLACK)
		_pips.draw_circle(at, 6.0, Color("#ffc34d") if i < _standing else Color(0.3, 0.3, 0.3))

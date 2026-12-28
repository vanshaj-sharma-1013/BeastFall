extends Control
## The picture between two screens: the gates open while the next screen loads. Shows where the player is
## going, how far it is, and something worth knowing.

const Backdrop := preload("res://ui/backdrop.gd")
const PICTURE := "res://ui/art/loading.png"
## In the picture's pixels: the two bowls, the small lamps, and the light between the gates.
const FIRES: Array[Vector3] = [Vector3(553, 522, 120), Vector3(1119, 522, 120), Vector3(557, 680, 45), Vector3(1117, 680, 45), Vector3(833, 640, 260), Vector3(833, 360, 170)]
const TIPS: Array[String] = [
	"Tap a warrior's card to swap, even in the middle of a fight.",
	"Warriors who rest off the field get their stamina and skills back.",
	"Dodge at the right moment and the blow goes straight past you.",
	"Meat heals your warriors. Hunt animals to get more.",
	"The compass under your health bar leads to the nearest pack leader.",
	"Defeat a whole pack to win shards of its leader.",
	"New regions open as your level rises. Look at the world map.",
	"A sprint costs stamina. Keep some for the fight.",
]
const FADE_S := 0.25
## Even a quick change of screen shows the picture this long, so it does not flash by.
const SHORTEST_S := 1.0

## Such as "Entering the Jungle".
var note := "":
	set(value):
		note = value
		if _note != null:
			_note.text = value
## 0 to 1. Starts full where there is nothing to count, such as while the ground is still loading.
var progress := 1.0

var _shown := 1.0
var _note: Label
var _bar: ProgressBar


func _init() -> void:
	theme = preload("res://ui/theme.tres")
	set_anchors_preset(Control.PRESET_FULL_RECT)


## The big picture is only in memory while it is on the screen.
func _notification(what: int) -> void:
	if what not in [NOTIFICATION_READY, NOTIFICATION_VISIBILITY_CHANGED]:
		return
	if is_visible_in_tree() and _bar == null:
		_build()
	elif not is_visible_in_tree() and _bar != null:
		_bar = null
		_note = null
		for child in get_children():
			child.queue_free()


func _build() -> void:
	var back := Backdrop.new()
	back.picture = load(PICTURE)
	back.fires = PackedVector3Array(FIRES)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(0.02, 0.02, 0.03, 0.0), Color(0.02, 0.02, 0.03, 0.88)])
	var dark := GradientTexture2D.new()
	dark.gradient = fade
	dark.width = 4
	dark.height = 64
	dark.fill_to = Vector2(0, 1)
	var ground := TextureRect.new()
	ground.texture = dark
	ground.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ground.set_anchors_preset(Control.PRESET_FULL_RECT)
	ground.anchor_top = 0.6
	add_child(ground)

	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.anchor_top = 0.5
	column.offset_bottom = -26.0
	column.alignment = BoxContainer.ALIGNMENT_END
	column.add_theme_constant_override("separation", 12)
	add_child(column)
	_note = Label.new()
	_note.theme_type_variation = &"TitleLabel"
	_note.text = note
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_note)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(460, 12)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.show_percentage = false
	_shown = progress
	_bar.value = _shown
	column.add_child(_bar)
	var tip := Label.new()
	tip.text = TIPS.pick_random()
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(tip)


func _process(delta: float) -> void:
	if _bar != null:
		_shown = move_toward(_shown, progress, delta * 1.6)
		_bar.value = _shown


## Loads a scene while the picture keeps moving.
func load_scene(path: String) -> PackedScene:
	var until := Time.get_ticks_msec() + SHORTEST_S * 1000.0
	progress = 0.0
	_shown = 0.0
	if ResourceLoader.load_threaded_request(path) == OK:
		var share := []
		while ResourceLoader.load_threaded_get_status(path, share) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			progress = maxf(progress, share[0] * 0.9)
			await get_tree().process_frame
		progress = 1.0
		while Time.get_ticks_msec() < until:
			await get_tree().process_frame
		var scene := ResourceLoader.load_threaded_get(path) as PackedScene
		if scene != null:
			return scene
	return load(path)


func fade_in() -> void:
	modulate.a = 0.0
	await create_tween().tween_property(self, "modulate:a", 1.0, FADE_S).finished


## Makes way for the new screen, and is gone for good together with the layer it is on.
func fade_out() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE # The new screen can be used right away.
	await create_tween().tween_property(self, "modulate:a", 0.0, FADE_S).finished
	get_parent().queue_free()

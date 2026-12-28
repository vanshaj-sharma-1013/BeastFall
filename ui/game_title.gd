extends VBoxContainer
## The name of the game in gold letters.

const GOLD_TEXT := preload("res://ui/gold_text.gdshader")
const ORNAMENT := preload("res://ui/art/frame_middle.png")

@export var letter_size := 92


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", roundi(letter_size * -0.16))
	_line("BEASTFALL", letter_size, 0.6)
	_line("FIRST HUNT", roundi(letter_size * 0.36), 0.0)
	var ornament := TextureRect.new()
	ornament.texture = ORNAMENT
	ornament.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ornament.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ornament.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ornament.custom_minimum_size.y = letter_size * 0.62
	ornament.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ornament)


func _line(text: String, letters: int, gleam: float) -> void:
	var label := Label.new()
	label.theme_type_variation = &"TitleLabel"
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", letters)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_constant_override("outline_size", maxi(4, letters / 9))
	var gold := ShaderMaterial.new()
	gold.shader = GOLD_TEXT
	gold.set_shader_parameter("gleam", gleam)
	label.material = gold
	label.resized.connect(func() -> void: gold.set_shader_parameter("area", label.size))
	add_child(label)

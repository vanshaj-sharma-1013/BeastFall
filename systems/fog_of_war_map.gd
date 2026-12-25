extends Control
## World map with fog of war. Unlocked regions show in colour, locked ones as dark shapes
## with a lock badge. Also provides the 3D storm wall that closes locked borders.

signal region_pressed(region: String)

const GameData := preload("res://systems/game_data.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const MAP_SHADER := preload("res://ui/fog_map.gdshader")
const MIST_SHADER := preload("res://world/mist_barrier.gdshader")
const MAP_RESOLUTION := 128

const MIST_CELL_M := 20.0
const MIST_REACH_M := 200.0
const MIST_HEIGHT_M := 34.0

var _map := ColorRect.new()
var _material := ShaderMaterial.new()
var _badges: Dictionary = {}
var _marker := Label.new()
var _marker_uv := Vector2(-1.0, -1.0)


static func is_region_unlocked(profile: Dictionary, region: String) -> bool:
	return region in profile.unlocked_regions


func _ready() -> void:
	_material.shader = MAP_SHADER
	_map.material = _material
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_map)
	for region: String in GameData.world().region_order:
		var badge := Button.new()
		badge.custom_minimum_size = Vector2(150, 60)
		badge.pressed.connect(region_pressed.emit.bind(region))
		add_child(badge)
		_badges[region] = badge
	_marker.text = "YOU"
	_marker.add_theme_color_override("font_color", Color(1, 0.9, 0.3))
	_marker.add_theme_constant_override("outline_size", 8)
	_marker.add_theme_color_override("font_outline_color", Color.BLACK)
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.hide()
	add_child(_marker)
	resized.connect(_layout)
	_layout()


## Draws the map for this profile. Pass player_uv (0..1) to show the player's position.
func show_profile(profile: Dictionary, sampler: ChunkStreamer.Sampler, player_uv := Vector2(-1.0, -1.0)) -> void:
	if _material.get_shader_parameter("region_map") == null:
		_material.set_shader_parameter("region_map", _bake_region_map(sampler))
		if ResourceLoader.exists(ChunkStreamer.GROUND_COLOR_PATH):
			_material.set_shader_parameter("painted", load(ChunkStreamer.GROUND_COLOR_PATH))
			_material.set_shader_parameter("has_painted", 1.0)
	var colors := PackedVector3Array()
	var unlocked := PackedFloat32Array()
	for region: String in GameData.world().region_order:
		var data: Dictionary = GameData.world().regions[region]
		var is_open := is_region_unlocked(profile, region)
		var color := Color(data.color as String)
		colors.append(Vector3(color.r, color.g, color.b))
		unlocked.append(1.0 if is_open else 0.0)
		var badge: Button = _badges[region]
		badge.text = data.display_name if is_open else "%s\nLOCKED  Lv %d" % [data.display_name, data.unlock_level]
		badge.modulate = Color.WHITE if is_open else Color(0.75, 0.75, 0.8)
	_material.set_shader_parameter("region_colors", colors)
	_material.set_shader_parameter("unlocked", unlocked)
	_marker_uv = player_uv
	_marker.visible = player_uv.x >= 0.0
	_layout()


func _layout() -> void:
	var side := minf(size.x, size.y)
	var origin := (size - Vector2(side, side)) * 0.5
	_map.position = origin
	_map.size = Vector2(side, side)
	for region: String in _badges:
		var center: Array = GameData.world().regions[region].center
		var badge: Button = _badges[region]
		badge.position = origin + Vector2(center[0], center[1]) * side - badge.size * 0.5
	_marker.position = origin + _marker_uv * side - Vector2(_marker.size.x * 0.5, 44.0)


static func _bake_region_map(sampler: ChunkStreamer.Sampler) -> ImageTexture:
	var image := Image.create_empty(MAP_RESOLUTION, MAP_RESOLUTION, false, Image.FORMAT_RGB8)
	for y in MAP_RESOLUTION:
		for x in MAP_RESOLUTION:
			var uv := (Vector2(x, y) + Vector2(0.5, 0.5)) / MAP_RESOLUTION
			var pos := (uv - Vector2(0.5, 0.5)) * sampler.size_m
			var land := 1.0 if sampler.raw_height(pos.x, pos.y) > sampler.sea_y else 0.0
			image.set_pixel(x, y, Color(sampler.biome_index(uv) / 8.0, land, 0.0))
	return ImageTexture.create_from_image(image)


## Creates the reusable storm wall. Refresh it with update_mist() as the player moves.
static func create_mist() -> MultiMeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(MIST_CELL_M, MIST_HEIGHT_M)
	var material := ShaderMaterial.new()
	material.shader = MIST_SHADER
	quad.material = material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## Places a wall panel on every nearby cell edge where unlocked land meets locked land.
static func update_mist(node: MultiMeshInstance3D, sampler: ChunkStreamer.Sampler, unlocked: Array, center: Vector3) -> void:
	var reach := int(MIST_REACH_M / MIST_CELL_M)
	var cx := floori(center.x / MIST_CELL_M)
	var cz := floori(center.z / MIST_CELL_M)
	var side := reach * 2 + 1
	var open: Array[bool] = []
	for z in side:
		for x in side:
			var wx := (cx - reach + x + 0.5) * MIST_CELL_M
			var wz := (cz - reach + z + 0.5) * MIST_CELL_M
			open.append(sampler.biome_at(wx, wz) in unlocked)
	var panels: Array[Transform3D] = []
	for z in side:
		for x in side:
			var here := open[z * side + x]
			var wx := (cx - reach + x) * MIST_CELL_M
			var wz := (cz - reach + z) * MIST_CELL_M
			if x + 1 < side and open[z * side + x + 1] != here:
				panels.append(_panel(sampler, wx + MIST_CELL_M, wz + MIST_CELL_M * 0.5, PI * 0.5))
			if z + 1 < side and open[(z + 1) * side + x] != here:
				panels.append(_panel(sampler, wx + MIST_CELL_M * 0.5, wz + MIST_CELL_M, 0.0))
	node.multimesh.instance_count = panels.size()
	for i in panels.size():
		node.multimesh.set_instance_transform(i, panels[i])


static func _panel(sampler: ChunkStreamer.Sampler, x: float, z: float, angle: float) -> Transform3D:
	# Sunk a little so slopes do not leave a gap underneath.
	var y := maxf(sampler.ground_height(x, z), sampler.sea_y) + MIST_HEIGHT_M * 0.5 - 6.0
	return Transform3D(Basis(Vector3.UP, angle), Vector3(x, y, z))

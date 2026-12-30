extends Node3D
## Everything far away: the sky dome, the sea, and a simple copy of the island that shows mountains and the
## volcano from afar. The copy is made of square tiles. Coarse ones cover the whole island and always stay;
## near the player they give way to four finer ones each, up to twice.

const GameData := preload("res://systems/game_data.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
## Coarsest tiles along one side of the island.
const ROOTS := 8
const TILE_CELLS := 16
## A tile closer than this many of its own widths is drawn as four finer ones.
const SPLIT_AT := 1.15
const FINEST := 2
## The copy sinks this deep where the real ground is, so it never pokes through.
const SINK_M := 260.0
## Tiles look again after the player has moved this far.
const LOOK_AGAIN_M := 120.0

@export var streamer: ChunkStreamer
@export var sun: DirectionalLight3D
@export var air: WorldEnvironment

var haze := 0.0
var _day: Dictionary = {} # Light and air on a clear day.
var _sky := MeshInstance3D.new()
var _sea := MeshInstance3D.new()
var _island_material: ShaderMaterial
var _root_m := 0.0
var _tiles: Dictionary = {} # Vector3i(x, z, level) -> MeshInstance3D, or null for open sea
var _wanted: Array[Vector3i] = []
var _looked_from := Vector3.INF
var _task := -1
var _made: Dictionary = {}
var _indices := PackedInt32Array()


func _ready() -> void:
	var to_sun := sun.global_basis.z
	var dome := SphereMesh.new()
	dome.radius = 1.0
	dome.height = 2.0
	dome.radial_segments = 24
	dome.rings = 12
	_sky.mesh = dome
	_sky.material_override = _material(preload("res://world/sky.gdshader"), to_sun)
	_sky.material_override.render_priority = -100 # Behind the sea and the mist.
	_sky.material_override.set_shader_parameter("clouds", preload("res://world/art/clouds.png"))
	_sky.material_override.set_shader_parameter("cloud_band", preload("res://world/art/cloud_band.png"))
	_sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sky)
	_sea.mesh = PlaneMesh.new()
	_sea.material_override = _material(preload("res://world/water.gdshader"), to_sun)
	_sea.material_override.set_shader_parameter("ground_color", streamer.ground_texture())
	_sea.material_override.set_shader_parameter("noise", preload("res://world/art/noise.png"))
	_sea.material_override.set_shader_parameter("world_size", streamer.sampler.size_m)
	_sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sea)
	_island_material = streamer.make_ground_material()
	_island_material.set_shader_parameter("sink_depth", SINK_M)
	_root_m = streamer.sampler.size_m / ROOTS
	_indices = _tile_indices()


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Matches the sky and sea to the camera's view distance. `density` is that of the haze on a clear day.
func apply_graphics(view_distance: float, density: float) -> void:
	haze = density
	air.environment.fog_density = density
	_sky.scale = Vector3.ONE * view_distance * 0.96
	(_sea.mesh as PlaneMesh).size = Vector2.ONE * view_distance * 2.0


## Turns the day into dusk: 0 is a clear day, 1 the darkest there is, in the colour of a gate's fire.
func set_gloom(amount: float, fire: Color) -> void:
	if _day.is_empty():
		var day := air.environment
		_day = {"sun": sun.light_energy, "sun_color": sun.light_color, "ambient": day.ambient_light_energy, "ambient_color": day.ambient_light_color, "haze": day.fog_light_color}
	for thing: MeshInstance3D in [_sky, _sea]:
		thing.material_override.set_shader_parameter("gloom", amount)
	_sky.material_override.set_shader_parameter("gloom_color", fire)
	var dusk := fire.lerp(Color(0.16, 0.13, 0.15), 0.72).darkened(0.45)
	sun.light_energy = lerpf(_day.sun, _day.sun * 0.34, amount)
	sun.light_color = _day.sun_color.lerp(fire.lerp(Color.WHITE, 0.55), amount)
	var now := air.environment
	now.ambient_light_energy = lerpf(_day.ambient, _day.ambient * 0.72, amount)
	now.ambient_light_color = _day.ambient_color.lerp(fire.lerp(Color(0.35, 0.33, 0.42), 0.7), amount)
	now.fog_light_color = _day.haze.lerp(dusk, amount)
	now.background_color = now.fog_light_color
	now.fog_density = lerpf(haze, maxf(haze, 0.009), amount * amount)


## True once the far view around a point is there, at least coarsely.
func is_ready() -> bool:
	return _looked_from != Vector3.INF and _wanted.all(func(tile: Vector3i) -> bool: return tile.z > 0)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		_sky.global_position = camera.global_position
		_sea.global_position = Vector3(camera.global_position.x, streamer.sampler.sea_y, camera.global_position.z)
	if streamer.target == null:
		return
	# The copy hides wherever the detailed ground is streamed in.
	var at := streamer.target.global_position
	var size := float(GameData.world().streaming.chunk_size_m)
	var chunk := streamer.chunk_coord(at)
	_island_material.set_shader_parameter("sink_center", (Vector2(chunk) + Vector2(0.5, 0.5)) * size)
	_island_material.set_shader_parameter("sink_half", (streamer.reach_m() / size + 0.5) * size)
	if _task != -1:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_add_tile()
	if Vector2(at.x - _looked_from.x, at.z - _looked_from.z).length() > LOOK_AGAIN_M or not is_finite(_looked_from.x):
		_looked_from = at
		_choose()
	if not _wanted.is_empty():
		_made = {"tile": _wanted.pop_front()}
		_task = WorkerThreadPool.add_task(_build.bind(_made), false, "Far view")


## Decides which tiles to draw, and which are still to be built, coarse ones first and near ones before far.
func _choose() -> void:
	var needed := {}
	for z in ROOTS:
		for x in ROOTS:
			_choose_in(Vector3i(x, z, 0), needed)
	_wanted.clear()
	for tile: Vector3i in needed:
		if not _tiles.has(tile):
			_wanted.append(tile)
	_wanted.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return a.z < b.z if a.z != b.z else _far_from(a) < _far_from(b))
	for tile: Vector3i in _tiles.keys():
		if tile.z > 0 and not needed.has(tile) and _far_from(tile) > _width(tile.z) * (SPLIT_AT * 2.0 + 1.0):
			if _tiles[tile] != null:
				_tiles[tile].queue_free()
			_tiles.erase(tile)
	for z in ROOTS:
		for x in ROOTS:
			_draw_tile(Vector3i(x, z, 0), needed)


func _choose_in(tile: Vector3i, needed: Dictionary) -> void:
	needed[tile] = true
	if tile.z < FINEST and _far_from(tile) < _width(tile.z) * SPLIT_AT:
		for child in _children(tile):
			_choose_in(child, needed)


## Shows a tile, or the four finer ones in its place once all of them are there.
func _draw_tile(tile: Vector3i, needed: Dictionary) -> void:
	var finer := _children(tile)
	var split := tile.z < FINEST and finer.all(func(child: Vector3i) -> bool: return needed.has(child) and _tiles.has(child))
	if _tiles.get(tile) != null:
		_tiles[tile].visible = not split
	if tile.z < FINEST:
		for child in finer:
			if split:
				_draw_tile(child, needed)
			else:
				_hide(child)


func _hide(tile: Vector3i) -> void:
	if _tiles.get(tile) != null:
		_tiles[tile].visible = false
	if tile.z < FINEST:
		for child in _children(tile):
			_hide(child)


static func _children(tile: Vector3i) -> Array[Vector3i]:
	return [Vector3i(tile.x * 2, tile.y * 2, tile.z + 1), Vector3i(tile.x * 2 + 1, tile.y * 2, tile.z + 1),
			Vector3i(tile.x * 2, tile.y * 2 + 1, tile.z + 1), Vector3i(tile.x * 2 + 1, tile.y * 2 + 1, tile.z + 1)]


func _width(level: int) -> float:
	return _root_m / (1 << level)


func _origin(tile: Vector3i) -> Vector2:
	return Vector2(tile.x, tile.y) * _width(tile.z) - Vector2.ONE * streamer.sampler.size_m * 0.5


## From the player to the nearest edge of a tile.
func _far_from(tile: Vector3i) -> float:
	var from := _origin(tile)
	var at := Vector2(_looked_from.x, _looked_from.z)
	return at.distance_to(at.clamp(from, from + Vector2.ONE * _width(tile.z)))


func _add_tile() -> void:
	var node: MeshInstance3D = null
	if _made.has("arrays"): # Otherwise it is open sea.
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _made.arrays)
		node = MeshInstance3D.new()
		node.mesh = mesh
		node.material_override = _island_material
		var from := _origin(_made.tile)
		node.position = Vector3(from.x, 0.0, from.y)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = SINK_M # The shader lowers tiles near the player.
		add_child(node)
	_tiles[_made.tile] = node
	_made = {}
	_choose()


func _material(shader: Shader, to_sun: Vector3) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("to_sun", to_sun)
	return material


# --- Worker thread ------------------------------------------------------------

func _build(result: Dictionary) -> void:
	var sampler := streamer.sampler
	var from := _origin(result.tile)
	var step := _width(result.tile.z) / TILE_CELLS
	var side := TILE_CELLS + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var highest := 0.0
	for z in side:
		for x in side:
			var wx := from.x + x * step
			var wz := from.y + z * step
			var h := sampler.raw_height(wx, wz)
			highest = maxf(highest, h)
			vertices.append(Vector3(x * step, h, z * step))
			var reach := step * 0.4
			normals.append(Vector3(sampler.raw_height(wx - reach, wz) - sampler.raw_height(wx + reach, wz), 2.0 * reach,
					sampler.raw_height(wx, wz - reach) - sampler.raw_height(wx, wz + reach)).normalized())
			colors.append(sampler.weights_near(wx, wz, Vector2.ZERO))
	if highest <= sampler.sea_y:
		return
	# A curtain round the edge hides the cracks towards coarser neighbours.
	for edge in 4:
		for k in side:
			var top := ChunkStreamer._edge_index(edge, k, TILE_CELLS)
			vertices.append(vertices[top] + Vector3.DOWN * step * 0.5)
			normals.append(normals[top])
			colors.append(colors[top])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	result["arrays"] = arrays


static func _tile_indices() -> PackedInt32Array:
	return ChunkStreamer._grid_indices(TILE_CELLS)

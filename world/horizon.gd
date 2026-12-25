extends Node3D
## Everything far away: the sky dome, the sea, and a low-detail copy of the whole island that shows
## mountains and the volcano from across the map.

const GameData := preload("res://systems/game_data.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const TILES := 8
const TILE_CELLS := 20

@export var streamer: ChunkStreamer
@export var sun: DirectionalLight3D

var _sky := MeshInstance3D.new()
var _sea := MeshInstance3D.new()
var _island_material: ShaderMaterial
var _task := -1
var _built: Array[Dictionary] = []
var _mutex := Mutex.new()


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
	_task = WorkerThreadPool.add_task(_build_island, false, "Distant island")


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Matches the sky and sea to the camera's view distance.
func apply_graphics(view_distance: float) -> void:
	_sky.scale = Vector3.ONE * view_distance * 0.96
	(_sea.mesh as PlaneMesh).size = Vector2.ONE * view_distance * 2.0
	_island_material.set_shader_parameter("sink_depth", streamer.sampler.max_height * 0.25)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		_sky.global_position = camera.global_position
		_sea.global_position = Vector3(camera.global_position.x, streamer.sampler.sea_y, camera.global_position.z)
	# The distant island hides wherever the detailed ground is streamed in.
	if streamer.target != null:
		var size := float(GameData.world().streaming.chunk_size_m)
		var chunk := streamer.chunk_coord(streamer.target.global_position)
		_island_material.set_shader_parameter("sink_center", (Vector2(chunk) + Vector2(0.5, 0.5)) * size)
		_island_material.set_shader_parameter("sink_half", (streamer.reach_m() / size + 0.5) * size)
	if _task == -1:
		return
	_mutex.lock()
	var tile: Dictionary = _built.pop_front() if not _built.is_empty() else {}
	_mutex.unlock()
	if not tile.is_empty():
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, tile.arrays)
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.material_override = _island_material
		node.position = tile.origin
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The shader lowers this mesh near the player, so give culling some slack.
		node.extra_cull_margin = streamer.sampler.max_height * 0.25
		add_child(node)
	elif WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _material(shader: Shader, to_sun: Vector3) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("to_sun", to_sun)
	return material


func _build_island() -> void:
	var sampler := streamer.sampler
	var size := sampler.size_m / TILES
	var step := size / TILE_CELLS
	var side := TILE_CELLS + 1
	var indices := PackedInt32Array()
	for z in TILE_CELLS:
		for x in TILE_CELLS:
			var a := z * side + x
			indices.append_array([a, a + 1, a + side, a + 1, a + side + 1, a + side])
	for tz in TILES:
		for tx in TILES:
			var origin := Vector3(tx * size - sampler.size_m * 0.5, 0.0, tz * size - sampler.size_m * 0.5)
			var vertices := PackedVector3Array()
			var normals := PackedVector3Array()
			var colors := PackedColorArray()
			var highest := 0.0
			for z in side:
				for x in side:
					var wx := origin.x + x * step
					var wz := origin.z + z * step
					var h := sampler.raw_height(wx, wz)
					highest = maxf(highest, h)
					vertices.append(Vector3(x * step, h, z * step))
					var reach := step * 0.4
					normals.append(Vector3(sampler.raw_height(wx - reach, wz) - sampler.raw_height(wx + reach, wz), 2.0 * reach,
							sampler.raw_height(wx, wz - reach) - sampler.raw_height(wx, wz + reach)).normalized())
					colors.append(sampler.weights_at(wx, wz))
			if highest <= sampler.sea_y:
				continue # Open sea.
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = vertices
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_COLOR] = colors
			arrays[Mesh.ARRAY_INDEX] = indices
			_mutex.lock()
			_built.append({"origin": origin, "arrays": arrays})
			_mutex.unlock()

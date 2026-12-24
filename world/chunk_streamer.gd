extends Node3D
## Streams island terrain in chunks around a target. Meshes and prop transforms are built on
## worker threads and handed to the scene one per frame.
##
## There is no terrain collision: characters stand on ground_height(), which matches the
## nearest LOD's triangles exactly and costs far less than physics on a phone.

signal chunk_loaded(coord: Vector2i)
signal chunk_unloaded(coord: Vector2i)

const GameData := preload("res://systems/game_data.gd")
const TERRAIN_SHADER := preload("res://world/biome_terrain.gdshader")
const HEIGHTMAP_PATH := "res://world/heightmap_30km.png"
const BIOME_MASK_PATH := "res://world/biome_mask_30km.png"

## Edge length of the island. 6 km keeps development fast; set to 30 for the full world.
@export_range(1.0, 30.0, 0.5) var world_size_km := 6.0
@export var target: Node3D


## Answers height and biome questions for any point. Read-only after creation, so worker
## threads can share it. Uses the PNG maps when present and noise otherwise.
class Sampler:
	extends RefCounted

	var size_m: float
	var max_height: float
	var sea_y: float
	var cell_m: float
	var biomes: Array = []

	var _centers: Array[Vector2] = []
	var _base: Array[float] = []
	var _relief: Array[float] = []
	var _mask_colors: Array[Color] = []
	var _noise := FastNoiseLite.new()
	var _heightmap: Image
	var _mask: Image

	func _init(size_km: float) -> void:
		var world := GameData.world()
		var streaming: Dictionary = world.streaming
		size_m = size_km * 1000.0
		max_height = streaming.max_height_m_full_scale * size_km / streaming.full_world_size_km
		sea_y = streaming.sea_level * max_height
		cell_m = float(streaming.chunk_size_m) / int(streaming.lod_subdivisions[0])
		biomes = world.region_order
		for id: String in biomes:
			var region: Dictionary = world.regions[id]
			_centers.append(Vector2(region.center[0], region.center[1]))
			_base.append(region.base_height)
			_relief.append(region.relief)
			_mask_colors.append(Color(region.mask_color as String))
		_noise.seed = 7331
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_noise.frequency = 9.0
		_noise.fractal_octaves = 4
		_heightmap = _load_image(HEIGHTMAP_PATH)
		_mask = _load_image(BIOME_MASK_PATH)

	func to_uv(x: float, z: float) -> Vector2:
		return Vector2(x / size_m + 0.5, z / size_m + 0.5)

	func region_center(id: String) -> Vector3:
		var c := _centers[biomes.find(id)]
		var x := (c.x - 0.5) * size_m
		var z := (c.y - 0.5) * size_m
		return Vector3(x, ground_height(x, z), z)

	func biome_index(uv: Vector2) -> int:
		if _mask != null:
			var pixel := _mask.get_pixel(_pixel(uv.x, _mask.get_width()), _pixel(uv.y, _mask.get_height()))
			return _closest_mask_color(pixel)
		var p := _warp(uv)
		var best := 0
		for i in range(1, _centers.size()):
			if p.distance_squared_to(_centers[i]) < p.distance_squared_to(_centers[best]):
				best = i
		return best

	func biome_at(x: float, z: float) -> String:
		return biomes[biome_index(to_uv(x, z))]

	## Terrain height before it is snapped to the mesh grid.
	func raw_height(x: float, z: float) -> float:
		var uv := to_uv(x, z)
		if _heightmap != null:
			return _sample_heightmap(uv) * max_height
		var p := _warp(uv)
		var base := 0.0
		var relief := 0.0
		var total := 0.0
		for i in _centers.size():
			# Steep inverse-distance weights blend regions only near their borders.
			var weight := 1.0 / (pow(p.distance_squared_to(_centers[i]), 3.0) + 1e-7)
			base += _base[i] * weight
			relief += _relief[i] * weight
			total += weight
		var noise := _noise.get_noise_2d(uv.x, uv.y) * 0.5 + 0.5
		var coast := 1.0 - smoothstep(0.36, 0.49, uv.distance_to(Vector2(0.5, 0.5)))
		return (base + relief * noise * noise) / total * coast * max_height

	## Height of the rendered surface at a point (nearest LOD).
	func ground_height(x: float, z: float) -> float:
		var gx := floorf(x / cell_m)
		var gz := floorf(z / cell_m)
		var fx := x / cell_m - gx
		var fz := z / cell_m - gz
		var b := raw_height((gx + 1.0) * cell_m, gz * cell_m)
		var c := raw_height(gx * cell_m, (gz + 1.0) * cell_m)
		if fx + fz <= 1.0:
			var a := raw_height(gx * cell_m, gz * cell_m)
			return a + (b - a) * fx + (c - a) * fz
		var d := raw_height((gx + 1.0) * cell_m, (gz + 1.0) * cell_m)
		return d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)

	func is_land(x: float, z: float) -> bool:
		return ground_height(x, z) > sea_y

	func _warp(uv: Vector2) -> Vector2:
		# Wobble the borders so regions do not meet in straight lines.
		return uv + Vector2(_noise.get_noise_2d(uv.x + 40.0, uv.y), _noise.get_noise_2d(uv.x, uv.y + 40.0)) * 0.05

	func _sample_heightmap(uv: Vector2) -> float:
		var px := clampf(uv.x, 0.0, 1.0) * (_heightmap.get_width() - 1)
		var py := clampf(uv.y, 0.0, 1.0) * (_heightmap.get_height() - 1)
		var x0 := int(px)
		var y0 := int(py)
		var x1 := mini(x0 + 1, _heightmap.get_width() - 1)
		var y1 := mini(y0 + 1, _heightmap.get_height() - 1)
		var top := lerpf(_heightmap.get_pixel(x0, y0).r, _heightmap.get_pixel(x1, y0).r, px - x0)
		var bottom := lerpf(_heightmap.get_pixel(x0, y1).r, _heightmap.get_pixel(x1, y1).r, px - x0)
		return lerpf(top, bottom, py - y0)

	func _closest_mask_color(pixel: Color) -> int:
		var best := 0
		var best_distance := INF
		for i in _mask_colors.size():
			var c := _mask_colors[i]
			var distance := Vector3(pixel.r - c.r, pixel.g - c.g, pixel.b - c.b).length_squared()
			if distance < best_distance:
				best = i
				best_distance = distance
		return best

	static func _pixel(t: float, size: int) -> int:
		return clampi(int(t * size), 0, size - 1)

	static func _load_image(path: String) -> Image:
		if not ResourceLoader.exists(path):
			return null
		var texture := load(path) as Texture2D
		var image := texture.get_image() if texture != null else null
		if image != null and image.is_compressed():
			image.decompress()
		return image


var sampler: Sampler

var _chunk_size: float
var _radii: Array
var _subdivisions: Array
var _prop_radius: int
var _skirt: float
var _max_parallel: int
var _material: ShaderMaterial
var _prop_meshes: Dictionary = {}
var _biome_colors: Array[Color] = []
var _chunks: Dictionary = {} # Vector2i -> {"node", "lod", "props"}
var _tasks: Dictionary = {} # Vector2i -> worker task id
var _results: Array[Dictionary] = []
var _mutex := Mutex.new()


func _ready() -> void:
	var rules: Dictionary = GameData.world().streaming
	_chunk_size = rules.chunk_size_m
	_radii = rules.lod_radii_chunks
	_subdivisions = rules.lod_subdivisions
	_prop_radius = int(rules.prop_radius_chunks)
	_skirt = rules.skirt_depth_m
	_max_parallel = int(rules.max_parallel_builds)
	sampler = Sampler.new(world_size_km)
	for id: String in sampler.biomes:
		var region: Dictionary = GameData.world().regions[id]
		_biome_colors.append(Color(region.color as String))
		for prop: Dictionary in region.props:
			_prop_meshes[_prop_key(prop)] = _make_prop_mesh(prop)
	_material = ShaderMaterial.new()
	_material.shader = TERRAIN_SHADER
	_material.set_shader_parameter("sea_y", sampler.sea_y)
	_material.set_shader_parameter("lava_glow", 0.9)


func _exit_tree() -> void:
	for task: int in _tasks.values():
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()


func _process(_delta: float) -> void:
	if target == null:
		return
	_apply_one_result()
	var center := chunk_coord(target.global_position)
	_unload_far(center)
	_request_missing(center)


func chunk_coord(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / _chunk_size), floori(pos.z / _chunk_size))


func ground_height(pos: Vector3) -> float:
	return sampler.ground_height(pos.x, pos.z)


func loaded_chunk_count() -> int:
	return _chunks.size()


func is_idle() -> bool:
	return _tasks.is_empty()


## LOD index for a chunk at this distance, or -1 when it is out of view.
func _lod_for(ring: int) -> int:
	for i in _radii.size():
		if ring <= int(_radii[i]):
			return i
	return -1


static func _ring(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


func _request_missing(center: Vector2i) -> void:
	var reach := int(_radii[-1])
	for ring in range(0, reach + 1):
		for dz in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if _tasks.size() >= _max_parallel:
					return
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				var coord := center + Vector2i(dx, dz)
				if _tasks.has(coord) or not _in_world(coord):
					continue
				var lod := _lod_for(ring)
				var props := ring <= _prop_radius
				var chunk: Dictionary = _chunks.get(coord, {})
				if not chunk.is_empty() and chunk.lod == lod and chunk.props == props:
					continue
				_tasks[coord] = WorkerThreadPool.add_task(_build.bind(coord, lod, props), false, "Terrain chunk")


func _in_world(coord: Vector2i) -> bool:
	var half := sampler.size_m * 0.5
	var origin := Vector2(coord) * _chunk_size
	return origin.x < half and origin.y < half and origin.x + _chunk_size > -half and origin.y + _chunk_size > -half


func _unload_far(center: Vector2i) -> void:
	for coord: Vector2i in _chunks.keys():
		# One extra ring avoids reloading when the player walks along a chunk edge.
		if _ring(coord, center) > int(_radii[-1]) + 1:
			_chunks[coord].node.queue_free()
			_chunks.erase(coord)
			chunk_unloaded.emit(coord)


func _apply_one_result() -> void:
	_mutex.lock()
	var result: Dictionary = _results.pop_front() if not _results.is_empty() else {}
	_mutex.unlock()
	if result.is_empty():
		return
	var coord: Vector2i = result.coord
	WorkerThreadPool.wait_for_task_completion(_tasks[coord])
	_tasks.erase(coord)
	if _lod_for(_ring(coord, chunk_coord(target.global_position))) == -1:
		return # The player left before the chunk was ready.
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, result.arrays)
	mesh.surface_set_material(0, _material)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = Vector3(coord.x * _chunk_size, 0.0, coord.y * _chunk_size)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for key: String in result.props:
		node.add_child(_make_prop_instance(key, result.props[key]))
	if _chunks.has(coord):
		_chunks[coord].node.queue_free()
	add_child(node)
	_chunks[coord] = {"node": node, "lod": result.lod, "props": result.with_props}
	chunk_loaded.emit(coord)


# --- Worker thread ------------------------------------------------------------

func _build(coord: Vector2i, lod: int, with_props: bool) -> void:
	var result := {
		"coord": coord,
		"lod": lod,
		"with_props": with_props,
		"arrays": _build_arrays(coord, int(_subdivisions[lod])),
		"props": _scatter(coord) if with_props else {},
	}
	_mutex.lock()
	_results.append(result)
	_mutex.unlock()


func _build_arrays(coord: Vector2i, cells: int) -> Array:
	var step := _chunk_size / cells
	var origin := Vector2(coord) * _chunk_size
	var side := cells + 1
	# Sample one extra ring so normals match across chunk borders.
	var padded := side + 2
	var heights := PackedFloat32Array()
	heights.resize(padded * padded)
	for z in padded:
		for x in padded:
			heights[z * padded + x] = sampler.raw_height(origin.x + (x - 1) * step, origin.y + (z - 1) * step)

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var lava := sampler.biomes.find("lava_ash")
	for z in side:
		for x in side:
			var i := (z + 1) * padded + x + 1
			vertices.append(Vector3(x * step, heights[i], z * step))
			normals.append(Vector3(heights[i - 1] - heights[i + 1], 2.0 * step, heights[i - padded] - heights[i + padded]).normalized())
			var biome := sampler.biome_index(sampler.to_uv(origin.x + x * step, origin.y + z * step))
			var color := _biome_colors[biome]
			color.a = 1.0 if biome == lava else 0.0 # Alpha marks where lava may glow.
			colors.append(color)
	for z in cells:
		for x in cells:
			var a := z * side + x
			indices.append_array([a, a + 1, a + side, a + 1, a + side + 1, a + side])

	# Skirts hide cracks between neighbouring LODs. Both windings: they are seen from either side.
	for edge in 4:
		var previous_top := -1
		var previous_low := -1
		for k in side:
			var top: int = [k, cells * side + k, k * side, k * side + cells][edge]
			var low := vertices.size()
			vertices.append(vertices[top] + Vector3.DOWN * _skirt)
			normals.append(normals[top])
			colors.append(colors[top])
			if k > 0:
				indices.append_array([previous_top, top, low, previous_top, low, previous_low])
				indices.append_array([previous_top, low, top, previous_top, previous_low, low])
			previous_top = top
			previous_low = low

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## Deterministic prop placement: the same chunk always grows the same trees.
func _scatter(coord: Vector2i) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(coord)
	var origin := Vector2(coord) * _chunk_size
	var biome := sampler.biome_at(origin.x + _chunk_size * 0.5, origin.y + _chunk_size * 0.5)
	var placed := {}
	for prop: Dictionary in GameData.world().regions[biome].props:
		var transforms: Array[Transform3D] = []
		for i in int(prop.per_chunk):
			var local := Vector2(rng.randf(), rng.randf()) * _chunk_size
			var angle := rng.randf() * TAU
			var size := rng.randf_range(0.7, 1.3)
			var ground := sampler.ground_height(origin.x + local.x, origin.y + local.y)
			if ground < sampler.sea_y + 0.5:
				continue
			var basis_ := Basis(Vector3.UP, angle).scaled(Vector3.ONE * size)
			transforms.append(Transform3D(basis_, Vector3(local.x, ground, local.y)))
		if not transforms.is_empty():
			placed[_prop_key(prop)] = transforms
	return placed


# --- Props --------------------------------------------------------------------

static func _prop_key(prop: Dictionary) -> String:
	return "%s|%s|%s|%s" % [prop.shape, prop.color, prop.height_m, prop.radius_m]


static func _make_prop_mesh(prop: Dictionary) -> Mesh:
	var height: float = prop.height_m
	var radius: float = prop.radius_m
	var surface := SurfaceTool.new()
	var shape: PrimitiveMesh
	var lift := height * 0.5
	if prop.shape == "rock":
		var rock := SphereMesh.new()
		rock.radius = radius
		rock.height = height
		rock.radial_segments = 6
		rock.rings = 2
		shape = rock
		lift = height * 0.25
	else:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.0 if prop.shape == "cone" else radius * 0.8
		cylinder.bottom_radius = radius
		cylinder.height = height
		cylinder.radial_segments = 6
		cylinder.rings = 0
		shape = cylinder
	surface.append_from(shape, 0, Transform3D(Basis.IDENTITY, Vector3.UP * lift))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(prop.color as String)
	material.roughness = 1.0
	material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	surface.set_material(material)
	return surface.commit()


func _make_prop_instance(key: String, transforms: Array[Transform3D]) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _prop_meshes[key]
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance

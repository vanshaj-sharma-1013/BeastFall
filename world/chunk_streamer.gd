extends Node3D
## Streams the island's ground in chunks around a target. Meshes and plant positions are built on
## worker threads and handed to the scene one per frame.
##
## There is no terrain collision: characters stand on ground_height(), which matches the
## nearest detail level's triangles exactly and costs far less than physics on a phone.

signal chunk_loaded(coord: Vector2i)
signal chunk_unloaded(coord: Vector2i)
## Plants for a chunk, for the vegetation node to draw. Empty when the chunk goes away.
signal plants_changed(coord: Vector2i, cells: Array)

const GameData := preload("res://systems/game_data.gd")
const PlantScatter := preload("res://world/plant_scatter.gd")
const Clearings := preload("res://world/clearings.gd")
const TERRAIN_SHADER := preload("res://world/biome_terrain.gdshader")
const HEIGHTMAP_PATH := "res://world/heightmap_30km.png"
const BIOME_MASK_PATH := "res://world/biome_mask_30km.png"
const WEIGHTS_PATH := "res://world/ground_weights_30km.png"
const PLANTS_PATH := "res://world/plants_30km.png"
const GROUND_COLOR_PATH := "res://world/ground_color_30km.png"
const WORLD_SIZE_KM := 30.0

## Edge length of the island's pictures.
@export_range(1.0, 30.0, 0.5) var world_size_km := WORLD_SIZE_KM
@export var target: Node3D


## Answers height, biome and planting questions for any point. Read-only after creation, so
## worker threads can share it. Uses the PNG maps when present and noise otherwise. A pixel of the maps is
## 15 to 30 metres wide, so everything smaller is added here: see "ground_detail" in data/world_rules.json.
class Sampler:
	extends RefCounted

	var size_m: float
	var max_height: float
	var sea_y: float
	var cell_m: float
	var biomes: Array = []
	var clearings: Clearings

	var _centers: Array[Vector2] = []
	var _base: Array[float] = []
	var _relief: Array[float] = []
	var _mask_colors: Array[Color] = []
	var _mask_lookup: Dictionary = {}
	var _noise := FastNoiseLite.new()
	## Three bytes a pixel, row by row: 16-bit little-endian height, and how bumpy the ground is.
	var _heights := PackedByteArray()
	var _height_side := 0
	var _height_scale := 0.0
	var _bumps := FastNoiseLite.new()
	var _bump_scale := 0.0
	var _drift := FastNoiseLite.new()
	var _drift_m := 0.0
	var _clumps := FastNoiseLite.new()
	var _clump_strength := 0.0
	var _mask: Image
	var _weights: Image
	var _plants: Image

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
			var mask_color := Color(region.mask_color as String)
			_mask_lookup[mask_color.to_rgba32()] = _mask_colors.size()
			_mask_colors.append(mask_color)
		clearings = Clearings.new(size_m)
		var detail: Dictionary = world.ground_detail
		_bump_scale = float(detail.bump_full_m) / 255.0
		_drift_m = detail.border_wobble_m
		_clump_strength = detail.clump_strength
		for made: Array in [[_bumps, 11, detail.bump_size_m, 3], [_drift, 23, detail.border_wobble_size_m, 2], [_clumps, 37, detail.clump_size_m, 2]]:
			var noise: FastNoiseLite = made[0]
			noise.seed = made[1]
			noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			noise.frequency = 1.0 / float(made[2])
			noise.fractal_octaves = made[3]
			noise.fractal_gain = 0.42
		_noise.seed = 7331
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_noise.frequency = 9.0
		_noise.fractal_octaves = 4
		_mask = _load_image(BIOME_MASK_PATH)
		_weights = _load_image(WEIGHTS_PATH)
		_plants = _load_image(PLANTS_PATH)
		var heightmap := _load_image(HEIGHTMAP_PATH)
		if heightmap != null:
			# Red is the low byte and green the high byte of the height.
			heightmap.convert(Image.FORMAT_RGB8)
			_heights = heightmap.get_data()
			_height_side = heightmap.get_width()
			_height_scale = max_height / 65535.0

	func to_uv(x: float, z: float) -> Vector2:
		return Vector2(x / size_m + 0.5, z / size_m + 0.5)

	func region_center(id: String) -> Vector3:
		return at_uv(_centers[biomes.find(id)])

	func at_uv(uv: Vector2) -> Vector3:
		var x := (uv.x - 0.5) * size_m
		var z := (uv.y - 0.5) * size_m
		return Vector3(x, ground_height(x, z), z)

	func biome_index(uv: Vector2) -> int:
		if _mask != null:
			var pixel := _pixel(_mask, uv)
			var known: int = _mask_lookup.get(pixel.to_rgba32(), -1)
			return known if known != -1 else _closest_mask_color(pixel)
		var p := _warp(uv)
		var best := 0
		for i in range(1, _centers.size()):
			if p.distance_squared_to(_centers[i]) < p.distance_squared_to(_centers[best]):
				best = i
		return best

	func biome_at(x: float, z: float) -> String:
		var off := wobble(x, z)
		return biomes[biome_index(to_uv(x + off.x, z + off.y))]

	## Where the ground of a point is looked up, in metres from it. Borders between grounds wander with it.
	func wobble(x: float, z: float) -> Vector2:
		return Vector2(_drift.get_noise_2d(x, z), _drift.get_noise_2d(x + 5000.0, z - 5000.0)) * _drift_m

	## Terrain height before it is snapped to the mesh grid.
	func raw_height(x: float, z: float) -> float:
		if _height_side == 0:
			return _made_up_height(to_uv(x, z))
		var last := _height_side - 1.001
		var px := clampf((x / size_m + 0.5) * _height_side - 0.5, 0.0, last)
		var py := clampf((z / size_m + 0.5) * _height_side - 0.5, 0.0, last)
		var x0 := int(px)
		var y0 := int(py)
		var fx := px - x0
		var fy := py - y0
		var at := (y0 * _height_side + x0) * 3
		var below := at + _height_side * 3
		var top := lerpf(_heights.decode_u16(at), _heights.decode_u16(at + 3), fx)
		var bottom := lerpf(_heights.decode_u16(below), _heights.decode_u16(below + 3), fx)
		var rough := lerpf(lerpf(_heights[at + 2], _heights[at + 5], fx), lerpf(_heights[below + 2], _heights[below + 5], fx), fy)
		return lerpf(top, bottom, fy) * _height_scale + _bumps.get_noise_2d(x, z) * rough * _bump_scale

	## Height of the rendered surface at a point (nearest detail level).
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

	## Surface mix: r grass, g sand, b snow, a dirt. Ice is snow at six tenths, and lava has no weight at all.
	func weights_at(x: float, z: float) -> Color:
		return weights_near(x, z, wobble(x, z))

	func weights_near(x: float, z: float, off: Vector2) -> Color:
		var uv := to_uv(x + off.x, z + off.y)
		if _weights != null:
			return _blend(_weights, uv)
		return [Color(1, 0, 0, 0), Color(0.2, 0, 0, 0.8), Color(0, 0, 1, 0), Color(0, 0, 0, 1), Color(0, 1, 0, 0)][biome_index(uv)]

	func is_lava(x: float, z: float) -> bool:
		var w := weights_at(x, z)
		return w.r + w.g + w.b + w.a < 0.5

	## How densely things grow: r trees, g grass, b rocks, a bushes.
	func plants_at(x: float, z: float) -> Color:
		var here := clearings.around(x, z)
		return growing_at(x, z) if here.is_empty() else growing_at(x, z) * clearings.growth(here, x, z)

	## The same without the trails, camps and other open places.
	func growing_at(x: float, z: float) -> Color:
		var density := Color(0.25, 0.5, 0.2, 0.3)
		if _plants != null:
			var off := wobble(x, z)
			density = _blend(_plants, to_uv(x + off.x, z + off.y))
		elif raw_height(x, z) <= sea_y + 1.0:
			return Color(0, 0, 0, 0)
		# Trees and bushes stand in groups, stones in others, and grass is thinner between.
		var clump := _clumps.get_noise_2d(x, z) * _clump_strength
		return Color(density.r * maxf(0.0, 1.0 + clump), density.g * (1.0 + minf(0.0, clump * 0.6)), density.b * maxf(0.0, 1.0 - clump), density.a * maxf(0.0, 1.0 + clump * 0.8))

	func _made_up_height(uv: Vector2) -> float:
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

	func _warp(uv: Vector2) -> Vector2:
		# Wobble the borders so regions do not meet in straight lines.
		return uv + Vector2(_noise.get_noise_2d(uv.x + 40.0, uv.y), _noise.get_noise_2d(uv.x, uv.y + 40.0)) * 0.05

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

	## Between the four nearest pixels.
	static func _blend(image: Image, uv: Vector2) -> Color:
		var x := clampf(uv.x * image.get_width() - 0.5, 0.0, image.get_width() - 1.001)
		var y := clampf(uv.y * image.get_height() - 0.5, 0.0, image.get_height() - 1.001)
		var x0 := int(x)
		var y0 := int(y)
		return image.get_pixel(x0, y0).lerp(image.get_pixel(x0 + 1, y0), x - x0) \
				.lerp(image.get_pixel(x0, y0 + 1).lerp(image.get_pixel(x0 + 1, y0 + 1), x - x0), y - y0)

	static func _pixel(image: Image, uv: Vector2) -> Color:
		return image.get_pixel(clampi(int(uv.x * image.get_width()), 0, image.get_width() - 1),
				clampi(int(uv.y * image.get_height()), 0, image.get_height() - 1))

	## The maps are imported as plain images. A texture works too, in case the import was changed.
	static func _load_image(path: String) -> Image:
		if not ResourceLoader.exists(path):
			return null
		var resource := load(path)
		if resource is Texture2D:
			resource = (resource as Texture2D).get_image()
		var image := resource as Image
		if image == null:
			return null
		image = image.duplicate() as Image
		if image.is_compressed():
			image.decompress()
		return image


## Squares of ground that are remembered at most.
const KNOWN_MOST := 6000

var sampler: Sampler
var material: ShaderMaterial

## Vector2i -> what is known about the ground between four corners of the finest mesh: their heights, the
## sum of their ground weights, and the region. Whoever walks asks about the same few squares all the time.
## Only for the main thread.
var _known: Dictionary = {}

var _chunk_size: float
var _radii: Array
var _subdivisions: Array
var _skirt: float
var _max_parallel: int
var _chunks: Dictionary = {} # Vector2i -> {"node", "lod"}
var _tasks: Dictionary = {} # Vector2i -> worker task id
var _results: Array[Dictionary] = []
var _mutex := Mutex.new()
var _indices: Array[PackedInt32Array] = []


func _ready() -> void:
	var rules: Dictionary = GameData.world().streaming
	_chunk_size = rules.chunk_size_m
	_radii = rules.lod_radii_chunks
	_subdivisions = rules.lod_subdivisions
	_skirt = rules.skirt_depth_m
	_max_parallel = int(rules.max_parallel_builds)
	for cells: float in _subdivisions:
		_indices.append(_grid_indices(int(cells)))
	sampler = Sampler.new(world_size_km)
	material = make_ground_material()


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


## Changes how far each detail level reaches, in chunks (graphics settings).
func set_reach(radii: Array) -> void:
	_radii = radii


func reach_m() -> float:
	return int(_radii[-1]) * _chunk_size


func make_ground_material() -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = TERRAIN_SHADER
	result.set_shader_parameter("ground_color", ground_texture())
	result.set_shader_parameter("detail", preload("res://world/art/ground_detail.png"))
	result.set_shader_parameter("rock", preload("res://world/art/rock.png"))
	result.set_shader_parameter("lava", preload("res://world/art/lava.png"))
	result.set_shader_parameter("world_size", sampler.size_m)
	result.set_shader_parameter("sea_y", sampler.sea_y)
	return result


## The painted ground, or flat region colours when the map picture is missing.
func ground_texture() -> Texture2D:
	if ResourceLoader.exists(GROUND_COLOR_PATH):
		return load(GROUND_COLOR_PATH)
	var image := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			var color := Color(GameData.world().regions[sampler.biomes[sampler.biome_index(Vector2(x, y) / 256.0)]].color as String)
			image.set_pixel(x, y, Color(color, 0.0))
	return ImageTexture.create_from_image(image)


func chunk_coord(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / _chunk_size), floori(pos.z / _chunk_size))


func ground_height(pos: Vector3) -> float:
	return _between(_square(pos), 0, pos)


## Ground that carries somebody: not lava, and no deeper under water than they can wade.
func is_firm(pos: Vector3) -> bool:
	var square := _square(pos)
	return _between(square, 4, pos) > 0.5 and _between(square, 0, pos) > sampler.sea_y - float(GameData.combat().movement.wade_depth_m)


func biome_at(pos: Vector3) -> String:
	return sampler.biomes[int(_square(pos)[8])]


func _square(pos: Vector3) -> PackedFloat32Array:
	var cell := Vector2i(floori(pos.x / sampler.cell_m), floori(pos.z / sampler.cell_m))
	var known: Variant = _known.get(cell)
	if known != null:
		return known
	if _known.size() >= KNOWN_MOST:
		_known.clear()
	var made := PackedFloat32Array()
	var at := Vector2(cell) * sampler.cell_m
	var next := at + Vector2.ONE * sampler.cell_m
	for corner: Vector2 in [at, Vector2(next.x, at.y), Vector2(at.x, next.y), next]:
		made.append(sampler.raw_height(corner.x, corner.y))
	for corner: Vector2 in [at, Vector2(next.x, at.y), Vector2(at.x, next.y), next]:
		var w := sampler.weights_at(corner.x, corner.y)
		made.append(w.r + w.g + w.b + w.a)
	var middle := (at + next) * 0.5
	made.append(sampler.biomes.find(sampler.biome_at(middle.x, middle.y)))
	_known[cell] = made
	return made


## Between four corners, along the two triangles that are drawn there.
func _between(square: PackedFloat32Array, first: int, pos: Vector3) -> float:
	var fx := fposmod(pos.x / sampler.cell_m, 1.0)
	var fz := fposmod(pos.z / sampler.cell_m, 1.0)
	if fx + fz <= 1.0:
		var a := square[first]
		return a + (square[first + 1] - a) * fx + (square[first + 2] - a) * fz
	var d := square[first + 3]
	return d + (square[first + 2] - d) * (1.0 - fx) + (square[first + 1] - d) * (1.0 - fz)


## Whether everything that grows in a chunk is loaded, and not just its trees from afar.
func is_detailed(coord: Vector2i) -> bool:
	return _chunks.has(coord) and _chunks[coord].lod == 0


func loaded_chunk_count() -> int:
	return _chunks.size()


func is_idle() -> bool:
	return _tasks.is_empty()


## True once the ground right around a point is on screen in full detail.
func is_ready_at(pos: Vector3) -> bool:
	var center := chunk_coord(pos)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var coord := center + Vector2i(dx, dz)
			if _in_world(coord) and _chunks.get(coord, {}).get("lod", -1) != 0:
				return false
	return true


## Detail level for a chunk at this distance, or -1 when it is out of view.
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
				if _chunks.get(coord, {}).get("lod", -1) != lod:
					_tasks[coord] = WorkerThreadPool.add_task(_build.bind(coord, lod), false, "Terrain chunk")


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
			plants_changed.emit(coord, [])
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
	mesh.surface_set_material(0, material)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = Vector3(coord.x * _chunk_size, 0.0, coord.y * _chunk_size)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _chunks.has(coord):
		_chunks[coord].node.queue_free()
	add_child(node)
	_chunks[coord] = {"node": node, "lod": result.lod}
	plants_changed.emit(coord, result.plants)
	chunk_loaded.emit(coord)


# --- Worker thread ------------------------------------------------------------

func _build(coord: Vector2i, lod: int) -> void:
	var result := {
		"coord": coord,
		"lod": lod,
		"arrays": _build_arrays(coord, lod),
		"plants": PlantScatter.scatter(sampler, coord, _chunk_size, lod == 0),
	}
	_mutex.lock()
	_results.append(result)
	_mutex.unlock()


func _build_arrays(coord: Vector2i, lod: int) -> Array:
	var cells := int(_subdivisions[lod])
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
	var worn := PackedVector2Array()
	var offs := PackedVector2Array()
	# Trails are a few metres wide: too narrow for the corners of the coarser levels.
	var open := sampler.clearings.around(origin.x + 1.0, origin.y + 1.0) if lod == 0 else {}
	for z in side:
		for x in side:
			var i := (z + 1) * padded + x + 1
			var at := origin + Vector2(x, z) * step
			vertices.append(Vector3(x * step, heights[i], z * step))
			normals.append(Vector3(heights[i - 1] - heights[i + 1], 2.0 * step, heights[i - padded] - heights[i + padded]).normalized())
			var off := sampler.wobble(at.x, at.y)
			offs.append(off)
			colors.append(sampler.weights_near(at.x, at.y, off))
			worn.append(Vector2.ZERO if open.is_empty() else Vector2(sampler.clearings.wear(open, at.x, at.y), 0.0))
	# Skirts hide cracks between neighbouring detail levels.
	for edge in 4:
		for k in side:
			var top := _edge_index(edge, k, cells)
			vertices.append(vertices[top] + Vector3.DOWN * _skirt)
			normals.append(normals[top])
			colors.append(colors[top])
			worn.append(worn[top])
			offs.append(offs[top])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = worn
	arrays[Mesh.ARRAY_TEX_UV2] = offs
	arrays[Mesh.ARRAY_INDEX] = _indices[lod]
	return arrays


static func _edge_index(edge: int, k: int, cells: int) -> int:
	return [k, cells * (cells + 1) + k, k * (cells + 1), k * (cells + 1) + cells][edge]


## Triangles for one chunk. Every chunk of a detail level shares the same list.
static func _grid_indices(cells: int) -> PackedInt32Array:
	var indices := PackedInt32Array()
	var side := cells + 1
	for z in cells:
		for x in cells:
			var a := z * side + x
			indices.append_array([a, a + 1, a + side, a + 1, a + side + 1, a + side])
	for edge in 4:
		for k in range(1, side):
			var top := _edge_index(edge, k, cells)
			var before := _edge_index(edge, k - 1, cells)
			var low := side * side + edge * side + k
			# Both windings: a skirt can be seen from either side.
			indices.append_array([before, top, low, before, low, low - 1])
			indices.append_array([before, low, top, before, low - 1, low])
	return indices

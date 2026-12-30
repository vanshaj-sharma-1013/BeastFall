extends Node3D
## Draws everything that grows. Each plant type is one MultiMesh per detail level, refilled on a
## worker thread with only the cells the camera can see, so a whole forest costs a few draw calls.

const GameData := preload("res://systems/game_data.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const PlantScatter := preload("res://world/plant_scatter.gd")
const Obstacles := preload("res://world/obstacles.gd")
const PROPS := preload("res://world/art/props.scn")
const STRIDE := PlantScatter.STRIDE
const GRASS_CELL_M := 8.0
## Cells this close are always drawn, so nothing pops when the camera swings round.
const ALWAYS_M := 45.0

@export var streamer: ChunkStreamer
## Grass bends away from this node.
@export var walker: Node3D

## What stands in the way, for the chunks that are loaded.
var obstacles := Obstacles.new()

var _plants: Dictionary = {} # chunk coord -> cells from PlantScatter
var _near: Dictionary = {} # mesh name -> MultiMesh
var _far: Dictionary = {}
var _shadows: Dictionary = {}
var _cards: MultiMesh
var _grass: MultiMesh
var _grass_material: ShaderMaterial
var _cell_half := 0.0
var _rules: Dictionary = {}

var _task := -1
var _result: Dictionary = {}
var _dirty := true
var _last_eye := Vector3.INF
var _last_forward := Vector2.ZERO
var _grass_cells: Dictionary = {} # Vector2i -> floats. Only the worker touches it while it runs.


func _ready() -> void:
	PlantScatter.cards() # Read once here, before worker threads need them.
	PlantScatter.outlines()
	_cell_half = float(GameData.world().streaming.chunk_size_m) / PlantScatter.CELLS * 0.72
	streamer.plants_changed.connect(_on_plants_changed)


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Creates the draw batches for a graphics preset. Call again when the preset changes.
func apply_graphics(preset: Dictionary) -> void:
	_exit_tree()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_rules = preset
	_grass_cells.clear()
	_near.clear()
	_far.clear()
	_shadows.clear()
	var leaves := _material(preload("res://world/foliage.gdshader"), {"layers": preload("res://world/art/leaf_layers.png"), "wind": 1.0})
	var stone := _material(preload("res://world/rock_prop.gdshader"), {"rock": preload("res://world/art/rock.png")})
	var props := PROPS.instantiate()
	for child in props.get_children():
		var parts := String(child.name).rsplit("_", true, 1)
		var material := stone if parts[0].begins_with("rock") else leaves
		(_near if parts[1] == "near" else _far)[parts[0]] = _batch(child.mesh, material, true)
		if parts[1] == "far" and preset.shadows and not parts[0].begins_with("bush"):
			# Trees throw the shadow of their simple version: it looks the same and costs a quarter.
			_shadows[parts[0]] = _batch(child.mesh, material, true, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	props.free()
	var quad := QuadMesh.new()
	_cards = _batch(quad, _material(preload("res://world/billboard.gdshader"), {"sheet": preload("res://world/art/billboards.png")}), true)
	_grass_material = _material(preload("res://world/grass.gdshader"), {"noise": preload("res://world/art/noise.png"), "radius": float(preset.grass_radius_m), "wind": 1.0})
	_grass = _batch(_make_tuft(int(preset.grass_blades)), _grass_material, true)
	_dirty = true


func _process(_delta: float) -> void:
	if _rules.is_empty():
		return
	if walker != null:
		_grass_material.set_shader_parameter("walker", walker.global_position)
	if _task != -1:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_show(_result)
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	var forward := Vector2(-camera.global_basis.z.x, -camera.global_basis.z.z).normalized()
	if not _dirty and eye.distance_to(_last_eye) < 4.0 and forward.dot(_last_forward) > 0.985:
		return
	_dirty = false
	_last_eye = eye
	_last_forward = forward
	_task = WorkerThreadPool.add_task(_sort.bind(_plants.values(), Vector2(eye.x, eye.z), forward), false, "Plants")


func _on_plants_changed(coord: Vector2i, cells: Array) -> void:
	if cells.is_empty():
		_plants.erase(coord)
	else:
		_plants[coord] = cells
	obstacles.set_chunk(coord, cells)
	_dirty = true


func _show(result: Dictionary) -> void:
	for set_: Array in [[_near, result.near], [_far, result.far], [_shadows, result.shadows]]:
		for mesh: String in set_[0]:
			_fill(set_[0][mesh], set_[1].get(mesh, PackedFloat32Array()))
	_fill(_cards, result.cards)
	_fill(_grass, result.grass)
	if result.unfinished:
		_dirty = true


## Grows a batch only when it is too small: reallocating every time would stutter.
static func _fill(batch: MultiMesh, floats: PackedFloat32Array) -> void:
	@warning_ignore("integer_division")
	var count := floats.size() / STRIDE
	if batch.instance_count < count:
		batch.instance_count = int(count * 1.4) + 16
	batch.visible_instance_count = count
	if count == 0:
		return
	floats.resize(batch.instance_count * STRIDE)
	batch.buffer = floats


# --- Worker thread ------------------------------------------------------------

func _sort(chunks: Array, eye: Vector2, forward: Vector2) -> void:
	var near := {}
	var far := {}
	var shadows := {}
	var cards := PackedFloat32Array()
	for cells: Array in chunks:
		for cell: Dictionary in cells:
			var to: Vector2 = cell.mid - eye
			var distance := maxf(0.0, to.length() - _cell_half)
			if distance > float(_rules.cards_m):
				continue
			if _rules.shadows and distance < float(_rules.shadow_distance_m):
				_collect(shadows, cell.meshes)
			if distance > ALWAYS_M and to.normalized().dot(forward) < 0.17:
				continue
			if distance < float(_rules.near_plants_m) and not cell.meshes.is_empty():
				_collect(near, cell.meshes)
			elif distance < float(_rules.far_plants_m) and not cell.meshes.is_empty():
				_collect(far, cell.meshes)
			else:
				cards.append_array(cell.cards)
	var grass := _gather_grass(eye, forward)
	_result = {"near": _join(near), "far": _join(far), "shadows": _join(shadows), "cards": cards, "grass": grass[0], "unfinished": grass[1]}


static func _collect(into: Dictionary, meshes: Dictionary) -> void:
	for mesh: String in meshes:
		if not into.has(mesh):
			into[mesh] = []
		into[mesh].append(meshes[mesh])


static func _join(lists: Dictionary) -> Dictionary:
	var joined := {}
	for mesh: String in lists:
		var all := PackedFloat32Array()
		for part: PackedFloat32Array in lists[mesh]:
			all.append_array(part)
		joined[mesh] = all
	return joined


## Returns [floats, whether some cells are still to be grown].
func _gather_grass(eye: Vector2, forward: Vector2) -> Array:
	var all := PackedFloat32Array()
	var radius := float(_rules.grass_radius_m)
	var reach := ceili(radius / GRASS_CELL_M)
	var home := Vector2i((eye / GRASS_CELL_M).floor())
	var budget := 60
	for ring in range(0, reach + 1):
		for dz in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dz)) != ring:
					continue
				var cell := home + Vector2i(dx, dz)
				var to := (Vector2(cell) + Vector2(0.5, 0.5)) * GRASS_CELL_M - eye
				if to.length() > radius + GRASS_CELL_M * 0.7 or (ring > 1 and to.normalized().dot(forward) < 0.1):
					continue
				if not _grass_cells.has(cell):
					if budget == 0:
						return [all, true]
					budget -= 1
					_grass_cells[cell] = _grow(cell)
				all.append_array(_grass_cells[cell])
	if _grass_cells.size() > 900:
		for cell: Vector2i in _grass_cells.keys():
			if maxi(absi(cell.x - home.x), absi(cell.y - home.y)) > reach + 4:
				_grass_cells.erase(cell)
	return [all, false]


## Plants one square of grass exactly on the ground triangles.
func _grow(cell: Vector2i) -> PackedFloat32Array:
	var floats := PackedFloat32Array()
	var sampler := streamer.sampler
	var origin := Vector2(cell) * GRASS_CELL_M
	var step := sampler.cell_m
	var side := int(GRASS_CELL_M / step) + 1
	var heights := PackedFloat32Array()
	var thickness := PackedFloat32Array()
	var offs := PackedVector2Array()
	for z in side:
		for x in side:
			heights.append(sampler.raw_height(origin.x + x * step, origin.y + z * step))
			offs.append(sampler.wobble(origin.x + x * step, origin.y + z * step))
			thickness.append(sampler.growing_at(origin.x + x * step, origin.y + z * step).g)
	var here := sampler.clearings.around(origin.x + 1.0, origin.y + 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cell)
	for i in int(GRASS_CELL_M * GRASS_CELL_M * float(_rules.grass_per_m2)):
		var x := rng.randf() * GRASS_CELL_M * 0.9999
		var z := rng.randf() * GRASS_CELL_M * 0.9999
		var chance := rng.randf()
		var turn := rng.randf() * TAU
		var size := rng.randf_range(0.72, 1.25)
		var gx := int(x / step)
		var gz := int(z / step)
		var fx := x / step - gx
		var fz := z / step - gz
		var at := gz * side + gx
		var thick := lerpf(lerpf(thickness[at], thickness[at + 1], fx), lerpf(thickness[at + side], thickness[at + side + 1], fx), fz)
		if chance >= thick:
			continue
		if not here.is_empty():
			# Grass grows right up to the worn ground, trees keep further away.
			thick *= 1.0 - smoothstep(sampler.clearings.EDGE_M - 1.4, sampler.clearings.EDGE_M + 0.4, sampler.clearings.wear(here, origin.x + x, origin.y + z))
			if chance >= thick:
				continue
		var b := heights[at + 1]
		var c := heights[at + side]
		var dx: float
		var dz: float
		var y: float
		if fx + fz <= 1.0:
			dx = b - heights[at]
			dz = c - heights[at]
			y = heights[at] + dx * fx + dz * fz
		else:
			dx = heights[at + side + 1] - c
			dz = heights[at + side + 1] - b
			y = heights[at + side + 1] - dx * (1.0 - fx) - dz * (1.0 - fz)
		# Tufts lean with the slope, which also shades them like the ground they stand on.
		var up := Vector3(-dx, step, -dz).normalized()
		var right := Vector3(cos(turn), 0.0, sin(turn))
		right = (right - up * right.dot(up)).normalized() * size
		var front := right.cross(up)
		up *= size * (0.55 + 0.45 * thick)
		floats.append_array([right.x, up.x, front.x, origin.x + x, right.y, up.y, front.y, y, right.z, up.z, front.z, origin.y + z, 1.0, 1.0, 1.0, 1.0, rng.randf(), rng.randf_range(0.82, 1.18), offs[at].x, offs[at].y])
	return floats


# --- Meshes and materials -----------------------------------------------------

func _batch(mesh: Mesh, material: Material, custom: bool, shadow := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = custom
	batch.mesh = mesh
	# Always visible: the worker has already dropped what the camera cannot see.
	batch.custom_aabb = AABB(Vector3.ONE * -40000.0, Vector3.ONE * 80000.0)
	batch.instance_count = 16
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = material
	node.cast_shadow = shadow
	add_child(node)
	return batch


func _material(shader: Shader, parameters: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	for key: String in parameters:
		material.set_shader_parameter(key, parameters[key])
	material.set_shader_parameter("ground_color", streamer.ground_texture())
	material.set_shader_parameter("world_size", streamer.world_size_km * 1000.0)
	return material


## A tuft of bent blades, three triangles each. UV.y runs from root to tip.
static func _make_tuft(blades: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in blades:
		var angle := rng.randf() * TAU
		var root := Vector2.from_angle(TAU * i / blades + rng.randf()) * sqrt(rng.randf()) * 0.52
		var height := rng.randf_range(0.34, 0.74)
		var across := Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(0.034, 0.058)
		var lean := Vector3(-sin(angle), 0.0, cos(angle)) * rng.randf_range(0.06, 0.26)
		var base := Vector3(root.x, -0.04, root.y)
		var first := vertices.size()
		vertices.append_array([base - across, base + across, base + lean * 0.35 + Vector3.UP * height * 0.55 - across * 0.75,
				base + lean * 0.35 + Vector3.UP * height * 0.55 + across * 0.75, base + lean + Vector3.UP * height])
		for level: float in [0.0, 0.0, 0.55, 0.55, 1.0]:
			uvs.append(Vector2(0.5, level))
			normals.append(Vector3.UP)
		indices.append_array([first, first + 1, first + 2, first + 1, first + 3, first + 2, first + 2, first + 3, first + 4])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

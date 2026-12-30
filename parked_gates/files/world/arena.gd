extends Node3D
## The space behind a gate, made for nothing but fighting: a floor of burning cracks in a ring of rock and
## ribs, under a black sun. It floats high above the place where its gate stands, so the island around that
## place stays loaded and the way back is short. Everything up there is in an arena, everything below is not.

const Gate := preload("res://world/gate.gd")
const NOISE := preload("res://world/art/noise.png")
const CRACKS := preload("res://world/art/cracks.png")
## The floor. The island ends far below it.
const FLOOR_Y := 3000.0
const RADIUS_M := 25.0
## Where somebody comes in, and where the enemy waits, seen from the middle.
const WAY_IN := Vector3(0.0, 0.0, 17.0)
const LAIR := Vector3(0.0, 0.0, -9.0)
const TO_SUN := Vector3(0.0, 0.40, -0.92)
const RIM_M := 36.0

## Middles of the arenas that are in use: on this phone, or by a visitor whose fight this phone runs.
static var middles: Dictionary = {}

var gate := Gate.new()


static func holds(at: Vector3) -> bool:
	return at.y > FLOOR_Y * 0.5


static func above(at: Vector3) -> Vector3:
	return Vector3(at.x, FLOOR_Y, at.z)


static func can_stand_at(at: Vector3) -> bool:
	return middles.keys().any(func(middle: Vector3) -> bool: return Vector2(at.x - middle.x, at.z - middle.z).length() < RADIUS_M)


## Back over the floor, for somebody who would leave it.
static func slide(at: Vector3) -> Vector3:
	for middle: Vector3 in middles:
		var off := Vector2(at.x - middle.x, at.z - middle.z)
		if off.length() < RADIUS_M + 6.0:
			off = off.limit_length(RADIUS_M - 0.1)
			return Vector3(middle.x + off.x, at.y, middle.z + off.y)
	return at


## `cover_color` is what lies on the ground of its region, such as snow, and `cover` how much of it.
func build(fire: Color, cover_color: Color, cover: float) -> void:
	var stone := Gate.stone(fire, cover_color, cover)
	var meshes := Gate.shapes()
	var ground := MeshInstance3D.new()
	ground.mesh = _floor()
	ground.material_override = Gate.shader_material(preload("res://world/arena_floor.gdshader"), {"noise": NOISE, "cracks": CRACKS, "rock": preload("res://world/art/rock.png"),
			"fire": fire, "cover_color": cover_color, "cover": cover * 0.8})
	add_child(ground)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var near: Array = []
	var far: Array = []
	var ribs: Array = []
	var heaps: Array = []
	for i in 40:
		var angle := TAU * i / 40.0 + rng.randf_range(-0.05, 0.05)
		if absf(angle_difference(angle, PI * 0.5)) > 0.28: # The gate stands there.
			near.append(_on_ring(angle, rng.randf_range(28.0, 32.0), rng.randf_range(0.65, 1.35), rng.randf() * 360.0))
	for i in 26:
		far.append(_on_ring(TAU * i / 26.0 + rng.randf_range(-0.08, 0.08), rng.randf_range(42.0, 62.0), rng.randf_range(2.2, 4.4), rng.randf() * 360.0))
	for i in 14:
		var angle := TAU * (i + 0.5) / 14.0
		if absf(angle_difference(angle, PI * 0.5)) > 0.3:
			ribs.append(_on_ring(angle, RADIUS_M + 1.9, rng.randf_range(1.35, 1.75), -rad_to_deg(angle) + rng.randf_range(-9.0, 9.0)))
	for i in 7:
		var angle := TAU * (i + 0.5) / 7.0 + 0.22 - PI * 0.5
		heaps.append(_on_ring(angle, RADIUS_M + 1.5, rng.randf_range(0.95, 1.3), 90.0 - rad_to_deg(angle)))
	add_child(Gate.several(meshes.spire, stone, near))
	var peaks := Gate.several(meshes.spire, stone, far)
	peaks.position.y = -7.0
	add_child(peaks)
	add_child(Gate.several(meshes.claw, stone, ribs))
	add_child(Gate.several(meshes.heap, stone, heaps))
	add_child(Gate.flames(heaps.map(func(place: Array) -> Array: return [Vector3(place[0], 0.75, place[1]), 1.9 * place[2], 3.0 * place[2]]), fire))
	gate.build("", fire, 0.95, true, cover_color, true)
	gate.position = Vector3(0.0, 0.0, RADIUS_M + 2.6)
	gate.rotation.y = PI
	add_child(gate)
	for side: float in [-1.0, 1.0]:
		var light := OmniLight3D.new()
		light.light_color = fire.lerp(Color.WHITE, 0.15)
		light.light_energy = 2.4
		light.omni_range = 30.0
		light.omni_attenuation = 0.9
		light.position = Vector3(side * 15.0, 5.0, -10.0)
		add_child(light)
	var sky := MeshInstance3D.new()
	var dome := SphereMesh.new()
	dome.radius = 260.0
	dome.height = 520.0
	dome.radial_segments = 32
	dome.rings = 16
	sky.mesh = dome
	sky.material_override = Gate.shader_material(preload("res://world/arena_sky.gdshader"), {"noise": NOISE, "fire": fire, "to_sun": TO_SUN})
	sky.material_override.render_priority = -100
	sky.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sky)


static func _on_ring(angle: float, far: float, size: float, turn_deg: float) -> Array:
	return [cos(angle) * far, sin(angle) * far, size, turn_deg]


## Flat where people fight, broken and rising around it.
static func _floor() -> ArrayMesh:
	const STEPS := 72
	var rings: Array[float] = [0.0, 6.0, 12.0, 18.0, 23.0, 26.0, 28.0, 30.0, 33.0, RIM_M, 44.0]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var heights: Array[PackedFloat32Array] = []
	for i in rings.size():
		var row := PackedFloat32Array()
		for k in STEPS + 1:
			row.append(0.0 if rings[i] < 27.0 else rng.randf_range(0.0, 0.10) * (rings[i] - 26.0) if rings[i] < RIM_M else (-1.5 if rings[i] == RIM_M else -14.0))
		row[STEPS] = row[0]
		heights.append(row)
	for i in rings.size():
		for k in STEPS + 1:
			var angle := TAU * k / STEPS
			vertices.append(Vector3(cos(angle) * rings[i], heights[i][k], sin(angle) * rings[i]))
			uvs.append(Vector2(rings[i], 0.0))
			var out := heights[mini(i + 1, rings.size() - 1)][k] - heights[maxi(i - 1, 0)][k]
			var width := maxf(1.0, rings[mini(i + 1, rings.size() - 1)] - rings[maxi(i - 1, 0)])
			normals.append(Vector3(-cos(angle) * out / width, 1.0, -sin(angle) * out / width).normalized())
	var indices := PackedInt32Array()
	for i in rings.size() - 1:
		for k in STEPS:
			var a := i * (STEPS + 1) + k
			var b := a + STEPS + 1
			indices.append_array([a, b, a + 1, a + 1, b, b + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

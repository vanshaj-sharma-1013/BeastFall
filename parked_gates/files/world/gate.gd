extends Node3D
## One gate as it stands in the world: a beast of bone that crouches over a door of fire. It looks along +z.
## Its shape comes from tools/art/gate. Locked, chains hang in front of it and the fire is low.

## The chains are gone and the fire burns.
signal opened

const GameData := preload("res://systems/game_data.gd")
const MODELS := preload("res://world/art/gate.glb")
const NOISE := preload("res://world/art/noise.png")
const TITLE_FONT := preload("res://ui/art/Seshat.otf")
const FLAME := preload("res://world/flame.gdshader")
## How strongly a locked gate burns.
const ASLEEP := 0.28
## Fire, light and sparks only play for somebody this close.
const LIVELY_M := 75.0
## Where the iron seal hangs, in the middle of the way.
const SEAL := Vector3(0.0, 2.35, 1.2)
## The claws along the way in: place beside the way, how far in front, size, turn in degrees.
const CLAWS: Array = [[3.0, 4.6, 1.0, 0.0], [3.3, 6.9, 0.86, 6.0], [3.6, 9.0, 0.70, -8.0]]
const SPIRES: Array = [[-5.6, -2.6, 1.0, 20.0], [5.9, -2.2, 0.92, 200.0], [-6.9, 0.4, 0.62, 80.0], [6.8, 1.0, 0.68, 140.0], [-3.6, -4.2, 0.8, 300.0], [3.2, -4.4, 0.9, 40.0], [0.2, -4.0, 1.05, 170.0], [-7.4, 3.2, 0.42, 10.0], [7.2, 3.8, 0.45, 250.0]]
const HEAPS: Array = [[-4.9, 3.3, 0.95, 24.0], [4.9, 3.2, 1.0, -20.0]]
## What nobody can walk through: the outline of the left half, and the doorway. x and z, seen from the gate.
const PILLAR: Array[Vector2] = [Vector2(-5.0, -1.9), Vector2(-4.7, 1.1), Vector2(-3.9, 2.2), Vector2(-2.2, 2.4), Vector2(-1.8, 0.7), Vector2(-1.8, -1.6)]
const DOORWAY: Array[Vector2] = [Vector2(-1.9, -1.5), Vector2(-1.9, -0.1), Vector2(1.9, -0.1), Vector2(1.9, -1.5)]
const CLAW_M := 0.62
const SPIRE_M := 1.1
const HEAP_M := 0.95
## Breaking the chains: they glow and shake for so long, and then the pieces fly for so long.
const STRAIN_S := 1.3
const BURST_S := 1.6

static var _shared: Dictionary = {} # Meshes, kept while the game runs.

var fire := Color("#ff5a1e")
## 0 out, 1 burning.
var power := 1.0:
	set(value):
		power = value
		for material: ShaderMaterial in _fires:
			material.set_shader_parameter("power", value)

var _fires: Array[ShaderMaterial] = []
var _portal: ShaderMaterial
var _light := OmniLight3D.new()
var _sparks := CPUParticles3D.new()
var _lively := Node3D.new()
var _chains: Node3D
var _iron: ShaderMaterial
var _links: MultiMesh
var _pieces: Array[Dictionary] = [] # {"at", "speed", "spin"} for each link
var _seal: MeshInstance3D
var _opening := -1.0 # Seconds since the chains began to break.
var _name := Label3D.new()
var _time := randf() * 10.0
var _awake := 0.0


## The meshes of the gate and of everything that belongs to it, by name.
static func shapes() -> Dictionary:
	if _shared.is_empty():
		var scene: Node = MODELS.instantiate()
		for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			_shared[String(part.name)] = part.mesh
		scene.free()
	return _shared


static func stone(fire_: Color, cover_color: Color, cover := 0.75) -> ShaderMaterial:
	return shader_material(preload("res://world/gate.gdshader"), {"colors": preload("res://world/art/gate_color.png"), "facings": preload("res://world/art/gate_facing.png"),
			"glows": preload("res://world/art/gate_glow.png"), "rock": preload("res://world/art/rock.png"), "fire": fire_, "cover_color": cover_color, "cover": cover})


## Everything solid about a gate, for Obstacles. `turned` is which way it looks, in radians.
static func solids(at: Vector3, turned: float, size: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var place := func(spot: Vector2) -> Vector2:
		var away := Vector3(spot.x, 0.0, spot.y).rotated(Vector3.UP, turned) * size
		return Vector2(at.x + away.x, at.z + away.z)
	for shape: Array[Vector2] in [PILLAR, _mirrored(PILLAR), DOORWAY]:
		var hull := PackedVector2Array(shape.map(place))
		hull.append(hull[0])
		var middle := Vector2.ZERO
		for i in shape.size():
			middle += hull[i] / shape.size()
		var reach := 0.0
		for corner in hull:
			reach = maxf(reach, corner.distance_to(middle))
		found.append({"at": middle, "reach": reach, "hull": hull})
	for group: Array in [[CLAWS, CLAW_M], [_mirrored_places(CLAWS), CLAW_M], [SPIRES, SPIRE_M], [HEAPS, HEAP_M]]:
		for spot: Array in group[0]:
			found.append({"at": place.call(Vector2(spot[0], spot[1])), "reach": group[1] * spot[2] * size, "hull": PackedVector2Array()})
	return found


static func _mirrored(shape: Array[Vector2]) -> Array[Vector2]:
	var other: Array[Vector2] = []
	for corner in shape:
		other.append(Vector2(-corner.x, corner.y))
	return other


static func _mirrored_places(places: Array) -> Array:
	return places.map(func(spot: Array) -> Array: return [-spot[0], spot[1], spot[2], 0.0])


## The glow in the sky that shows from far away where a gate stands.
static func beacon(fire_: Color, power_: float) -> MeshInstance3D:
	var glow := MeshInstance3D.new()
	glow.mesh = _card(Vector2(1, 1))
	glow.scale = Vector3(26, 90, 1)
	glow.extra_cull_margin = 60.0
	glow.material_override = shader_material(preload("res://world/beacon.gdshader"), {"fire": fire_, "power": power_})
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return glow


static func shader_material(shader: Shader, parameters: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	for key: String in parameters:
		material.set_shader_parameter(key, parameters[key])
	return material


## Several of the same thing in one go. `places`: [x, z, size, turn in degrees].
static func several(mesh: Mesh, material: Material, places: Array, mirrored := false) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = places.size() * (2 if mirrored else 1)
	for i in places.size():
		var place: Array = places[i]
		var turn := Basis(Vector3.UP, deg_to_rad(place[3])).scaled(Vector3.ONE * place[2])
		batch.set_instance_transform(i, Transform3D(turn, Vector3(place[0], 0.0, place[1])))
		if mirrored:
			turn = Basis(Vector3.UP, PI - deg_to_rad(place[3])).scaled(Vector3.ONE * place[2])
			batch.set_instance_transform(places.size() + i, Transform3D(turn, Vector3(-place[0], 0.0, place[1])))
	var shown := MultiMeshInstance3D.new()
	shown.multimesh = batch
	shown.material_override = material
	return shown


## Flames on cards: [[foot, width, height]].
static func flames(spots: Array, fire_: Color) -> MultiMeshInstance3D:
	var cards := MultiMesh.new()
	cards.transform_format = MultiMesh.TRANSFORM_3D
	cards.mesh = _card(Vector2(1, 1))
	cards.instance_count = spots.size()
	for i in spots.size():
		cards.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(spots[i][1], spots[i][2], 1.0)), spots[i][0]))
	var burning := MultiMeshInstance3D.new()
	burning.multimesh = cards
	burning.material_override = shader_material(FLAME, {"noise": NOISE, "fire": fire_})
	burning.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return burning


## `cover_color` is the colour of the ground there, `title` what stands above it. `is_bare` leaves out
## everything around it.
func build(title: String, fire_: Color, size: float, is_locked: bool, cover_color: Color, is_bare := false) -> void:
	fire = fire_
	scale = Vector3.ONE * size
	var meshes := shapes()
	var stone_ := stone(fire, cover_color)
	_fires.append(stone_)
	var body := MeshInstance3D.new()
	body.mesh = meshes.gate
	body.material_override = stone_
	add_child(body)
	if not is_bare:
		for group: Array in [[meshes.claw, CLAWS, true], [meshes.spire, SPIRES, false], [meshes.heap, HEAPS, false]]:
			add_child(several(group[0], stone_, group[1], group[2]))
		_add_surroundings()

	var door := MeshInstance3D.new()
	var card := QuadMesh.new()
	card.size = Vector2(4.8, 6.0) # Wider than the doorway, so its edges are inside the rock.
	door.mesh = card
	door.position = Vector3(0.0, 2.98, -0.35)
	_portal = shader_material(preload("res://world/portal.gdshader"), {"noise": NOISE, "fire": fire})
	door.material_override = _portal
	_fires.append(_portal)
	add_child(door)

	_name.text = title
	_name.font = TITLE_FONT
	_name.font_size = 96
	_name.pixel_size = 0.0150
	_name.outline_size = 22
	_name.modulate = fire.lerp(Color.WHITE, 0.45)
	_name.outline_modulate = Color(0.06, 0.0, 0.0, 0.9)
	_name.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_name.position = Vector3(0.0, 9.75, 1.4)
	_name.visibility_range_end = 170.0
	add_child(_name)

	add_child(_lively)
	# In the eyes, and on the heaps of skulls.
	var spots: Array = [[Vector3(0.98, 6.32, 1.75), 1.0, 1.7], [Vector3(-0.98, 6.32, 1.75), 1.0, 1.7]]
	if not is_bare:
		spots.append_array([[Vector3(-4.9, 0.9, 3.3), 1.7, 2.5], [Vector3(4.9, 0.9, 3.2), 1.7, 2.5], [Vector3(-4.75, 0.55, 3.6), 1.1, 1.5], [Vector3(4.75, 0.55, 3.5), 1.1, 1.5]])
	var burning := flames(spots, fire)
	_fires.append(burning.material_override)
	_lively.add_child(burning)
	_light.light_color = fire.lerp(Color.WHITE, 0.12)
	_light.omni_range = 17.0
	_light.omni_attenuation = 1.1
	_light.position = Vector3(0.0, 2.6, 2.6)
	_lively.add_child(_light)
	_add_sparks()
	if is_locked:
		_iron = stone(fire, cover_color)
		_chains = _make_chains(_iron)
		add_child(_chains)
	power = ASLEEP if is_locked else 1.0


## The chains glow, shake and burst, and whatever is behind them wakes up.
func open_up() -> void:
	if _chains != null and _opening < 0.0:
		_opening = 0.0


func is_locked() -> bool:
	return _chains != null and _opening < 0.0


## The burnt ground around it.
func _add_surroundings() -> void:
	var burnt := MeshInstance3D.new()
	var disc := PlaneMesh.new()
	disc.size = Vector2(27, 27)
	burnt.mesh = disc
	burnt.position = Vector3(0.0, 0.05, 2.5)
	burnt.material_override = shader_material(preload("res://world/scorch.gdshader"), {"noise": NOISE, "cracks": preload("res://world/art/cracks.png"), "fire": fire})
	_fires.append(burnt.material_override)
	add_child(burnt)


func _add_sparks() -> void:
	_sparks.amount = 30
	_sparks.lifetime = 4.0
	_sparks.preprocess = 4.0
	_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_sparks.emission_box_extents = Vector3(4.5, 0.2, 3.0)
	_sparks.position = Vector3(0.0, 0.3, 2.2)
	_sparks.direction = Vector3.UP
	_sparks.spread = 25.0
	_sparks.gravity = Vector3(0.0, 0.35, 0.0)
	_sparks.initial_velocity_min = 0.7
	_sparks.initial_velocity_max = 2.0
	_sparks.scale_amount_min = 0.5
	_sparks.scale_amount_max = 1.3
	_sparks.color_ramp = Gradient.new()
	_sparks.color_ramp.set_color(0, fire.lerp(Color.WHITE, 0.5))
	_sparks.color_ramp.set_color(1, Color(fire, 0.0))
	var spark := QuadMesh.new()
	spark.size = Vector2(0.055, 0.055)
	var bright := StandardMaterial3D.new()
	bright.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bright.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bright.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bright.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	bright.vertex_color_use_as_albedo = true
	spark.material = bright
	_sparks.mesh = spark
	_lively.add_child(_sparks)


static func _card(size: Vector2) -> QuadMesh:
	var card := QuadMesh.new()
	card.size = size
	card.center_offset = Vector3(0.0, size.y * 0.5, 0.0)
	return card


## Chains from the pillars to an iron seal in the middle of the way.
func _make_chains(material: Material) -> Node3D:
	const STEP_M := 0.46
	var chains := Node3D.new()
	_seal = MeshInstance3D.new()
	_seal.mesh = shapes().lock
	_seal.material_override = material
	_seal.position = SEAL
	chains.add_child(_seal)
	var places: Array[Transform3D] = []
	for anchor: Vector3 in [Vector3(2.35, 4.7, 0.72), Vector3(-2.35, 4.5, 0.72), Vector3(2.45, 0.75, 0.85), Vector3(-2.45, 0.9, 0.85), Vector3(2.5, 2.6, 0.80), Vector3(-2.5, 2.75, 0.80)]:
		var from := SEAL + (anchor - SEAL).normalized() * 0.55
		var many := ceili(from.distance_to(anchor) / STEP_M) + 1
		for i in many:
			var t := float(i) / (many - 1)
			var at := from.lerp(anchor, t) + Vector3.DOWN * sin(t * PI) * 0.22
			var next := from.lerp(anchor, t + 0.1) + Vector3.DOWN * sin((t + 0.1) * PI) * 0.22
			var along := (next - at).normalized()
			var across := along.cross(Vector3.BACK).normalized()
			var turn := Basis(across, along, across.cross(along)).rotated(along, PI * 0.5 * (i % 2) + 0.35)
			places.append(Transform3D(turn, at))
	_links = MultiMesh.new()
	_links.transform_format = MultiMesh.TRANSFORM_3D
	_links.mesh = shapes().link
	_links.instance_count = places.size()
	_pieces.clear()
	for i in places.size():
		_links.set_instance_transform(i, places[i])
		var away := (places[i].origin - SEAL + Vector3(0.0, 0.6, 0.4)).normalized()
		_pieces.append({"at": places[i], "speed": away * randf_range(2.0, 6.5) + Vector3(randf_range(-1.0, 1.0), randf_range(1.0, 4.0), randf_range(1.5, 5.0)),
				"spin": Vector3(randf_range(-9.0, 9.0), randf_range(-9.0, 9.0), randf_range(-9.0, 9.0))})
	var shown := MultiMeshInstance3D.new()
	shown.multimesh = _links
	shown.extra_cull_margin = 6.0
	shown.material_override = material
	chains.add_child(shown)
	return chains


## The chains strain and glow, burst at once, and lie around for a moment before they are gone.
func _break_chains(delta: float) -> void:
	var before := _opening
	_opening += delta
	var strain := clampf(_opening / STRAIN_S, 0.0, 1.0)
	_iron.set_shader_parameter("forged", strain * strain * 1.6 if _opening < STRAIN_S else maxf(0.0, 1.6 - (_opening - STRAIN_S) * 1.4))
	if _opening < STRAIN_S:
		_chains.position = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * 0.05 * strain
		power = lerpf(ASLEEP, 0.7, strain * strain)
		return
	if before < STRAIN_S:
		_chains.position = Vector3.ZERO
		_burst_sparks()
		opened.emit()
	var t := _opening - STRAIN_S
	power = 1.0 + 0.9 * exp(-t * 3.0)
	for i in _pieces.size():
		var piece := _pieces[i]
		var at: Vector3 = piece.at.origin + piece.speed * t + Vector3.DOWN * 5.5 * t * t
		if at.y < 0.08: # Lies on the ground.
			piece.speed *= Vector3(0.9, 1.0, 0.9)
			at.y = 0.08
		_links.set_instance_transform(i, Transform3D(piece.at.basis * Basis.from_euler(piece.spin * minf(t, 0.9)), at))
	_seal.position = SEAL + Vector3(0.0, 2.2 * t - 5.5 * t * t, 3.2 * t)
	_seal.position.y = maxf(_seal.position.y, 0.35)
	_seal.rotation.x = minf(t * 5.0, PI * 0.5)
	if t > BURST_S:
		_chains.queue_free()
		_chains = null
		power = 1.0


func _burst_sparks() -> void:
	var burst := _sparks.duplicate() as CPUParticles3D
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.amount = 70
	burst.lifetime = 1.6
	burst.preprocess = 0.0
	burst.emission_box_extents = Vector3(1.4, 1.6, 0.2)
	burst.position = SEAL
	burst.direction = Vector3(0.0, 0.5, 1.0)
	burst.spread = 70.0
	burst.gravity = Vector3(0.0, -5.0, 0.0)
	burst.initial_velocity_min = 3.0
	burst.initial_velocity_max = 10.0
	burst.scale_amount_min = 1.0
	burst.scale_amount_max = 2.6
	burst.emitting = true
	burst.finished.connect(burst.queue_free)
	add_child(burst)


func _process(delta: float) -> void:
	_time += delta
	if _opening >= 0.0 and _chains != null:
		_break_chains(delta)
	var camera := get_viewport().get_camera_3d()
	var away := camera.global_position.distance_to(global_position) if camera != null else INF
	_lively.visible = away < LIVELY_M
	_sparks.emitting = _lively.visible
	if not _lively.visible:
		return
	_light.light_energy = (2.6 + 0.5 * sin(_time * 7.3) + 0.35 * sin(_time * 13.7)) * power
	# Whatever is inside notices whoever comes near.
	_awake = move_toward(_awake, clampf((34.0 - away) / 12.0, 0.0, 1.0) * (0.55 if _chains != null else 1.0), delta * 1.4)
	_portal.set_shader_parameter("awake", _awake)

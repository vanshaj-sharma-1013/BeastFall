extends RefCounted
## Decides what grows where. Density comes from the painted plant map, and the choice of plants from
## each region's "plants" lists in data/world_rules.json. A chunk always grows the same plants.

const GameData := preload("res://systems/game_data.gd")
const PROPS := preload("res://world/art/props.scn")

## Chunks are split into this many cells a side. The camera shows or hides whole cells.
const CELLS := 4
## How densely things grow is looked up on a grid this wide, and between its points in between.
const LOOKUP_M := 10.0
## Floats per instance: a 3x4 transform, a colour (always white) and four custom values.
## The Compatibility renderer feeds shaders junk vertex colours unless instances carry a colour.
const STRIDE := 20
const CHANNELS := {"trees": 0, "rocks": 2, "bushes": 3}

static var _cards: Dictionary = {}
static var _outlines: Dictionary = {}


## Distant-tree cards: mesh name -> [cell in the sheet, card size in metres].
static func cards() -> Dictionary:
	if _cards.is_empty():
		var state := PROPS.get_state()
		for i in state.get_node_property_count(0):
			if state.get_node_property_name(0, i) == &"metadata/billboards":
				_cards = state.get_node_property_value(0, i)
	return _cards


## Points on the surface of each stone, from which the outline of a turned and tilted one is made:
## mesh name -> points. The part that is sunk into the ground is left out.
static func outlines() -> Dictionary:
	if _outlines.is_empty():
		var props := PROPS.instantiate()
		for child in props.get_children():
			var parts := String(child.name).rsplit("_", true, 1)
			if parts[1] != "near" or not parts[0].begins_with("rock"):
				continue
			var points := PackedVector3Array()
			for surface: int in child.mesh.get_surface_count():
				for point: Vector3 in child.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
					if point.y > 0.2:
						points.append(point)
			_outlines[parts[0]] = points
		props.free()
	return _outlines


## Returns CELLS x CELLS cells: {"mid": Vector2, "meshes": {name: floats}, "cards": floats,
## "solids": [see world/obstacles.gd]}. Chunks further away only get their tree cards.
static func scatter(sampler: RefCounted, coord: Vector2i, chunk_size: float, everything: bool) -> Array:
	var origin := Vector2(coord) * chunk_size
	var cell_size := chunk_size / CELLS
	var cells: Array = []
	for i in CELLS * CELLS:
		@warning_ignore("integer_division")
		cells.append({"mid": origin + Vector2(i % CELLS + 0.5, i / CELLS + 0.5) * cell_size, "meshes": {}, "cards": [], "solids": []})
	var world := GameData.world()
	var sheet := cards()
	var side := int(chunk_size / LOOKUP_M) + 1
	var growing: Array[Color] = []
	for gz in side:
		for gx in side:
			growing.append(sampler.growing_at(origin.x + gx * LOOKUP_M, origin.y + gz * LOOKUP_M))
	var open: Dictionary = sampler.clearings.around(origin.x + 1.0, origin.y + 1.0)
	for layer: String in CHANNELS:
		var rules: Dictionary = world.plant_layers[layer]
		if not everything and not rules.seen_from_afar:
			continue
		var channel: int = CHANNELS[layer]
		var density := PackedFloat32Array()
		for color in growing:
			density.append(color[channel])
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([coord, layer])
		var count := int(chunk_size / float(rules.spacing_m))
		var step := chunk_size / count
		for gz in count:
			for gx in count:
				# Always roll the same dice, so near and distant versions of a chunk agree.
				var x := origin.x + (gx + rng.randf()) * step
				var z := origin.y + (gz + rng.randf()) * step
				var chance := rng.randf()
				var pick := rng.randf()
				var size_roll := rng.randf()
				var shade := rng.randf()
				var turn := rng.randf() * TAU
				var u := (x - origin.x) / LOOKUP_M
				var v := (z - origin.y) / LOOKUP_M
				var at := int(v) * side + int(u)
				var thick := lerpf(lerpf(density[at], density[at + 1], u - int(u)), lerpf(density[at + side], density[at + side + 1], u - int(u)), v - int(v))
				if chance >= thick:
					continue
				if not open.is_empty() and chance >= thick * sampler.clearings.growth(open, x, z):
					continue
				var plant := _choose(world.regions[sampler.biome_at(x, z)].plants.get(layer, []), pick)
				if plant.is_empty():
					continue
				var size := lerpf(plant.scale[0], plant.scale[1], pow(size_roll, float(rules.size_bias)))
				var cell: Dictionary = cells[int((z - origin.y) / cell_size) * CELLS + int((x - origin.x) / cell_size)]
				var y: float = sampler.ground_height(x, z) - float(plant.get("sink_m", 0.05)) * size
				_place(cell, plant, Vector3(x, y, z), size, shade, turn, sheet, everything)
	for cell: Dictionary in cells:
		for mesh: String in cell.meshes:
			cell.meshes[mesh] = PackedFloat32Array(cell.meshes[mesh])
		cell.cards = PackedFloat32Array(cell.cards)
	return cells


static func _choose(plants: Array, pick: float) -> Dictionary:
	var total := 0.0
	for plant: Dictionary in plants:
		total += float(plant.weight)
	var left := pick * total
	for plant: Dictionary in plants:
		left -= float(plant.weight)
		if left < 0.0:
			return plant
	return {}


static func _place(cell: Dictionary, plant: Dictionary, at: Vector3, size: float, shade: float, turn: float, sheet: Dictionary, everything: bool) -> void:
	var tint := Color(plant.tint[0] as String).lerp(Color(plant.tint[1] as String), shade) * float(plant.get("brightness", 1.0))
	var snow := float(plant.get("snow", 0.0))
	if sheet.has(plant.mesh):
		var card: Array = sheet[plant.mesh]
		var s: float = size * float(card[1])
		cell.cards.append_array([s, 0.0, 0.0, at.x, 0.0, s, 0.0, at.y, 0.0, 0.0, s, at.z, 1.0, 1.0, 1.0, 1.0, float(card[0]), tint.get_luminance(), snow, 0.0])
	if not everything:
		return
	var tilt := deg_to_rad(float(plant.get("tilt_deg", 3.0)))
	var b := Basis.from_euler(Vector3((shade - 0.5) * tilt, turn, (fposmod(shade * 7.0, 1.0) - 0.5) * tilt)).scaled(Vector3.ONE * size)
	if not cell.meshes.has(plant.mesh):
		cell.meshes[plant.mesh] = []
	cell.meshes[plant.mesh].append_array([b.x.x, b.y.x, b.z.x, at.x, b.x.y, b.y.y, b.z.y, at.y, b.x.z, b.y.z, b.z.z, at.z, 1.0, 1.0, 1.0, 1.0, tint.r, tint.g, tint.b, snow])
	var radius := float(plant.get("solid_radius_m", 0.0)) * size
	if outlines().has(plant.mesh):
		var points := PackedVector2Array()
		for point: Vector3 in outlines()[plant.mesh]:
			var turned := b * point
			points.append(Vector2(at.x + turned.x, at.z + turned.z))
		var hull := Geometry2D.convex_hull(points)
		var reach := 0.0
		for corner in hull:
			reach = maxf(reach, corner.distance_to(Vector2(at.x, at.z)))
		cell.solids.append({"at": Vector2(at.x, at.z), "reach": reach, "hull": hull})
	elif radius > 0.2:
		cell.solids.append({"at": Vector2(at.x, at.z), "reach": radius, "hull": PackedVector2Array()})

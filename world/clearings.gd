extends RefCounted
## Open places on the island: camps, base plots, gates, and the trails between them. Nothing grows there and
## the ground is worn. The map pictures are far too coarse for a trail, so these are kept as real shapes.
## Read-only once made, so worker threads can share it.

const GameData := preload("res://systems/game_data.gd")
## Shapes are sorted into squares of this size. Same as a chunk, so a chunk has one square.
const SQUARE_M := 160.0
## How far around a worn spot its distance is still told apart.
const EDGE_M := 6.0

var _squares: Dictionary = {} # Vector2i -> {"spots": [[middle, clear, worn]], "trails": segment ends}
var _trail_clear: float
var _trail_worn: float


func _init(size_m: float) -> void:
	var world := GameData.world()
	var rules: Dictionary = world.clearings
	_trail_clear = rules.trail.clear_m
	_trail_worn = rules.trail.worn_m
	var to_m := func(uv: Array) -> Vector2: return (Vector2(uv[0], uv[1]) - Vector2(0.5, 0.5)) * size_m
	for region: String in world.regions:
		_add_spot(to_m.call(world.regions[region].center), rules.camp)
	for plot: Dictionary in GameData.kingdom().plots:
		var center: Array = world.regions[plot.region].center
		_add_spot(to_m.call([center[0] + plot.offset[0], center[1] + plot.offset[1]]), rules.plot)
	for gate: Dictionary in GameData.table("gates").gates:
		_add_spot(to_m.call(gate.at), rules.gate)
	for trail: Array in GameData.table("trails").trails:
		for i in trail.size() - 1:
			_add_step(to_m.call(trail[i]), to_m.call(trail[i + 1]))


## What lies in the square around a point. Empty almost everywhere.
func around(x: float, z: float) -> Dictionary:
	return _squares.get(Vector2i(floori(x / SQUARE_M), floori(z / SQUARE_M)), {})


## How worn the ground is: EDGE_M right on the edge of a trail or camp, more inside, 0 from EDGE_M outside.
func wear(square: Dictionary, x: float, z: float) -> float:
	var at := Vector2(x, z)
	var most := 0.0
	for spot: Array in square.spots:
		most = maxf(most, EDGE_M + spot[2] - at.distance_to(spot[0]))
	var steps: PackedVector2Array = square.trails
	for i in range(0, steps.size(), 2):
		most = maxf(most, EDGE_M + _trail_worn - at.distance_to(Geometry2D.get_closest_point_to_segment(at, steps[i], steps[i + 1])))
	return most


## 0 where nothing may grow, 1 away from every open place.
func growth(square: Dictionary, x: float, z: float) -> float:
	var at := Vector2(x, z)
	var least := 1.0
	for spot: Array in square.spots:
		least = minf(least, smoothstep(spot[1] * 0.75, spot[1] * 1.15, at.distance_to(spot[0])))
	var steps: PackedVector2Array = square.trails
	for i in range(0, steps.size(), 2):
		if least <= 0.0:
			break
		least = minf(least, smoothstep(_trail_clear * 0.7, _trail_clear * 1.3, at.distance_to(Geometry2D.get_closest_point_to_segment(at, steps[i], steps[i + 1]))))
	return least


func _add_spot(at: Vector2, rule: Dictionary) -> void:
	var reach := maxf(float(rule.clear_m) * 1.15, float(rule.worn_m) + EDGE_M)
	for square in _touched(at, at, reach):
		square.spots.append([at, float(rule.clear_m), float(rule.worn_m)])


func _add_step(from: Vector2, to: Vector2) -> void:
	for square in _touched(from, to, maxf(_trail_clear * 1.3, _trail_worn + EDGE_M)):
		var steps: PackedVector2Array = square.trails
		steps.append_array([from, to])
		square.trails = steps


func _touched(a: Vector2, b: Vector2, reach: float) -> Array[Dictionary]:
	var first := Vector2i(((a.min(b) - Vector2(reach, reach)) / SQUARE_M).floor())
	var last := Vector2i(((a.max(b) + Vector2(reach, reach)) / SQUARE_M).floor())
	var found: Array[Dictionary] = []
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, z)
			if not _squares.has(key):
				_squares[key] = {"spots": [], "trails": PackedVector2Array()}
			found.append(_squares[key])
	return found

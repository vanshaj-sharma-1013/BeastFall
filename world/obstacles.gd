extends RefCounted
## Trunks and boulders that nobody can walk through. Stones have the outline of their real shape; trunks
## are round. A host's phone also works them out around visitors who are far away (online/shared_hunt.gd).

const GameData := preload("res://systems/game_data.gd")
const PlantScatter := preload("res://world/plant_scatter.gd")
## Room kept between the middle of a body and anything solid.
const BODY_M := 0.4
## Standing this much closer still counts as free, or a body touching a stone would be stuck to it.
const GIVE_M := 0.06

## Square of land -> its solids: {"at": Vector2, "reach": radius around "at", "hull": outline or empty}.
var _squares: Dictionary = {}
var _square_m := float(GameData.world().streaming.chunk_size_m) / PlantScatter.CELLS
## The furthest any solid reaches from its middle, so neighbouring squares are looked at too.
var _longest := 0.0


## Cells as made by PlantScatter.scatter(). An empty list forgets the chunk.
func set_chunk(chunk: Vector2i, cells: Array) -> void:
	for i in PlantScatter.CELLS * PlantScatter.CELLS:
		@warning_ignore("integer_division")
		var square := chunk * PlantScatter.CELLS + Vector2i(i % PlantScatter.CELLS, i / PlantScatter.CELLS)
		if cells.is_empty() or cells[i].solids.is_empty():
			_squares.erase(square)
			continue
		_squares[square] = cells[i].solids
		for solid: Dictionary in cells[i].solids:
			_longest = maxf(_longest, solid.reach)


func is_blocked(pos: Vector3, room := BODY_M) -> bool:
	var at := Vector2(pos.x, pos.z)
	for solid in _around(at, room):
		if _way_out(solid, at, room - GIVE_M) != Vector2.ZERO:
			return true
	return false


## Everything solid no further than `reach` away.
func within(pos: Vector3, reach: float) -> Array[Dictionary]:
	return _around(Vector2(pos.x, pos.z), reach)


## The nearest place where a body fits. Moving somewhere and then calling this slides along things.
func slide(pos: Vector3, room := BODY_M) -> Vector3:
	var at := Vector2(pos.x, pos.z)
	for attempt in 3: # Getting out of one can lead into the next.
		var moved := false
		for solid in _around(at, room):
			var out := _way_out(solid, at, room)
			if out != Vector2.ZERO:
				at += out
				moved = true
		if not moved:
			break
	return Vector3(at.x, pos.y, at.y)


func _around(at: Vector2, room: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var far := Vector2.ONE * (_longest + room)
	var first := Vector2i(((at - far) / _square_m).floor())
	var last := Vector2i(((at + far) / _square_m).floor())
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for solid: Dictionary in _squares.get(Vector2i(x, z), []):
				var reach: float = solid.reach + room
				if at.distance_squared_to(solid.at) < reach * reach:
					found.append(solid)
	return found


## The shortest step that leaves `room` between a point and a solid. Zero when there is enough.
static func _way_out(solid: Dictionary, at: Vector2, room: float) -> Vector2:
	var hull: PackedVector2Array = solid.hull
	if hull.is_empty():
		var off: Vector2 = at - solid.at
		var short: float = solid.reach + room - off.length()
		return Vector2.ZERO if short <= 0.0 else (off.normalized() if off.length() > 0.001 else Vector2.RIGHT) * short
	var nearest := Vector2.INF
	var inside := Geometry2D.is_point_in_polygon(at, hull)
	for i in hull.size() - 1:
		var on_edge := Geometry2D.get_closest_point_to_segment(at, hull[i], hull[i + 1])
		if at.distance_squared_to(on_edge) < at.distance_squared_to(nearest):
			nearest = on_edge
	var gap := at.distance_to(nearest)
	if not inside and gap >= room:
		return Vector2.ZERO
	if gap < 0.001:
		return (at - (solid.at as Vector2)).normalized() * room
	return (nearest - at) / gap * (gap + room) if inside else (at - nearest) / gap * (room - gap)

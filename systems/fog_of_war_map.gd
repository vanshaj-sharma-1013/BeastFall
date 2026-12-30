extends RefCounted
## Which regions are open to the player, and the storm wall in the world that closes the others.
## The map on the screen is ui/island_map.gd.

const GameData := preload("res://systems/game_data.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const MIST_SHADER := preload("res://world/mist_barrier.gdshader")
const MIST_CELL_M := 20.0
const MIST_REACH_M := 200.0
const MIST_HEIGHT_M := 34.0


static func is_region_unlocked(profile: Dictionary, region: String) -> bool:
	return region in profile.unlocked_regions


## Creates the reusable storm wall. Refresh it with update_mist() as the player moves.
static func create_mist() -> MultiMeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(MIST_CELL_M, MIST_HEIGHT_M)
	var material := ShaderMaterial.new()
	material.shader = MIST_SHADER
	quad.material = material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	var node := MultiMeshInstance3D.new()
	node.multimesh = multimesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## Places a wall panel on every nearby cell edge where unlocked land meets locked land.
static func update_mist(node: MultiMeshInstance3D, sampler: ChunkStreamer.Sampler, unlocked: Array, center: Vector3) -> void:
	var reach := int(MIST_REACH_M / MIST_CELL_M)
	var cx := floori(center.x / MIST_CELL_M)
	var cz := floori(center.z / MIST_CELL_M)
	var side := reach * 2 + 1
	var open: Array[bool] = []
	for z in side:
		for x in side:
			var wx := (cx - reach + x + 0.5) * MIST_CELL_M
			var wz := (cz - reach + z + 0.5) * MIST_CELL_M
			open.append(sampler.biome_at(wx, wz) in unlocked)
	var panels: Array[Transform3D] = []
	for z in side:
		for x in side:
			var here := open[z * side + x]
			var wx := (cx - reach + x) * MIST_CELL_M
			var wz := (cz - reach + z) * MIST_CELL_M
			if x + 1 < side and open[z * side + x + 1] != here:
				panels.append(_panel(sampler, wx + MIST_CELL_M, wz + MIST_CELL_M * 0.5, PI * 0.5))
			if z + 1 < side and open[(z + 1) * side + x] != here:
				panels.append(_panel(sampler, wx + MIST_CELL_M * 0.5, wz + MIST_CELL_M, 0.0))
	node.multimesh.instance_count = panels.size()
	for i in panels.size():
		node.multimesh.set_instance_transform(i, panels[i])


static func _panel(sampler: ChunkStreamer.Sampler, x: float, z: float, angle: float) -> Transform3D:
	# Sunk a little so slopes do not leave a gap underneath.
	var y := maxf(sampler.ground_height(x, z), sampler.sea_y) + MIST_HEIGHT_M * 0.5 - 6.0
	return Transform3D(Basis(Vector3.UP, angle), Vector3(x, y, z))

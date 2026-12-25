extends SceneTree
## Turns props.json (from build_props.py) into world/art/props.scn: one MeshInstance3D per prop and detail level.
func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("PROPS_JSON")))
	var sizes: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("BILL_JSON")))
	var root := Node3D.new()
	root.name = "Props"
	for prop: String in data.props:
		for lod: String in ["near", "far"]:
			if not data.props[prop].has(lod):
				continue
			var m: Dictionary = data.props[prop][lod]
			var count: int = m.l.size()
			var vertices := PackedVector3Array()
			var normals := PackedVector3Array()
			var uvs := PackedVector2Array()
			var layers := PackedVector2Array()
			var colors := PackedColorArray()
			for i in count:
				vertices.append(Vector3(m.p[i * 3], m.p[i * 3 + 1], m.p[i * 3 + 2]))
				normals.append(Vector3(m.n[i * 3], m.n[i * 3 + 1], m.n[i * 3 + 2]).normalized())
				uvs.append(Vector2(m.u[i * 2], m.u[i * 2 + 1]))
				layers.append(Vector2(m.l[i], 0.0))
				colors.append(Color(m.c[i * 3], m.c[i * 3 + 1], m.c[i * 3 + 2]))
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = vertices
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_TEX_UV] = uvs
			arrays[Mesh.ARRAY_TEX_UV2] = layers
			arrays[Mesh.ARRAY_COLOR] = colors
			# Godot treats clockwise triangles as front faces.
			var indices := PackedInt32Array(m.i)
			for t in range(0, indices.size(), 3):
				var swap := indices[t + 1]
				indices[t + 1] = indices[t + 2]
				indices[t + 2] = swap
			arrays[Mesh.ARRAY_INDEX] = indices
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var node := MeshInstance3D.new()
			node.name = "%s_%s" % [prop, lod]
			node.mesh = mesh
			root.add_child(node)
			node.owner = root
	var cells := {}
	for prop: String in data.billboards:
		cells[prop] = [data.billboards[prop][0] + data.billboards[prop][1] * 8, sizes[prop]]
	root.set_meta("billboards", cells)
	var scene := PackedScene.new()
	scene.pack(root)
	print("props.scn ", error_string(ResourceSaver.save(scene, "res://world/art/props.scn", ResourceSaver.FLAG_COMPRESS)), " children ", root.get_child_count())
	quit()

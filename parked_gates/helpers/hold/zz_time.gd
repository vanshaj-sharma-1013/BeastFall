extends SceneTree
func _initialize() -> void:
	_run()
func _run() -> void:
	await process_frame
	for kind: String in ["zz_old", "world"]:
		var streamer: Node = load("res://%s/chunk_streamer.gd" % kind).new()
		var scatter: GDScript = load("res://%s/plant_scatter.gd" % kind)
		scatter.cards(); scatter.outlines()
		var t0 := Time.get_ticks_usec()
		root.add_child(streamer)
		var ready := (Time.get_ticks_usec() - t0) / 1000.0
		var s: RefCounted = streamer.sampler
		var line := "%-7s ready %.0f ms;" % [kind, ready]
		for region: String in s.biomes:
			var c: Vector3 = s.region_center(region)
			var coord := Vector2i(floori(c.x / 160.0) + 2, floori(c.z / 160.0) + 1)
			var ms := []
			for lod in 3:
				var t := Time.get_ticks_usec()
				for i in 3: streamer._build_arrays(coord + Vector2i(i, 0), lod)
				var a := (Time.get_ticks_usec() - t) / 3000.0
				t = Time.get_ticks_usec()
				for i in 3: scatter.scatter(s, coord + Vector2i(i, 0), 160.0, lod == 0)
				ms.append("%.1f+%.1f" % [a, (Time.get_ticks_usec() - t) / 3000.0])
			line += " %s %s" % [region, ms]
		var t := Time.get_ticks_usec()
		var c: Vector3 = s.region_center("mountains")
		for i in 20000: s.raw_height(c.x + i * 0.7, c.z + i * 0.3)
		var raw := (Time.get_ticks_usec() - t) / 20000.0
		t = Time.get_ticks_usec()
		for i in 20000: s.ground_height(c.x + i * 0.7, c.z + i * 0.3)
		var gh := (Time.get_ticks_usec() - t) / 20000.0
		t = Time.get_ticks_usec()
		for i in 20000: s.is_lava(c.x + i * 0.7, c.z + i * 0.3)
		var lv := (Time.get_ticks_usec() - t) / 20000.0
		t = Time.get_ticks_usec()
		for i in 20000: s.biome_at(c.x + i * 0.7, c.z + i * 0.3)
		print("RESULT ", line, " | raw %.2f us, ground %.2f us, lava %.2f us, biome %.2f us" % [raw, gh, lv, (Time.get_ticks_usec() - t) / 20000.0])
		streamer.free()
	quit()

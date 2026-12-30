extends SceneTree
# Pictures of chosen places: name preset then "u,v,look_u,look_v[,up_m]" ...
const SaveManager := preload("res://systems/save_manager.gd")
const GameData := preload("res://systems/game_data.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const OUT := "C:/Users/SHREE/AppData/Local/Temp/claude/s/286999642179/scratchpad/shots/"
func _initialize() -> void:
	_run()
func _run() -> void:
	var args := OS.get_cmdline_user_args()
	SaveManager.save_dir = "user://claude_isl_%d" % OS.get_process_id()
	var profile := SaveManager.ensure_current()
	profile.level = 40
	profile.unlocked_regions = GameData.world().region_order.duplicate()
	ShardUnlock.grant_warrior(profile, "lynx")
	profile.squad = ["lynx"]
	await process_frame
	var world: Node = load("res://world/exploration.tscn").instantiate()
	root.add_child(world)
	await process_frame
	world.apply_graphics(load("res://systems/graphics_settings.gd").rules().presets[args[1]])
	Engine.max_fps = 0
	var spots := args.slice(2)
	var sheet := Image.create(3 * 800, ceili(spots.size() / 3.0) * 450, false, Image.FORMAT_RGB8)
	for n in spots.size():
		var p := Array(spots[n].split(",")).map(func(t: String) -> float: return float(t))
		var at: Vector3 = world._streamer.sampler.at_uv(Vector2(p[0], p[1]))
		world.place_player(at)
		world._spawner.set_process(false)
		world._spawner.clear_all()
		var to: Vector3 = world._streamer.sampler.at_uv(Vector2(p[2], p[3])) - at
		world._pivot.rotation = Vector3(0, atan2(-to.x, -to.z), 0)
		var asked := Time.get_ticks_msec()
		for i in 4000:
			await process_frame
			if not world._cover.visible and world._streamer.is_idle() and world._horizon.is_ready() and world._horizon._wanted.is_empty() and i > 30: break
		var took := Time.get_ticks_msec() - asked
		await create_timer(0.7).timeout
		world._hud.hide()
		world._spawner.clear_all()
		if p.size() > 4:
			world._camera.top_level = true
			world.set_process(false)
			world._camera.global_position = at + Vector3(0, p[4], 0) - to.normalized() * p[4] * 1.2
			world._camera.look_at(at + to.normalized() * p[4] * 2.5)
			await create_timer(0.4).timeout
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		shot.convert(Image.FORMAT_RGB8)
		shot.resize(800, 450, Image.INTERPOLATE_LANCZOS)
		@warning_ignore("integer_division")
		sheet.blit_rect(shot, Rect2i(0, 0, 800, 450), Vector2i(n % 3 * 800, n / 3 * 450))
		world.set_process(true)
		world._camera.top_level = false
		world._camera.rotation = Vector3(-0.2, 0, 0)
		print("RESULT ", spots[n], " at ", world._player.global_position, " biome ", profile.current_region, " firm ", world.can_stand_at(world._player.global_position), " loaded in ", took, " ms, tris ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " fps ", Engine.get_frames_per_second())
	sheet.save_png(OUT + args[0] + ".png")
	quit()

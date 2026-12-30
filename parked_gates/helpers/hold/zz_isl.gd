extends SceneTree
# Pictures of the island from fixed places. Arguments: name, size in km, places ("camps", or u,v,yaw,zoom...).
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
	if args.size() > 1:
		world.get_node("ChunkStreamer").world_size_km = float(args[1])
	root.add_child(world)
	await process_frame
	world.apply_graphics(load("res://systems/graphics_settings.gd").rules().presets[args[2] if args.size() > 2 else "high"])
	Engine.max_fps = 0
	var sheet := Image.create(5 * 640, 2 * 360, false, Image.FORMAT_RGB8)
	var col := 0
	for region: String in GameData.world().region_order:
		world.travel_to(region)
		world._spawner.clear_all()
		world._spawner.set_process(false)
		for i in 2000:
			await process_frame
			if not world._cover.visible and world._streamer.is_idle() and i > 30: break
		await create_timer(0.8).timeout
		world._hud.hide()
		world._spawner.clear_all()
		for view in 2:
			if view == 1:
				world._pivot.rotation.y += 2.2
				world._pivot.rotation.x = 0.12
				await create_timer(0.4).timeout
			await RenderingServer.frame_post_draw
			var shot := root.get_texture().get_image()
			shot.convert(Image.FORMAT_RGB8)
			shot.resize(640, 360, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(shot, Rect2i(0, 0, 640, 360), Vector2i(col * 640, view * 360))
		world._pivot.rotation.x = 0.0
		var c: Vector3 = world._player.global_position
		print("RESULT ", region, " at ", c, " draw calls ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " tris ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " chunks ", world._streamer.loaded_chunk_count())
		col += 1
	sheet.save_png(OUT + args[0] + ".png")
	var dir := ProjectSettings.globalize_path(SaveManager.save_dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir + "/" + f)
	DirAccess.remove_absolute(dir)
	quit()

extends SceneTree
const SaveManager := preload("res://systems/save_manager.gd")
const GameData := preload("res://systems/game_data.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const OUT := "C:/Users/SHREE/AppData/Local/Temp/claude/s/286999642179/scratchpad/shots/"
func _initialize() -> void:
	_run()
func _run() -> void:
	SaveManager.save_dir = "user://claude_map_%d" % OS.get_process_id()
	var profile := SaveManager.ensure_current()
	profile.level = 10
	profile.unlocked_regions = ["jungle", "snow", "mountains"]
	profile.current_region = "jungle"
	ShardUnlock.grant_warrior(profile, "lynx")
	profile.squad = ["lynx"]
	await process_frame
	var world: Node = load("res://world/exploration.tscn").instantiate()
	root.add_child(world)
	for i in 3000:
		await process_frame
		if not world._cover.visible and world._streamer.is_idle() and i > 60: break
	world._spawner.clear_all()
	world._spawner.spawn_pack("bengal_tiger", world._player.global_position + Vector3(60, 0, -50))
	world._spawner.spawn_normal("jungle", world._player.global_position + Vector3(-50, 0, 40))
	for shot in 2:
		if shot == 1:
			world.close_menu()
			world.place_player(world._streamer.sampler.at_uv(Vector2(0.3595, 0.40)))
			for i in 3000:
				await process_frame
				if not world._cover.visible and world._streamer.is_idle() and i > 60: break
		world.open_menu("map")
		await create_timer(1.2).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OUT + "map%d.png" % shot)
	quit()

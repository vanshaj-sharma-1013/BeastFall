extends SceneTree
const SaveManager := preload("res://systems/save_manager.gd")
const GameData := preload("res://systems/game_data.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const Gate := preload("res://world/gate.gd")
const Arena := preload("res://world/arena.gd")
const OUT := "C:/Users/SHREE/AppData/Local/Temp/claude/s/286999642179/scratchpad/shots/"
func _initialize() -> void:
	_run()
func _run() -> void:
	var wanted := OS.get_cmdline_user_args() # gate id, colour, locked, title
	GameData.table("online_rules").api_url = "http://127.0.0.1:9"
	SaveManager.save_dir = "user://claude_gate_%d" % OS.get_process_id()
	var profile := SaveManager.ensure_current()
	profile.level = 30
	profile.unlocked_regions = ["jungle", "snow", "mountains", "desert", "lava_ash"]
	var place: Dictionary = GameData.table("gates").gates.filter(func(g): return g.id == wanted[0])[0]
	profile.current_region = place.region
	ShardUnlock.grant_warrior(profile, "lynx")
	profile.squad = ["lynx"]
	await process_frame
	var world: Node = load("res://world/exploration.tscn").instantiate()
	root.add_child(world)
	var at: Vector3 = world._streamer.sampler.at_uv(Vector2(place.at[0], place.at[1]))
	at.y = world._streamer.ground_height(at)
	world.place_player(at + Vector3(0, 0, 14))
	world._spawner.set_process(false)
	var gate := Gate.new()
	world.add_child(gate)
	gate.global_position = at
	var ground := Color(GameData.world().regions[place.region].color as String)
	gate.build(wanted[3], Color(wanted[1]), 1.0, wanted[2] == "locked", ground)
	for i in 3000:
		await process_frame
		if not world._cover.visible and world._streamer.is_idle() and i > 40: break
	for shot: Array in [["far", 95.0, 0.0], ["mid", 26.0, 0.0], ["near", 11.0, 0.0], ["close", 6.5, 24.0]]:
		world._player.global_position = at + Vector3(sin(deg_to_rad(shot[2])), 0, cos(deg_to_rad(shot[2]))) * shot[1]
		world._player.snap_to_ground()
		world._pivot.rotation = Vector3(0.10 if shot[1] < 40.0 else 0.03, deg_to_rad(shot[2]), 0)
		world._player.face(at - world._player.global_position)
		world._pivot.global_position = world._player.global_position
		world._hud.hide()
		world._horizon.set_gloom({"far": 0.0, "mid": 0.55, "near": 0.9, "close": 1.0}[shot[0]], Color(wanted[1]))
		await create_timer(1.6 if shot[0] == "far" else 0.9).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OUT + "g_%s_%s.png" % [wanted[0], shot[0]])
	var arena := Arena.new()
	world.add_child(arena)
	arena.global_position = Arena.above(at)
	arena.build(Color(wanted[1]), ground, {"snow": 0.9, "desert": 0.7}.get(place.region, 0.35))
	Arena.middles[Arena.above(at)] = true
	for hidden in [world._streamer, world._vegetation, world._horizon, world._mist, gate]:
		hidden.hide()
	world._horizon.set_gloom(1.0, Color(wanted[1]))
	world._sun.basis = Basis.looking_at(-Arena.TO_SUN)
	world.set_process(false)
	world.set_physics_process(false)
	world._player.set_physics_process(false)
	world._player.ground_height = func(_p: Vector3) -> float: return Arena.FLOOR_Y
	for shot: Array in [["arena_in", Vector3(0, 0, 17), 0.0, 0.06], ["arena_side", Vector3(-8, 0, 3), 70.0, 0.0], ["arena_out", Vector3(0, 0, 6), 180.0, 0.08], ["arena_top", Vector3(0, 9, 14), 0.0, -0.45]]:
		world._player.global_position = Arena.above(at) + shot[1]
		world._pivot.global_position = world._player.global_position
		world._pivot.rotation = Vector3(shot[3], deg_to_rad(shot[2]), 0)
		world._player.rotation.y = deg_to_rad(shot[2]) + PI
		await create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OUT + "g_%s_%s.png" % [wanted[0], shot[0]])
	print("fps ", Engine.get_frames_per_second(), " primitives ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	quit()

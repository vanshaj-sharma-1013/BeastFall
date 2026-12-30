extends SceneTree
const SaveManager := preload("res://systems/save_manager.gd")
const GameData := preload("res://systems/game_data.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const StandInRooms := preload("res://tests/stand_in_rooms.gd")
const Worlds := preload("res://online/worlds.gd")
const Visit := preload("res://online/visit.gd")
const Duel := preload("res://online/duel.gd")
const CombatSystem := preload("res://world/combat_system.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")
const OUT := "C:/Users/SHREE/AppData/Local/Temp/claude/s/286999642179/scratchpad/shots/"
var world: Node
func _initialize() -> void:
	_run()
func snap(called: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT + "duel_%s.png" % called)
func until(condition: Callable, most := 8.0) -> void:
	var end := Time.get_ticks_msec() + most * 1000.0
	while not condition.call() and Time.get_ticks_msec() < end:
		await process_frame
func _pass(role: String, room: String, called: String) -> Callable:
	return func() -> Dictionary: return {"ok": true, "url": "ws://127.0.0.1:%d/%s/%s/%s" % [17801, role, room, called], "pass": "x"}
func _run() -> void:
	GameData.table("online_rules").api_url = "http://127.0.0.1:9"
	SaveManager.save_dir = "user://claude_duel_%d" % OS.get_process_id()
	var profile := SaveManager.ensure_current()
	profile.display_name = "Ana"
	profile.level = 10
	profile.unlocked_regions = ["jungle", "snow", "mountains"]
	profile.current_region = "jungle"
	for id in ["lynx", "raccoon", "coyote"]:
		ShardUnlock.grant_warrior(profile, id)
	profile.squad = ["lynx", "raccoon", "coyote"]
	await process_frame
	var rooms := StandInRooms.new()
	root.add_child(rooms)
	rooms.listen(17801)
	world = load("res://world/exploration.tscn").instantiate()
	root.add_child(world)
	var worlds := Worlds.new()
	worlds.host.room.get_pass = _pass("owner", "Ana", "Ana")
	worlds.invites.set_process(false)
	Visit.Session.online = false
	world._meet_others(worlds)
	for i in 3000:
		await process_frame
		if not world._cover.visible and world._streamer.is_idle() and i > 60: break
	world._spawner.set_process(false)
	var guests := []
	for entry: Array in [["Ben", "raccoon", Vector3(3, 0, -4)], ["Cora", "barn_owl", Vector3(2600, 0, 900)]]:
		var screen := SubViewport.new()
		screen.own_world_3d = true
		root.add_child(screen)
		var body: Node3D = WARRIOR_SCENE.instantiate()
		body.warrior_id = entry[1]
		body.level = 6
		body.ground_height = world._streamer.ground_height
		screen.add_child(body)
		body.global_position = world._player.global_position + entry[2]
		body.snap_to_ground()
		var visit := Visit.new()
		visit.player = body
		visit.host_name = "Ana"
		visit.room.get_pass = _pass("visitor", "Ana", entry[0])
		visit.herd.combat = CombatSystem.new()
		visit.herd.combat.ground_height = world._streamer.ground_height
		visit.herd.ground_height = world._streamer.ground_height
		visit.others.combat = visit.herd.combat
		body.combat = visit.herd.combat
		visit.add_child(visit.herd.combat)
		screen.add_child(visit)
		var duel := Duel.new()
		duel.player = body
		duel.others = func() -> Node: return visit.others
		duel.own_number = func() -> int: return visit.number
		duel.is_busy = func() -> bool: return false
		duel.has_arrived = func() -> bool: return true
		duel.own_squad = func() -> Dictionary: return {"standing": 2 if not body.is_ko() else 0, "size": 3, "share": body.hp_ratio() * 0.6}
		duel.drop = func(_how: String) -> Array[Dictionary]: return [{"type": "coins", "id": "coins", "amount": 135}, {"type": "shards", "id": "raccoon", "amount": 4}] as Array[Dictionary]
		duel.tell.connect(visit.tell)
		visit.told.connect(duel.on_message)
		screen.add_child(duel)
		guests.append({"visit": visit, "duel": duel, "body": body})
	await until(func() -> bool: return worlds.hunters().size() == 2 and worlds.others().body_of(guests[0].visit.number) != null)
	var ben: Dictionary = guests[0]
	world._pivot.rotation.y = atan2(-3.0, 4.0)
	ben.body.face(world._player.global_position - ben.body.global_position)
	await create_timer(0.8).timeout
	await snap("friend")
	var mirrored: Node3D = worlds.others().body_of(ben.visit.number)
	world._hud.tapped.emit(world._camera.unproject_position(mirrored.global_position + Vector3.UP * 1.2))
	await create_timer(0.2).timeout
	await snap("card")
	world.open_menu("map")
	await create_timer(1.0).timeout
	await snap("map")
	world._menu.open_card("hunter", guests[1].visit.number)
	world._menu.get_node("%Island").look_at(world._menu.get_node("%Island").marks[-1].at, 6.0)
	await create_timer(0.3).timeout
	await snap("map_card")
	world._menu.open_card("camp", "lava_ash")
	world._menu.get_node("%Island").look_at(Vector2(0.5, 0.5), 1.0)
	await create_timer(0.3).timeout
	await snap("map_region")
	world.close_menu()
	ben.duel.ask(0)
	await until(func() -> bool: return world._hud._prompt.visible)
	await create_timer(0.2).timeout
	await snap("question")
	world._on_prompt_answered(true)
	await until(func() -> bool: return worlds.duel.state == Duel.COUNTING)
	await create_timer(1.2).timeout
	await snap("count")
	await until(func() -> bool: return worlds.duel.state == Duel.FIGHTING and ben.duel.state == Duel.FIGHTING)
	await create_timer(0.3).timeout
	await snap("fight")
	ben.body.global_position = world._player.global_position + Vector3(1.4, 0, -1.8)
	await create_timer(0.5).timeout
	ben.body.face(world._player.global_position - ben.body.global_position)
	await create_timer(0.3).timeout
	ben.body.try_slot(1)
	world._player.face(ben.body.global_position - world._player.global_position)
	world._player.try_slot(1)
	await create_timer(0.42).timeout
	await snap("blow")
	await create_timer(1.0).timeout
	await snap("bars")
	ben.duel.lose()
	await create_timer(0.6).timeout
	await snap("won")
	print("coins ", profile.coins, " shards ", profile.shards.unconverted, " xp ", profile.xp, " state ", worlds.duel.state)
	quit()

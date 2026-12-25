extends RefCounted
## Checks of the test phase, run by tests/validate_systems.gd while this folder exists.

const TestPhase := preload("res://testing/test_phase.gd")
const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const SquadEnergy := preload("res://systems/squad_energy.gd")


static func run(suite: SceneTree) -> void:
	suite.check(TestPhase.is_allowed(true, true) and not TestPhase.is_allowed(true, false) and not TestPhase.is_allowed(false, true),
			"the test phase needs its switch and a debug build")
	if not TestPhase.settings().enabled:
		return
	var normal_dir := SaveManager.save_dir
	var normal_saves := _files(normal_dir)
	suite.change_scene_to_file(TestPhase.LOGIN_SCENE)
	await suite.scene_changed
	suite.check(suite.current_scene.find_child("TestButton", true, false) != null, "the login screen offers the test phase")
	var before := _rules()

	await TestPhase.open_world(suite, true)
	var profile := SaveManager.current
	suite.check(SaveManager.save_dir == TestPhase.settings().save_dir and SaveManager.save_dir != normal_dir, "the tester has its own save folder")
	suite.check(profile.owned_warriors.size() == GameData.warriors().size() and profile.unlocked_regions.size() == GameData.world().regions.size(), "everything is unlocked")
	suite.check(SquadEnergy.validate_squad(profile.squad, profile.level, profile.owned_warriors).ok, "the tester's squad is valid")
	var world := suite.current_scene
	var panel := world.get_node("TestPanel")
	var player: Node3D = world._player
	panel.toggle_panel()

	for entry: Dictionary in GameData.warriors():
		panel.play_as(entry.id)
		suite.check(player.warrior_id == entry.id and entry.id in profile.squad and SquadEnergy.validate_squad(profile.squad, profile.level, profile.owned_warriors).ok, "can play as the %s" % entry.id)
	for move: String in GameData.table("roster_manifest").animation_sets.biped_shared.combat + ["dodge", "jump"]:
		panel.play_move(move)
	panel.set_warrior_level(10)
	suite.check(player.level == 10, "the warrior's level can be set")

	for region: String in GameData.world().regions:
		var center: Array = GameData.world().regions[region].center
		panel.go_to(Vector2(center[0], center[1]))
		suite.check(world.can_stand_at(player.global_position) and world._streamer.sampler.biome_at(player.global_position.x, player.global_position.z) == region, "can go to the %s" % region)
	panel.go_to(Vector2(0.02, 0.02))
	suite.check(world.can_stand_at(player.global_position), "a tap on the sea ends on the nearest land")
	panel.go_to(Vector2(0.3066, 0.4453))

	panel._group_size = 3
	for species: String in GameData.world().wildlife.species:
		panel.call_animals(species)
		suite.check(world._actors.size() == 3 and world._spawner.encounters.values()[0].species == species, "calls three %s" % species)
		world._spawner.clear_all("test")
	panel.call_pack("raccoon")
	suite.check(world._spawner.count("pack") == 1, "calls a pack with its leader")
	world._spawner.clear_all("test")

	panel.set_cheat("safe", true)
	suite.check(player.take_damage(50.0) == 0.0, "can't be hurt")
	panel.set_cheat("safe", false)
	player._dodge_left = 0.0
	suite.check(player.take_damage(50.0) > 0.0, "can be hurt again")
	panel.set_cheat("ghost", true)
	suite.check(not player.can_stand_at.is_valid(), "walks through anything")
	panel.set_cheat("ghost", false)
	panel.set_cheat("empty", true)
	panel.set_cheat("calm", true)
	suite.check(float(GameData.world().wildlife.aggro_range_m) == 0.0, "animals ignore the tester")
	panel._slow = 0.1
	panel._process(0.0)

	TestPhase.leave(suite)
	await suite.scene_changed
	suite.check(_rules() == before, "leaving puts every rule back")
	suite.check(Engine.time_scale == 1.0, "leaving ends the slow motion")
	suite.check(SaveManager.save_dir == "user://saves" and SaveManager.current.is_empty(), "leaving returns to the normal save folder")
	SaveManager.save_dir = normal_dir
	suite.check(_files(normal_dir) == normal_saves, "no player save was touched")
	suite.unload_current_scene()


static func _rules() -> String:
	return JSON.stringify(GameData.world().wildlife) + JSON.stringify(GameData.combat().movement)


static func _files(dir: String) -> int:
	return DirAccess.get_files_at(dir).size() if DirAccess.dir_exists_absolute(dir) else 0

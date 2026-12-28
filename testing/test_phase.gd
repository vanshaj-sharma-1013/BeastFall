extends RefCounted
## The test phase: a second button on the login screen that opens the real game with every map and
## warrior unlocked, plus a TEST panel in the world (test_panel.gd).
##
## It keeps its own save folder and changes rules only in memory, so player saves and the files in
## data/ stay as they are. It works in the editor and in debug apps, never in a release app.
## To go live, delete the "testing" folder. The game looks for it in a few places and carries on
## without it: ui/login_starter.gd, ui/lobby.gd, tests/validate_systems.gd and tests/validate_ui.gd.

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const SquadEnergy := preload("res://systems/squad_energy.gd")
const Messages := preload("res://ui/messages.gd")
const SETTINGS := "res://testing/test_phase.json"
const PANEL := "res://testing/test_panel.gd"
const LOGIN_SCENE := "res://ui/login_starter.tscn"
const WORLD_SCENE := "res://world/exploration.tscn"
const ACCOUNT := "tester"


static func settings() -> Dictionary:
	return (load(SETTINGS) as JSON).data


static func is_allowed(enabled: bool, debug_build: bool) -> bool:
	return enabled and debug_build


## Whether the tester's own save is open now.
static func is_on() -> bool:
	return SaveManager.save_dir == settings().save_dir


## Adds the test button to the login screen. Called by ui/login_starter.gd.
static func add_to(login: Control) -> void:
	if not is_allowed(settings().enabled, OS.is_debug_build()):
		return
	var button := Messages.button("Test everything", func() -> void: open_world(login.get_tree()))
	button.name = "TestButton"
	button.custom_minimum_size = Vector2(340, 50)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var note := Messages.label("Test phase: all maps and warriors unlocked, with its own save.")
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.modulate = Color(1, 1, 1, 0.7)
	var panel := login.get_node("%LoginPanel")
	panel.add_child(button)
	panel.add_child(note)


## Opens the world as the tester. `start_over` forgets everything the tester did before.
static func open_world(tree: SceneTree, start_over := false) -> void:
	SaveManager.save_dir = settings().save_dir
	SaveManager.current = make_profile(start_over)
	SaveManager.save_current()
	await Messages.open_slow_scene(tree, WORLD_SCENE)
	tree.current_scene.add_child((load(PANEL) as GDScript).new())


## Back to the normal game's first screen and the normal save folder.
static func leave(tree: SceneTree) -> void:
	SaveManager.save_current()
	SaveManager.save_dir = SaveManager.home().path_join("saves")
	SaveManager.current = {}
	tree.change_scene_to_file(LOGIN_SCENE)


## The tester owns every warrior and may enter every region. Coins, buildings and the like are kept
## from the last visit.
static func make_profile(start_over := false) -> Dictionary:
	var rules: Dictionary = settings().profile
	var profile := {} if start_over else SaveManager.load_profile(ACCOUNT)
	if profile.is_empty():
		profile = SaveManager.new_profile(ACCOUNT)
		profile.display_name = rules.display_name
		profile.onboarding_complete = true
		profile.level = int(rules.level)
		profile.coins = int(rules.coins)
		profile.meat = int(rules.meat)
		for potion: String in profile.potions:
			profile.potions[potion] = int(rules.potions)
		profile.starter_region = rules.first_region
		profile.current_region = rules.first_region
	profile.unlocked_regions = GameData.world().region_order.duplicate()
	for entry: Dictionary in GameData.warriors():
		if not profile.owned_warriors.has(entry.id):
			ShardUnlock.grant_warrior(profile, entry.id)
			profile.owned_warriors[entry.id].level = int(rules.warrior_level)
		profile.owned_warriors[entry.id].hp_ratio = 1.0
	if profile.squad.is_empty():
		put_in_squad(profile, rules.first_warrior)
		for entry: Dictionary in GameData.warriors():
			if ResourceLoader.exists(entry.glb_path) and entry.id not in profile.squad \
					and SquadEnergy.validate_squad(profile.squad + [entry.id], profile.level, profile.owned_warriors).ok:
				profile.squad.append(entry.id)
	return profile


## Makes room for a warrior in the squad, so menus and swapping work with it.
static func put_in_squad(profile: Dictionary, id: String) -> void:
	if id in profile.squad:
		return
	profile.squad.push_front(id)
	while profile.squad.size() > 1 and not SquadEnergy.validate_squad(profile.squad, profile.level, profile.owned_warriors).ok:
		profile.squad.pop_back()

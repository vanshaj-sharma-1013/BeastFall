extends SceneTree
## Walks through every screen without a window: login, lobby, menus, world and back. Run from the project root:
##   godot --headless --path . -s tests/validate_ui.gd

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const Onboarding := preload("res://systems/auth_onboarding.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const Lobby := preload("res://ui/lobby.gd")
const Hud := preload("res://ui/hud.gd")
const Messages := preload("res://ui/messages.gd")
const LOGIN := "res://ui/login_starter.tscn"
const LOBBY := "res://ui/lobby.tscn"
const TEST_PHASE := "res://testing/test_phase.gd"
## Normal, long and very long phones, and a tablet.
const SHAPES: Array[Vector2i] = [Vector2i(1152, 648), Vector2i(1440, 648), Vector2i(1512, 648), Vector2i(1152, 864)]
## The smallest side of a button that a thumb hits without trouble.
const THUMB := 44.0

## A folder of its own for each run, so two at once do not get in each other's way.
var _saves := "user://ui_test_saves_%d" % OS.get_process_id()
var _checks := 0
var _failures := 0


func _initialize() -> void:
	await process_frame
	var normal_saves := SaveManager.save_dir
	SaveManager.save_dir = _saves
	_test_drawings()
	await _test_shapes()
	await _test_first_visit()
	await _test_there_and_back()
	SaveManager.save_dir = normal_saves
	if ResourceLoader.exists(TEST_PHASE) and load(TEST_PHASE).settings().enabled:
		await _test_tester(normal_saves)
	for file in DirAccess.get_files_at(_saves):
		DirAccess.remove_absolute(_saves.path_join(file))
	DirAccess.remove_absolute(_saves)
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: %s" % what)


func _player(squad: Array) -> Dictionary:
	var profile := SaveManager.new_profile("ui_test")
	profile.display_name = "A Name As Long 16"
	profile.onboarding_complete = true
	profile.level = 40
	profile.coins = 9999999
	profile.meat = 99999
	profile.starter_region = "jungle"
	profile.current_region = "jungle"
	profile.unlocked_regions = ["jungle", "desert"]
	for id: String in squad:
		ShardUnlock.grant_warrior(profile, id)
	profile.squad = squad
	return profile


func _go(path: String) -> Node:
	change_scene_to_file(path)
	await scene_changed
	await process_frame
	await process_frame
	return current_scene


## Waits until a screen with this file is open and the loading picture is gone.
func _arrive_at(path: String) -> Node:
	for i in 3000:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path and _loading_layers() == 0:
			return current_scene
	check(false, "%s opens" % path)
	return null


func _loading_layers() -> int:
	return root.get_children().filter(func(node: Node) -> bool: return node is CanvasLayer and node.layer == 100).size()


func _test_drawings() -> void:
	for menu: String in Lobby.MENUS:
		check(Messages.icon(menu) != null, "the %s button has a drawing" % menu)
		check(ResourceLoader.exists(Lobby.MENUS[menu][1]), "the %s screen exists" % menu)
	for action: String in Hud.PADS:
		check(Messages.icon(action) != null, "the %s button has a drawing" % action)


# --- Every button can be seen and pressed ---------------------------------------

func _check_buttons(screen: Node, what: String) -> void:
	for i in 3:
		await process_frame
	var visible_area := root.get_visible_rect()
	var seen: Array[Button] = []
	for button: Button in screen.find_children("*", "Button", true, false):
		if not button.is_visible_in_tree():
			continue
		var area := button.get_global_rect()
		var name_ := "%s: %s" % [what, button.text if not button.text.is_empty() else String(button.name)]
		check(minf(area.size.x, area.size.y) >= THUMB, "%s is big enough for a thumb %s" % [name_, area.size])
		if button.find_parent("*Roster*") == null and not _is_in_list(button):
			check(visible_area.encloses(area), "%s is on the screen %s" % [name_, area])
			for other in seen:
				check(not other.get_global_rect().grow(-1.0).intersects(area.grow(-1.0)), "%s keeps clear of %s" % [name_, other.text])
			seen.append(button)
	check(not seen.is_empty(), "%s has buttons" % what)


## Lists scroll, so not everything in them is on the screen.
func _is_in_list(node: Node) -> bool:
	while node != null:
		if node is ScrollContainer:
			return true
		node = node.get_parent()
	return false


func _test_shapes() -> void:
	for shape in SHAPES:
		root.size = shape
		var login := await _go(LOGIN)
		await _check_buttons(login, "login %s" % shape)
		login._show_step(Onboarding.Step.NAME)
		await _check_buttons(login, "name %s" % shape)
		login._onboarding.profile = SaveManager.new_profile("ui_test")
		login._onboarding.profile.starter_region = "lava_ash"
		login._show_step(Onboarding.Step.STARTER)
		await _check_buttons(login, "starter %s" % shape)

		SaveManager.current = _player(["raccoon", "coyote", "lynx", "wolverine", "barn_owl"])
		var lobby := await _go(LOBBY)
		check(root.get_visible_rect().size.is_equal_approx(Vector2(shape)), "the screen is %s" % shape)
		await _check_buttons(lobby, "lobby %s" % shape)
		_check_lobby_layout(lobby, str(shape))
		for menu: String in Lobby.MENUS:
			lobby.open_menu(menu)
			await _check_buttons(lobby._menu, "%s %s" % [menu, shape])
			check(not lobby.get_node("%Stage").is_visible_in_tree(), "the lobby rests behind the %s" % menu)
			lobby._menu.closed.emit()
			await process_frame
			check(lobby._menu == null and lobby.get_node("%Page").visible, "the %s closes again" % menu)

		var hud := Hud.new()
		hud.size = Vector2(shape)
		root.add_child(hud)
		hud.show_squad(GameData.warrior("raccoon"), [{"id": "raccoon", "name": "Raccoon", "active": true, "hp": 1.0, "stamina": 1.0, "effects": []}] as Array[Dictionary])
		await _check_buttons(hud, "world %s" % shape)
		for button: Button in hud.find_children("*", "Button", true, false):
			check(not button.is_visible_in_tree() or not button.get_global_rect().intersects(hud._squad.card_rect(0)), "%s keeps clear of the squad cards %s" % [button.text, shape])
		hud.free()


func _check_lobby_layout(lobby: Node, shape: String) -> void:
	var parts := {}
	for part: String in ["Player", "Purse", "Menus", "Hero", "Squad", "Start"]:
		parts[part] = (lobby.get_node("%" + part) as Control).get_global_rect()
		check(root.get_visible_rect().encloses(parts[part]), "lobby %s: %s is on the screen %s" % [shape, part, parts[part]])
		for other: String in parts:
			check(other == part or not parts[other].intersects(parts[part]), "lobby %s: %s keeps clear of %s" % [shape, part, other])
	var stage: Control = lobby.get_node("%Stage")
	var feet: Vector2 = stage.backdrop.at(stage.FEET)
	check(feet.y < parts.Squad.position.y - 20.0, "lobby %s: the warrior stands above the squad's faces" % shape)
	check(feet.x > parts.Menus.end.x + 100.0 and feet.x < parts.Hero.position.x - 100.0, "lobby %s: the warrior stands between the menus and its card" % shape)


# --- The way through the game ---------------------------------------------------

func _test_first_visit() -> void:
	root.size = SHAPES[1]
	var login := await _go(LOGIN)
	var guest := Onboarding.GuestAuthAdapter.new()
	guest.id_path = _saves.path_join("guest.cfg")
	DirAccess.make_dir_recursive_absolute(_saves)
	login._onboarding.adapter = guest # Not this computer's real player, and no internet.
	login.get_node("%LoginButton").pressed.emit()
	await process_frame
	check(login.get_node("%NamePanel").visible and not login.get_node("%LoginPanel").visible, "a new player is asked for a name")
	login.get_node("%NameEdit").text = "x"
	login.get_node("%NameButton").pressed.emit()
	check(not login.get_node("%Message").text.is_empty() and login.get_node("%NamePanel").visible, "a name that is too short is explained")
	login.get_node("%NameEdit").text = "Tester"
	login.get_node("%NameButton").pressed.emit()
	check(login.get_node("%StarterPanel").visible, "then for a warrior")
	var cards := login.get_node("%StarterList").get_children()
	check(cards.size() == login._onboarding.starter_options().size() and cards.size() > 1, "one card for each choice")
	var picked: String = cards[1].name
	cards[1].pressed.emit()
	var lobby := await _arrive_at(LOBBY)
	check(SaveManager.current.squad == [picked] and lobby._stage.warrior_id == picked, "the %s waits in the lobby" % picked)
	check(lobby.get_node("%PlayerName").text == "Tester", "under the player's name")


func _test_there_and_back() -> void:
	SaveManager.current = _player(["raccoon", "coyote", "lynx"])
	var profile := SaveManager.current
	var lobby := await _go(LOBBY)
	check(lobby._stage.warrior_id == "raccoon", "the first warrior of the squad stands in the lobby")
	lobby.get_node("%Squad/lynx").pressed.emit()
	await process_frame
	check(profile.squad == ["lynx", "raccoon", "coyote"] and lobby._stage.warrior_id == "lynx", "a tap on a face lets that warrior lead %s" % [profile.squad])
	check(lobby.get_node("%Squad").get_children().map(func(face: Node) -> String: return face.name) == ["raccoon", "coyote", "lynx"], "the faces keep their places")
	check(SaveManager.load_profile("ui_test").squad[0] == "lynx", "and it is saved")
	for i in 12:
		lobby._stage._show_move()
		await process_frame
	check(lobby._stage._warrior.global_position.is_zero_approx(), "moves in the lobby do not walk it off the platform")

	lobby.open_menu("map")
	lobby._menu._on_region_pressed("desert")
	await process_frame
	check(lobby._menu == null and lobby.get_node("%Region").text == GameData.world().regions.desert.display_name, "the map sets where the hunt starts")
	lobby.open_menu("squad")
	lobby._menu._toggle("lynx")
	lobby._menu.closed.emit()
	await process_frame
	check(lobby._stage.warrior_id == "raccoon" and lobby.get_node("%Squad").get_child_count() == 2, "a change to the squad shows in the lobby")

	lobby.get_node("%HuntButton").pressed.emit()
	lobby.get_node("%HuntButton").pressed.emit() # An impatient second tap.
	check(_loading_layers() == 1, "one loading picture, however often it is pressed")
	var world := await _arrive_at("res://world/exploration.tscn")
	check(world._player.warrior_id == "raccoon" and profile.current_region == "desert", "the raccoon enters the desert")
	check(world._cover.get_child_count() == 1 and world._loading.note.ends_with(GameData.world().regions.desert.display_name), "the loading picture says where")
	for i in 2000:
		if not world._cover.visible:
			break
		await process_frame
	check(not world._cover.visible and world._loading.get_child_count() == 0, "it goes away, and its picture leaves the memory")
	Engine.time_scale = 0.05 # As in the middle of a hit.
	profile.coins += 5
	world._hud.menu_requested.emit("lobby")
	Engine.time_scale = 1.0
	lobby = await _arrive_at(LOBBY)
	check(lobby.get_node("%Coins").text == str(profile.coins) and SaveManager.load_profile("ui_test").coins == profile.coins, "what was earned is there in the lobby, and saved")
	check(Engine.time_scale == 1.0, "time runs normally")
	for button: Button in lobby.get_node("%Tools").get_children():
		if button.text == "Account":
			button.pressed.emit()
	var login := await _arrive_at(LOGIN)
	check(login.get_node("%LoginPanel").visible and SaveManager.current.is_empty(), "the account button leads to the login screen")


## The test phase goes through the lobby too, and never mixes its save with the player's.
func _test_tester(normal_saves: String) -> void:
	var test_phase: GDScript = load(TEST_PHASE)
	await test_phase.open_world(self)
	check(test_phase.is_on() and current_scene.has_node("TestPanel"), "the test phase opens the world with its panel")
	var panel := current_scene.get_node("TestPanel")
	panel.toggle_panel()
	for shape: Vector2i in SHAPES:
		root.size = shape
		for tab: int in panel._tabs.get_tab_count():
			panel._tabs.current_tab = tab
			await process_frame
			await process_frame
			check(root.get_visible_rect().grow(5.0).encloses(panel._panel.get_global_rect()), "test panel %s, tab %d fits on the screen %s" % [shape, tab, panel._panel.get_global_rect()])
	root.size = SHAPES[1]
	panel.toggle_panel()
	current_scene._hud.menu_requested.emit("lobby")
	var lobby := await _arrive_at(LOBBY)
	check(lobby.get_node("%Squad").get_child_count() > 1, "the tester's squad is in the lobby")
	lobby.get_node("%HuntButton").pressed.emit()
	await _arrive_at("res://world/exploration.tscn")
	check(current_scene.has_node("TestPanel"), "and goes hunting with the panel again")
	current_scene._hud.menu_requested.emit("lobby")
	lobby = await _arrive_at(LOBBY)
	lobby._to_login()
	await _arrive_at(LOGIN)
	check(not test_phase.is_on() and SaveManager.save_dir == SaveManager.home().path_join("saves") and SaveManager.current.is_empty(), "leaving goes back to the player's own saves (%s, %s)" % [SaveManager.save_dir, normal_saves])

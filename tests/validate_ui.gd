extends SceneTree
## Walks through every screen without a window: login, lobby, menus, world and back. Run from the project root:
##   godot --headless --path . -s tests/validate_ui.gd
## With "-- wide", "-- tall", "-- first", "-- trip" or "-- tester" it only does that part, so that all of
## them can run at the same time.

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const Onboarding := preload("res://systems/auth_onboarding.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const Lobby := preload("res://ui/lobby.gd")
const Hud := preload("res://ui/hud.gd")
const Messages := preload("res://ui/messages.gd")
const Worlds := preload("res://online/worlds.gd")
const Duel := preload("res://online/duel.gd")
const Wire := preload("res://online/wire.gd")
const LOGIN := "res://ui/login_starter.tscn"
const LOBBY := "res://ui/lobby.tscn"
const TEST_PHASE := "res://testing/test_phase.gd"
## Normal, long and very long phones, and a tablet.
const SHAPES: Array[Vector2i] = [Vector2i(1152, 648), Vector2i(1440, 648), Vector2i(1512, 648), Vector2i(1152, 864)]
## The smallest side of a button that a thumb hits without trouble.
const THUMB := 44.0

## The player at home with visitors, without a server.
class HomeWithGuests extends Worlds:
	var sent_home: Array[int] = []

	func is_hosting() -> bool:
		return true

	func send_home(id: int) -> void:
		sent_home.append(id)


## A folder of its own for each run, so two at once do not get in each other's way.
var _saves := "user://ui_test_saves_%d" % OS.get_process_id()
var _checks := 0
var _failures := 0


func _initialize() -> void:
	await process_frame
	GameData.table("online_rules").api_url = "http://127.0.0.1:9" # Never the real server.
	var normal_saves := SaveManager.save_dir
	SaveManager.save_dir = _saves
	_test_drawings()
	var parts := {"wide": _test_shapes.bind(SHAPES.slice(0, 2)), "tall": _test_shapes.bind(SHAPES.slice(2)), "first": _test_first_visit, "trip": _test_there_and_back}
	if ResourceLoader.exists(TEST_PHASE) and load(TEST_PHASE).settings().enabled:
		parts.tester = _test_tester.bind(normal_saves)
	var wanted := OS.get_cmdline_user_args()
	for part: String in parts:
		if wanted.is_empty() or part in wanted:
			await parts[part].call()
	SaveManager.save_dir = normal_saves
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


func _test_shapes(shapes: Array[Vector2i]) -> void:
	for shape in shapes:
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
	root.size = SHAPES[1]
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
	await process_frame
	lobby._menu.open_card("camp", "snow")
	check(lobby._menu._card.visible and "storm" in lobby._menu._card.about.text and lobby._menu._card.about.actions[0].text == "Unlock", "a closed region says why")
	_press_on_card(lobby._menu._card, "Unlock")
	check("snow" in profile.unlocked_regions and lobby._menu._card.about.actions[0].text == "Start here", "and opens at the right level")
	lobby._menu.get_node("%Island").tap(lobby._menu.get_node("%Island").place_of(Vector2(0.5, 0.72)))
	check(lobby._menu._card.about.title == GameData.world().regions.desert.display_name, "a tap on the land tells about the region")
	await process_frame
	_test_map_fingers(lobby._menu.get_node("%Island"))
	_press_on_card(lobby._menu._card, "Start here")
	await process_frame
	check(lobby._menu == null and lobby.get_node("%Region").text == GameData.world().regions.desert.display_name and SaveManager.load_profile("ui_test").current_region == "desert", "the map sets where the hunt starts")
	lobby.open_menu("squad")
	lobby._menu._toggle("lynx")
	lobby._menu.closed.emit()
	await process_frame
	check(lobby._stage.warrior_id == "raccoon" and lobby.get_node("%Squad").get_child_count() == 2, "a change to the squad shows in the lobby")

	# Every warrior can be looked at, and put in the lobby or in the place of another one.
	var before: Array = profile.squad.duplicate()
	ShardUnlock.grant_warrior(profile, "barn_owl")
	lobby.open_menu("warriors")
	await process_frame
	var browser: Control = lobby._menu
	check(browser._list.get_child_count() == GameData.warriors().size(), "every warrior is on the list")
	browser._select("barn_owl")
	browser._put_in_slot(1)
	check(browser._stage.warrior_id == "barn_owl" and profile.squad == [before[0], "barn_owl"], "a warrior takes the place of another %s" % [profile.squad])
	browser._remove.pressed.emit()
	check(profile.squad == [before[0]], "and leaves again")
	browser._select(before[1])
	browser._add.pressed.emit()
	check(profile.squad == before and "joins" in browser._message.text, "and another one joins %s" % [profile.squad])
	profile.owned_warriors.erase("barn_owl")
	browser._select("barn_owl")
	browser._put_in_slot(0)
	check(profile.squad == before and not browser._add.visible, "a warrior the player does not own stays out")
	browser.closed.emit()
	await process_frame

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
	await _test_no_healing_in_a_fight(world)
	await _test_people(world)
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


func _press_on_card(card: Control, text: String) -> void:
	for button: Button in card.find_children("*", "Button", true, false):
		if button.text == text and not button.disabled:
			button.pressed.emit()
			return
	check(false, "the card has a button %s" % text)


## Another player can be tapped in the world and on both maps, and challenged or sent home from there.
func _test_people(world: Node) -> void:
	var worlds := HomeWithGuests.new()
	worlds.host.room.get_pass = func() -> Dictionary: return {"ok": false, "error": "rooms_not_set_up"}
	worlds.invites.set_process(false)
	world._meet_others(worlds)
	var told: Array[int] = []
	worlds.duel.tell.connect(func(who: int, message: StreamPeerBuffer) -> void: told.append_array([who, message.data_array[0]]))
	var ahead: Vector3 = -world._camera.global_basis.z
	var near: Vector3 = world._player.global_position + Vector3(ahead.x, 0.0, ahead.z).normalized() * 5.0
	near.y = world._streamer.ground_height(near)
	_arrive(worlds, 1, "Ben", "raccoon", near)
	_arrive(worlds, 2, "Cora", "barn_owl", world._player.global_position + Vector3(1500, 0, 0))
	for i in 30:
		await physics_frame
	var hud: Control = world._hud
	var body: Node3D = worlds.others().body_of(1)
	check(body != null and worlds.others().body_of(2) == null, "a friend nearby can be seen, and one far away cannot")
	var middle: Vector2 = world._camera.unproject_position(body.global_position + Vector3.UP)
	_tap(Vector2(20, 330))
	check(not hud.card.visible, "a tap on the ground opens nothing")
	_tap(middle)
	check(hud.card.visible and hud.card.about.title == "Ben" and "Level 7" in hud.card.about.text and "right here" in hud.card.about.text, "a tap on a friend opens their card")
	for i in 4:
		await process_frame
	await _check_buttons(hud, "a friend's card")
	check(root.get_visible_rect().encloses(hud.card.get_global_rect()) and hud.card.size.y < 330.0, "the card is only as big as it has to be %s" % hud.card.get_global_rect())
	check(hud.card.get_global_rect().get_center().distance_to(root.get_visible_rect().get_center()) < 3.0, "and in the middle")
	var clicks := [0]
	var count := func(_action: String) -> void: clicks[0] += 1
	hud.action_pressed.connect(count)
	_tap(hud.card.get_global_rect().get_center())
	check(clicks[0] == 0, "a tap on the card does not reach the world behind it")
	hud.action_pressed.disconnect(count)
	_press_on_card(hud.card, "Send home")
	check(worlds.sent_home.is_empty() and hud.card.visible, "nobody is sent home by accident")
	_press_on_card(hud.card, "Sure?")
	check(worlds.sent_home == [1] and not hud.card.visible, "the second tap does it")

	# From the map, however far away they are.
	world.open_menu("map")
	await process_frame
	var map: Control = world._menu
	var island: Control = map.get_node("%Island")
	island.look_at(island.marks.filter(func(mark: Dictionary) -> bool: return mark.kind == "hunter" and mark.id == 2)[0].at, 8.0)
	await process_frame
	_tap(island.get_global_rect().get_center())
	check(map._card.visible and map._card.about.title == "Cora" and "1.5 km away" in map._card.about.text and not map._nearby.visible, "a friend on the map can be tapped too")
	for i in 4:
		await process_frame
	check(map.get_node("%Side").get_global_rect().grow(2.0).encloses(map._card.get_global_rect()), "their card fits beside the map %s" % map._card.get_global_rect())
	map._card._close()
	check(map._nearby.visible, "without the card the ground nearby shows again")
	for i in 30:
		if not map._nearby._view.is_empty():
			break
		await process_frame
	map._nearby.queue_redraw()
	var dot: Dictionary = map._nearby.within_range(map._nearby._view.at, map._nearby._view.things).filter(func(thing: Dictionary) -> bool: return thing.kind == "hunter")[0]
	_tap(map._nearby.get_global_rect().position + (Vector2.ONE + dot.place) * map._nearby.size.x * 0.5)
	check(map._card.visible and map._card.about.title == "Ben", "and so can the dot of one nearby")
	_press_on_card(map._card, "Duel")
	check(world._menu == null and worlds.duel.state == Duel.ASKING and told == [1, Wire.ASK], "a challenge closes the map and reaches them %s" % [told])

	# The duel itself.
	var from := Wire.message(Wire.ANSWER)
	from.put_u8(Duel.YES)
	worlds.duel.on_message(1, _again(from))
	await process_frame
	from = Wire.message(Wire.READY)
	from.put_float(near.x)
	from.put_float(near.y)
	from.put_float(near.z)
	Wire.put_squad(from, {"standing": 2, "size": 3, "share": 0.5})
	worlds.duel.on_message(1, _again(from))
	await process_frame
	check(worlds.duel.state == Duel.COUNTING and world._ring != null and hud._versus.visible and not hud._shout.text.is_empty(), "a yes starts the countdown inside a ring")
	for i in 4:
		await process_frame
	await _check_buttons(hud, "a duel")
	check(not hud._versus.get_global_rect().intersects(hud._squad.card_rect(0)), "the rival's health keeps clear of the squad")
	world.open_menu("squad")
	world._eat()
	check(world._menu == null, "menus wait until the duel is over")
	var ring: float = Duel.rules().ring_radius_m
	check(world.can_stand_at(world._player.global_position) and not world.can_stand_at(worlds.duel.middle + Vector3(ring + 2.0, 0, 0)), "nobody walks out of the ring")
	hud._versus._press()
	check(worlds.duel.is_on(), "one tap does not give up")
	hud._versus._press()
	await process_frame
	check(worlds.duel.state == Duel.FREE and world._ring == null and not hud._versus.visible, "two taps do")
	worlds.queue_free()
	world._worlds = null
	await process_frame


## A message as it arrives on the other phone.
func _again(message: StreamPeerBuffer) -> StreamPeerBuffer:
	return Wire.open(message.data_array)


func _arrive(worlds: Worlds, id: int, called: String, warrior: String, at: Vector3) -> void:
	worlds.others().add(id, called, 7)
	for time: int in [1000, 1100]:
		worlds.others().heard(id, time, {"at": at, "yaw": 0.0, "stance": 0, "warrior": GameData.warriors().find(GameData.warrior(warrior)), "level": 6, "hp": 0.5})


## A finger on the screen, and off again.
func _tap(at: Vector2) -> void:
	for down: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = at
		touch.pressed = down
		root.push_input(touch)


## Two fingers and one finger on the map of the island.
func _test_map_fingers(island: Control) -> void:
	island.look_at(Vector2(0.5, 0.5), 1.0)
	var spot: Vector2 = island.size * Vector2(0.4, 0.6)
	var under: Vector2 = island.uv_at(spot)
	island.zoom_at(spot, 4.0)
	check(is_equal_approx(island.zoom, 4.0) and island.uv_at(spot).distance_to(under) < 0.001, "the map zooms in on the place between the fingers")
	var before: Vector2 = island.middle
	var middle: Vector2 = island.get_global_rect().get_center()
	var seen := []
	var note := func(kind: String, _id: Variant) -> void: seen.append(kind)
	island.picked.connect(note)
	for step in 3:
		var event: InputEvent = InputEventScreenTouch.new() if step != 1 else InputEventScreenDrag.new()
		event.position = middle + (Vector2(60, 0) if step > 0 else Vector2.ZERO)
		if step == 1:
			event.relative = Vector2(60, 0)
		else:
			event.pressed = step == 0
		root.push_input(event)
	check(island.middle.x < before.x and seen.is_empty(), "one finger moves it, without picking anything")
	for place: Vector2 in [Vector2(-40, 0), Vector2(40, 0)]:
		var touch := InputEventScreenTouch.new()
		touch.index = 0 if place.x < 0.0 else 1
		touch.position = middle + place
		touch.pressed = true
		root.push_input(touch)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = middle + Vector2(120, 0)
	drag.relative = Vector2(80, 0)
	root.push_input(drag)
	check(is_equal_approx(island.zoom, 8.0), "two fingers zoom %s" % island.zoom)
	for index in 2:
		var touch := InputEventScreenTouch.new()
		touch.index = index
		touch.position = middle
		root.push_input(touch)
	check(seen.is_empty(), "and pick nothing")
	island.picked.disconnect(note)
	for i in 20:
		island.zoom_at(Vector2.ZERO, 0.5)
	check(island.zoom == 1.0 and island.region_at(Vector2(0.02, 0.02)) == "" and island.region_at(Vector2(0.5, 0.72)) == "desert", "zoomed out it shows everything, sea and land")


## The Squad screen heals nobody while enemies are after the player, however long it stays open.
func _test_no_healing_in_a_fight(world: Node) -> void:
	var profile := SaveManager.current
	world._spawner.clear_all()
	world._fight_left = 0.0
	profile.owned_warriors.coyote.hp_ratio = 0.4
	profile.potions.health = 3
	var can_heal := func() -> bool:
		var open: Array = world._menu.find_children("*", "Button", true, false).filter(func(button: Button) -> bool:
			return not button.disabled and (button.text.begins_with("Feed") or button.text.begins_with("Potion")))
		return not open.is_empty()
	world.open_menu("squad")
	check(can_heal.call() and not world._menu.in_fight, "the squad can be healed when nobody is around")
	world.close_menu()
	var boar: Dictionary = world._spawner.spawn_normal("jungle", world._player.global_position + Vector3(3, 0, 0))
	for actor: Dictionary in world._actors:
		actor.aggressive = true
	world._update_actors(0.1)
	world._physics_process(0.1)
	check(world.is_fighting(), "an animal that comes for the player starts a fight")
	world.open_menu("squad")
	for i in 100: # Ten seconds: the animals lose interest meanwhile.
		world._physics_process(0.1)
	check(world.is_fighting() and world._menu.in_fight and not can_heal.call(), "no healing in the middle of a fight, even after waiting")
	world._menu._heal("coyote", "potion")
	check(profile.owned_warriors.coyote.hp_ratio == 0.4 and profile.potions.health == 3 and "fight" in world._menu.get_node("%Message").text, "and the screen says why")
	world.close_menu()
	world._spawner._remove(boar.id, "test")
	for i in 60:
		world._physics_process(0.1)
	world.open_menu("squad")
	check(not world.is_fighting() and can_heal.call(), "a while after the fight the squad can be healed again")
	world.close_menu()
	world._spawner.clear_all()
	await process_frame


## The test phase goes through the lobby too, and never mixes its save with the player's.
func _test_tester(normal_saves: String) -> void:
	SaveManager.save_dir = normal_saves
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

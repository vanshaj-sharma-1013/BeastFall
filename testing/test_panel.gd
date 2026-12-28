extends CanvasLayer
## Test phase only: the TEST button and its panel, added on top of the real world by test_phase.gd.
## Play as any warrior, go anywhere, call any animal, play any move, switch on cheats. Everything
## here reaches into the running world from outside; the game itself knows nothing about it.

const TestPhase := preload("res://testing/test_phase.gd")
const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const FogMap := preload("res://systems/fog_of_war_map.gd")
const GraphicsSettings := preload("res://systems/graphics_settings.gd")
const Messages := preload("res://ui/messages.gd")
const CAMERAS := {"Normal": Vector3.ZERO, "Close": Vector3(0, 1.9, 3.6), "Far": Vector3(0, 7, 15)}

## The switches on the Cheats and Animals tabs.
var cheats := {"safe": false, "stamina": false, "cooldowns": false, "ghost": false, "calm": false, "empty": false}

var _world: Node3D
var _player: Node3D
var _settings := TestPhase.settings()
var _open_button := Messages.button("TEST", toggle_panel)
var _look_area := Control.new()
var _panel := PanelContainer.new()
var _tabs := TabContainer.new()
var _info := Messages.label("")
var _map: FogMap
var _speed := 1.0
var _slow := 1.0
var _camera := Vector3.ZERO
var _group_size := 0 # 0 rolls it like the game does.
## The real values of the rules changed below: [table, key, value].
var _real_rules: Array[Array] = []


func _ready() -> void:
	name = "TestPanel"
	layer = 5
	process_priority = 100 # After the world has placed its camera.
	_world = get_parent()
	_player = _world._player
	_player.health.can_be_hit = func() -> bool: return not cheats.safe and not _player.is_dodging()
	var page := Control.new()
	page.theme = _make_theme()
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	page.offset_left = Messages.notch_inset(get_viewport())
	page.offset_right = -page.offset_left

	page.add_child(_open_button)
	_open_button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 12)
	page.add_child(_info)
	_info.add_theme_font_size_override("font_size", 14)
	_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_info.position += Vector2(235, -58)

	# While the panel is open, dragging on the picture beside it turns the camera.
	_look_area.set_anchors_preset(Control.PRESET_FULL_RECT)
	_look_area.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_world._look(event.relative))
	page.add_child(_look_area)
	page.add_child(_panel)
	_panel.anchor_left = 0.56
	_panel.anchor_right = 1.0
	_panel.anchor_bottom = 1.0
	var column := VBoxContainer.new()
	_panel.add_child(column)
	var title := Messages.label("Test phase", true)
	title.add_theme_font_size_override("font_size", 24)
	Messages.row(column, [title, Messages.button("Close", toggle_panel)])
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_tabs)
	_fill_warriors(_tab("Warriors"))
	_fill_moves(_tab("Moves"))
	_fill_maps()
	_fill_animals(_tab("Animals"))
	_fill_cheats(_tab("Cheats"))
	_fill_view(_tab("View"))
	_tabs.tab_changed.connect(func(_index: int) -> void: _refresh_map())
	_show_panel(false)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	for rule in _real_rules:
		rule[0][rule[1]] = rule[2]


func _process(_delta: float) -> void:
	_open_button.visible = _world._menu == null and not _panel.visible
	_player.speed_scale = _speed
	if cheats.stamina:
		_player.stamina = float(GameData.energy().stamina.max)
	if cheats.cooldowns:
		_player._cooldowns.clear()
	if not _world._hitstop_busy:
		Engine.time_scale = _slow
	if _camera != Vector3.ZERO:
		var camera: Camera3D = _world._camera
		camera.position = _camera
		camera.global_position.y = maxf(camera.global_position.y, _world._streamer.ground_height(camera.global_position) + 0.4)
	if _info.visible:
		_info.text = info_line() if _world._menu == null else ""


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_T and _world._menu == null:
		toggle_panel()


func toggle_panel() -> void:
	_show_panel(not _panel.visible)


## Animals leave the player alone while the panel is open.
func _show_panel(shown: bool) -> void:
	_panel.visible = shown
	_look_area.visible = shown
	_world._hud.visible = not shown
	_world._camera.h_offset = 1.6 if shown else 0.0 # Keeps the warrior in the free half.
	_apply_rules()
	_refresh_map()


# --- What the buttons do ---------------------------------------------------------------------------

func play_as(id: String) -> void:
	TestPhase.put_in_squad(SaveManager.current, id)
	_world._store_hp()
	SaveManager.current.owned_warriors[id].hp_ratio = 1.0
	_world._activate_warrior(id)


func set_warrior_level(level: int) -> void:
	SaveManager.current.owned_warriors[_player.warrior_id].level = level
	play_as(_player.warrior_id)


func play_move(move: String) -> void:
	if move == "ko":
		_player.play_combat("ko")
		await get_tree().create_timer(3.5).timeout
		if is_instance_valid(_player) and not _player.is_ko():
			_player._tree.set(_player.LIFE, "up")
	elif move == "dodge":
		_player.try_dodge()
	elif move == "jump":
		_player.try_jump()
	else:
		_player.play_combat(move)


## Goes to a spot on the map (0..1 each way). From water, lava or rock it moves towards the middle of
## the island until there is ground to stand on.
func go_to(uv: Vector2) -> void:
	var at: Vector3 = _world._streamer.sampler.at_uv(uv)
	var inland := -Vector3(at.x, 0, at.z).normalized() * 6.0
	while not cheats.ghost and not _world.can_stand_at(at) and Vector2(at.x, at.z).length() > 6.0:
		at += inland
	_world.place_player(at)
	_refresh_map()


## Calls a group of one species. It appears in front of the warrior.
func call_animals(species: String) -> void:
	var spawner: Node = _world._spawner
	var many: int = _group_size if _group_size > 0 else GameData.roll(GameData.world().wildlife.normal.group_size, spawner.rng)
	var members := {}
	for i in many:
		members["m%d" % i] = false
	spawner._register({"type": "normal", "species": species, "position": _spot_ahead(), "members": members, "sizes": spawner.roll_sizes(members.keys())})


func call_pack(leader_id: String) -> void:
	_world._spawner.spawn_pack(leader_id, _spot_ahead())


func set_cheat(cheat: String, on: bool) -> void:
	cheats[cheat] = on
	_apply_rules()


## Changes the rules in memory only, and puts them back when the switch goes off.
func _apply_rules() -> void:
	var wildlife: Dictionary = GameData.world().wildlife
	var calm: bool = cheats.calm or _panel.visible
	_rule(wildlife, "aggro_range_m", 0.0, calm)
	_rule(wildlife, "give_up_range_m", 0.0, calm)
	_rule(wildlife.normal, "max_active", 0, cheats.empty)
	_rule(wildlife.packs, "max_active", 0, cheats.empty)
	_rule(GameData.combat().movement, "max_climb_deg", 89.9, cheats.ghost)
	_player.can_stand_at = Callable() if cheats.ghost else _world.can_stand_at


func _rule(table: Dictionary, key: String, value: Variant, on: bool) -> void:
	var changed := _real_rules.filter(func(rule: Array) -> bool: return is_same(rule[0], table) and rule[1] == key)
	if on and changed.is_empty():
		_real_rules.append([table, key, table[key]])
		table[key] = value
	elif not on and not changed.is_empty():
		table[key] = changed[0][2]
		_real_rules = _real_rules.filter(func(rule: Array) -> bool: return not (is_same(rule[0], table) and rule[1] == key))


func _spot_ahead() -> Vector3:
	var ahead: Vector3 = -_world._pivot.global_basis.z
	ahead.y = 0.0
	ahead = ahead.normalized() * float(_settings.spawn_distance_m)
	for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.8, -1.8, PI]:
		var spot: Vector3 = _player.global_position + ahead.rotated(Vector3.UP, turn)
		if _world.can_stand_at(spot):
			return spot
	return _player.global_position


func info_line() -> String:
	var at := _player.global_position
	return "%s   x %d, z %d, height %d m   %s Lv %d\n%d fps   %d draws   %d MB video   graphics %s" % [
			GameData.world().regions[SaveManager.current.current_region].display_name, at.x, at.z, at.y, GameData.warrior(_player.warrior_id).display_name, _player.level,
			Engine.get_frames_per_second(), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, GraphicsSettings.level()]


## The info line plus the phone's name, ready to paste into a message about a problem.
func copy_details() -> void:
	DisplayServer.clipboard_set("%s\n%s, %s, %s, memory %d MB, screen %s" % [info_line(), OS.get_model_name(), OS.get_name(),
			RenderingServer.get_video_adapter_name(), OS.get_memory_info().physical / 1048576, DisplayServer.window_get_size()])


# --- The panel ---------------------------------------------------------------------------------------

func _fill_warriors(list: Control) -> void:
	list.add_child(Messages.label("Tap a warrior to play as it.", true))
	var buttons: Array[Button] = []
	for entry: Dictionary in GameData.warriors():
		var note: String = _settings.notes.get(entry.id, "" if ResourceLoader.exists(entry.glb_path) else "no model yet, simple body")
		buttons.append(_choice_button("%s\n%s" % [entry.display_name, note if not note.is_empty() else "%s, %s" % [entry.category, entry.rarity]], play_as.bind(entry.id)))
		buttons[-1].button_pressed = entry.id == _player.warrior_id
	_grid(list, 2, buttons)
	_choices(list, "Warrior level", _settings.levels.map(func(level: float) -> Array: return [str(int(level)), int(level)]), set_warrior_level, -1)


func _fill_moves(list: Control) -> void:
	var clips := load(GameData.table("roster_manifest").rig.clip_library) as AnimationLibrary
	list.add_child(Messages.label("Plays the move on the spot. Moves marked * are stand-ins until their Mixamo file is added.", true))
	var buttons: Array[Button] = []
	for move: String in GameData.table("roster_manifest").animation_sets.biped_shared.combat + ["dodge", "jump"]:
		var stand_in: bool = clips.has_animation(move) and clips.get_animation(move).get_meta("from", "") == "stand-in"
		buttons.append(Messages.button(move.capitalize() + ("*" if stand_in else ""), play_move.bind(move)))
	_grid(list, 3, buttons)


func _fill_maps() -> void:
	var list := VBoxContainer.new()
	list.name = "Maps"
	_tabs.add_child(list)
	var buttons: Array[Button] = []
	for region: String in GameData.world().region_order:
		buttons.append(Messages.button(GameData.world().regions[region].display_name, func() -> void:
			_world.travel_to(region)
			_refresh_map()))
	_grid(list, 3, buttons)
	list.add_child(Messages.label("Or tap the map to go right there.", true))
	_map = FogMap.new()
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_child(_map)
	_map.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var uv: Vector2 = (event.position - _map._map.position) / _map._map.size
			if Rect2(0, 0, 1, 1).has_point(uv):
				go_to(uv))


func _refresh_map() -> void:
	if _map != null and _map.is_visible_in_tree():
		var sampler: RefCounted = _world._streamer.sampler
		_map.show_profile(SaveManager.current, sampler, sampler.to_uv(_player.global_position.x, _player.global_position.z))
		for badge: Button in _map._badges.values():
			badge.hide() # The buttons above do the same without covering the map.


func _fill_animals(list: Control) -> void:
	_choices(list, "How many", [["Random", 0], ["1", 1], ["2", 2], ["3", 3], ["4", 4]], func(many: int) -> void: _group_size = many, 0)
	_grid(list, 3, [_switch("Ignore me", "calm"), _switch("No new ones", "empty"),
			Messages.button("Clear all", func() -> void: _world._spawner.clear_all("test"))])
	list.add_child(Messages.label("Tap an animal to call it. They wait until this panel is closed.", true))
	var buttons: Array[Button] = []
	for id: String in GameData.world().wildlife.species:
		buttons.append(Messages.button(String(GameData.world().wildlife.species[id].display_name).trim_prefix("Wild "), call_animals.bind(id)))
	_grid(list, 3, buttons)
	list.add_child(Messages.label("Or a full pack with its leader:", true))
	var leaders: Array[Button] = []
	for entry: Dictionary in GameData.warriors():
		leaders.append(Messages.button(entry.display_name, call_pack.bind(entry.id)))
	_grid(list, 3, leaders)


func _fill_cheats(list: Control) -> void:
	_grid(list, 2, [_switch("Can't be hurt", "safe"), _switch("Endless stamina", "stamina"),
			_switch("No cooldowns", "cooldowns"), _switch("Walk through anything", "ghost")])
	_choices(list, "Speed", _settings.speeds.map(func(speed: float) -> Array: return ["%dx" % speed, speed]), func(speed: float) -> void: _speed = speed, 1.0)
	_choices(list, "Player level", _settings.levels.map(func(level: float) -> Array: return [str(int(level)), int(level)]),
			func(level: int) -> void: SaveManager.current.level = level, SaveManager.current.level)
	_grid(list, 2, [
		Messages.button("Heal", func() -> void: _player.set_hp_ratio(1.0)),
		Messages.button("Knock me out", func() -> void:
			if not _player.is_ko():
				_player.set_hp_ratio(0.0)
				_player.health.died.emit(null)),
		Messages.button("+10,000 coins", func() -> void: SaveManager.current.coins += 10000),
		Messages.button("+50 meat", func() -> void: SaveManager.current.meat += 50),
		Messages.button("Start over", func() -> void: TestPhase.open_world(get_tree(), true)),
		Messages.button("Leave test mode", func() -> void: TestPhase.leave(get_tree())),
	])


func _fill_view(list: Control) -> void:
	_choices(list, "Slow motion", _settings.slow_motion.map(func(rate: float) -> Array: return ["Off" if rate >= 1.0 else "%sx" % rate, rate]), func(rate: float) -> void: _slow = rate, 1.0)
	_choices(list, "Camera", CAMERAS.keys().map(func(id: String) -> Array: return [id, CAMERAS[id]]), func(at: Vector3) -> void: _camera = at, Vector3.ZERO)
	var levels: Array = [["Auto", GraphicsSettings.AUTO]]
	for id: String in GraphicsSettings.rules().presets:
		levels.append([GraphicsSettings.rules().presets[id].display_name, id])
	_choices(list, "Graphics", levels, func(id: String) -> void:
		GraphicsSettings.choose(id)
		_world.apply_graphics(GraphicsSettings.preset()), GraphicsSettings.choice())
	var info := Messages.button("Info line", func() -> void: _info.visible = not _info.visible)
	info.toggle_mode = true
	info.button_pressed = true
	_grid(list, 2, [info, Messages.button("Copy details", copy_details)])
	list.add_child(Messages.label("Drag on the picture beside this panel to look around the warrior. Copy details puts the place, frame rate and phone on the clipboard, to paste into a message.", true))


func _tab(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	return list


func _grid(list: Control, columns: int, buttons: Array) -> void:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var group := ButtonGroup.new()
	for button: Button in buttons:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 58)
		button.mouse_filter = Control.MOUSE_FILTER_PASS # So the list also scrolls when dragged on a button.
		if button.has_meta("one_of"):
			button.button_group = group
		grid.add_child(button)
	list.add_child(grid)


## A row of buttons of which one is lit.
func _choices(list: Control, title: String, options: Array, action: Callable, current: Variant) -> void:
	list.add_child(Messages.label(title))
	var buttons: Array[Button] = []
	for option: Array in options:
		buttons.append(_choice_button(option[0], action.bind(option[1])))
		buttons[-1].button_pressed = option[1] == current
	_grid(list, options.size(), buttons)


func _choice_button(text: String, action: Callable) -> Button:
	var button := Messages.button(text, action)
	button.toggle_mode = true
	button.set_meta("one_of", true)
	return button


func _switch(text: String, cheat: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.toggled.connect(func(on: bool) -> void: set_cheat(cheat, on))
	return button


func _make_theme() -> Theme:
	var look: Theme = preload("res://ui/theme.tres").duplicate()
	for state: String in ["normal", "hover", "disabled"]: # Narrow buttons, because there are many.
		look.set_stylebox(state, "Button", look.get_stylebox(state, "IconButton"))
	var lit: StyleBox = look.get_stylebox("hover_pressed", "Button").duplicate()
	lit.content_margin_left = 8.0
	lit.content_margin_right = 8.0
	look.set_stylebox("pressed", "Button", lit) # A switch that is on is lit.
	look.set_stylebox("hover_pressed", "Button", lit)
	for kind: String in ["Button", "TabContainer"]:
		look.set_font_size("font_size", kind, 15)
	look.set_stylebox("panel", "TabContainer", StyleBoxEmpty.new())
	for state: String in ["tab_selected", "tab_unselected", "tab_hovered"]:
		var tab: StyleBox = look.get_stylebox(state, "TabContainer").duplicate()
		tab.content_margin_left = 10.0
		tab.content_margin_right = 10.0
		look.set_stylebox(state, "TabContainer", tab)
	return look

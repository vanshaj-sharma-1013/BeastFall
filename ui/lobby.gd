extends Control
## The home screen between the login and the world: the squad's warrior on its platform, what the player
## has, the menus, and the button that starts the hunt.

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const Progression := preload("res://systems/progression.gd")
const GraphicsSettings := preload("res://systems/graphics_settings.gd")
const Session := preload("res://online/session.gd")
const CloudSave := preload("res://online/cloud_save.gd")
const Doorbell := preload("res://online/doorbell.gd")
const HeroStage := preload("res://ui/hero_stage.gd")
const Messages := preload("res://ui/messages.gd")
const Question := preload("res://ui/question.gd")
const WORLD_SCENE := "res://world/exploration.tscn"
const LOGIN_SCENE := "res://ui/login_starter.tscn"
## The buttons on the left, in this order. The drawing on each is ui/art/icons/<key>.svg. The screens
## open on top of the lobby and send "closed", like in the world (see world/exploration.gd).
const MENUS := {
	"map": ["World Map", "res://ui/world_map.tscn"],
	"squad": ["Squad", "res://ui/squad_builder.tscn"],
	"warriors": ["Warriors", "res://ui/warrior_browser.tscn"],
	"camp": ["Camp", "res://ui/shop_raid.tscn"],
	"friends": ["Friends", "res://ui/friends.tscn"],
}
## The test phase starts the world in its own way. Without the "testing" folder this does nothing.
const TEST_PHASE := "res://testing/test_phase.gd"

var _profile: Dictionary
## The squad as its faces are shown. Whoever leads it comes first in the save, but keeps its place here.
var _faces: Array[String] = []
var _menu: Control
var _leaving := false
var _cloud: CloudSave
## Friends can reach the player here too. Null while the player is not online.
var _doorbell: Doorbell
var _question := Question.new()
var _asked: Dictionary = {}

@onready var _stage: HeroStage = %Stage
@onready var _page: Control = %Page


func _ready() -> void:
	_profile = SaveManager.ensure_current()
	Engine.max_fps = int(GraphicsSettings.preset().max_fps)
	var notch := Messages.notch_inset(get_viewport())
	$Margin.offset_left = notch
	$Margin.offset_right = -notch
	for menu: String in MENUS:
		%Menus.add_child(_big_button(MENUS[menu][0], menu, open_menu.bind(menu)))
	%Tools.add_child(Messages.menu_button("Graphics", "graphics", _next_graphics))
	%Tools.add_child(Messages.menu_button("Account", "account", _to_login))
	%HuntButton.pressed.connect(_hunt)
	_refresh()
	_arrive()
	_go_online()


## The same saving as in the world, so what is bought here is safe too, and invites from friends.
func _go_online() -> void:
	if not Session.online or _profile.account_id != Session.account_id:
		return
	_cloud = CloudSave.new()
	_cloud.taken_over.connect(_to_login.bind("You are playing on another device now."))
	_cloud.session_ended.connect(_to_login.bind("Please log in again."))
	add_child(_cloud)
	_cloud.soon()
	_page.add_child(_question)
	_question.answered.connect(func(accepted: bool) -> void: _doorbell.invites.answer(_asked, accepted))
	var invites := Messages.count_on(%Menus.get_child(MENUS.keys().find("friends")))
	_doorbell = Doorbell.new()
	_doorbell.closed.connect(func(reason: String) -> void:
		if Doorbell.Room.SIGNED_OUT.has(reason):
			_to_login(Doorbell.Room.SIGNED_OUT[reason]))
	_doorbell.rang.connect(func(called: String) -> void:
		_say("%s is here. Opening your world..." % called)
		_hunt())
	_doorbell.invites.said.connect(_say)
	_doorbell.invites.changed.connect(func() -> void: Messages.set_count(invites, _doorbell.invites.count()))
	_doorbell.invites.go_wanted.connect(func(called: String) -> void:
		Doorbell.Invites.destination = called
		_hunt())
	add_child(_doorbell)


func _process(_delta: float) -> void:
	var asked := _doorbell.invites.question() if _doorbell != null else {}
	if not is_same(asked, _asked):
		_asked = asked
		if asked.is_empty():
			_question.hide()
		else:
			_question.ask(asked.text, asked.accept, "Not now")


# --- What is shown ------------------------------------------------------------

func _refresh() -> void:
	%PlayerName.text = _profile.display_name if not _profile.display_name.is_empty() else "Hunter"
	%Level.text = "Level %d" % _profile.level
	%Xp.value = float(_profile.xp) / maxi(1, Progression.player_xp_to_next(_profile.level))
	%Coins.text = str(_profile.coins)
	%Meat.text = str(_profile.meat)
	var regions: Dictionary = GameData.world().regions
	%Region.text = regions[_profile.current_region].display_name if regions.has(_profile.current_region) else ""
	var kept := _faces.filter(func(id: String) -> bool: return id in _profile.squad)
	kept.append_array(_profile.squad.filter(func(id: String) -> bool: return id not in kept))
	_faces.assign(kept)
	%HuntButton.disabled = _faces.is_empty()
	%Hero.visible = not _faces.is_empty()
	_stage.visible = not _faces.is_empty()
	if not _faces.is_empty():
		_show_leader(_profile.squad[0])


func _show_leader(id: String) -> void:
	var entry := GameData.warrior(id)
	var state: Dictionary = _profile.owned_warriors[id]
	_stage.show_warrior(id, state.level)
	%HeroName.text = entry.display_name
	%HeroRank.text = "%s  •  %s" % [String(entry.rarity).capitalize(), String(entry.category).capitalize()]
	%HeroRank.add_theme_color_override("font_color", Messages.RARITY_COLORS[entry.rarity])
	%HeroLevel.text = "Level %d" % state.level
	%HeroHealth.value = state.hp_ratio
	%HeroHealthText.text = "Knocked out" if state.hp_ratio <= 0.0 else "%d%% health" % ceili(state.hp_ratio * 100.0)
	var kind: Dictionary = GameData.combat().categories[entry.category]
	%HeroStrong.text = "Strong against %s" % " and ".join(kind.strong_vs.map(func(name_: String) -> String: return name_.capitalize()))
	%HeroWeak.text = "Weak against %s" % " and ".join(kind.weak_vs.map(func(name_: String) -> String: return name_.capitalize()))
	Messages.clear(%Squad)
	for member in _faces:
		%Squad.add_child(_face_button(member, member == id))


## The first warrior of the squad is the one who enters the world.
func _lead_with(id: String) -> void:
	if id == _profile.squad[0]:
		return
	_profile.squad.erase(id)
	_profile.squad.push_front(id)
	_save()
	_show_leader(id)


func _face_button(id: String, lit: bool) -> Button:
	var node := Messages.button("", _lead_with.bind(id))
	node.name = id
	node.custom_minimum_size = Vector2(66, 66)
	if lit:
		node.add_theme_stylebox_override("normal", get_theme_stylebox("hover_pressed", "Button"))
		node.add_theme_stylebox_override("hover", get_theme_stylebox("hover_pressed", "Button"))
	var face := Messages.portrait(GameData.warrior(id).display_name, id, 48.0)
	face.add_theme_stylebox_override("panel", StyleBoxEmpty.new()) # The button is the frame.
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 7)
	if _profile.owned_warriors[id].hp_ratio <= 0.0:
		face.modulate = Color(0.45, 0.45, 0.45)
	node.add_child(face)
	return node


func _big_button(text: String, icon_name: String, action: Callable) -> Button:
	var node := Messages.button(text, action)
	node.icon = Messages.icon(icon_name)
	node.alignment = HORIZONTAL_ALIGNMENT_LEFT
	node.custom_minimum_size = Vector2(212, 60)
	node.add_theme_font_override("font", get_theme_font("font", "TitleLabel"))
	node.add_theme_font_size_override("font_size", 23)
	node.add_theme_constant_override("h_separation", 14)
	return node


## Everything slides into place, and the big button goes on glowing.
func _arrive() -> void:
	for part: Array in [[%Player, Vector2(-60, 0)], [%Menus, Vector2(-90, 0)], [%Purse, Vector2(60, 0)], [%Hero, Vector2(90, 0)], [%Squad, Vector2(0, 60)], [%Start, Vector2(90, 0)]]:
		var node: Control = part[0]
		node.modulate.a = 0.0
		node.offset_transform_enabled = true
		node.offset_transform_position = part[1]
		var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_property(node, "modulate:a", 1.0, 0.45)
		tween.tween_property(node, "offset_transform_position", Vector2.ZERO, 0.55)
	var glow := create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	glow.tween_property(%HuntButton, "self_modulate", Color(1.14, 1.1, 1.02), 0.9)
	glow.tween_property(%HuntButton, "self_modulate", Color.WHITE, 0.9)


# --- Buttons ------------------------------------------------------------------

func open_menu(menu: String) -> void:
	if _menu != null or _leaving:
		return
	_menu = (load(MENUS[menu][1]) as PackedScene).instantiate()
	if menu == "map":
		var center: Array = GameData.world().regions.get(_profile.current_region, {}).get("center", [-1.0, -1.0])
		_menu.player_uv = Vector2(center[0], center[1])
		_menu.travel_text = "Start here"
		_menu.travel_requested.connect(_travel_to)
	elif menu == "friends" and _doorbell != null:
		_menu.invites = _doorbell.invites
	_menu.closed.connect(close_menu)
	add_child(_menu)
	var margin: Control = _menu.get_node("Margin")
	margin.offset_left = $Margin.offset_left
	margin.offset_right = $Margin.offset_right
	for part: Control in [$Backdrop, _stage, _page]: # Nothing to draw behind a menu that fills the screen.
		part.hide()


func close_menu() -> void:
	if _menu == null:
		return
	_menu.queue_free()
	_menu = null
	for part: Control in [$Backdrop, _stage, _page]:
		part.show()
	_save()
	_refresh()


## The world opens in the region that is picked on the map.
func _travel_to(region: String) -> void:
	close_menu()
	_profile.current_region = region
	_save()
	_refresh()


func _hunt() -> void:
	if _leaving or _faces.is_empty():
		return
	_leaving = true
	_save()
	if _test_phase() != null:
		_test_phase().open_world(get_tree())
	else:
		Messages.open_slow_scene(get_tree(), WORLD_SCENE, "Entering the %s" % %Region.text)


## Logging out, and logging in with Google, are on the login screen.
func _to_login(why := "") -> void:
	if _leaving:
		return
	_leaving = true
	_save()
	if _test_phase() != null:
		_test_phase().leave(get_tree())
		return
	Session.notice = why
	SaveManager.current = {}
	Messages.open_slow_scene(get_tree(), LOGIN_SCENE)


## Steps through Auto, Low, Medium and High, like the button in the world.
func _next_graphics() -> void:
	var order: Array = [GraphicsSettings.AUTO] + GraphicsSettings.rules().presets.keys()
	GraphicsSettings.choose(order[(order.find(GraphicsSettings.choice()) + 1) % order.size()])
	Engine.max_fps = int(GraphicsSettings.preset().max_fps)
	var shown: String = GraphicsSettings.rules().presets[GraphicsSettings.level()].display_name
	_say("Graphics: %s" % (shown + " (auto)" if GraphicsSettings.choice() == GraphicsSettings.AUTO else shown))


func _say(text: String) -> void:
	%Note.text = text
	%Note.modulate.a = 1.0
	create_tween().tween_property(%Note, "modulate:a", 0.0, 0.5).set_delay(2.0)


func _save() -> void:
	var result := SaveManager.save_current()
	if not result.ok:
		push_error("Saving failed: %s" % result.error)
	elif _cloud != null:
		_cloud.soon()


func _test_phase() -> GDScript:
	var script: GDScript = load(TEST_PHASE) if ResourceLoader.exists(TEST_PHASE) else null
	return script if script != null and script.is_on() else null

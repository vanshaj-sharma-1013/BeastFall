extends Node3D
## Open-world scene: moves the player, runs wildlife bodies and AI, and connects the HUD
## and overlay screens to the game systems.

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const EconomyShop := preload("res://systems/economy_shop.gd")
const Progression := preload("res://systems/progression.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const FogMap := preload("res://systems/fog_of_war_map.gd")
const Spawner := preload("res://systems/wildlife_spawner.gd")
const PvpLoot := preload("res://systems/pvp_loot.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const Vegetation := preload("res://world/vegetation.gd")
const Horizon := preload("res://world/horizon.gd")
const GraphicsSettings := preload("res://systems/graphics_settings.gd")
const ViewZoom := preload("res://systems/view_zoom.gd")
const CombatSystem := preload("res://world/combat_system.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const ActionQueue := preload("res://characters/action_queue.gd")
const Hunt := preload("res://world/hunt.gd")
const Session := preload("res://online/session.gd")
const CloudSave := preload("res://online/cloud_save.gd")
const Worlds := preload("res://online/worlds.gd")
const Duel := preload("res://online/duel.gd")
const Ring := preload("res://world/ring.gd")
const Hud := preload("res://ui/hud.gd")
const Messages := preload("res://ui/messages.gd")
const LoadingScreen := preload("res://ui/loading_screen.gd")
const MENUS := {
	"map": "res://ui/world_map.tscn",
	"squad": "res://ui/squad_builder.tscn",
	"camp": "res://ui/shop_raid.tscn",
	"friends": "res://ui/friends.tscn",
}
const LOGIN_SCENE := "res://ui/login_starter.tscn"
const LOBBY_SCENE := "res://ui/lobby.tscn"
const AUTOSAVE_S := 20.0
const NPC_RANGE_M := 4.0
## A friend this close is easy to see, so the compass leaves them out.
const FRIEND_NEAR_M := 25.0
## A tap this many screen units beside another player still means them.
const TAP_REACH := 42.0
const REVIVE_RATIO := 0.5
## Camera position behind the player at 100% zoom (see systems/view_zoom.gd), and how far it can tilt up and down (radians).
const CAMERA_OFFSET := Vector3(0, 2.7, 4.8)
const LOOK_UP_LIMIT := 0.45
const LOOK_DOWN_LIMIT := -0.6
## Direction of the sun. The shadows painted into the ground map were baked for this direction.
const TO_SUN := Vector3(-0.461, 0.669, 0.583)

var _profile: Dictionary
## Animals and pack leaders in this player's own world.
var _hunt := Hunt.new()
var _hunter: Dictionary = {}
## Friends, and whose world this is. Null when the player is not online.
var _worlds: Worlds
var _cloud: CloudSave
var _actors: Array[Dictionary]:
	get:
		return _worlds.visit.herd.actors if _is_visiting() else _hunt.actors
var _npcs: Array[Dictionary] = []
var _near_npc := ""
var _prompt_kind := ""
var _question: Dictionary = {}
var _menu: Control
var _leaving := false
var _loading := LoadingScreen.new()
var _mist: MultiMeshInstance3D
var _mist_center := Vector3.INF
var _autosave := AUTOSAVE_S
var _graphics: Dictionary = {}
var _fps_check := 0.0
var _render_scale := 1.0
var _hitstop_busy := false
var _actions := ActionQueue.new()
## The squad's models, kept loaded so a swap does not make the phone stutter.
var _squad_models: Dictionary = {}
## Seconds until a fight counts as over. It stands still while a menu is open: enemies leave a player in a
## menu alone, and waiting there must not be a way to heal in the middle of a fight.
var _fight_left := 0.0
## The line around a duel.
var _ring: Ring

@onready var _streamer: ChunkStreamer = $ChunkStreamer
@onready var _player: Warrior = $Player
@onready var _pivot: Node3D = $CameraPivot
@onready var _spawner: Spawner = $WildlifeSpawner
@onready var _hud: Hud = $Overlay/Hud
@onready var _vegetation: Vegetation = $Vegetation
@onready var _horizon: Horizon = $Horizon
@onready var _sun: DirectionalLight3D = $Sun
## How far the camera is, compared with 100% zoom. Follows the fingers smoothly.
var _zoomed := ViewZoom.distance_scale()

@onready var _camera: Camera3D = $CameraPivot/Camera3D
@onready var _cover: ColorRect = $Overlay/Cover
@onready var _combat: CombatSystem = $Combat


func _ready() -> void:
	_profile = SaveManager.ensure_current()
	_sun.basis = Basis.looking_at(-TO_SUN)
	apply_graphics(GraphicsSettings.preset())
	_player.can_stand_at = can_stand_at
	_player.slide = _vegetation.obstacles.slide
	_player.ground_height = _streamer.ground_height
	_player.water_y = _streamer.sampler.sea_y
	_player.combat = _combat
	_combat.can_stand_at = _animal_can_stand_at
	_combat.ground_height = _streamer.ground_height
	_combat.hit_landed.connect(_on_hit_landed)
	_hunter = {"node": _player, "health": _player.health, "away": false}
	_hunt.fighters.append(_hunter)
	_hunt.combat = _combat
	_hunt.rng = _spawner.rng
	_hunt.can_stand_at = _animal_can_stand_at
	_hunt.ground_height = _streamer.ground_height
	_hunt.slide = _animal_slide
	_hunt.defeated.connect(_on_defeated)
	add_child(_hunt)
	_player.knocked_out.connect(_on_player_knocked_out)
	_player.resting_hurt.connect(_on_resting_hurt)
	_spawner.encounter_spawned.connect(_on_encounter_spawned)
	_spawner.encounter_removed.connect(_on_encounter_removed)
	_spawner.rewards_granted.connect(_on_rewards_granted)
	_hud.action_pressed.connect(_on_action)
	_hud.menu_requested.connect(open_menu)
	_hud.look_dragged.connect(_look)
	_hud.prompt_answered.connect(_on_prompt_answered)
	_hud.pinched.connect(_on_pinched)
	_hud.tapped.connect(_on_tapped)
	_hud.gave_up.connect(func() -> void: _worlds.duel.quit())
	_hud.pinch_ended.connect(ViewZoom.keep)
	var notch := Messages.notch_inset(get_viewport())
	_hud.offset_left = notch
	_hud.offset_right = -notch
	_cover.add_child(_loading)
	_mist = FogMap.create_mist()
	add_child(_mist)
	_spawn_npcs()
	_activate_warrior(_first_able_warrior())
	travel_to(_profile.current_region)
	_go_online()


## Saves in the cloud and friends, for whoever signed in with a server. Alone otherwise.
func _go_online() -> void:
	if not Session.online or _profile.account_id != Session.account_id:
		return
	_cloud = CloudSave.new()
	_cloud.taken_over.connect(_leave_to_login.bind("You are playing on another device now."))
	_cloud.session_ended.connect(_leave_to_login.bind("Please log in again."))
	add_child(_cloud)
	_meet_others(Worlds.new())


## Whose world this is, friends who visit, and duels with them.
func _meet_others(worlds: Worlds) -> void:
	_worlds = worlds
	_worlds.player = _player
	_worlds.combat = _combat
	_worlds.is_away = func() -> bool: return _menu != null or _cover.visible or _is_dueling()
	_worlds.level = _profile.level
	_worlds.said.connect(_hud.notify)
	_worlds.set_out.connect(close_menu)
	_worlds.moved.connect(_go_to)
	_worlds.earned.connect(_on_earned)
	_worlds.pack_seen.connect(_announce_pack)
	_worlds.signed_out.connect(_leave_to_login)
	_worlds.changed.connect(func() -> void: _hud.show_invites(_worlds.invites.count()))
	var shared := _worlds.host.hunt
	shared.hunt = _hunt
	shared.spawner = _spawner
	shared.streamer = _streamer
	shared.obstacles = _vegetation.obstacles
	shared.open_regions = _profile.unlocked_regions
	var duel := _worlds.duel
	duel.is_busy = func() -> bool: return _menu != null or _cover.visible or _player.is_ko()
	duel.has_arrived = func() -> bool: return _menu == null and not _cover.visible
	duel.own_squad = _squad_condition
	duel.drop = func(how: String) -> Array[Dictionary]: return PvpLoot.drop(_profile, how, _spawner.rng)
	duel.called_over.connect(_on_called_over)
	duel.changed.connect(_on_duel_changed)
	duel.won.connect(_on_duel_won)
	duel.lost.connect(_on_duel_lost)
	add_child(_worlds)


## In a friend's world the animals come from the friend's phone, and this player's own ones rest.
func _is_visiting() -> bool:
	return _worlds != null and _worlds.is_visiting()


## Friends are here, and hunt the same animals.
func _is_hosting() -> bool:
	return _worlds != null and _worlds.is_hosting()


func _is_dueling() -> bool:
	return _worlds != null and _worlds.duel.is_on()


## Next to a friend whose world this is, or back to where the player was at home.
func _go_to(at: Vector3) -> void:
	_spawner.clear_all("travel")
	if _is_visiting():
		_go_near(at)
	else:
		place_player(at)


## Puts the player down a few steps away from somebody. Returns false when that region is closed to them.
func _go_near(at: Vector3, least_m := 2.0, most_m := 4.0) -> bool:
	if not _streamer.biome_at(at) in _profile.unlocked_regions:
		_hud.notify("Your friend is in a region that you have not unlocked. Meet them somewhere else.")
		return false
	var spot := at
	for attempt in 12:
		spot = at + Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * randf_range(least_m, most_m)
		if can_stand_at(spot):
			break
	place_player(spot)
	_pivot.rotation.y = atan2(spot.x - at.x, spot.z - at.z) # Looking at them.
	return true


func _leave_to_login(why: String) -> void:
	if _leaving:
		return
	_save()
	_leaving = true
	Session.notice = why
	SaveManager.current = {}
	Messages.open_slow_scene(get_tree(), LOGIN_SCENE)


## Dragging turns the camera left and right, and tilts it up and down.
func _look(relative: Vector2) -> void:
	_pivot.rotation.y -= relative.x * 0.006
	_pivot.rotation.x = clampf(_pivot.rotation.x - relative.y * 0.004, LOOK_DOWN_LIMIT, LOOK_UP_LIMIT)


## Open ground: unlocked, not lava, no deeper than wading depth, and no trunk or boulder in the way.
func can_stand_at(pos: Vector3) -> bool:
	return _streamer.biome_at(pos) in _profile.unlocked_regions and _streamer.is_firm(pos) \
			and not _vegetation.obstacles.is_blocked(pos) and (not _is_dueling() or _worlds.duel.is_inside(pos))


## Animals go where the player can get at them. With visitors, one of the players is enough.
func _animal_can_stand_at(pos: Vector3) -> bool:
	return _worlds.host.hunt.can_stand_at(pos) if _is_hosting() else can_stand_at(pos)


func _animal_slide(pos: Vector3) -> Vector3:
	return _worlds.host.hunt.slide(pos) if _is_hosting() else _vegetation.obstacles.slide(pos)


## Applies a preset from data/graphics_rules.json.
func apply_graphics(preset: Dictionary) -> void:
	_graphics = preset
	_render_scale = float(preset.render_scale)
	Engine.max_fps = int(preset.max_fps)
	var viewport := get_viewport()
	viewport.scaling_3d_scale = _render_scale
	viewport.msaa_3d = Viewport.MSAA_2X if int(preset.msaa) > 0 else Viewport.MSAA_DISABLED
	_sun.shadow_enabled = preset.shadows
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.directional_shadow_max_distance = float(preset.shadow_distance_m)
	RenderingServer.directional_shadow_atlas_set_size(int(preset.shadow_map), true)
	var air := ($WorldEnvironment as WorldEnvironment).environment
	air.glow_enabled = preset.glow
	air.fog_density = float(GraphicsSettings.rules().haze_at_view_end) / float(preset.view_distance_m)
	_camera.far = float(preset.view_distance_m)
	_streamer.set_reach(preset.lod_radii_chunks)
	_vegetation.apply_graphics(preset)
	_horizon.apply_graphics(float(preset.view_distance_m))


func travel_to(region: String) -> void:
	_loading.note = "Entering the %s" % GameData.world().regions[region].display_name
	_profile.current_region = region
	place_player(_streamer.sampler.region_center(region))
	# Face the region's landmark on arrival.
	var view: Array = GameData.world().regions[region].get("arrival_view", [])
	if view.size() == 2:
		var toward := _streamer.sampler.at_uv(Vector2(view[0], view[1])) - _player.global_position
		_pivot.rotation.y = atan2(-toward.x, -toward.z)
	_hud.notify("Entering the %s" % GameData.world().regions[region].display_name)


## Puts the player down somewhere else. The view stays covered until the ground there has loaded.
func place_player(at: Vector3) -> void:
	if not _is_hosting(): # Visitors may be in the middle of a fight.
		_spawner.clear_all("travel")
	_player.global_position = at
	_player.snap_to_ground()
	_pivot.global_position = _player.global_position
	_cover.show()
	_mist_center = Vector3.INF


func _process(delta: float) -> void:
	var pos := _player.global_position
	_pivot.global_position = _pivot.global_position.lerp(pos, 1.0 - exp(-12.0 * delta)) if _pivot.global_position.distance_to(pos) < 40.0 else pos
	# Keep the camera above steep ground behind the player.
	_zoomed = lerpf(_zoomed, ViewZoom.distance_scale(), 1.0 - exp(-14.0 * delta))
	_camera.position = CAMERA_OFFSET * _zoomed
	_camera.global_position.y = maxf(_camera.global_position.y, _streamer.ground_height(_camera.global_position) + 1.0)
	if _cover.visible and _streamer.is_ready_at(pos) and _horizon.is_ready():
		_cover.hide()
	_keep_frame_rate(delta)
	if pos.distance_to(_mist_center) > 30.0:
		_mist_center = pos
		FogMap.update_mist(_mist, _streamer.sampler, _profile.unlocked_regions, pos)
	_hud.show_status(_profile, GameData.warrior(_player.warrior_id).display_name, _player.hp_ratio(), _player.stamina_ratio(), _player.is_winded())
	_hud.show_squad(GameData.warrior(_player.warrior_id), _squad_members())
	_hud.show_cooldowns({"stomp": _player.cooldown_ratio(2), "skill": _player.cooldown_ratio(3)})
	_update_compass(pos)
	_update_duel()
	_update_question()
	_update_npc_prompt(pos)
	_autosave -= delta
	if _autosave <= 0.0:
		_save()


func _physics_process(delta: float) -> void:
	_read_movement()
	if _menu == null:
		_play_actions(delta)
		_fight_left = _calm_s() if _is_hunted() else maxf(0.0, _fight_left - delta)
	var pos := _player.global_position
	_profile.current_region = _streamer.biome_at(pos)
	if _is_visiting():
		return
	if _is_hosting():
		_worlds.host.hunt.tick(delta, {"id": 0, "at": pos, "biome": _profile.current_region, "level": _profile.level, "can_spawn_at": can_stand_at})
	else:
		_spawner.tick(delta, pos, _profile.current_region, can_stand_at)
	_update_actors(delta)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_GO_BACK_REQUEST] and is_node_ready():
		_save()


# --- Input --------------------------------------------------------------------

func _read_movement() -> void:
	var input := _hud.stick
	if _menu == null:
		input.x += float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		input.y += float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	input = input.limit_length()
	_player.move_direction = Vector3(input.x, 0, input.y).rotated(Vector3.UP, _pivot.rotation.y)
	_player.wants_sprint = _hud.sprint_held or Input.is_physical_key_pressed(KEY_SHIFT)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or _menu != null:
		return
	match key.physical_keycode:
		KEY_J: _on_action("slot1")
		KEY_K: _on_action("stomp")
		KEY_L: _on_action("skill")
		KEY_SPACE: _on_action("jump")
		KEY_C: _on_action("dodge")
		KEY_Q: _on_action("swap")
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
			var place := key.physical_keycode - KEY_1
			if place < _profile.squad.size():
				_on_action("swap:" + _profile.squad[place])
		KEY_F: _on_action("eat")
		KEY_M: open_menu("map")


## Two fingers on the view bring the warrior closer or show more of the world.
func _on_pinched(ratio: float) -> void:
	ViewZoom.change(ratio)
	_hud.notify("Zoom %d%%" % ViewZoom.percent())


func _on_action(action: String) -> void:
	if action == "eat":
		_eat()
	else:
		_actions.press(action)


## Starts the next pressed button as soon as the warrior is free for it.
func _play_actions(delta: float) -> void:
	var refusal := _actions.update(delta, _player.blocker, _start_action)
	if not refusal.is_empty():
		_hud.notify(refusal)


func _start_action(action: String) -> void:
	match action:
		"slot1", "stomp", "skill":
			var target := _nearest_actor(_player.global_position, 8.0)
			if not target.is_empty() and action != "stomp":
				_player.face(target.node.global_position - _player.global_position)
			_player.try_slot(Warrior.SLOTS[action])
		"dodge":
			_player.try_dodge()
		"jump":
			_player.try_jump()
		"swap": # Only from the keyboard. On the phone a card names the warrior.
			_swap_to_next()
		_:
			_swap_to(action.trim_prefix("swap:"))


# --- Squad --------------------------------------------------------------------

func _first_able_warrior() -> String:
	for id: String in _profile.squad:
		if _profile.owned_warriors[id].hp_ratio > 0.0:
			return id
	return ""


func _activate_warrior(id: String) -> void:
	if id.is_empty():
		_revive_squad()
		id = _profile.squad[0]
	var state: Dictionary = _profile.owned_warriors[id]
	_keep_squad_models()
	_player.setup(id, state.level, state.hp_ratio)
	_player.enter()
	_hud.set_pad_label("slot1", CombatMath.attack_for(_player.category, 1).get("button", "Attack"))


func _keep_squad_models() -> void:
	var kept := {}
	for id: String in _profile.squad:
		var path: String = GameData.warrior(id).glb_path
		if _squad_models.has(id):
			kept[id] = _squad_models[id]
		elif ResourceLoader.exists(path):
			kept[id] = load(path)
	_squad_models = kept


## What the cards on the right show.
func _squad_members() -> Array[Dictionary]:
	var members: Array[Dictionary] = []
	for id: String in _profile.squad:
		var active: bool = id == _player.warrior_id
		var member := _player.member_state(id)
		member.merge({"id": id, "name": GameData.warrior(id).display_name, "active": active,
				"hp": _player.hp_ratio() if active else float(_profile.owned_warriors[id].hp_ratio)})
		members.append(member)
	return members


func _swap_to(id: String) -> void:
	if id == _player.warrior_id or id not in _profile.squad:
		return
	if _profile.owned_warriors[id].hp_ratio <= 0.0:
		_hud.notify("%s is knocked out." % GameData.warrior(id).display_name)
		return
	_store_hp()
	_activate_warrior(id)


## The warrior the swap key brings in, or "" when nobody else can fight.
func _next_able_warrior() -> String:
	var squad: Array = _profile.squad
	var start := squad.find(_player.warrior_id)
	for i in range(1, squad.size()):
		var id: String = squad[(start + i) % squad.size()]
		if _profile.owned_warriors[id].hp_ratio > 0.0:
			return id
	return ""


func _swap_to_next() -> void:
	var next := _next_able_warrior()
	if next.is_empty():
		_hud.notify("No other warrior is ready.")
		return
	_swap_to(next)


func _eat() -> void:
	if _is_dueling():
		_hud.notify("Nobody eats in a duel.")
		return
	_store_hp()
	var result := EconomyShop.feed_warrior(_profile, _player.warrior_id, is_fighting(), int(Time.get_unix_time_from_system()))
	if result.ok:
		_player.set_hp_ratio(result.hp_ratio)
	_hud.notify("Ate some meat." if result.ok else Messages.describe(result))


func is_fighting() -> bool:
	return _fight_left > 0.0


static func _calm_s() -> float:
	return float(GameData.economy().healing.calm_after_fight_s)


## Whether an enemy is after this player. In a friend's world this phone does not know whom an animal is
## after, so there it is enough that one is close.
func _is_hunted() -> bool:
	var reach := float(GameData.world().wildlife.aggro_range_m)
	for actor in _actors:
		if not is_instance_valid(actor.node) or actor.health.is_dead():
			continue
		if actor.has("chasing"):
			if actor.chasing and actor.prey.get("node") == _player:
				return true
		elif actor.node.global_position.distance_to(_player.global_position) < reach:
			return true
	return false


func _store_hp() -> void:
	_profile.owned_warriors[_player.warrior_id].hp_ratio = _player.hp_ratio()


func _revive_squad() -> void:
	for id: String in _profile.squad:
		_profile.owned_warriors[id].hp_ratio = REVIVE_RATIO
	_player.refresh_squad()


## Poison or bleeding goes on hurting a warrior who was swapped out, and can knock it out.
func _on_resting_hurt(id: String, share: float) -> void:
	var state: Dictionary = _profile.owned_warriors[id]
	if state.hp_ratio <= 0.0:
		return
	state.hp_ratio = maxf(0.0, state.hp_ratio - share)
	if state.hp_ratio <= 0.0:
		_hud.notify("%s was knocked out while resting." % GameData.warrior(id).display_name)


func _on_player_knocked_out() -> void:
	_actions.clear()
	_store_hp()
	await get_tree().create_timer(1.2).timeout
	if not _player.is_ko():
		return # Swapped or healed from a menu in the meantime.
	var next := _first_able_warrior()
	if next.is_empty():
		if _is_dueling():
			_worlds.duel.quit()
		travel_to(_profile.current_region)
		_hud.notify("Your squad fell back to camp.")
	_activate_warrior(next)


# --- Wildlife bodies and AI ---------------------------------------------------

func _on_defeated(actor: Dictionary) -> void:
	# Alone, whatever falls is the player's. With visitors, everybody is paid for what they helped with.
	var is_ours := func(encounter: Dictionary, kind: String) -> bool:
		return not _is_hosting() or _worlds.host.hunt.share_defeat(actor, encounter, kind)
	_spawner.report_defeat(_profile, actor.encounter_id, actor.member_id, is_ours)


func _on_encounter_spawned(encounter: Dictionary) -> void:
	_hunt.leader_level = _profile.level
	_hunt.add_encounter(encounter)
	if encounter.type == "pack" and encounter.position.distance_to(_player.global_position) < Spawner.PACK_FORGET_M:
		_announce_pack(encounter.leader_id)


func _announce_pack(leader_id: String) -> void:
	_hud.notify("A %s pack is nearby." % GameData.warrior(leader_id).display_name)


func _on_encounter_removed(encounter: Dictionary, _reason: String) -> void:
	_hunt.remove_encounter(encounter)


func _update_actors(delta: float) -> void:
	_hunter.away = _menu != null or _is_dueling()
	_hunt.update(delta)


func _nearest_actor(pos: Vector3, reach: float) -> Dictionary:
	var best := {}
	for actor in _actors:
		if not is_instance_valid(actor.node) or actor.health.is_dead():
			continue
		var distance := pos.distance_to(actor.node.global_position)
		if distance <= reach:
			reach = distance
			best = actor
	return best


func _on_hit_landed(target: Node, amount: float, attacker: Node) -> void:
	var by_player: bool = attacker.team == _player.team
	_combat.show_number(target, amount, Color(1.0, 0.95, 0.6) if by_player else Color(1.0, 0.35, 0.3))
	_combat.flash(target.body)
	if attacker == _player.health or target == _player.health:
		_fight_left = _calm_s()
	if target.team != _player.team:
		_combat.show_bar(target)
	if attacker == _player.health and not _hitstop_busy and not _is_hosting() and not _is_dueling():
		_hitstop() # Not with visitors: their animals would stop too.


## A very short slow-down when the player lands a hit, so blows feel solid.
func _hitstop() -> void:
	_hitstop_busy = true
	Engine.time_scale = 0.05
	await get_tree().create_timer(float(GameData.combat().damage.hitstop_s), true, false, true).timeout
	Engine.time_scale = 1.0
	_hitstop_busy = false


## Loot from a hunt in a friend's world, by the same rules as at home.
func _on_earned(kind: String, leader_id: String) -> void:
	var beaten := {"type": "pack", "leader_id": leader_id, "leader_defeated": true, "members": {"m0": true}, "claimed": false}
	_on_rewards_granted(beaten, _spawner.pay(_profile, beaten, kind))


func _on_rewards_granted(encounter: Dictionary, rewards: Dictionary) -> void:
	var text := "+%d coins" % rewards.coins
	if rewards.meat > 0:
		text += ", +%d meat" % rewards.meat
	if rewards.shards > 0:
		text = "Pack cleared! +%d %s shards, " % [rewards.shards, GameData.warrior(encounter.leader_id).display_name] + text
	if rewards.get("levels_gained", 0) > 0:
		text += "   Level %d!" % _profile.level
	_hud.notify(text)
	_save()
	if _cloud != null:
		_cloud.soon()


# --- World dressing and prompts -----------------------------------------------

func _spawn_npcs() -> void:
	for data: Dictionary in GameData.world().npcs:
		var center := _streamer.sampler.region_center(data.region)
		var pos := center + Vector3(data.offset_m[0], 0, data.offset_m[1])
		pos.y = _streamer.ground_height(pos)
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.3
		capsule.height = 1.8
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#d9b45b") if data.shop else Color("#6fa6c9")
		capsule.material = material
		var body := MeshInstance3D.new()
		body.mesh = capsule
		body.visibility_range_end = 200.0
		var tag := Label3D.new()
		tag.text = data.display_name
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position.y = 1.4
		tag.visibility_range_end = 60.0
		body.add_child(tag)
		add_child(body)
		body.global_position = pos + Vector3.UP * 0.9
		_npcs.append({"data": data, "position": pos})


func _update_npc_prompt(pos: Vector3) -> void:
	var found := {}
	for npc in _npcs:
		if pos.distance_to(npc.position) < NPC_RANGE_M:
			found = npc.data
	var id: String = found.get("id", "")
	if id == _near_npc:
		return
	_near_npc = id
	if not found.is_empty() and _prompt_kind in ["", "npc"]:
		_prompt_kind = "npc"
		_hud.show_prompt("%s\n%s" % [found.display_name, "\n".join(found.dialogue)], "Open shop" if found.shop else "")
	elif found.is_empty() and _prompt_kind == "npc":
		_close_prompt()


func _update_compass(pos: Vector3) -> void:
	var ping := Spawner.bearing_to_nearest(_worlds.visit.herd.packs if _is_visiting() else _spawner.encounters.values(), pos)
	var lines := [_way("%s pack" % GameData.warrior(ping.leader_id).display_name, ping.distance_m, ping.bearing_deg) if ping.found else "No pack leader nearby"]
	for friend: Dictionary in _worlds.hunters() if _worlds != null else []:
		var to: Vector3 = friend.at - pos
		if Vector2(to.x, to.z).length() > FRIEND_NEAR_M:
			lines.append(_way(friend.name, Vector2(to.x, to.z).length(), fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0)))
	_hud.show_compass("\n".join(lines))


## Such as "Ana: 120 m NE (left)". The bearing is in degrees clockwise from north.
func _way(what: String, distance_m: float, bearing_deg: float) -> String:
	const POINTS: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	# Relative to the camera, so "ahead" is always up the screen.
	var relative := wrapf(bearing_deg + rad_to_deg(_pivot.rotation.y), -180.0, 180.0)
	var turn := "ahead" if absf(relative) < 25.0 else ("behind" if absf(relative) > 155.0 else ("right" if relative > 0.0 else "left"))
	return "%s: %d m %s (%s)" % [what, roundi(distance_m), POINTS[roundi(bearing_deg / 45.0) % 8], turn]


## A challenge, an invite, or a friend who said yes. It goes before anything else that asks for an answer.
func _update_question() -> void:
	var question := {}
	if _worlds != null and _menu == null and not _is_dueling():
		question = _worlds.duel.question()
		if question.is_empty():
			question = _worlds.invites.question()
	if is_same(question, _question) or (question.is_empty() and _question.is_empty()):
		return
	_question = question
	if not question.is_empty():
		_prompt_kind = "friend"
		_hud.show_prompt(question.text, question.accept, "Not now")
	elif _prompt_kind == "friend":
		_close_prompt()


func _on_prompt_answered(accepted: bool) -> void:
	var kind := _prompt_kind
	var question := _question
	_close_prompt()
	if kind == "npc" and accepted:
		open_menu("camp")
	elif kind == "friend":
		_question = {}
		if question.kind == "duel":
			_worlds.duel.answer(accepted)
		else:
			_worlds.invites.answer(question, accepted)


func _close_prompt() -> void:
	if _prompt_kind == "friend":
		_near_npc = "" # Somebody nearby may have something to say again.
	_prompt_kind = ""
	_hud.hide_prompt()


# --- Other players ------------------------------------------------------------

## A tap on another player opens their card.
func _on_tapped(at: Vector2) -> void:
	if _worlds == null or _is_dueling():
		return
	var found := -1
	var nearest := TAP_REACH
	for id: int in _worlds.others().ids():
		var body := _worlds.others().body_of(id)
		if body == null or _camera.is_position_behind(body.global_position):
			continue
		var feet := _camera.unproject_position(body.global_position)
		var head := _camera.unproject_position(body.global_position + Vector3.UP * 2.3)
		var beside := Geometry2D.get_closest_point_to_segment(at, feet, head).distance_to(at) - feet.distance_to(head) * 0.2
		if beside < nearest:
			nearest = beside
			found = id
	if found != -1:
		_hud.card.open(_person_card(found))


## What the card of another player says and offers. {} when they are gone.
func _person_card(id: int) -> Dictionary:
	var person := _worlds.hunter(id)
	if person.is_empty():
		return {}
	var away := _flat_distance(person.at)
	var text := "Level %d hunter with the %s, %d%% health.\n%s, %s." % [person.level, GameData.warrior(person.warrior).display_name, roundi(person.hp * 100.0),
			GameData.world().regions[_streamer.biome_at(person.at)].display_name, "right here" if away < 15.0 else "%s away" % Messages.distance(away)]
	var actions: Array[Dictionary] = [
		{"text": "Duel", "act": _challenge.bind(id), "gold": true},
		{"text": "Go to them", "act": func() -> void: _go_near(person.at), "enabled": away > 15.0},
	]
	if _is_hosting():
		actions.append({"text": "Send home", "act": _worlds.send_home.bind(id), "sure": true})
	return {"title": person.name, "face": person.warrior, "text": text, "actions": actions}


func _flat_distance(to: Vector3) -> float:
	return Vector2(to.x - _player.global_position.x, to.z - _player.global_position.z).length()


func _challenge(id: int) -> void:
	var person := _worlds.hunter(id)
	if person.is_empty():
		return
	if not _streamer.biome_at(person.at) in _profile.unlocked_regions:
		_hud.notify("%s is in a region that you have not unlocked. Let them come to you." % person.name)
		return
	_worlds.duel.ask(id)


## The duel is where the one who said yes stands.
func _on_called_over(at: Vector3) -> void:
	if not _go_near(at, 7.0, 10.0):
		_worlds.duel.quit()


func _squad_condition() -> Dictionary:
	_store_hp()
	var shares: Array = _profile.squad.map(func(id: String) -> float: return float(_profile.owned_warriors[id].hp_ratio))
	return {"standing": shares.filter(func(share: float) -> bool: return share > 0.0).size(), "size": shares.size(),
			"share": shares.reduce(func(sum: float, share: float) -> float: return sum + share, 0.0) / maxi(1, shares.size())}


func _on_duel_changed() -> void:
	var duel := _worlds.duel
	if _ring != null and not duel.is_on():
		_ring.queue_free()
		_ring = null
	elif _ring == null and duel.is_on():
		_hud.card.hide()
		_ring = Ring.new()
		add_child(_ring)
		_ring.draw_around(duel.middle, float(Duel.rules().ring_radius_m), _streamer.ground_height, Color("#ff5a3c"))
	if duel.state == Duel.FIGHTING:
		_hud.shout("Fight!")


## The countdown, and then how the rival is doing.
func _update_duel() -> void:
	if not _is_dueling():
		_hud.hide_rival()
		return
	var duel := _worlds.duel
	var person := _worlds.hunter(duel.rival)
	if duel.state == Duel.COUNTING:
		_hud.shout(str(duel.seconds_left()), 0.5)
	_hud.show_rival(duel.rival_name, person.get("hp", 0.0), duel.rival_squad.standing, duel.rival_squad.size,
			"%d:%02d" % [duel.seconds_left() / 60, duel.seconds_left() % 60] if duel.state == Duel.FIGHTING else "", "Give up")


func _on_duel_won(called: String, items: Array[Dictionary]) -> void:
	var got := PvpLoot.pick_up(_profile, items)
	Progression.grant_player_xp(_profile, "pvp_win")
	_hud.shout("You win!", 2.5)
	_hud.notify("You beat %s! %s" % [called, "They had nothing to drop." if got.is_empty() else "+" + ", +".join(got.map(PvpLoot.describe))])
	_after_duel()


func _on_duel_lost(called: String, items: Array[Dictionary]) -> void:
	_hud.shout("You lost", 2.5)
	_hud.notify("%s beat you. %s" % [called, "You had nothing to drop." if items.is_empty() else "You dropped " + ", ".join(items.map(PvpLoot.describe)) + "."])
	_after_duel()


func _after_duel() -> void:
	_save()
	if _cloud != null:
		_cloud.soon()


# --- Menus and saving ---------------------------------------------------------

func open_menu(menu: String) -> void:
	if menu == "graphics":
		_next_graphics()
		return
	if _is_dueling():
		_hud.notify("Not in the middle of a duel.")
		return
	if menu == "lobby":
		_leave_to_lobby()
		return
	if _menu != null:
		return
	_store_hp()
	_actions.clear()
	_menu = (load(MENUS[menu]) as PackedScene).instantiate()
	if menu == "map":
		_menu.sampler = _streamer.sampler
		_menu.player_uv = _streamer.sampler.to_uv(_player.global_position.x, _player.global_position.z)
		_menu.look = _look_around
		_menu.solids_around = _vegetation.obstacles.within
		_menu.hunter_card = _person_card
		_menu.travel_requested.connect(func(region: String) -> void:
			close_menu()
			travel_to(region))
		_menu.region_unlocked.connect(func(_region: String) -> void: _mist_center = Vector3.INF)
	elif menu == "squad":
		_menu.in_fight = is_fighting()
	elif menu == "friends" and _worlds != null:
		_menu.worlds = _worlds
		_menu.invites = _worlds.invites
	_menu.closed.connect(close_menu)
	_hud.hide()
	$Overlay.add_child(_menu)
	var margin: Control = _menu.get_node("Margin")
	margin.offset_left = Messages.notch_inset(get_viewport())
	margin.offset_right = -margin.offset_left


func _leave_to_lobby() -> void:
	if _leaving:
		return
	_save()
	_leaving = true
	Messages.open_slow_scene(get_tree(), LOBBY_SCENE, "Back to the lobby")


func close_menu() -> void:
	if _menu == null:
		return
	_menu.queue_free()
	_menu = null
	_hud.show()
	# The squad or its health may have changed in the menu.
	var id := _player.warrior_id
	if id not in _profile.squad or _profile.owned_warriors[id].hp_ratio <= 0.0:
		_activate_warrior(_first_able_warrior())
	else:
		_player.set_hp_ratio(_profile.owned_warriors[id].hp_ratio)
	_keep_squad_models()
	_save()


## Everything the map can show near the player. Whatever is too far away, the map leaves out.
func _look_around() -> Dictionary:
	var things := []
	for actor in _actors:
		if not is_instance_valid(actor.node) or actor.health.is_dead() or not actor.node.visible:
			continue
		var species: Dictionary = GameData.world().wildlife.species
		if actor.leader != null:
			var leader := GameData.warrior(actor.leader.warrior_id)
			things.append({"at": actor.node.global_position, "kind": "leader", "face": leader.id, "title": leader.display_name,
					"name": species[leader.pack_species].display_name})
		else:
			things.append({"at": actor.node.global_position, "kind": "animal", "name": species[actor.node.species_id].display_name})
	if _worlds != null:
		things.append_array(_worlds.hunters())
	return {"at": _player.global_position, "yaw": _player.yaw(), "things": things}


## Steps through Auto, Low, Medium and High. The choice is kept on this phone.
func _next_graphics() -> void:
	var order: Array = [GraphicsSettings.AUTO] + GraphicsSettings.rules().presets.keys()
	GraphicsSettings.choose(order[(order.find(GraphicsSettings.choice()) + 1) % order.size()])
	apply_graphics(GraphicsSettings.preset())
	var shown: String = GraphicsSettings.rules().presets[GraphicsSettings.level()].display_name
	_hud.notify("Graphics: %s" % (shown + " (auto)" if GraphicsSettings.choice() == GraphicsSettings.AUTO else shown))


## Lowers the 3D resolution while the phone cannot keep up, and raises it again when it can.
func _keep_frame_rate(delta: float) -> void:
	var rules: Dictionary = GraphicsSettings.rules().steady_fps
	_fps_check += delta
	if _fps_check < float(rules.check_every_s) or _cover.visible:
		return
	_fps_check = 0.0
	var fps := Engine.get_frames_per_second()
	var target := float(_graphics.target_fps)
	var scale := _render_scale
	if fps < target * float(rules.lower_below):
		scale = maxf(float(_graphics.min_render_scale), _render_scale - float(rules.scale_step))
	elif fps >= minf(target * float(rules.raise_above), float(_graphics.max_fps) * 0.97):
		scale = minf(float(_graphics.render_scale), _render_scale + float(rules.scale_step))
	if not is_equal_approx(scale, _render_scale):
		_render_scale = scale
		get_viewport().scaling_3d_scale = scale


func _save() -> void:
	if _leaving:
		return
	_autosave = AUTOSAVE_S
	_store_hp()
	var result := SaveManager.save_current()
	if not result.ok:
		push_error("Autosave failed: %s" % result.error)

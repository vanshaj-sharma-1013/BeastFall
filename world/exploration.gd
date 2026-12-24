extends Node3D
## Open-world scene: moves the player, runs wildlife bodies and AI, and connects the HUD
## and overlay screens to the game systems.

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const EconomyShop := preload("res://systems/economy_shop.gd")
const FogMap := preload("res://systems/fog_of_war_map.gd")
const Spawner := preload("res://systems/wildlife_spawner.gd")
const PvpLoot := preload("res://systems/pvp_loot.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const Hud := preload("res://ui/hud.gd")
const Messages := preload("res://ui/messages.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")
const MENUS := {
	"map": "res://ui/world_map.tscn",
	"squad": "res://ui/squad_builder.tscn",
	"camp": "res://ui/shop_raid.tscn",
}
const AUTOSAVE_S := 20.0
const NPC_RANGE_M := 4.0
const REVIVE_RATIO := 0.5
## Animals circle the player at this distance instead of piling onto one spot.
const SURROUND_M := 1.5

## Filled by the network layer: player_id -> Vector3.
var remote_players: Dictionary = {}

var _profile: Dictionary
var _actors: Array[Dictionary] = []
var _npcs: Array[Dictionary] = []
var _near_npc := ""
var _prompt_kind := ""
var _prompt_player := ""
var _menu: Control
var _mist: MultiMeshInstance3D
var _mist_center := Vector3.INF
var _water := MeshInstance3D.new()
var _autosave := AUTOSAVE_S

@onready var _streamer: ChunkStreamer = $ChunkStreamer
@onready var _player: Warrior = $Player
@onready var _pivot: Node3D = $CameraPivot
@onready var _spawner: Spawner = $WildlifeSpawner
@onready var _pvp: PvpLoot = $Pvp
@onready var _hud: Hud = $Overlay/Hud


func _ready() -> void:
	_profile = SaveManager.ensure_current()
	_player.can_stand_at = can_stand_at
	_player.ground_height = _streamer.ground_height
	_player.attacked.connect(_on_player_attacked)
	_player.knocked_out.connect(_on_player_knocked_out)
	_spawner.encounter_spawned.connect(_on_encounter_spawned)
	_spawner.encounter_removed.connect(_on_encounter_removed)
	_spawner.rewards_granted.connect(_on_rewards_granted)
	_pvp.opponent_in_range.connect(_on_opponent_in_range)
	_pvp.opponent_left_range.connect(_on_opponent_left_range)
	_hud.action_pressed.connect(_on_action)
	_hud.menu_requested.connect(open_menu)
	_hud.look_dragged.connect(func(relative: Vector2) -> void: _pivot.rotation.y -= relative.x * 0.006)
	_hud.prompt_answered.connect(_on_prompt_answered)
	_mist = FogMap.create_mist()
	add_child(_mist)
	_setup_water()
	_spawn_npcs()
	_activate_warrior(_first_able_warrior())
	travel_to(_profile.current_region)


func can_stand_at(pos: Vector3) -> bool:
	return _streamer.sampler.biome_at(pos.x, pos.z) in _profile.unlocked_regions \
			and _streamer.ground_height(pos) > _streamer.sampler.sea_y + 0.3


func travel_to(region: String) -> void:
	_spawner.clear_all("travel")
	_profile.current_region = region
	_player.global_position = _streamer.sampler.region_center(region)
	_mist_center = Vector3.INF
	_hud.notify("Entering the %s" % GameData.world().regions[region].display_name)


func _process(delta: float) -> void:
	var pos := _player.global_position
	_pivot.global_position = _pivot.global_position.lerp(pos, 1.0 - exp(-12.0 * delta)) if _pivot.global_position.distance_to(pos) < 40.0 else pos
	# Keep the camera above steep ground behind the player.
	var camera: Camera3D = $CameraPivot/Camera3D
	camera.position.y = 3.6
	camera.global_position.y = maxf(camera.global_position.y, _streamer.ground_height(camera.global_position) + 1.0)
	_water.global_position = Vector3(pos.x, _streamer.sampler.sea_y, pos.z)
	if pos.distance_to(_mist_center) > 30.0:
		_mist_center = pos
		FogMap.update_mist(_mist, _streamer.sampler, _profile.unlocked_regions, pos)
	_hud.show_status(_profile, GameData.warrior(_player.warrior_id).display_name, _player.hp_ratio(), _player.stamina_ratio())
	_update_compass(pos)
	_update_npc_prompt(pos)
	_autosave -= delta
	if _autosave <= 0.0:
		_save()


func _physics_process(delta: float) -> void:
	_read_movement()
	var pos := _player.global_position
	_profile.current_region = _streamer.sampler.biome_at(pos.x, pos.z)
	_spawner.tick(delta, pos, _profile.current_region, can_stand_at)
	_pvp.update_nearby(pos, remote_players, Time.get_unix_time_from_system())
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
		KEY_J: _on_action("attack")
		KEY_K: _on_action("heavy")
		KEY_SPACE: _on_action("dodge")
		KEY_Q: _on_action("swap")
		KEY_F: _on_action("eat")
		KEY_M: open_menu("map")


func _on_action(action: String) -> void:
	match action:
		"attack", "heavy":
			var target := _nearest_actor(_player.global_position, 6.0)
			if not target.is_empty():
				_player.face(target.node.global_position - _player.global_position)
			_player.try_attack(action == "heavy")
		"dodge":
			_player.try_dodge()
		"swap":
			_swap_to_next()
		"eat":
			_eat()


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
	_player.setup(id, state.level, state.hp_ratio)
	_player.play_combat("swap_in")


func _swap_to_next() -> void:
	var squad: Array = _profile.squad
	var start := squad.find(_player.warrior_id)
	for i in range(1, squad.size()):
		var id: String = squad[(start + i) % squad.size()]
		if _profile.owned_warriors[id].hp_ratio > 0.0:
			_store_hp()
			_activate_warrior(id)
			return
	_hud.notify("No other warrior is ready.")


func _eat() -> void:
	_store_hp()
	var in_battle := not _nearest_actor(_player.global_position, GameData.world().wildlife.aggro_range_m).is_empty()
	var result := EconomyShop.feed_warrior(_profile, _player.warrior_id, in_battle, int(Time.get_unix_time_from_system()))
	if result.ok:
		_player.set_hp_ratio(result.hp_ratio)
	_hud.notify("Ate some meat." if result.ok else Messages.describe(result))


func _store_hp() -> void:
	_profile.owned_warriors[_player.warrior_id].hp_ratio = _player.hp_ratio()


func _revive_squad() -> void:
	for id: String in _profile.squad:
		_profile.owned_warriors[id].hp_ratio = REVIVE_RATIO


func _on_player_knocked_out() -> void:
	_store_hp()
	await get_tree().create_timer(1.2).timeout
	if not _player.is_ko():
		return # Swapped or healed from a menu in the meantime.
	var next := _first_able_warrior()
	if next.is_empty():
		travel_to(_profile.current_region)
		_hud.notify("Your squad fell back to camp.")
	_activate_warrior(next)


# --- Wildlife bodies and AI ---------------------------------------------------

func _on_encounter_spawned(encounter: Dictionary) -> void:
	var spread: Dictionary = GameData.world().wildlife.packs.spread_m
	for member_id: String in encounter.members:
		var species: Dictionary = GameData.world().wildlife.species[encounter.species]
		var offset := Vector3.ZERO
		if encounter.type == "pack":
			offset = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * GameData.roll(spread, _spawner.rng)
		# A member stuck in fog or water could never be beaten, which would block the payout.
		var spot: Vector3 = encounter.position + offset
		if not can_stand_at(spot):
			spot = encounter.position
		spot.y = _streamer.ground_height(spot)
		var body := _make_animal(species)
		add_child(body)
		body.global_position = spot
		_actors.append({
			"node": body, "encounter_id": encounter.id, "member_id": member_id, "home": body.global_position,
			"hp": float(species.max_hp), "attack": float(species.attack), "defense": float(species.defense),
			"category": species.category, "speed": float(species.speed), "cooldown": randf(), "leader": null,
			"slot": Vector3.FORWARD.rotated(Vector3.UP, TAU * _actors.size() / 10.0) * SURROUND_M,
		})
	if encounter.type == "pack":
		var leader: Warrior = WARRIOR_SCENE.instantiate()
		leader.warrior_id = encounter.leader_id
		leader.level = _profile.level
		leader.can_stand_at = can_stand_at
		leader.ground_height = _streamer.ground_height
		add_child(leader)
		leader.global_position = encounter.position
		var actor := {
			"node": leader, "encounter_id": encounter.id, "member_id": Spawner.LEADER, "home": encounter.position,
			"hp": leader.hp, "attack": float(leader.stats.attack), "defense": float(leader.stats.defense),
			"category": leader.category, "speed": 5.0, "cooldown": 1.0, "leader": leader,
			"slot": Vector3.ZERO,
		}
		leader.attacked.connect(func(move: String) -> void: _hit_player(actor, move))
		_actors.append(actor)
		_hud.notify("A %s pack is nearby." % GameData.warrior(encounter.leader_id).display_name)


func _make_animal(species: Dictionary) -> Node3D:
	var root := Node3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.from_hsv(fposmod(hash(species.display_name) * 0.0001, 0.12), 0.35, 0.5)
	for part: Array in [[Vector3(0.45, 0.45, 1.0), Vector3(0, 0.62, 0)], [Vector3(0.3, 0.3, 0.42), Vector3(0, 0.88, 0.62)],
			[Vector3(0.36, 0.42, 0.14), Vector3(0, 0.21, 0.36)], [Vector3(0.36, 0.42, 0.14), Vector3(0, 0.21, -0.36)]]:
		var box := BoxMesh.new()
		box.size = part[0]
		box.material = material
		var mesh := MeshInstance3D.new()
		mesh.mesh = box
		mesh.position = part[1]
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mesh)
	return root


func _on_encounter_removed(encounter: Dictionary, _reason: String) -> void:
	for actor in _actors:
		if actor.encounter_id == encounter.id:
			actor.node.queue_free()
	_actors = _actors.filter(func(a: Dictionary) -> bool: return a.encounter_id != encounter.id)


func _update_actors(delta: float) -> void:
	var rules: Dictionary = GameData.world().wildlife
	var target := _player.global_position
	var attackers := 0
	for actor in _actors:
		var node: Node3D = actor.node
		actor.cooldown = maxf(0.0, actor.cooldown - delta)
		var to_player := target - node.global_position
		var distance := to_player.length()
		var chasing: bool = not _player.is_ko() and _menu == null and distance < rules.aggro_range_m \
				and node.global_position.distance_to(actor.home) < rules.leash_range_m
		var goal := Vector3.ZERO
		if chasing and (to_player + actor.slot).length() > 0.4 and distance > rules.attack_range_m * 0.6:
			goal = to_player + actor.slot
		elif not chasing and node.global_position.distance_to(actor.home) > 2.0:
			goal = actor.home - node.global_position
		goal.y = 0.0
		if chasing and distance <= rules.attack_range_m:
			attackers += 1
			if actor.cooldown <= 0.0 and attackers <= int(rules.max_simultaneous_attackers):
				actor.cooldown = rules.attack_interval_s
				if actor.leader != null:
					actor.leader.face(to_player)
					actor.leader.try_attack()
				else:
					_hit_player(actor)
		if actor.leader != null:
			actor.leader.speed_scale = 0.75
			actor.leader.move_direction = goal.normalized() if goal.length() > 0.1 else Vector3.ZERO
		elif goal.length() > 0.1:
			var next := node.global_position + goal.normalized() * float(actor.speed) * delta
			if can_stand_at(next):
				next.y = _streamer.ground_height(next)
				node.global_position = next
			node.rotation.y = lerp_angle(node.rotation.y, atan2(goal.x, goal.z), 0.2)


func _nearest_actor(pos: Vector3, reach: float) -> Dictionary:
	var best := {}
	for actor in _actors:
		var distance := pos.distance_to(actor.node.global_position)
		if distance <= reach:
			reach = distance
			best = actor
	return best


func _hit_player(actor: Dictionary, move := "") -> void:
	var power := 1.0
	if not move.is_empty():
		var rules: Dictionary = GameData.combat().moves[move]
		if actor.node.global_position.distance_to(_player.global_position) > rules.range_m:
			return
		power = rules.power
	_player.take_damage(CombatMath.damage(actor.attack, actor.category, _player.stats.defense, _player.category, power))


func _on_player_attacked(move: String) -> void:
	var rules: Dictionary = GameData.combat().moves[move]
	var origin := _player.global_position
	for actor: Dictionary in _actors.duplicate():
		var offset: Vector3 = actor.node.global_position - origin
		offset.y = 0.0
		if offset.length() > rules.range_m or (offset.length() > 0.5 and _player.facing().dot(offset.normalized()) < 0.3):
			continue
		var damage := CombatMath.damage(_player.stats.attack, _player.category, actor.defense, actor.category, rules.power)
		if actor.leader != null:
			actor.leader.take_damage(damage)
			actor.hp = actor.leader.hp
		else:
			actor.hp -= damage
		if actor.hp <= 0.0:
			_defeat(actor)


func _defeat(actor: Dictionary) -> void:
	_actors.erase(actor)
	if actor.leader != null:
		actor.leader.move_direction = Vector3.ZERO
		get_tree().create_timer(2.5).timeout.connect(actor.node.queue_free)
	else:
		actor.node.queue_free()
	_spawner.report_defeat(_profile, actor.encounter_id, actor.member_id)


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


# --- World dressing and prompts -----------------------------------------------

func _setup_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(2400, 2400)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#2b5d78")
	material.roughness = 0.6
	plane.material = material
	_water.mesh = plane
	add_child(_water)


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
	if not found.is_empty() and _prompt_kind != "pvp":
		_prompt_kind = "npc"
		_hud.show_prompt("%s\n%s" % [found.display_name, "\n".join(found.dialogue)], "Open shop" if found.shop else "")
	elif found.is_empty() and _prompt_kind == "npc":
		_close_prompt()


func _update_compass(pos: Vector3) -> void:
	var ping := _spawner.get_nearest_spawn_bearing(pos)
	if not ping.found:
		_hud.show_compass("No pack leader nearby")
		return
	const POINTS: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	# Relative to the camera, so "ahead" is always up the screen.
	var relative := wrapf(ping.bearing_deg + rad_to_deg(_pivot.rotation.y), -180.0, 180.0)
	var turn := "ahead" if absf(relative) < 25.0 else ("behind" if absf(relative) > 155.0 else ("right" if relative > 0.0 else "left"))
	_hud.show_compass("%s pack: %d m %s (%s)" % [GameData.warrior(ping.leader_id).display_name, roundi(ping.distance_m),
			POINTS[roundi(ping.bearing_deg / 45.0) % 8], turn])


func _on_opponent_in_range(player_id: String, distance_m: float) -> void:
	_prompt_kind = "pvp"
	_prompt_player = player_id
	_hud.show_prompt("%s is %d m away." % [player_id, roundi(distance_m)], "Challenge")


func _on_opponent_left_range(player_id: String) -> void:
	if _prompt_kind == "pvp" and _prompt_player == player_id:
		_close_prompt()


func _on_prompt_answered(accepted: bool) -> void:
	var kind := _prompt_kind
	_close_prompt()
	if kind == "npc" and accepted:
		open_menu("camp")
	elif kind == "pvp":
		var now := Time.get_unix_time_from_system()
		if accepted:
			var result := _pvp.request_duel(_prompt_player, now)
			_hud.notify("Challenge sent." if result.ok else Messages.describe(result))
		else:
			_pvp.decline_duel(_prompt_player, now)


func _close_prompt() -> void:
	_prompt_kind = ""
	_hud.hide_prompt()


# --- Menus and saving ---------------------------------------------------------

func open_menu(menu: String) -> void:
	if _menu != null:
		return
	_store_hp()
	_menu = (load(MENUS[menu]) as PackedScene).instantiate()
	if menu == "map":
		_menu.sampler = _streamer.sampler
		_menu.player_uv = _streamer.sampler.to_uv(_player.global_position.x, _player.global_position.z)
		_menu.travel_requested.connect(func(region: String) -> void:
			close_menu()
			travel_to(region))
		_menu.region_unlocked.connect(func(_region: String) -> void: _mist_center = Vector3.INF)
	_menu.closed.connect(close_menu)
	_hud.hide()
	$Overlay.add_child(_menu)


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
	_save()


func _save() -> void:
	_autosave = AUTOSAVE_S
	_store_hp()
	var result := SaveManager.save_current()
	if not result.ok:
		push_error("Autosave failed: %s" % result.error)

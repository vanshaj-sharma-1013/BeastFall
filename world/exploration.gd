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
const Vegetation := preload("res://world/vegetation.gd")
const Horizon := preload("res://world/horizon.gd")
const GraphicsSettings := preload("res://systems/graphics_settings.gd")
const Health := preload("res://systems/health.gd")
const CombatSystem := preload("res://world/combat_system.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const ActionQueue := preload("res://characters/action_queue.gd")
const WildAnimal := preload("res://characters/wild_animal.gd")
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
## Camera position behind the player, and how far it can tilt up and down (radians).
const CAMERA_OFFSET := Vector3(0, 3.6, 7)
const LOOK_UP_LIMIT := 0.45
const LOOK_DOWN_LIMIT := -0.6
## Direction of the sun. The shadows painted into the ground map were baked for this direction.
const TO_SUN := Vector3(-0.461, 0.669, 0.583)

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
var _autosave := AUTOSAVE_S
var _graphics: Dictionary = {}
var _fps_check := 0.0
var _render_scale := 1.0
var _hitstop_busy := false
var _actions := ActionQueue.new()
## The squad's models, kept loaded so a swap does not make the phone stutter.
var _squad_models: Dictionary = {}
var _animal_scenes: Dictionary = {}
## Groups of defensive animals (like horses) that have been attacked and now fight back.
var _provoked: Dictionary = {}

@onready var _streamer: ChunkStreamer = $ChunkStreamer
@onready var _player: Warrior = $Player
@onready var _pivot: Node3D = $CameraPivot
@onready var _spawner: Spawner = $WildlifeSpawner
@onready var _pvp: PvpLoot = $Pvp
@onready var _hud: Hud = $Overlay/Hud
@onready var _vegetation: Vegetation = $Vegetation
@onready var _horizon: Horizon = $Horizon
@onready var _sun: DirectionalLight3D = $Sun
@onready var _camera: Camera3D = $CameraPivot/Camera3D
@onready var _cover: ColorRect = $Overlay/Cover
@onready var _combat: CombatSystem = $Combat


func _ready() -> void:
	_profile = SaveManager.ensure_current()
	_sun.basis = Basis.looking_at(-TO_SUN)
	apply_graphics(GraphicsSettings.preset())
	_player.can_stand_at = can_stand_at
	_player.ground_height = _streamer.ground_height
	_player.water_y = _streamer.sampler.sea_y
	_player.combat = _combat
	_combat.can_stand_at = can_stand_at
	_combat.ground_height = _streamer.ground_height
	_combat.hit_landed.connect(_on_hit_landed)
	_player.knocked_out.connect(_on_player_knocked_out)
	_player.resting_hurt.connect(_on_resting_hurt)
	_spawner.encounter_spawned.connect(_on_encounter_spawned)
	_spawner.encounter_removed.connect(_on_encounter_removed)
	_spawner.rewards_granted.connect(_on_rewards_granted)
	_pvp.opponent_in_range.connect(_on_opponent_in_range)
	_pvp.opponent_left_range.connect(_on_opponent_left_range)
	_hud.action_pressed.connect(_on_action)
	_hud.menu_requested.connect(open_menu)
	_hud.look_dragged.connect(_look)
	_hud.prompt_answered.connect(_on_prompt_answered)
	var notch := Messages.notch_inset(get_viewport())
	_hud.offset_left = notch
	_hud.offset_right = -notch
	_cover.add_child(Messages.loading_note())
	_mist = FogMap.create_mist()
	add_child(_mist)
	_spawn_npcs()
	_activate_warrior(_first_able_warrior())
	travel_to(_profile.current_region)


## Dragging turns the camera left and right, and tilts it up and down.
func _look(relative: Vector2) -> void:
	_pivot.rotation.y -= relative.x * 0.006
	_pivot.rotation.x = clampf(_pivot.rotation.x - relative.y * 0.004, LOOK_DOWN_LIMIT, LOOK_UP_LIMIT)


## Open ground: unlocked, not lava, no deeper than wading depth, and no trunk or boulder in the way.
func can_stand_at(pos: Vector3) -> bool:
	var sampler := _streamer.sampler
	return sampler.biome_at(pos.x, pos.z) in _profile.unlocked_regions \
			and _streamer.ground_height(pos) > sampler.sea_y - float(GameData.combat().movement.wade_depth_m) \
			and not sampler.is_lava(pos.x, pos.z) and not _vegetation.is_blocked(pos)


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
	($WorldEnvironment as WorldEnvironment).environment.glow_enabled = preset.glow
	_camera.far = float(preset.view_distance_m)
	_streamer.set_reach(preset.lod_radii_chunks)
	_vegetation.apply_graphics(preset)
	_horizon.apply_graphics(float(preset.view_distance_m))


func travel_to(region: String) -> void:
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
	_camera.position = CAMERA_OFFSET
	_camera.global_position.y = maxf(_camera.global_position.y, _streamer.ground_height(_camera.global_position) + 1.0)
	if _cover.visible and _streamer.is_ready_at(pos):
		_cover.hide()
	_keep_frame_rate(delta)
	if pos.distance_to(_mist_center) > 30.0:
		_mist_center = pos
		FogMap.update_mist(_mist, _streamer.sampler, _profile.unlocked_regions, pos)
	_hud.show_status(_profile, GameData.warrior(_player.warrior_id).display_name, _player.hp_ratio(), _player.stamina_ratio(), _player.is_winded())
	_hud.show_squad(GameData.warrior(_player.warrior_id), _squad_members())
	_hud.show_cooldowns({"stomp": _player.cooldown_ratio(2), "skill": _player.cooldown_ratio(3)})
	_update_compass(pos)
	_update_npc_prompt(pos)
	_autosave -= delta
	if _autosave <= 0.0:
		_save()


func _physics_process(delta: float) -> void:
	_read_movement()
	if _menu == null:
		_play_actions(delta)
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
		elif encounter.members.size() > 1:
			offset = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * GameData.roll(GameData.world().wildlife.normal.group_spread_m, _spawner.rng)
		# A member stuck in fog or water could never be beaten, which would block the payout.
		var spot: Vector3 = encounter.position + offset
		if not can_stand_at(spot):
			spot = encounter.position
		spot.y = _streamer.ground_height(spot)
		var size: float = encounter.get("sizes", {}).get(member_id, 1.0)
		var body := _make_animal(encounter.species, size)
		add_child(body)
		body.global_position = spot
		body.rotation.y = randf() * TAU
		var health := Health.new()
		health.name = "Health"
		health.body = body
		body.add_child(health)
		var growth: Dictionary = GameData.world().wildlife.size
		health.setup(float(species.max_hp) * pow(size, float(growth.hp_power)), float(species.defense),
				float(species.attack) * pow(size, float(growth.attack_power)), species.category, "wild")
		var actor := {
			"node": body, "health": health, "encounter_id": encounter.id, "member_id": member_id, "home": body.global_position,
			"speed": float(species.speed), "cooldown": randf(), "leader": null, "chasing": false, "bite_in": 0.0,
			"place": Vector3.ZERO, "settled": false,
			"aggressive": species.get("temperament", "aggressive") == "aggressive",
		}
		# Distances count from the nose.
		actor.body_m = float(species.length_m) * size * 0.5
		health.half_length = maxf(health.half_side, actor.body_m)
		actor.stand_m = float(GameData.world().wildlife.stand_off_m) + actor.body_m
		health.died.connect(func(_by: Node) -> void: _defeat(actor))
		health.knocked.connect(func(push: Vector3) -> void: _combat.shove(body, push))
		var encounter_id: int = encounter.id
		health.damaged.connect(func(_amount: float, _by: Node, type: String) -> void:
			_provoked[encounter_id] = true
			if type not in ["bleed", "poison"]:
				body.flinch())
		health.status_added.connect(func(status: String, seconds: float) -> void:
			if status == "stagger":
				actor.bite_in = 0.0
				body.stagger(seconds))
		_actors.append(actor)
	if encounter.type == "pack":
		var leader: Warrior = WARRIOR_SCENE.instantiate()
		leader.warrior_id = encounter.leader_id
		leader.level = _profile.level
		leader.team = "wild"
		leader.can_stand_at = can_stand_at
		leader.ground_height = _streamer.ground_height
		leader.combat = _combat
		add_child(leader)
		leader.global_position = encounter.position
		var actor := {
			"node": leader, "health": leader.health, "encounter_id": encounter.id, "member_id": Spawner.LEADER,
			"home": encounter.position, "speed": 5.0, "cooldown": 1.0, "leader": leader, "aggressive": true,
			"chasing": false, "bite_in": 0.0, "place": Vector3.ZERO, "body_m": float(GameData.world().wildlife.warrior_body_m), "stand_m": float(GameData.world().wildlife.leader_stand_m),
		}
		leader.health.died.connect(func(_by: Node) -> void: _defeat(actor))
		_actors.append(actor)
		_hud.notify("A %s pack is nearby." % GameData.warrior(encounter.leader_id).display_name)


func _make_animal(species: String, size := 1.0) -> WildAnimal:
	var body := WildAnimal.new()
	body.can_stand_at = can_stand_at
	body.ground_height = _streamer.ground_height
	var path: String = GameData.world().wildlife.species[species].model
	if not _animal_scenes.has(path) and ResourceLoader.exists(path):
		_animal_scenes[path] = load(path) # Kept, so the next group appears without a hitch.
	body.setup(species, size)
	return body


func _on_encounter_removed(encounter: Dictionary, _reason: String) -> void:
	_provoked.erase(encounter.id)
	for actor in _actors:
		if actor.encounter_id == encounter.id and is_instance_valid(actor.node):
			actor.node.queue_free()
	_actors = _actors.filter(func(a: Dictionary) -> bool: return a.encounter_id != encounter.id)


func _update_actors(delta: float) -> void:
	var rules: Dictionary = GameData.world().wildlife
	var target := _player.global_position
	var attackers := 0
	# A group notices the player together, and loses sight of it together.
	var sight := {}
	for actor in _actors:
		sight[actor.encounter_id] = minf(sight.get(actor.encounter_id, INF), actor.node.global_position.distance_to(target))
	_surround_player()
	for actor in _actors:
		var node: Node3D = actor.node
		var health: Node = actor.health
		actor.cooldown = maxf(0.0, actor.cooldown - delta)
		var to_player := target - node.global_position
		var distance := to_player.length()
		# Once it is after the player it does not give up at the first step out of range, and once it has
		# turned back it does not change its mind at every step.
		var notices: float = rules.give_up_range_m if actor.chasing else rules.aggro_range_m
		var roams: float = rules.leash_range_m if actor.chasing else rules.rejoin_range_m
		var chasing: bool = not _player.is_ko() and _menu == null and sight[actor.encounter_id] < notices \
				and node.global_position.distance_to(actor.home) < roams \
				and (actor.aggressive or _provoked.has(actor.encounter_id))
		if chasing and not actor.chasing:
			actor.place = -to_player.normalized() * actor.stand_m
		actor.chasing = chasing
		var goal := Vector3.ZERO
		var close := false
		if health.has_status("stagger"):
			pass
		elif chasing:
			close = distance <= rules.attack_range_m + actor.body_m
			if actor.leader != null:
				if distance > actor.stand_m:
					goal = to_player
			else:
				# Once it stands in its place it does not shuffle about for every small change.
				goal = to_player + actor.place
				actor.settled = Vector2(goal.x, goal.z).length() < (0.6 if actor.settled else WildAnimal.ARRIVED_M)
				if actor.settled:
					goal = Vector3.ZERO
		elif node.global_position.distance_to(actor.home) > 2.0:
			goal = actor.home - node.global_position
		goal.y = 0.0
		if close:
			attackers += 1
			if actor.cooldown <= 0.0 and attackers <= int(rules.max_simultaneous_attackers):
				actor.cooldown = rules.attack_interval_s
				if actor.leader != null:
					actor.leader.face(to_player)
					# Pack leaders mostly use their type attack and sometimes stomp.
					actor.leader.try_slot(2 if randf() < 0.2 else 1)
				else:
					actor.bite_in = maxf(0.01, node.attack())
		if actor.leader != null:
			actor.leader.speed_scale = 0.75
			actor.leader.move_direction = goal.normalized() if goal.length() > 0.1 else Vector3.ZERO
			continue
		if actor.bite_in > 0.0:
			actor.bite_in -= delta
			if actor.bite_in <= 0.0 and distance <= rules.bite_reach_m + actor.body_m:
				_animal_bite(health)
		var pace: float = actor.speed if chasing else node.stroll_speed()
		node.move(goal, pace * (1.0 - health.status_value("slow")), delta)
		if chasing and goal == Vector3.ZERO or actor.bite_in > 0.0:
			node.face(to_player, delta)
	_keep_apart(delta)


## Gives everyone who is after the player a place to stand: on its own side and next to the others.
## Whoever does not fit around the player waits in a second row.
func _surround_player() -> void:
	var share := float(GameData.world().wildlife.motion.spacing) * 1.1
	var coming := _actors.filter(func(actor: Dictionary) -> bool: return actor.chasing)
	for actor in coming:
		var from_player: Vector3 = actor.node.global_position - _player.global_position
		actor.bearing = atan2(from_player.x, from_player.z)
		actor.gap = from_player.length() - actor.stand_m if actor.leader == null else 0.0
	coming.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.gap < b.gap)
	var behind := 0.0
	while not coming.is_empty():
		var row: Array[Dictionary] = []
		var taken := 0.0
		for actor: Dictionary in coming:
			actor.radius = actor.stand_m + behind
			actor.half_turn = actor.body_m * share / actor.radius
			if row.is_empty() or taken + actor.half_turn * 2.0 < TAU:
				taken += actor.half_turn * 2.0
				row.append(actor)
		coming = coming.filter(func(actor: Dictionary) -> bool: return actor not in row)
		_spread_row(row)
		behind += row.reduce(func(longest: float, actor: Dictionary) -> float: return maxf(longest, actor.body_m), 0.0) * 2.2


## Neighbours in a row push each other along until nobody is in anybody's way.
func _spread_row(row: Array[Dictionary]) -> void:
	row.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.bearing < b.bearing)
	var last := row.size() - 1
	for actor in row:
		actor.turn = actor.bearing
	for step in 6 if last > 0 else 0:
		for i in row.size():
			var a := row[i]
			var b := row[0 if i == last else i + 1]
			var missing: float = a.half_turn + b.half_turn - (b.turn - a.turn + (TAU if i == last else 0.0))
			if missing > 0.0:
				a.turn -= missing * 0.5
				b.turn += missing * 0.5
	for actor in row:
		# At most a sixth of the way round at a time, so nobody cuts through the player.
		var turn: float = actor.bearing + clampf(actor.turn - actor.bearing, -1.0, 1.0)
		actor.place = Vector3(sin(turn), 0.0, cos(turn)) * actor.radius


## Eases apart bodies that stand too close together: a group spreads out around the player, and nobody
## stands inside anybody else. Only animals give way.
func _keep_apart(delta: float) -> void:
	var rules: Dictionary = GameData.world().wildlife
	var spacing := float(rules.motion.spacing)
	var bodies: Array = _actors + [{"node": _player, "leader": _player, "body_m": float(rules.warrior_body_m)}]
	for i in bodies.size():
		for j in range(i + 1, bodies.size()):
			var a: Dictionary = bodies[i]
			var b: Dictionary = bodies[j]
			var apart: Vector3 = a.node.global_position - b.node.global_position
			apart.y = 0.0
			var gap := apart.length()
			var missing: float = (a.body_m + b.body_m) * spacing - gap
			if missing <= 0.0:
				continue
			var step := (apart / gap if gap > 0.01 else Vector3.RIGHT.rotated(Vector3.UP, i)) * missing * minf(0.5, 4.0 * delta)
			for push: Array in [[a, step], [b, -step]]:
				if push[0].leader != null:
					continue
				# Those at the front are not shoved into the player by the ones behind.
				var inward: Vector3 = _player.global_position - push[0].node.global_position
				inward.y = 0.0
				if inward.length() < push[0].stand_m + WildAnimal.ARRIVED_M:
					push[1] -= inward.normalized() * maxf(0.0, push[1].dot(inward.normalized()))
				var next: Vector3 = push[0].node.global_position + push[1]
				if can_stand_at(next):
					next.y = _streamer.ground_height(next)
					push[0].node.global_position = next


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


## Wild animals have no attack kit: a plain bite at their own attack value.
func _animal_bite(health: Node) -> void:
	_player.take_damage(CombatMath.raw_damage(health.attack, health.category, _player.category), health, "bite")


func _on_hit_landed(target: Node, amount: float, attacker: Node) -> void:
	var by_player: bool = attacker == _player.health or attacker.is_summon
	_combat.show_number(target, amount, Color(1.0, 0.95, 0.6) if by_player else Color(1.0, 0.35, 0.3))
	_combat.flash(target.body)
	if target.team == "wild":
		_combat.show_bar(target)
	if attacker == _player.health and not _hitstop_busy:
		_hitstop()


## A very short slow-down when the player lands a hit, so blows feel solid.
func _hitstop() -> void:
	_hitstop_busy = true
	Engine.time_scale = 0.05
	await get_tree().create_timer(float(GameData.combat().damage.hitstop_s), true, false, true).timeout
	Engine.time_scale = 1.0
	_hitstop_busy = false


func _defeat(actor: Dictionary) -> void:
	if not actor in _actors:
		return
	_actors.erase(actor)
	if actor.leader != null:
		actor.leader.move_direction = Vector3.ZERO
		get_tree().create_timer(2.5).timeout.connect(actor.node.queue_free)
	else:
		actor.node.die()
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
	if menu == "graphics":
		_next_graphics()
		return
	if _menu != null:
		return
	_store_hp()
	_actions.clear()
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
	var margin: Control = _menu.get_node("Margin")
	margin.offset_left = Messages.notch_inset(get_viewport())
	margin.offset_right = -margin.offset_left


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
	_autosave = AUTOSAVE_S
	_store_hp()
	var result := SaveManager.save_current()
	if not result.ok:
		push_error("Autosave failed: %s" % result.error)

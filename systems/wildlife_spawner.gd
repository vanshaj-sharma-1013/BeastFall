extends Node
## Tracks wildlife encounters. This node owns the rules and bookkeeping; the scene that
## uses it is responsible for bodies and AI, and reports defeats back here.

signal encounter_spawned(encounter: Dictionary)
signal encounter_removed(encounter: Dictionary, reason: String)
signal rewards_granted(encounter: Dictionary, rewards: Dictionary)

const GameData := preload("res://systems/game_data.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const Progression := preload("res://systems/progression.gd")

const LEADER := "leader"

var rng := RandomNumberGenerator.new()
var encounters: Dictionary = {}

var _next_id := 1
var _normal_timer := 0.0
var _pack_timer := 0.0


func _init() -> void:
	rng.randomize()
	_pack_timer = GameData.roll(GameData.world().wildlife.packs.first_spawn_s, rng)


## Advances spawn timers. `can_spawn_at(position) -> bool` filters out water and fogged land.
func tick(delta: float, player_pos: Vector3, biome: String, can_spawn_at: Callable) -> void:
	var rules: Dictionary = GameData.world().wildlife
	_expire(delta, player_pos)
	_normal_timer -= delta
	if _normal_timer <= 0.0:
		_normal_timer = GameData.roll(rules.normal.spawn_interval_s, rng)
		if count("normal") < int(rules.normal.max_active):
			var spot := _find_spot(player_pos, rules.normal.spawn_distance_m, can_spawn_at)
			if spot.is_finite():
				spawn_normal(biome, spot)
	_pack_timer -= delta
	if _pack_timer <= 0.0:
		_pack_timer = GameData.roll(rules.packs.spawn_interval_s, rng)
		if count("pack") < int(rules.packs.max_active):
			var spot := _find_spot(player_pos, rules.packs.spawn_distance_m, can_spawn_at)
			if spot.is_finite():
				spawn_pack(pick_leader(biome), spot)
			else:
				_pack_timer = 5.0


func count(type: String) -> int:
	return encounters.values().filter(func(e: Dictionary) -> bool: return e.type == type).size()


func spawn_normal(biome: String, position: Vector3) -> Dictionary:
	var options: Array[String] = []
	var species: Dictionary = GameData.world().wildlife.species
	for id: String in species:
		if biome in species[id].biomes:
			options.append(id)
	if options.is_empty():
		return {}
	# A group of one species: a lone animal or a few together.
	var members := {}
	for i in GameData.roll(GameData.world().wildlife.normal.group_size, rng):
		members["m%d" % i] = false
	return _register({
		"type": "normal",
		"species": options[rng.randi_range(0, options.size() - 1)],
		"position": position,
		"members": members,
		"sizes": roll_sizes(members.keys()),
	})


## A pack of the leader's own species plus one humanoid beast warrior leading it.
func spawn_pack(leader_id: String, position: Vector3) -> Dictionary:
	var leader := GameData.warrior(leader_id)
	if leader.is_empty():
		return {}
	var rules: Dictionary = GameData.world().wildlife.packs
	var members := {}
	for i in GameData.roll(rules.pack_size, rng):
		members["m%d" % i] = false
	return _register({
		"type": "pack",
		"species": leader.pack_species,
		"leader_id": leader_id,
		"leader_defeated": false,
		"position": position,
		"members": members,
		"sizes": roll_sizes(members.keys()),
		"time_left": float(rules.lifetime_s),
		"claimed": false,
	})


## A size factor for each animal. Each one gets its own share of the size range, so a group
## always mixes small and big animals, and the exact sizes differ every time.
func roll_sizes(ids: Array) -> Dictionary:
	var rules: Dictionary = GameData.world().wildlife.size
	var slots := range(ids.size())
	for i in range(slots.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var keep: int = slots[i]
		slots[i] = slots[j]
		slots[j] = keep
	var sizes := {}
	for i in ids.size():
		sizes[ids[i]] = lerpf(float(rules.min), float(rules.max), (slots[i] + 0.25 + 0.5 * rng.randf()) / ids.size())
	return sizes


## Chooses a rarity by weight among those native to the biome, then a warrior of that rarity.
func pick_leader(biome: String) -> String:
	var weights: Dictionary = GameData.world().wildlife.packs.leader_rarity_weights
	var by_rarity := {}
	for entry: Dictionary in GameData.warriors():
		if entry.primary_biome == biome:
			by_rarity.get_or_add(entry.rarity, []).append(entry.id)
	var available := {}
	for rarity_id: String in by_rarity:
		available[rarity_id] = weights.get(rarity_id, 0)
	var picked := GameData.pick_weighted(available, rng)
	if picked.is_empty():
		return ""
	var ids: Array = by_rarity[picked]
	return ids[rng.randi_range(0, ids.size() - 1)]


## Marks one animal (or LEADER) as beaten and pays out if that finishes the encounter.
## Returns the rewards granted by this defeat, or {}.
func report_defeat(profile: Dictionary, encounter_id: int, member_id: String) -> Dictionary:
	if not encounters.has(encounter_id):
		return {}
	var encounter: Dictionary = encounters[encounter_id]
	if member_id == LEADER and encounter.type == "pack":
		if encounter.leader_defeated:
			return {}
		encounter.leader_defeated = true
	elif encounter.members.get(member_id, true):
		return {}
	else:
		encounter.members[member_id] = true

	var rewards := {}
	if encounter.type == "normal":
		rewards = ShardUnlock.claim_normal_reward(profile, rng)
		rewards.levels_gained = Progression.grant_player_xp(profile, "normal_kill")
	elif ShardUnlock.is_full_clear(encounter):
		rewards = ShardUnlock.claim_pack_payout(profile, encounter, rng)
		rewards.levels_gained = Progression.grant_player_xp(profile, "pack_clear")
	elif member_id != LEADER and GameData.economy().hunt_rewards.pack_clear.members_grant_normal_rewards:
		rewards = ShardUnlock.claim_normal_reward(profile, rng)
	if not rewards.is_empty():
		rewards_granted.emit(encounter, rewards)
	var all_down: bool = encounter.members.values().all(func(down: bool) -> bool: return down)
	if (encounter.type == "normal" and all_down) or encounter.get("claimed", false):
		_remove(encounter_id, "cleared")
	return rewards


## Compass ping for the closest pack leader hunt.
## Bearing is in degrees clockwise from north (-Z).
func get_nearest_spawn_bearing(player_pos: Vector3) -> Dictionary:
	var best := {"found": false, "bearing_deg": 0.0, "distance_m": INF, "encounter_id": -1, "leader_id": ""}
	for encounter: Dictionary in encounters.values():
		if encounter.type != "pack":
			continue
		var offset: Vector3 = encounter.position - player_pos
		var distance := Vector2(offset.x, offset.z).length()
		if distance < best.distance_m:
			best = {
				"found": true,
				"bearing_deg": fposmod(rad_to_deg(atan2(offset.x, -offset.z)), 360.0),
				"distance_m": distance,
				"encounter_id": encounter.id,
				"leader_id": encounter.leader_id,
			}
	return best


func clear_all(reason := "reset") -> void:
	for id: int in encounters.keys():
		_remove(id, reason)


func _register(encounter: Dictionary) -> Dictionary:
	encounter.id = _next_id
	_next_id += 1
	encounters[encounter.id] = encounter
	encounter_spawned.emit(encounter)
	return encounter


func _remove(id: int, reason: String) -> void:
	var encounter: Dictionary = encounters[id]
	encounters.erase(id)
	encounter_removed.emit(encounter, reason)


func _expire(delta: float, player_pos: Vector3) -> void:
	var despawn: float = GameData.world().wildlife.normal.despawn_distance_m
	for id: int in encounters.keys():
		var encounter: Dictionary = encounters[id]
		if encounter.type == "normal":
			if player_pos.distance_to(encounter.position) > despawn:
				_remove(id, "out_of_range")
		else:
			encounter.time_left -= delta
			if encounter.time_left <= 0.0:
				_remove(id, "expired")


func _find_spot(center: Vector3, distance: Dictionary, can_spawn_at: Callable) -> Vector3:
	for attempt in 12:
		var spot := center + Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU) * GameData.roll(distance, rng)
		if can_spawn_at.call(spot):
			return spot
	return Vector3.INF

extends Node
## Proximity PvP prompts and loot. Player positions come from whatever network layer is
## plugged in. In production, resolve_loot() must run on the server.

signal opponent_in_range(player_id: String, distance_m: float)
signal opponent_left_range(player_id: String)
signal duel_requested(player_id: String)
signal duel_started(player_id: String)
signal duel_declined(player_id: String, reason: String)

const GameData := preload("res://systems/game_data.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")

var _in_range: Dictionary = {}
var _cooldown_until: Dictionary = {}
var _pending: Dictionary = {}


## `others` maps player_id -> Vector3. Prompts once per approach, not every frame.
func update_nearby(player_pos: Vector3, others: Dictionary, now: float) -> void:
	var rules: Dictionary = GameData.economy().pvp
	for id: String in _in_range.keys():
		if not others.has(id) or player_pos.distance_to(others[id]) > rules.pvp_detection_radius_m:
			_in_range.erase(id)
			_pending.erase(id)
			opponent_left_range.emit(id)
	for id: String in others:
		var distance := player_pos.distance_to(others[id])
		if _in_range.has(id) or distance > rules.pvp_detection_radius_m or now < _cooldown_until.get(id, 0.0):
			continue
		_in_range[id] = true
		opponent_in_range.emit(id, distance)
	for id: String in _pending.keys():
		if now >= _pending[id]:
			decline_duel(id, now, "timeout")


func request_duel(player_id: String, now: float) -> Dictionary:
	if not _in_range.has(player_id):
		return GameData.fail("out_of_range")
	if now < _cooldown_until.get(player_id, 0.0):
		return GameData.fail("cooldown")
	if _pending.has(player_id):
		return GameData.fail("already_requested")
	_pending[player_id] = now + GameData.economy().pvp.request_timeout_s
	duel_requested.emit(player_id)
	return GameData.ok()


func accept_duel(player_id: String) -> Dictionary:
	if not _pending.erase(player_id):
		return GameData.fail("no_pending_request")
	duel_started.emit(player_id)
	return GameData.ok()


func decline_duel(player_id: String, now: float, reason := "declined") -> void:
	_pending.erase(player_id)
	_cooldown_until[player_id] = now + GameData.economy().pvp.decline_cooldown_s
	duel_declined.emit(player_id, reason)


## Moves 1-3 random items from loser to winner. `outcome` is a key of pvp.outcomes.
## Only unconverted shards, coins, meat and potions are ever read here: owned warriors
## and converted shards are not in the pool and cannot be added to it through JSON.
static func resolve_loot(winner: Dictionary, loser: Dictionary, outcome: String, rng: RandomNumberGenerator) -> Dictionary:
	var rules: Dictionary = GameData.economy().pvp
	if not rules.outcomes.has(outcome):
		return GameData.fail("unknown_outcome")
	if winner.account_id == loser.account_id:
		return GameData.fail("same_player")
	var pool := {}
	for type: String in rules.loot_pool:
		if not _droppable(loser, type).is_empty():
			pool[type] = rules.loot_pool[type].weight
	var item_count := int(GameData.pick_weighted(rules.outcomes[outcome].item_count_weights, rng))
	var items: Array[Dictionary] = []
	while items.size() < item_count and not pool.is_empty():
		var type := GameData.pick_weighted(pool, rng)
		if type.is_empty():
			break
		pool.erase(type)
		var ids := _droppable(loser, type)
		var id: String = ids[rng.randi_range(0, ids.size() - 1)]
		var amount := _roll_amount(_balance(loser, type, id), rules.loot_pool[type].fraction, rng)
		_add(loser, type, id, -amount)
		_add(winner, type, id, amount)
		items.append({"type": type, "id": id, "amount": amount})
	return GameData.ok({"items": items})


static func _max_fraction(fraction: Dictionary) -> float:
	return minf(fraction.max, GameData.economy().pvp.hard_max_fraction)


## Ids of this loot type the loser holds enough of to lose at least one unit.
static func _droppable(profile: Dictionary, type: String) -> Array[String]:
	var candidates: Array = []
	match type:
		"shards":
			candidates = profile.shards.unconverted.keys()
		"potions":
			candidates = profile.potions.keys()
		"coins", "meat":
			candidates = [type]
	var fraction: Dictionary = GameData.economy().pvp.loot_pool[type].fraction
	var ids: Array[String] = []
	for id: String in candidates:
		if _drop_ceiling(_balance(profile, type, id), fraction) >= 1:
			ids.append(id)
	return ids


## Most units that may drop. Always leaves the loser at least one.
static func _drop_ceiling(balance: int, fraction: Dictionary) -> int:
	return mini(floori(balance * _max_fraction(fraction)), balance - 1)


static func _roll_amount(balance: int, fraction: Dictionary, rng: RandomNumberGenerator) -> int:
	var rolled := floori(balance * rng.randf_range(fraction.min, _max_fraction(fraction)))
	return clampi(rolled, 1, _drop_ceiling(balance, fraction))


static func _balance(profile: Dictionary, type: String, id: String) -> int:
	match type:
		"shards":
			return ShardUnlock.unconverted(profile, id)
		"potions":
			return int(profile.potions.get(id, 0))
	return int(profile[id])


static func _add(profile: Dictionary, type: String, id: String, amount: int) -> void:
	match type:
		"shards":
			ShardUnlock.add_unconverted(profile, id, amount)
		"potions":
			profile.potions[id] = int(profile.potions.get(id, 0)) + amount
		_:
			profile[id] += amount

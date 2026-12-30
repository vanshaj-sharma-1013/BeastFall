extends RefCounted
## What changes hands after a duel (online/duel.gd): 1 to 3 kinds of things the loser drops. The loser's
## phone picks them with drop(), and the winner's phone adds them with pick_up().
## Only unconverted shards, coins, meat and potions are ever read here: owned warriors and converted
## shards are not in the pool and cannot be added to it through JSON.

const GameData := preload("res://systems/game_data.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")


## How clear a win was, a key of pvp.outcomes: by the share of health the winner's squad has left.
static func outcome(winner_share: float) -> String:
	var rules: Dictionary = GameData.economy().pvp.outcome_by_health_left
	if winner_share < float(rules.close_below):
		return "close"
	return "decisive" if winner_share >= float(rules.decisive_from) else "standard"


## Takes 1 to 3 kinds of things away from the loser. Returns them: [{"type", "id", "amount"}].
static func drop(loser: Dictionary, how: String, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var rules: Dictionary = GameData.economy().pvp
	var pool := {}
	for type: String in rules.loot_pool:
		if not _droppable(loser, type).is_empty():
			pool[type] = rules.loot_pool[type].weight
	var item_count := int(GameData.pick_weighted(rules.outcomes[how].item_count_weights, rng))
	var items: Array[Dictionary] = []
	while items.size() < item_count and not pool.is_empty():
		var type := GameData.pick_weighted(pool, rng)
		if type.is_empty():
			break
		pool.erase(type)
		var ids := _droppable(loser, type)
		var id: String = ids[rng.randi_range(0, ids.size() - 1)]
		var amount := _roll_amount(_balance(loser, type, id), rules.loot_pool[type], rng)
		_add(loser, type, id, -amount)
		items.append({"type": type, "id": id, "amount": amount})
	return items


## Gives the winner what another phone says was dropped, as far as the rules allow it. Returns what they got.
static func pick_up(winner: Dictionary, items: Array) -> Array[Dictionary]:
	var pool: Dictionary = GameData.economy().pvp.loot_pool
	var got: Array[Dictionary] = []
	for item: Dictionary in items:
		if pool.has(item.type) and item.id in _ids(winner, item.type) and not got.any(func(before: Dictionary) -> bool: return before.type == item.type):
			var amount := clampi(int(item.amount), 0, int(pool[item.type].most))
			if amount > 0:
				_add(winner, item.type, item.id, amount)
				got.append({"type": item.type, "id": item.id, "amount": amount})
	return got


## Such as "35 coins" or "3 Lynx shards".
static func describe(item: Dictionary) -> String:
	match item.type:
		"shards":
			return "%d %s shards" % [item.amount, GameData.warrior(item.id).display_name]
		"potions":
			return "%d %s potion%s" % [item.amount, item.id, "" if item.amount == 1 else "s"]
	return "%d %s" % [item.amount, item.id]


static func _ids(profile: Dictionary, type: String) -> Array:
	match type:
		"shards":
			return GameData.warriors().map(func(entry: Dictionary) -> String: return entry.id)
		"potions":
			return profile.potions.keys()
	return [type] if type in ["coins", "meat"] else []


static func _max_fraction(fraction: Dictionary) -> float:
	return minf(fraction.max, GameData.economy().pvp.hard_max_fraction)


## Ids of this loot type the loser holds enough of to lose at least one unit.
static func _droppable(profile: Dictionary, type: String) -> Array[String]:
	var rules: Dictionary = GameData.economy().pvp.loot_pool[type]
	var ids: Array[String] = []
	for id: String in _ids(profile, type):
		if _drop_ceiling(_balance(profile, type, id), rules) >= 1:
			ids.append(id)
	return ids


## Most units that may drop. Always leaves the loser at least one.
static func _drop_ceiling(balance: int, rules: Dictionary) -> int:
	return mini(int(rules.most), mini(floori(balance * _max_fraction(rules.fraction)), balance - 1))


static func _roll_amount(balance: int, rules: Dictionary, rng: RandomNumberGenerator) -> int:
	var rolled := floori(balance * rng.randf_range(rules.fraction.min, _max_fraction(rules.fraction)))
	return clampi(rolled, 1, _drop_ceiling(balance, rules))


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

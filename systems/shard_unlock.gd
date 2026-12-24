extends RefCounted
## Shard payouts from pack hunts and conversion of shards into warriors.

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")


## An encounter pays out only when the leader and every pack member are down.
static func is_full_clear(encounter: Dictionary) -> bool:
	if encounter.get("type", "") != "pack" or encounter.members.is_empty():
		return false
	return encounter.leader_defeated \
			and encounter.members.values().all(func(defeated: bool) -> bool: return defeated)


## Applies the payout for a cleared pack. Each encounter can be claimed once.
static func claim_pack_payout(profile: Dictionary, encounter: Dictionary, rng: RandomNumberGenerator = null) -> Dictionary:
	if encounter.get("type", "") != "pack":
		return GameData.fail("not_a_pack")
	if encounter.claimed:
		return GameData.fail("already_claimed")
	if not is_full_clear(encounter):
		return GameData.fail("pack_not_cleared")
	var rules: Dictionary = GameData.economy().hunt_rewards.pack_clear
	var leader := GameData.warrior(encounter.leader_id)
	var shards := GameData.roll(rules.shards[leader.rarity], rng)
	var coins := GameData.roll(rules.coins, rng)
	encounter.claimed = true
	add_unconverted(profile, encounter.leader_id, shards)
	profile.coins += coins
	return GameData.ok({"warrior_id": encounter.leader_id, "shards": shards, "coins": coins, "meat": 0})


## Coins and occasional meat for an ordinary animal. Never shards.
static func claim_normal_reward(profile: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var rules: Dictionary = GameData.economy().hunt_rewards.normal
	var coins := GameData.roll(rules.coins, rng)
	var meat := GameData.roll(rules.meat, rng) if rng.randf() < rules.meat_chance else 0
	profile.coins += coins
	profile.meat += meat
	return GameData.ok({"coins": coins, "meat": meat, "shards": 0})


static func add_unconverted(profile: Dictionary, warrior_id: String, amount: int) -> void:
	var pool: Dictionary = profile.shards.unconverted
	pool[warrior_id] = int(pool.get(warrior_id, 0)) + amount


static func unconverted(profile: Dictionary, warrior_id: String) -> int:
	return int(profile.shards.unconverted.get(warrior_id, 0))


## Spends the required shards and unlocks the warrior permanently.
static func convert(profile: Dictionary, warrior_id: String) -> Dictionary:
	var entry := GameData.warrior(warrior_id)
	if entry.is_empty():
		return GameData.fail("unknown_warrior")
	if profile.owned_warriors.has(warrior_id):
		return GameData.fail("already_owned")
	var required := int(entry.shards_required)
	var have := unconverted(profile, warrior_id)
	if have < required:
		return GameData.fail("not_enough_shards", {"have": have, "required": required})
	profile.shards.unconverted[warrior_id] = have - required
	profile.shards.converted[warrior_id] = int(profile.shards.converted.get(warrior_id, 0)) + required
	grant_warrior(profile, warrior_id)
	return GameData.ok({"warrior_id": warrior_id})


static func grant_warrior(profile: Dictionary, warrior_id: String) -> void:
	if not profile.owned_warriors.has(warrior_id):
		profile.owned_warriors[warrior_id] = SaveManager.new_warrior_state()

extends RefCounted
## Coin shop, consumables and region unlocks. Functions change the profile only on success.

const GameData := preload("res://systems/game_data.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const Progression := preload("res://systems/progression.gd")

const DAY_S := 86400


# --- Meat and potions ---------------------------------------------------------

static func buy_meat(profile: Dictionary, amount: int) -> Dictionary:
	if amount <= 0:
		return GameData.fail("invalid_amount")
	var paid := _spend(profile, amount * int(GameData.economy().meat.buy_price))
	if paid.ok:
		profile.meat += amount
	return paid


static func sell_meat(profile: Dictionary, amount: int) -> Dictionary:
	if amount <= 0:
		return GameData.fail("invalid_amount")
	if profile.meat < amount:
		return GameData.fail("not_enough_meat")
	var earned := amount * int(GameData.economy().meat.sell_price)
	profile.meat -= amount
	profile.coins += earned
	return GameData.ok({"earned": earned})


static func buy_potion(profile: Dictionary, kind: String, amount := 1) -> Dictionary:
	var rules: Dictionary = GameData.economy().potions
	if not rules.has(kind):
		return GameData.fail("unknown_potion")
	if amount <= 0:
		return GameData.fail("invalid_amount")
	var paid := _spend(profile, amount * int(rules[kind].price))
	if paid.ok:
		profile.potions[kind] = int(profile.potions.get(kind, 0)) + amount
	return paid


## Feeds one meat. In battle each warrior has a cooldown and a KO'd warrior cannot eat.
static func feed_warrior(profile: Dictionary, warrior_id: String, in_battle: bool, now: int) -> Dictionary:
	var rules: Dictionary = GameData.economy().meat
	var check := _can_heal(profile, warrior_id, in_battle)
	if not check.ok:
		return check
	var state: Dictionary = profile.owned_warriors[warrior_id]
	if in_battle and now < int(state.meat_ready_at):
		return GameData.fail("cooldown", {"seconds_left": int(state.meat_ready_at) - now})
	if profile.meat < 1:
		return GameData.fail("not_enough_meat")
	profile.meat -= 1
	state.hp_ratio = minf(1.0, state.hp_ratio + rules.heal_ratio)
	if in_battle:
		state.meat_ready_at = now + int(rules.in_battle_cooldown_s)
	return GameData.ok({"hp_ratio": state.hp_ratio})


static func use_health_potion(profile: Dictionary, warrior_id: String, in_battle := false) -> Dictionary:
	var check := _can_heal(profile, warrior_id, in_battle)
	if not check.ok:
		return check
	if int(profile.potions.get("health", 0)) < 1:
		return GameData.fail("no_potion")
	var state: Dictionary = profile.owned_warriors[warrior_id]
	profile.potions.health -= 1
	state.hp_ratio = minf(1.0, state.hp_ratio + GameData.economy().potions.health.heal_ratio)
	return GameData.ok({"hp_ratio": state.hp_ratio})


## Raises a warrior, not the player, and only up to a daily limit.
static func use_xp_potion(profile: Dictionary, warrior_id: String, now: int) -> Dictionary:
	var rules: Dictionary = GameData.economy().potions.xp
	if not profile.owned_warriors.has(warrior_id):
		return GameData.fail("warrior_locked")
	if int(profile.potions.get("xp", 0)) < 1:
		return GameData.fail("no_potion")
	if not Progression.can_gain_warrior_xp(profile, warrior_id):
		return GameData.fail("warrior_at_player_level")
	var today := day_index(now)
	# Moving the device clock backwards never resets the allowance.
	var used := 0 if today > int(profile.xp_potion.day) else int(profile.xp_potion.xp)
	var amount := int(rules.warrior_xp)
	if used + amount > int(rules.daily_xp_cap):
		return GameData.fail("daily_xp_cap")
	profile.xp_potion.day = maxi(today, int(profile.xp_potion.day))
	profile.xp_potion.xp = used + amount
	profile.potions.xp -= 1
	Progression.grant_warrior_xp(profile, warrior_id, amount)
	return GameData.ok({"xp": amount})


# --- Shards and warriors ------------------------------------------------------

## Price of the next `amount` shards. Each shard already bought today raises the price.
static func shard_price(profile: Dictionary, warrior_id: String, amount: int, now: int) -> int:
	var rules := _shop_rules(warrior_id)
	if rules.is_empty():
		return -1
	var bought := bought_today(profile, warrior_id, now)
	var total := 0
	for i in amount:
		total += ceili(rules.shard_price * pow(rules.shard_price_growth, bought + i))
	return total


static func buy_shards(profile: Dictionary, warrior_id: String, amount: int, now: int) -> Dictionary:
	if GameData.warrior(warrior_id).is_empty():
		return GameData.fail("unknown_warrior")
	var rules := _shop_rules(warrior_id)
	if rules.is_empty():
		return GameData.fail("rarity_not_sold")
	if amount <= 0:
		return GameData.fail("invalid_amount")
	if bought_today(profile, warrior_id, now) + amount > int(rules.shard_daily_cap):
		return GameData.fail("daily_cap")
	if _bought_this_week(profile, warrior_id, now) + amount > int(rules.shard_weekly_cap):
		return GameData.fail("weekly_cap")
	var paid := _spend(profile, shard_price(profile, warrior_id, amount, now))
	if not paid.ok:
		return paid
	_roll_over_shop(profile, now)
	profile.shop.daily[warrior_id] = int(profile.shop.daily.get(warrior_id, 0)) + amount
	profile.shop.weekly[warrior_id] = int(profile.shop.weekly.get(warrior_id, 0)) + amount
	ShardUnlock.add_unconverted(profile, warrior_id, amount)
	return paid


static func warrior_price(profile: Dictionary, warrior_id: String) -> int:
	var rules := _shop_rules(warrior_id)
	if rules.is_empty():
		return -1
	return ceili(rules.warrior_price * pow(rules.warrior_price_growth, int(profile.shop.warriors_bought)))


## Buys the finished warrior. The weekly cap is per rarity.
static func buy_warrior(profile: Dictionary, warrior_id: String, now: int) -> Dictionary:
	if GameData.warrior(warrior_id).is_empty():
		return GameData.fail("unknown_warrior")
	var rules := _shop_rules(warrior_id)
	if rules.is_empty():
		return GameData.fail("rarity_not_sold")
	if profile.owned_warriors.has(warrior_id):
		return GameData.fail("already_owned")
	var key := "warrior:" + String(GameData.warrior(warrior_id).rarity)
	if _bought_this_week(profile, key, now) >= int(rules.warrior_weekly_cap):
		return GameData.fail("weekly_cap")
	var paid := _spend(profile, warrior_price(profile, warrior_id))
	if not paid.ok:
		return paid
	_roll_over_shop(profile, now)
	profile.shop.weekly[key] = int(profile.shop.weekly.get(key, 0)) + 1
	profile.shop.warriors_bought += 1
	ShardUnlock.grant_warrior(profile, warrior_id)
	return paid


static func bought_today(profile: Dictionary, warrior_id: String, now: int) -> int:
	return 0 if day_index(now) > int(profile.shop.day) else int(profile.shop.daily.get(warrior_id, 0))


# --- Regions ------------------------------------------------------------------

## Unlocks land to explore. Never touches player level, so the energy cap is unaffected.
static func unlock_region(profile: Dictionary, region: String, method: String) -> Dictionary:
	var rules: Dictionary = GameData.economy().region_unlock
	if not GameData.world().regions.has(region):
		return GameData.fail("unknown_region")
	if region in profile.unlocked_regions:
		return GameData.fail("already_unlocked")
	match method:
		"level":
			if not rules.level_enabled:
				return GameData.fail("method_disabled")
			var required := int(GameData.world().regions[region].unlock_level)
			if profile.level < required:
				return GameData.fail("level_too_low", {"required": required})
		"currency_stub":
			# Placeholder for a verified store purchase. Off by default because it charges nothing.
			if not rules.currency_stub_enabled:
				return GameData.fail("method_disabled")
		_:
			return GameData.fail("unknown_method")
	profile.unlocked_regions.append(region)
	return GameData.ok({"region": region})


# --- Helpers ------------------------------------------------------------------

static func day_index(now: int) -> int:
	return floori(now / float(DAY_S))


## Weeks start on Monday (1970-01-01 was a Thursday).
static func week_index(now: int) -> int:
	return floori((day_index(now) + 3) / 7.0)


static func _shop_rules(warrior_id: String) -> Dictionary:
	return GameData.economy().warrior_shop.get(GameData.warrior(warrior_id).get("rarity", ""), {})


static func _bought_this_week(profile: Dictionary, key: String, now: int) -> int:
	return 0 if week_index(now) > int(profile.shop.week) else int(profile.shop.weekly.get(key, 0))


## Clears expired purchase counters. Only moves forward, so clock rollback gains nothing.
static func _roll_over_shop(profile: Dictionary, now: int) -> void:
	if day_index(now) > int(profile.shop.day):
		profile.shop.day = day_index(now)
		profile.shop.daily.clear()
	if week_index(now) > int(profile.shop.week):
		profile.shop.week = week_index(now)
		profile.shop.weekly.clear()


static func _spend(profile: Dictionary, cost: int) -> Dictionary:
	if profile.coins < cost:
		return GameData.fail("not_enough_coins", {"cost": cost})
	profile.coins -= cost
	return GameData.ok({"cost": cost})


static func _can_heal(profile: Dictionary, warrior_id: String, in_battle: bool) -> Dictionary:
	if not profile.owned_warriors.has(warrior_id):
		return GameData.fail("warrior_locked")
	var hp: float = profile.owned_warriors[warrior_id].hp_ratio
	if hp >= 1.0:
		return GameData.fail("full_health")
	if in_battle and hp <= 0.0:
		return GameData.fail("warrior_ko")
	return GameData.ok()

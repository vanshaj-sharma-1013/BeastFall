extends SceneTree
## Headless checks. Run from the project root:
##   godot --headless --path . -s tests/validate_systems.gd
## Exits with code 0 when everything passes and 1 otherwise.

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const Onboarding := preload("res://systems/auth_onboarding.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const Progression := preload("res://systems/progression.gd")
const SquadEnergy := preload("res://systems/squad_energy.gd")
const Spawner := preload("res://systems/wildlife_spawner.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const PvpLoot := preload("res://systems/pvp_loot.gd")
const EconomyShop := preload("res://systems/economy_shop.gd")
const KingdomBase := preload("res://systems/kingdom_base.gd")
const RaidManager := preload("res://systems/raid_manager.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const BoneValidator := preload("res://characters/bone_validator.gd")

const NOW := 1_800_000_000
const TEST_SAVE_DIR := "user://test_saves"

var _checks := 0
var _failures := 0
var _group := ""


class FixedAuth:
	extends Onboarding.AuthAdapter
	var result: Dictionary

	func _init(value: Dictionary) -> void:
		result = value

	func sign_in() -> Dictionary:
		return result


func _initialize() -> void:
	SaveManager.save_dir = TEST_SAVE_DIR
	_wipe_test_saves()
	for test: Callable in [test_files, test_roster, test_combat, test_energy_caps, test_pack_gating, test_normal_wildlife,
			test_compass, test_conversion, test_pvp_loot, test_pvp_proximity, test_shop, test_consumables, test_regions,
			test_kingdom, test_factory_offline, test_raid, test_raid_settlement, test_save, test_world, test_rig]:
		_group = test.get_method()
		test.call()
	_group = "test_onboarding"
	await test_onboarding()
	_wipe_test_saves()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(condition: bool, what: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL %s: %s" % [_group, what])


func check_error(result: Dictionary, code: String) -> void:
	check(not result.ok and result.error == code, "expected %s, got %s" % [code, result])


func make_profile(id: String, level := 1, warriors: Array = []) -> Dictionary:
	var profile := SaveManager.new_profile(id)
	profile.level = level
	profile.unlocked_regions = ["jungle"]
	for warrior_id: String in warriors:
		ShardUnlock.grant_warrior(profile, warrior_id)
	return profile


func make_rng(seed_value := 1) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


func _wipe_test_saves() -> void:
	for file in DirAccess.get_files_at(TEST_SAVE_DIR) if DirAccess.dir_exists_absolute(TEST_SAVE_DIR) else PackedStringArray():
		DirAccess.remove_absolute(TEST_SAVE_DIR.path_join(file))


# --- Tests --------------------------------------------------------------------

func test_files() -> void:
	for dir: String in ["res://systems", "res://world", "res://characters", "res://ui"]:
		for file in DirAccess.get_files_at(dir):
			if file.get_extension() == "gd":
				var script := load(dir.path_join(file)) as GDScript
				check(script != null and script.can_instantiate(), "%s compiles" % file)
			elif file.get_extension() == "tscn":
				var scene := load(dir.path_join(file)) as PackedScene
				check(scene != null and scene.can_instantiate(), "%s loads" % file)
			elif file.get_extension() == "gdshader":
				check(load(dir.path_join(file)) is Shader, "%s loads" % file)
	for file in DirAccess.get_files_at("res://data"):
		if file.get_extension() == "json":
			check(not GameData.table(file.get_basename()).is_empty(), "%s parses" % file)


func test_roster() -> void:
	var by_rarity := {}
	var ids := {}
	for entry: Dictionary in GameData.warriors():
		ids[entry.id] = true
		by_rarity[entry.rarity] = by_rarity.get(entry.rarity, 0) + 1
		for key: String in ["id", "display_name", "rarity", "category", "primary_biome", "energy_cost", "shards_required", "glb_path", "sockets", "animation_set"]:
			check(entry.has(key), "%s has %s" % [entry.id, key])
		check(entry.energy_cost == GameData.rarity(entry.rarity).squad_energy, "%s energy matches its rarity" % entry.id)
		check(GameData.combat().categories.has(entry.category), "%s category exists" % entry.id)
		check(GameData.world().regions.has(entry.primary_biome), "%s biome exists" % entry.id)
		check(GameData.world().wildlife.species.has(entry.pack_species), "%s pack species exists" % entry.id)
		check(GameData.economy().hunt_rewards.pack_clear.shards.has(entry.rarity), "%s has a payout" % entry.id)
	check(ids.size() == 16, "16 unique warriors")
	for rarity: String in ["common", "rare", "epic", "legendary"]:
		check(by_rarity.get(rarity, 0) == 4, "4 %s warriors" % rarity)


func test_combat() -> void:
	var categories: Dictionary = GameData.combat().categories
	check(categories.size() == 6, "6 categories")
	for a: String in categories:
		check(categories[a].strong_vs.size() == 2 and categories[a].weak_vs.size() == 2, "%s has 2 strong, 2 weak" % a)
		for b: String in categories[a].strong_vs:
			check(CombatMath.relation(b, a) == "disadvantage", "%s > %s is mirrored" % [a, b])
	check(is_equal_approx(CombatMath.category_modifier("fang", "wing"), 1.30 * 1.20), "advantage")
	check(is_equal_approx(CombatMath.category_modifier("wing", "fang"), 0.75 * 0.85), "disadvantage")
	check(is_equal_approx(CombatMath.category_modifier("fang", "venom"), 1.0), "neutral")
	check(is_equal_approx(CombatMath.category_modifier("fang", "wing", 9.0), 2.20), "upper clamp")
	check(is_equal_approx(CombatMath.category_modifier("wing", "fang", 0.01), 0.45), "lower clamp")
	check(is_equal_approx(CombatMath.warrior_stats("polar_bear", 1).attack / CombatMath.warrior_stats("lynx", 1).attack, 1.5), "legendary stats are 1.5x")
	check(is_equal_approx(CombatMath.stamina_cost("polar_bear", "dodge") / CombatMath.stamina_cost("lynx", "dodge"), 1.4 / 0.9), "drain scales with rarity")


func test_energy_caps() -> void:
	for pair: Array in [[1, 5], [9, 5], [10, 8], [19, 8], [20, 12], [29, 12], [30, 16], [39, 16], [40, 25], [60, 25]]:
		check(SquadEnergy.cap_for_level(pair[0]) == pair[1], "level %d cap is %d" % pair)
	var owned: Dictionary = make_profile("a", 1, ["polar_bear", "lynx", "raccoon", "barn_owl", "coyote", "wolverine"]).owned_warriors
	check(SquadEnergy.validate_squad(["polar_bear"], 1, owned).ok, "one legendary fits at level 1")
	check(SquadEnergy.has_error(SquadEnergy.validate_squad(["polar_bear", "lynx"], 9, owned), "over_energy_cap"), "6 energy rejected at level 9")
	check(SquadEnergy.validate_squad(["polar_bear", "lynx"], 10, owned).ok, "6 energy fits at level 10")
	var six := ["polar_bear", "lynx", "raccoon", "barn_owl", "coyote", "wolverine"]
	var result := SquadEnergy.validate_squad(six, 40, owned)
	check(SquadEnergy.has_error(result, "over_squad_size") and not SquadEnergy.has_error(result, "over_energy_cap"), "six warriors rejected")
	check(SquadEnergy.has_error(SquadEnergy.validate_squad(["snow_leopard"], 40, owned), "warrior_locked"), "locked warrior rejected")
	check(SquadEnergy.has_error(SquadEnergy.validate_squad(["lynx", "lynx"], 40, owned), "duplicate_warrior"), "duplicates rejected")


func test_pack_gating() -> void:
	var spawner := Spawner.new()
	spawner.rng.seed = 5
	for leader: String in ["lynx", "wolverine", "bengal_tiger", "dire_wolf_alpha"]:
		var profile := make_profile("hunter")
		var coins: int = profile.coins
		var pack := spawner.spawn_pack(leader, Vector3.ZERO)
		check(pack.members.size() >= 8 and pack.members.size() <= 10, "pack size")
		var ids: Array = pack.members.keys()
		spawner.report_defeat(profile, pack.id, Spawner.LEADER)
		for i in range(1, ids.size()):
			spawner.report_defeat(profile, pack.id, ids[i])
		check(ShardUnlock.unconverted(profile, leader) == 0 and profile.coins == coins, "no payout with one member standing")
		check_error(ShardUnlock.claim_pack_payout(profile, pack), "pack_not_cleared")
		spawner.report_defeat(profile, pack.id, ids[0])
		var payout_range: Dictionary = GameData.economy().hunt_rewards.pack_clear.shards[GameData.warrior(leader).rarity]
		var shards := ShardUnlock.unconverted(profile, leader)
		check(shards >= payout_range.min and shards <= payout_range.max, "%s shard payout in range" % leader)
		check(profile.coins - coins >= 300 and profile.coins - coins <= 500, "pack coins in range")
		check_error(ShardUnlock.claim_pack_payout(profile, pack), "already_claimed")
		check(not spawner.encounters.has(pack.id), "cleared pack is removed")
	var profile := make_profile("hunter")
	var pack := spawner.spawn_pack("lynx", Vector3.ZERO)
	for id: String in pack.members:
		spawner.report_defeat(profile, pack.id, id)
	check(profile.shards.unconverted.is_empty(), "no payout while the leader stands")
	for biome: String in GameData.world().region_order:
		for i in 20:
			check(GameData.warrior(spawner.pick_leader(biome)).get("primary_biome", "") == biome, "%s leader is native" % biome)
	spawner.free()


func test_normal_wildlife() -> void:
	var spawner := Spawner.new()
	spawner.rng.seed = 9
	var profile := make_profile("hunter")
	for biome: String in GameData.world().region_order:
		for i in 20:
			var before: int = profile.coins
			var animal := spawner.spawn_normal(biome, Vector3.ZERO)
			var rewards := spawner.report_defeat(profile, animal.id, "m0")
			check(profile.coins - before >= 40 and profile.coins - before <= 60 and rewards.shards == 0, "coins only")
	check(profile.shards.unconverted.is_empty(), "normal wildlife never drops shards")
	check(profile.meat > 3, "meat drops sometimes")
	# Timers eventually produce a pack, and respect the active limits.
	var most_packs := 0
	var most_animals := 0
	for i in 2000:
		spawner.tick(0.5, Vector3.ZERO, "jungle", func(_p: Vector3) -> bool: return true)
		most_packs = maxi(most_packs, spawner.count("pack"))
		most_animals = maxi(most_animals, spawner.count("normal"))
	check(most_packs == 1 and most_animals == 6, "active limits are reached and hold")
	spawner.clear_all()
	for i in 200:
		spawner.tick(5.0, Vector3.ZERO, "jungle", func(_p: Vector3) -> bool: return false)
	check(spawner.encounters.is_empty(), "nothing spawns where it is not allowed")
	spawner.free()


func test_compass() -> void:
	var spawner := Spawner.new()
	check(not spawner.get_nearest_spawn_bearing(Vector3.ZERO).found, "no ping without packs")
	spawner.spawn_normal("jungle", Vector3(1, 0, 0))
	spawner.spawn_pack("lynx", Vector3(100, 0, 0))
	spawner.spawn_pack("raccoon", Vector3(0, 0, 300))
	var ping := spawner.get_nearest_spawn_bearing(Vector3.ZERO)
	check(ping.leader_id == "lynx" and is_equal_approx(ping.bearing_deg, 90.0) and is_equal_approx(ping.distance_m, 100.0), "east is 90 degrees")
	check(is_equal_approx(spawner.get_nearest_spawn_bearing(Vector3(0, 0, 400)).bearing_deg, 0.0), "north is 0 degrees")
	spawner.free()


func test_conversion() -> void:
	var profile := make_profile("a")
	ShardUnlock.add_unconverted(profile, "lynx", 99)
	check_error(ShardUnlock.convert(profile, "lynx"), "not_enough_shards")
	ShardUnlock.add_unconverted(profile, "lynx", 6)
	check(ShardUnlock.convert(profile, "lynx").ok and profile.owned_warriors.has("lynx"), "100 shards unlock")
	check(ShardUnlock.unconverted(profile, "lynx") == 5 and profile.shards.converted.lynx == 100, "shards move to converted")
	check_error(ShardUnlock.convert(profile, "lynx"), "already_owned")


func test_pvp_loot() -> void:
	var rng := make_rng(3)
	var sizes := {}
	var types := {}
	for i in 600:
		var winner := make_profile("winner")
		var loser := make_profile("loser", 12, ["lynx", "polar_bear"])
		loser.shards.converted = {"lynx": 100, "polar_bear": 100}
		loser.shards.unconverted = {"wolverine": 40, "lynx": 8}
		loser.coins = 1000
		loser.meat = 20
		loser.potions = {"health": 6, "xp": 3}
		var before: Dictionary = loser.duplicate(true)
		var winner_before: Dictionary = winner.duplicate(true)
		var result := PvpLoot.resolve_loot(winner, loser, ["close", "standard", "decisive"][i % 3], rng)
		sizes[result.items.size()] = true
		check(loser.owned_warriors == before.owned_warriors and loser.shards.converted == before.shards.converted, "owned warriors and converted shards are immune")
		check(winner.owned_warriors.is_empty() and winner.shards.converted.is_empty(), "winner gains no converted assets")
		for id: String in before.shards.unconverted:
			var lost: int = before.shards.unconverted[id] - loser.shards.unconverted[id]
			check(lost >= 0 and lost <= before.shards.unconverted[id] * 0.25, "at most 25% of shards")
			check(lost == int(winner.shards.unconverted.get(id, 0)), "shards are conserved")
		check(loser.coins >= 800 and loser.coins + winner.coins == before.coins + winner_before.coins, "coins are partial and conserved")
		check(loser.meat > 0 and loser.potions.health > 0 and loser.potions.xp > 0, "nothing is emptied")
		for item: Dictionary in result.items:
			types[item.type] = true
	check(sizes.has(1) and sizes.has(2) and sizes.has(3) and sizes.size() == 3, "1 to 3 items")
	check(types.size() == 4, "every loot type appears")
	# Even broken tuning cannot wipe a player out.
	GameData.economy().pvp.loot_pool.shards.fraction = {"min": 1.0, "max": 5.0}
	GameData.economy().pvp.loot_pool.coins.fraction = {"min": 1.0, "max": 5.0}
	for i in 50:
		var loser := make_profile("loser")
		loser.shards.unconverted = {"lynx": 10}
		loser.coins = 100
		PvpLoot.resolve_loot(make_profile("winner"), loser, "decisive", rng)
		check(loser.shards.unconverted.lynx >= 5 and loser.coins >= 50, "hard limit holds")
	GameData.reload()
	var broke := make_profile("broke")
	broke.coins = 0
	broke.meat = 0
	broke.potions = {"health": 0, "xp": 0}
	check(PvpLoot.resolve_loot(make_profile("w"), broke, "decisive", rng).items.is_empty(), "nothing to take is fine")
	check_error(PvpLoot.resolve_loot(broke, broke, "close", rng), "same_player")


func test_pvp_proximity() -> void:
	var pvp := PvpLoot.new()
	var seen: Array[String] = []
	pvp.opponent_in_range.connect(func(id: String, _d: float) -> void: seen.append(id))
	pvp.update_nearby(Vector3.ZERO, {"near": Vector3(50, 0, 0), "far": Vector3(50.5, 0, 0)}, 0.0)
	pvp.update_nearby(Vector3.ZERO, {"near": Vector3(49, 0, 0), "far": Vector3(50.5, 0, 0)}, 1.0)
	check(seen == (["near"] as Array[String]), "prompts once, only inside 50 m")
	check_error(pvp.request_duel("far", 1.0), "out_of_range")
	check(pvp.request_duel("near", 1.0).ok and pvp.accept_duel("near").ok, "duel can start")
	check_error(pvp.accept_duel("near"), "no_pending_request")
	pvp.decline_duel("near", 2.0)
	check_error(pvp.request_duel("near", 3.0), "cooldown")
	check(pvp.request_duel("near", 100.0).ok, "can ask again after the cooldown")
	pvp.update_nearby(Vector3.ZERO, {"near": Vector3(10, 0, 0)}, 200.0)
	check_error(pvp.accept_duel("near"), "no_pending_request")
	pvp.free()


func test_shop() -> void:
	var day := EconomyShop.DAY_S
	var profile := make_profile("a")
	profile.coins = 1_000_000
	check_error(EconomyShop.buy_shards(profile, "bengal_tiger", 1, NOW), "rarity_not_sold")
	check_error(EconomyShop.buy_warrior(profile, "polar_bear", NOW), "rarity_not_sold")
	check_error(EconomyShop.buy_shards(profile, "lynx", 11, NOW), "daily_cap")
	check_error(EconomyShop.buy_shards(profile, "lynx", -5, NOW), "invalid_amount")
	var first := EconomyShop.shard_price(profile, "lynx", 1, NOW)
	check(EconomyShop.buy_shards(profile, "lynx", 10, NOW).ok, "daily allowance")
	check(EconomyShop.shard_price(profile, "lynx", 1, NOW) > first, "price rises")
	check_error(EconomyShop.buy_shards(profile, "lynx", 1, NOW), "daily_cap")
	check_error(EconomyShop.buy_shards(profile, "lynx", 1, NOW - 3 * day), "daily_cap")
	# Start of a week, so six consecutive days share one weekly allowance.
	var monday := (EconomyShop.week_index(NOW) + 1) * 7 * day - 3 * day
	for i in 4:
		check(EconomyShop.buy_shards(profile, "lynx", 10, monday + i * day).ok, "day %d" % i)
	check_error(EconomyShop.buy_shards(profile, "lynx", 1, monday + 4 * day), "weekly_cap")
	check(EconomyShop.buy_shards(profile, "lynx", 1, monday + 7 * day).ok, "new week resets")
	check(EconomyShop.buy_warrior(profile, "raccoon", NOW + 30 * day).ok, "common warrior")
	check_error(EconomyShop.buy_warrior(profile, "coyote", NOW + 30 * day), "weekly_cap")
	check(EconomyShop.buy_warrior(profile, "wolverine", NOW + 30 * day).ok, "rare warrior")
	var poor := make_profile("b")
	poor.coins = 10
	check_error(EconomyShop.buy_shards(poor, "lynx", 1, NOW), "not_enough_coins")
	check(poor.coins == 10 and poor.shards.unconverted.is_empty() and poor.shop.daily.is_empty(), "failed purchase changes nothing")


func test_consumables() -> void:
	var profile := make_profile("a", 20, ["lynx"])
	profile.coins = 10_000
	check_error(EconomyShop.buy_meat(profile, -1), "invalid_amount")
	check(EconomyShop.buy_meat(profile, 5).ok and EconomyShop.sell_meat(profile, 2).ok and profile.meat == 6, "meat trades both ways")
	check(GameData.economy().meat.sell_price < GameData.economy().meat.buy_price, "no meat arbitrage")
	var lynx: Dictionary = profile.owned_warriors.lynx
	check_error(EconomyShop.feed_warrior(profile, "lynx", false, NOW), "full_health")
	lynx.hp_ratio = 0.1
	check(EconomyShop.feed_warrior(profile, "lynx", true, NOW).ok, "feed in battle")
	check_error(EconomyShop.feed_warrior(profile, "lynx", true, NOW + 19), "cooldown")
	check(EconomyShop.feed_warrior(profile, "lynx", true, NOW + 20).ok, "cooldown ends")
	check(EconomyShop.feed_warrior(profile, "lynx", false, NOW + 21).ok, "no cooldown after battle")
	lynx.hp_ratio = 0.0
	check_error(EconomyShop.use_health_potion(profile, "lynx", true), "warrior_ko")
	check(EconomyShop.use_health_potion(profile, "lynx").ok and lynx.hp_ratio == 1.0, "potion restores fully")
	EconomyShop.buy_potion(profile, "xp", 10)
	for i in 5:
		check(EconomyShop.use_xp_potion(profile, "lynx", NOW).ok, "xp potion %d" % i)
	check_error(EconomyShop.use_xp_potion(profile, "lynx", NOW), "daily_xp_cap")
	check(profile.level == 20 and lynx.level > 1, "potions raise the warrior, not the player")
	var novice := make_profile("b", 1, ["lynx"])
	novice.potions.xp = 1
	check_error(EconomyShop.use_xp_potion(novice, "lynx", NOW), "warrior_at_player_level")
	check(novice.potions.xp == 1, "a refused potion is not spent")


func test_regions() -> void:
	var profile := make_profile("a", 1)
	check_error(EconomyShop.unlock_region(profile, "desert", "level"), "level_too_low")
	check_error(EconomyShop.unlock_region(profile, "desert", "currency_stub"), "method_disabled")
	GameData.economy().region_unlock.currency_stub_enabled = true
	check(EconomyShop.unlock_region(profile, "desert", "currency_stub").ok, "stub unlocks when enabled")
	GameData.reload()
	check(profile.level == 1 and SquadEnergy.cap_for_level(profile.level) == 5, "early unlock leaves the energy cap alone")
	profile.level = 60
	for region: String in ["mountains", "snow", "lava_ash"]:
		check(EconomyShop.unlock_region(profile, region, "level").ok, "%s by level" % region)
	check_error(EconomyShop.unlock_region(profile, "snow", "level"), "already_unlocked")
	var climber := make_profile("b")
	for i in 2000:
		Progression.grant_player_xp(climber, "pack_clear")
	check(climber.level > 40 and climber.level <= 60, "level cap holds")


func test_kingdom() -> void:
	var profile := make_profile("a", 9)
	profile.coins = 100_000
	check_error(KingdomBase.claim_plot(profile, "jungle_1"), "level_too_low")
	profile.level = 10
	check_error(KingdomBase.claim_plot(profile, "snow_1"), "region_locked")
	check_error(KingdomBase.claim_plot(profile, "jungle_1", ["jungle_1"]), "plot_occupied")
	check_error(KingdomBase.place_building(profile, "home", NOW), "no_plot")
	check(KingdomBase.claim_plot(profile, "jungle_1").ok, "claim")
	check_error(KingdomBase.claim_plot(profile, "jungle_2"), "plot_already_claimed")
	check_error(KingdomBase.place_building(profile, "meat_factory", NOW), "missing_requirement")
	check(KingdomBase.place_building(profile, "home", NOW).ok, "home")
	check_error(KingdomBase.place_building(profile, "home", NOW), "building_limit")
	check(KingdomBase.place_building(profile, "meat_factory", NOW).ok, "factory")
	check_error(KingdomBase.place_building(profile, "meat_factory", NOW), "building_limit")
	check(KingdomBase.upgrade_building(profile, 1, NOW).ok and KingdomBase.plot_tier(profile) == 2, "home upgrade raises the tier")
	check(KingdomBase.place_building(profile, "meat_factory", NOW).ok, "tier 2 allows a second factory")
	check_error(KingdomBase.place_building(profile, "wall", NOW), "building_not_available")
	KingdomBase.register_building("mint", {"display_name": "Mint", "role": "producer", "output": "coins", "enabled": true,
		"requires": ["home"], "max_count": 1, "levels": [{"cost_coins": 0, "production_per_hour": 10, "storage_cap": 50}]})
	check("mint" in KingdomBase.available_buildings() and KingdomBase.place_building(profile, "mint", NOW).ok, "registry is extensible")
	check(KingdomBase.collect_all(profile, NOW + 3600).collected.get("coins", 0) == 10, "registered producer works")
	KingdomBase.unregister_building("mint")


func test_factory_offline() -> void:
	var profile := make_profile("a", 10)
	profile.coins = 100_000
	KingdomBase.claim_plot(profile, "jungle_1")
	KingdomBase.place_building(profile, "home", NOW)
	var factory: Dictionary = KingdomBase.place_building(profile, "meat_factory", NOW).building
	var data := KingdomBase.level_data(factory)
	var rate := int(data.production_per_hour)
	var cap := int(data.storage_cap)
	check(KingdomBase.pending_output(factory, NOW) == 0, "starts empty")
	check(KingdomBase.pending_output(factory, NOW + 3600) == rate, "one hour")
	check(KingdomBase.pending_output(factory, NOW + 365 * 86400) == cap, "a year offline stops at the cap")
	check(KingdomBase.pending_output(factory, NOW - 86400) == 0, "clock set back yields nothing")
	var meat: int = profile.meat
	KingdomBase.collect_all(profile, NOW + 365 * 86400)
	KingdomBase.collect_all(profile, NOW + 365 * 86400)
	check(profile.meat == meat + cap, "collecting twice pays once")
	# Collecting often must not lose or create production.
	var start := NOW + 365 * 86400
	meat = profile.meat
	for i in range(1, 361):
		KingdomBase.collect_all(profile, start + i * 100)
	check(profile.meat - meat == rate * 10, "frequent collection matches the hourly rate")
	var later := start + 36000
	KingdomBase.upgrade_building(profile, factory.id, later + 3600)
	check(factory.level == 2 and KingdomBase.pending_output(factory, later + 3600) == 0, "upgrade settles old output first")


func test_raid() -> void:
	var commons := ["lynx", "raccoon", "barn_owl", "coyote"]
	var member := func(id: String, warriors: Array, level := 40) -> Dictionary:
		return {"profile": make_profile(id, level, warriors), "warriors": warriors}
	var codes := func(party: Array) -> Array:
		return RaidManager.validate_party(party).errors.map(func(e: Dictionary) -> String: return e.code)
	check(codes.call([member.call("a", commons), member.call("b", commons.slice(0, 2))]) == ["under_min_raid_warriors"], "6 rejected")
	check(RaidManager.validate_party([member.call("a", commons), member.call("b", commons.slice(0, 3))]).ok, "7 accepted")
	check(RaidManager.validate_party([member.call("a", commons), member.call("b", commons.slice(0, 3)), member.call("c", commons.slice(0, 3))]).ok, "10 accepted")
	check(codes.call([member.call("a", commons), member.call("b", commons), member.call("c", commons.slice(0, 3))]) == ["over_max_raid_warriors"], "11 rejected")
	var two := commons.slice(0, 2)
	check("too_many_players" in codes.call([member.call("a", two), member.call("b", two), member.call("c", two), member.call("d", two)]), "4 players rejected")
	check("over_player_contribution" in codes.call([member.call("a", commons + ["wolverine"]), member.call("b", two)]), "per-player limit")
	check("under_player_contribution" in codes.call([member.call("a", commons), member.call("b", commons), member.call("c", [])]), "every player contributes")
	check("over_energy_cap" in codes.call([member.call("a", ["polar_bear", "snow_leopard"], 10), member.call("b", commons)]), "player energy cap applies")
	check("duplicate_player" in codes.call([member.call("a", commons), member.call("a", commons)]), "same player twice")
	var cheat: Dictionary = member.call("a", commons)
	cheat.profile.owned_warriors.erase("lynx")
	check("warrior_locked" in codes.call([cheat, member.call("b", commons)]), "unowned warrior")
	var lobby := RaidManager.new()
	for id: String in ["a", "b", "c"]:
		check(lobby.join(make_profile(id)).ok, "join %s" % id)
	check_error(lobby.join(make_profile("d")), "party_full")
	lobby.leave("b")
	check_error(lobby.join(make_profile("a")), "already_joined")


func test_raid_settlement() -> void:
	var commons := ["lynx", "raccoon", "barn_owl", "coyote"]
	var party: Array = []
	for id: String in ["a", "b"]:
		party.append({"profile": make_profile(id, 20, commons), "warriors": commons})
	var defender := make_profile("d", 10, ["polar_bear"])
	check_error(RaidManager.finish_raid(party, defender, 1.0, NOW), "target_has_no_base")
	defender.coins = 10_000
	defender.meat = 100
	defender.shards.unconverted = {"lynx": 30}
	KingdomBase.claim_plot(defender, "jungle_1")
	KingdomBase.place_building(defender, "home", NOW)
	KingdomBase.place_building(defender, "meat_factory", NOW)
	var now := NOW + 4 * 3600
	var total := func(key: String) -> int: return defender[key] + party[0].profile[key] + party[1].profile[key]
	var coins: int = total.call("coins")
	var meat: int = total.call("meat") + KingdomBase.pending_total(defender, "meat", now)
	var owned: Dictionary = defender.owned_warriors.duplicate(true)
	check(not RaidManager.finish_raid(party, defender, 0.3, now).victory and total.call("coins") == coins, "a failed raid takes nothing")
	var result := RaidManager.finish_raid(party, defender, 1.0, now)
	check(result.ok and result.victory and result.loot.coins > 0 and result.loot.meat > 0, "victory pays")
	check(total.call("coins") == coins, "coins conserved")
	check(total.call("meat") + KingdomBase.pending_total(defender, "meat", now) == meat, "meat conserved")
	check(defender.owned_warriors == owned and defender.shards.unconverted.lynx == 30, "warriors and shards untouched")
	check_error(RaidManager.finish_raid(party, defender, 1.0, now + 60), "target_shielded")


func test_save() -> void:
	var profile := make_profile("save_test", 7, ["lynx"])
	profile.display_name = "Tëst Hunter"
	profile.owned_warriors.lynx.hp_ratio = 0.375
	profile.owned_warriors.lynx.meat_ready_at = NOW
	check(SaveManager.save(profile).ok, "save")
	var loaded := SaveManager.load_profile("save_test")
	check(loaded == profile, "round trip is exact")
	check(loaded.coins is int and loaded.owned_warriors.lynx.meat_ready_at is int, "integers survive")
	profile.coins = 999
	SaveManager.save(profile)
	var path := SaveManager.path_for("save_test")
	FileAccess.open(path, FileAccess.WRITE).store_string("{broken")
	check(SaveManager.load_profile("save_test").get("display_name", "") == "Tëst Hunter", "backup is used when the save is damaged")
	profile.coins = 1234
	SaveManager.save(profile)
	check(SaveManager.load_profile("save_test").coins == 1234, "saving over a damaged file works")
	FileAccess.open(path, FileAccess.WRITE).store_string("{\"account_id\": \"save_test\", \"level\": \"x\"}")
	var repaired := SaveManager.load_profile("save_test")
	check(repaired.level == 1 and repaired.kingdom.has("plot_id"), "missing and mistyped fields get defaults")
	check(SaveManager.load_profile("nobody").is_empty() and not SaveManager.is_corrupt("nobody"), "unknown account")


func test_world() -> void:
	for size_km: float in [6.0, 30.0]:
		var sampler := ChunkStreamer.Sampler.new(size_km)
		for region: String in sampler.biomes:
			var center := sampler.region_center(region)
			check(sampler.biome_at(center.x, center.z) == region, "%s center is in %s at %d km" % [region, region, size_km])
			check(sampler.is_land(center.x, center.z), "%s center is land at %d km" % [region, size_km])
		check(not sampler.is_land(-size_km * 499.0, -size_km * 499.0), "corners are sea at %d km" % size_km)
		for plot: Dictionary in GameData.kingdom().plots:
			var c: Array = GameData.world().regions[plot.region].center
			var uv := Vector2(c[0] + plot.offset[0], c[1] + plot.offset[1])
			var pos := (uv - Vector2(0.5, 0.5)) * sampler.size_m
			check(sampler.biomes[sampler.biome_index(uv)] == plot.region and sampler.is_land(pos.x, pos.y), "plot %s is valid land at %d km" % [plot.id, size_km])


func test_rig() -> void:
	var skeleton := BoneValidator.build_placeholder_skeleton()
	check(BoneValidator.validate_skeleton(skeleton).ok, "placeholder rig is valid")
	check(skeleton.find_bone("Tail") == -1, "no tail needed")
	var arm := skeleton.find_bone("LeftUpperArm")
	var rest := skeleton.get_bone_rest(arm)
	skeleton.set_bone_rest(arm, Transform3D(Basis(Vector3.BACK, deg_to_rad(-45.0)), rest.origin))
	check(not BoneValidator.validate_skeleton(skeleton).ok, "A-pose is rejected")
	skeleton.free()
	var partial := Skeleton3D.new()
	partial.add_bone("Hips")
	check(BoneValidator.validate_skeleton(partial).errors.size() == BoneValidator.BIPED.size() - 1, "missing bones are listed")
	partial.free()
	check(BoneValidator.required_animations("biped_shared").size() == 12, "12 shared animations")


func test_onboarding() -> void:
	var regions := {}
	for i in 24:
		var flow := Onboarding.new(FixedAuth.new({"ok": true, "account_id": "new_%d" % i}))
		check_error(flow.choose_starter("raccoon"), "wrong_step")
		check((await flow.login()).ok and flow.step == Onboarding.Step.NAME, "login leads to naming")
		check_error(flow.set_display_name("  a "), "name_length")
		check_error(flow.set_display_name("bad<b>"), "name_characters")
		check(flow.set_display_name("  Hunter ").ok and flow.profile.display_name == "Hunter", "name is trimmed")
		var region: String = flow.profile.starter_region
		regions[region] = true
		check(flow.profile.unlocked_regions == [region], "exactly one region open")
		# Quitting here and returning must keep the same region.
		var resumed := Onboarding.new(FixedAuth.new({"ok": true, "account_id": "new_%d" % i}))
		await resumed.login()
		check(resumed.step == Onboarding.Step.STARTER and resumed.profile.starter_region == region, "region cannot be rerolled")
		check_error(resumed.choose_starter("polar_bear"), "invalid_starter")
		var starter: String = resumed.starter_options()[0]
		check(GameData.warrior(starter).primary_biome == region, "native starter is offered first")
		check(resumed.choose_starter(starter).ok and resumed.profile.owned_warriors.has(starter), "starter joins the roster")
		check_error(resumed.choose_starter(starter), "wrong_step")
	check(regions.size() == 2 and regions.has("jungle") and regions.has("snow"), "both starter regions occur")
	var offline := Onboarding.new(FixedAuth.new({"ok": false, "error": "offline"}))
	check_error(await offline.login(), "offline")

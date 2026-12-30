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
const PlantScatter := preload("res://world/plant_scatter.gd")
const Obstacles := preload("res://world/obstacles.gd")
const GraphicsSettings := preload("res://systems/graphics_settings.gd")
const Health := preload("res://systems/health.gd")
const CombatSystem := preload("res://world/combat_system.gd")
const WildAnimal := preload("res://characters/wild_animal.gd")
const Messages := preload("res://ui/messages.gd")
const ActionQueue := preload("res://characters/action_queue.gd")
const Hud := preload("res://ui/hud.gd")
const NearbyMap := preload("res://ui/nearby_map.gd")

const NOW := 1_800_000_000
const TEST_SAVE_DIR := "user://test_saves"
## Checks of the test phase, which come and go with the "testing" folder.
const TEST_PHASE_CHECKS := "res://testing/test_checks.gd"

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
			test_wild_groups, test_compass, test_nearby_map, test_conversion, test_pvp_loot, test_shop, test_consumables, test_regions,
			test_kingdom, test_factory_offline, test_raid, test_raid_settlement, test_save, test_world, test_terrain, test_trails, test_damage_rules,
			test_plants, test_graphics, test_rig]:
		_group = test.get_method()
		test.call()
	_group = "test_onboarding"
	await test_onboarding()
	# Nodes only get _ready() once the tree is running.
	await process_frame
	_group = "test_real_models"
	test_real_models()
	_group = "test_obstacles"
	test_obstacles()
	_group = "test_attacks"
	test_attacks()
	_group = "test_warrior_motion"
	test_warrior_motion()
	_group = "test_fast_actions"
	test_fast_actions()
	_group = "test_own_condition"
	test_own_condition()
	_group = "test_attack_reach"
	await test_attack_reach()
	_group = "test_lunge"
	await test_lunge()
	_group = "test_standing"
	await test_standing()
	_group = "test_zoom"
	test_zoom()
	_group = "test_sprint"
	test_sprint()
	_group = "test_touch"
	await test_touch()
	_group = "test_animal_motion"
	test_animal_motion()
	_group = "test_hunt"
	await test_hunt()
	_group = "test_phase"
	if ResourceLoader.exists(TEST_PHASE_CHECKS):
		await load(TEST_PHASE_CHECKS).run(self)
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
	spawner.clear_all() # The groups above still have members standing.
	# Timers eventually produce a pack, and respect the active limits.
	var most_packs := 0
	var most_animals := 0
	for i in 2000:
		spawner.tick(0.5, Vector3.ZERO, "jungle", func(_p: Vector3) -> bool: return true)
		most_packs = maxi(most_packs, spawner.count("pack"))
		most_animals = maxi(most_animals, spawner.count("normal"))
	check(most_packs == 1 and most_animals == int(GameData.world().wildlife.normal.max_active), "active limits are reached and hold")
	spawner.clear_all()
	for i in 200:
		spawner.tick(5.0, Vector3.ZERO, "jungle", func(_p: Vector3) -> bool: return false)
	check(spawner.encounters.is_empty(), "nothing spawns where it is not allowed")
	spawner.free()


func test_wild_groups() -> void:
	var spawner := Spawner.new()
	spawner.rng.seed = 21
	var species: Dictionary = GameData.world().wildlife.species
	var size_rules: Dictionary = GameData.world().wildlife.size
	var seen := {}
	var group_sizes := {}
	var mixed := true
	var in_range := true
	for region: String in GameData.world().region_order:
		for i in 150:
			var group := spawner.spawn_normal(region, Vector3.ZERO)
			seen[region + ":" + group.species] = true
			check(region in species[group.species].biomes, "%s lives in %s" % [group.species, region])
			var count: int = group.members.size()
			group_sizes[count] = true
			var sizes: Array = group.sizes.values()
			for s: float in sizes:
				in_range = in_range and s >= float(size_rules.min) and s <= float(size_rules.max)
			if count > 1:
				mixed = mixed and sizes.max() - sizes.min() >= (float(size_rules.max) - float(size_rules.min)) * (count - 1.5) / count - 0.001
			spawner.clear_all()
	check(group_sizes.keys().all(func(n: int) -> bool: return n >= 1 and n <= 4) and group_sizes.size() == 4, "groups of 1, 2, 3 and 4 all occur")
	check(in_range and mixed, "every animal has its own size and a group mixes small and big")
	for region: String in GameData.world().region_order:
		check(seen.has(region + ":wild_horse"), "horses roam the %s" % region)
	check(seen.has("jungle:wild_fox") and not seen.has("snow:wild_fox"), "foxes live in the jungle")
	check(seen.has("mountains:wild_bird") and not seen.has("jungle:wild_bird"), "eagles live in the mountains")
	check(seen.has("snow:wild_polar_bear") and not seen.has("desert:wild_polar_bear"), "polar bears live in the snow")
	for id: String in species:
		check(ResourceLoader.exists(species[id].model), "%s has a model" % id)
	var profile := make_profile("hunter")
	var group := {}
	while group.get("members", {}).size() < 3:
		spawner.clear_all()
		group = spawner.spawn_normal("jungle", Vector3.ZERO)
	var ids: Array = group.members.keys()
	spawner.report_defeat(profile, group.id, ids[0])
	check(spawner.encounters.has(group.id), "a group stays until every member is beaten")
	for i in range(1, ids.size()):
		spawner.report_defeat(profile, group.id, ids[i])
	check(not spawner.encounters.has(group.id), "a beaten group is removed")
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


func test_nearby_map() -> void:
	var here := Vector3(500, 20, -900)
	var reach := NearbyMap.range_m()
	check(NearbyMap.within_range(here, []).is_empty(), "an empty place shows nothing")
	var things := [
		{"at": here + Vector3(reach + 1.0, 0, 0), "kind": "animal", "name": "Wild Boar"},
		{"at": here + Vector3(0, 90, reach - 1.0), "kind": "animal", "name": "Wild Boar"},
		{"at": here + Vector3(5, 0, reach - 5.0), "kind": "animal", "name": "Wild Boar"},
		{"at": here + Vector3(0, 0, -50), "kind": "animal", "name": "Wild Boar"},
		{"at": here + Vector3(60, 0, 0), "kind": "leader", "name": "Wild Raccoon", "title": "Raccoon", "face": "raccoon"},
		{"at": here + Vector3(66, 0, 0), "kind": "animal", "name": "Wild Raccoon"},
	]
	var shown := NearbyMap.within_range(here, things)
	check(shown.size() == 5, "only what is close enough shows, however high it is")
	check(shown[2].place.y < 0.0 and shown[3].place.x > 0.0, "north is up and east is right")
	# The ground on it: the worn camp in the middle, and trees of the jungle around.
	var ground := ChunkStreamer.Sampler.new(ChunkStreamer.WORLD_SIZE_KM)
	var camp := ground.region_center("jungle")
	var picture := NearbyMap.paint(ground, camp, reach, [{"at": Vector2(camp.x + reach * 0.5, camp.z), "reach": 0.5, "hull": PackedVector2Array()}])
	@warning_ignore("integer_division")
	var middle := picture.get_pixel(NearbyMap.DOTS / 2, NearbyMap.DOTS / 2)
	@warning_ignore("integer_division")
	var tree := picture.get_pixel(NearbyMap.DOTS * 3 / 4, NearbyMap.DOTS / 2)
	check(middle.r > middle.g and tree.g > tree.r and tree.get_luminance() < 0.3, "the map shows the camp %s and a tree %s" % [middle, tree])
	var texts := NearbyMap.names(shown).map(func(entry: Dictionary) -> String: return entry.text)
	texts.sort()
	check(texts == ["Raccoon pack", "Wild Boar", "Wild Boar x2"], "each group has one name: %s" % [texts])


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
		var dropped := PvpLoot.drop(loser, ["close", "standard", "decisive"][i % 3], rng)
		check(PvpLoot.pick_up(winner, dropped) == dropped, "the winner gets all of it")
		sizes[dropped.size()] = true
		check(loser.owned_warriors == before.owned_warriors and loser.shards.converted == before.shards.converted, "owned warriors and converted shards are immune")
		check(winner.owned_warriors.is_empty() and winner.shards.converted.is_empty(), "winner gains no converted assets")
		for id: String in before.shards.unconverted:
			var lost: int = before.shards.unconverted[id] - loser.shards.unconverted[id]
			check(lost >= 0 and lost <= before.shards.unconverted[id] * 0.25, "at most 25% of shards")
			check(lost == int(winner.shards.unconverted.get(id, 0)), "shards are conserved")
		check(loser.coins >= 800 and loser.coins + winner.coins == before.coins + winner_before.coins, "coins are partial and conserved")
		check(loser.meat > 0 and loser.potions.health > 0 and loser.potions.xp > 0, "nothing is emptied")
		for item: Dictionary in dropped:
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
		PvpLoot.drop(loser, "decisive", rng)
		check(loser.shards.unconverted.lynx >= 5 and loser.coins >= 50, "hard limit holds")
	GameData.reload()
	var rich := make_profile("rich")
	rich.coins = 1000000
	rich.shards.unconverted = {"lynx": 5000}
	var most: Dictionary = GameData.economy().pvp.loot_pool
	for i in 50:
		for item: Dictionary in PvpLoot.drop(rich.duplicate(true), "decisive", rng):
			check(item.amount <= int(most[item.type].most), "nobody loses a fortune in one duel: %d %s" % [item.amount, item.id])
	# What another phone sends is only believed within the rules.
	var greedy := make_profile("greedy")
	var before_all: Dictionary = greedy.duplicate(true)
	var got := PvpLoot.pick_up(greedy, [{"type": "coins", "id": "coins", "amount": 999999999}, {"type": "coins", "id": "coins", "amount": 5}, {"type": "coins", "id": "level", "amount": 9},
			{"type": "level", "id": "level", "amount": 50}, {"type": "shards", "id": "unicorn", "amount": 5}, {"type": "shards", "id": "lynx", "amount": 4}, {"type": "meat", "id": "meat", "amount": -3}])
	check(got.size() == 2 and greedy.coins == before_all.coins + int(most.coins.most) and greedy.level == before_all.level, "a made-up haul is cut down: %s" % [got])
	check(greedy.shards.unconverted == {"lynx": 4} and greedy.meat == before_all.meat, "and nonsense is left out")
	check(PvpLoot.describe(got[1]) == "4 Lynx shards" and PvpLoot.describe({"type": "potions", "id": "health", "amount": 1}) == "1 health potion", "loot has a name")
	check(PvpLoot.outcome(0.1) == "close" and PvpLoot.outcome(0.5) == "standard" and PvpLoot.outcome(1.0) == "decisive", "a clear win brings more")
	var broke := make_profile("broke")
	broke.coins = 0
	broke.meat = 0
	broke.potions = {"health": 0, "xp": 0}
	check(PvpLoot.drop(broke, "decisive", rng).is_empty(), "nothing to take is fine")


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
	check(BoneValidator.required_animations("biped_shared").size() == 27, "27 shared animations")


func test_real_models() -> void:
	var clips := load(GameData.table("roster_manifest").rig.clip_library) as AnimationLibrary
	check(clips != null, "shared clip library loads")
	for animation: String in BoneValidator.required_animations("biped_shared"):
		if animation != "breathing_add": # Made per model from its own rest pose.
			check(clips != null and clips.has_animation(animation), "shared clip %s exists" % animation)
	for id: String in ["raccoon", "barn_owl", "lynx", "wolverine", "painted_dog", "coyote", "gila_monster", "mountain_ram", "bengal_tiger",
			"peregrine_falcon"]:
		var result := BoneValidator.validate_warrior(id)
		check(result.ok, "%s model is a valid T-pose biped %s" % [id, result.errors])
	var scene: PackedScene = load("res://characters/base_warrior.tscn")
	var warrior := scene.instantiate()
	warrior.warrior_id = "wolverine"
	root.add_child(warrior)
	var player := warrior.get_node("AnimationPlayer") as AnimationPlayer
	for animation: String in BoneValidator.required_animations("biped_shared"):
		check(player.has_animation(animation) and player.get_animation(animation).get_track_count() > 0, "wolverine has a working %s" % animation)
	var skeleton := warrior.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var hand := skeleton.find_bone("RightHand")
	var before := skeleton.get_bone_global_pose(hand).origin
	player.play("strike")
	player.seek(0.35, true)
	check(skeleton.get_bone_global_pose(hand).origin.distance_to(before) > 0.15, "a punch moves the hand")
	for blow: Array in [["strike", "RightHand"], ["slash_1", "LeftHand"], ["slash_2", "LeftHand"], ["slash_3", "LeftHand"], ["charge", "Head"]]:
		var clip := clips.get_animation(blow[0])
		check(clip.get_meta("from", "") == "Mixamo", "%s is the user's own Mixamo move" % blow[0])
		player.play(blow[0])
		player.seek(clip.get_marker_time("impact"), true)
		var reach := skeleton.get_bone_global_pose(skeleton.find_bone(blow[1])).origin.z - skeleton.get_bone_global_pose(skeleton.find_bone("Hips")).origin.z
		check(reach > 0.3, "%s reaches forward when it lands (%.2f m)" % [blow[0], reach])
	var ground := 10.0
	warrior.ground_height = func(_p: Vector3) -> float: return ground
	warrior.snap_to_ground()
	check(warrior.try_jump(), "a jump starts")
	var peak := 0.0
	for i in 120:
		warrior._physics_process(1.0 / 60.0)
		peak = maxf(peak, warrior.global_position.y - ground)
		if i == 9:
			check(warrior.is_airborne(), "the feet leave the ground after a short push-off")
	var height: float = GameData.combat().movement.jump_height_m
	check(absf(peak - height) < 0.15 and not warrior.is_airborne(), "jump peaks near %.1f m and lands (%.2f)" % [height, peak])
	warrior.ground_height = func(p: Vector3) -> float: return ground + maxf(0.0, p.x - warrior.position.x) * 3.0
	var start: Vector3 = warrior.global_position
	warrior.move_direction = Vector3.RIGHT
	for i in 30:
		warrior._physics_process(1.0 / 60.0)
	check(warrior.global_position.distance_to(start) < 0.05, "a 72 degree slope cannot be walked up")
	warrior.queue_free()


func test_damage_rules() -> void:
	check(is_equal_approx(CombatMath.final_damage(60.0, 25.0), 35.0), "damage is raw minus defense")
	check(is_equal_approx(CombatMath.final_damage(10.0, 25.0), 1.0), "every hit does at least 1")
	check(is_equal_approx(CombatMath.final_damage(60.0, 40.0, 0.5), 40.0), "armour piercing ignores half the defense")
	check(is_equal_approx(CombatMath.raw_damage(50.0, "fang", "wing", 1.2), 50.0 * 1.2 * 1.3 * 1.2), "type advantage multiplies raw damage")
	var required := BoneValidator.required_animations("biped_shared")
	for category: String in GameData.combat().categories:
		for slot in [1, 2, 3]:
			var attack := CombatMath.attack_for(category, slot)
			check(not attack.is_empty() and attack.has("kind") and float(attack.get("stamina", 0)) > 0.0, "%s has slot %d" % [category, slot])
			var clips: Array = attack.animation if attack.animation is Array else [attack.animation]
			for clip: String in clips:
				check(clip in required, "%s slot %d clip %s is in the animation set" % [category, slot, clip])
		check(float(CombatMath.attack_for(category, 3).cooldown_s) > 0.0, "%s skill has a cooldown" % category)
	for entry: Dictionary in GameData.warriors():
		check(GameData.combat().kits.has(entry.category), "%s has a kit" % entry.id)


func test_attacks() -> void:
	var combat: CombatSystem = CombatSystem.new()
	root.add_child(combat)
	var hero: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
	hero.warrior_id = "coyote"
	hero.combat = combat
	root.add_child(hero)
	hero.global_position = Vector3.ZERO
	hero.face(Vector3.BACK)
	var dummies: Array[Node] = []
	var dummy := func(at: Vector3, team := "wild", category := "horn") -> Node:
		var body := Node3D.new()
		root.add_child(body)
		body.global_position = at
		var health: Node = Health.new()
		health.body = body
		body.add_child(health)
		health.setup(400.0, 5.0, 10.0, category, team)
		dummies.append(health)
		return health
	var stomp := CombatMath.attack_for("pack", 2)
	var near: Node = dummy.call(Vector3(1.5, 0, 0))
	var far: Node = dummy.call(Vector3(4.0, 0, 0))
	var friend: Node = dummy.call(Vector3(-1.0, 0, 0), "player")
	check(combat.sweep(hero.health, Vector3.ZERO, hero.facing(), stomp, 1.1, 360.0) == 1, "stomp hits only the enemy within 2.5 m")
	var expected := CombatMath.final_damage(CombatMath.raw_damage(hero.health.attack, "pack", "horn", 1.1), 5.0)
	check(is_equal_approx(near.current_hp, 400.0 - expected) and far.current_hp == 400.0 and friend.current_hp == 400.0, "damage subtracts; no friendly fire")
	check(near.has_status("stagger"), "stomp staggers")
	check(friend.take_damage(100.0, hero.health) == 0.0 and hero.health.take_damage(100.0, hero.health) == 0.0, "no self or team damage")
	var behind: Node = dummy.call(Vector3(0, 0, -1.5))
	var claw := CombatMath.attack_for("claw", 1)
	combat.sweep(hero.health, Vector3.ZERO, Vector3.BACK, claw, 1.0, float(claw.arc_deg))
	check(behind.current_hp == 400.0, "a 110 degree sweep misses what is behind")
	var bitten: Node = dummy.call(Vector3(0, 0, 1.2))
	var bite := CombatMath.attack_for("fang", 1)
	var first := combat.strike(bitten, hero.health, bite, 1.2)
	var after_hit: float = bitten.current_hp
	for i in 4:
		bitten._process(0.5)
	check(first > 0.0 and bitten.current_hp < after_hit and bitten.current_hp > 0.0, "bleed ticks after the bite without killing in one go")
	bitten.add_status("marked", 4.0)
	hero.health.is_summon = true
	var marked := combat.strike(bitten, hero.health, bite, 1.0)
	hero.health.is_summon = false
	var plain := combat.strike(near, hero.health, bite, 1.0)
	check(marked > plain, "summons hit marked targets harder")
	for health in dummies:
		health.body.global_position = Vector3(0, 0, 50)
	check(combat.can_use(hero, CombatMath.attack_for("fang", 3)) and combat.last_refusal == "", "a skill still goes off with nobody in reach")
	var spat: Node = dummy.call(Vector3(0, 0, 4.0), "wild", "claw")
	var spitter: Node = dummy.call(Vector3(0, 0, -60), "player", "venom")
	spitter.attack = 50.0
	combat._shoot(spitter, Vector3.ZERO, Vector3.BACK, CombatMath.attack_for("venom", 1), null)
	for i in 20:
		combat._physics_process(0.05)
	var poisoned: float = spat.current_hp
	spat._process(1.1)
	check(poisoned < 400.0 and spat.current_hp < poisoned, "venom spit flies 4 m, hits and poisons")
	var lined: Node = dummy.call(Vector3(0.3, 0, 5.0))
	var past: Node = dummy.call(Vector3(0.3, 0, 8.0))
	var fissure := CombatMath.attack_for("horn", 3)
	combat._fissures.append({"me": hero.health, "attack": fissure, "origin": Vector3.ZERO, "dir": Vector3.BACK, "front": 0.0, "spikes": 0.0, "hit": []})
	for i in 30:
		combat._physics_process(0.05)
	check(lined.current_hp < 400.0 and past.current_hp == 400.0 and lined.has_status("stagger"), "fissure hits along its 6.5 m line only")
	var spun: Node = dummy.call(Vector3(1.0, 0, 0.5))
	var whirl := CombatMath.attack_for("claw", 3)
	combat._whirls.append({"warrior": hero, "attack": whirl, "left": float(whirl.duration_s), "wait": 0.0, "spin": 0.0})
	var start: float = spun.current_hp
	for i in 60:
		combat._physics_process(0.05)
	var per_tick := CombatMath.final_damage(CombatMath.raw_damage(hero.health.attack, "pack", "horn", float(whirl.multiplier)), 5.0)
	var ticks := roundi((start - spun.current_hp) / per_tick)
	check(ticks >= 7 and ticks <= 8, "whirlwind hits every 0.35 s for 2.5 s (%d hits)" % ticks)
	var call_pack := CombatMath.attack_for("pack", 3)
	hero.level = 1
	combat._summon(hero, call_pack)
	check(combat._summons_of(hero).size() == 1, "one summon at level 1")
	hero.level = 10
	combat._summon(hero, call_pack)
	combat._summon(hero, call_pack)
	check(combat._summons_of(hero).size() == 3, "three at level 10, never more")
	check(is_equal_approx(combat._summons[0].warrior.health.max_hp, hero.max_hp * 0.4), "summons have 40% health")
	check(not combat.can_use(hero, call_pack), "the pack cap blocks another call")
	for health in dummies:
		health.body.global_position = Vector3(0, 0, 80)
	hero.stamina = 100.0
	check(hero.try_slot(2) and hero.cooldown_left(2) > 2.9 and not hero.try_slot(2), "stomp goes on cooldown")
	for pal: Dictionary in combat._summons:
		pal.warrior.queue_free()
	hero.queue_free()
	combat.queue_free()
	for health in dummies:
		health.body.queue_free()


## The clips and the code that plays them: feet that stay put, blows that land on time, legs that
## keep running while the arms attack.
func test_warrior_motion() -> void:
	var clips := load(GameData.table("roster_manifest").rig.clip_library) as AnimationLibrary
	for animation: String in GameData.table("roster_manifest").animation_sets.biped_shared.combat:
		check(animation == "ko" or clips.has_animation(animation + "_upper"), "%s has an upper-body version" % animation)
		if animation not in ["hit_react", "ko", "swap_in"]:
			check(clips.get_animation(animation).has_marker("impact"), "%s marks its impact" % animation)
	var warrior: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
	warrior.warrior_id = "lynx"
	root.add_child(warrior)
	var player := warrior.get_node("AnimationPlayer") as AnimationPlayer
	var tree := warrior.get_node("AnimationTree") as AnimationTree
	var skeleton := warrior.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var leg := skeleton.get_bone_global_rest(skeleton.find_bone("LeftUpperLeg")).origin.y
	tree.active = false
	for gait: String in ["walk_loop", "run_loop", "sprint_loop"]:
		var clip := player.get_animation(gait)
		var shown := float(clip.get_meta("stride", 0.0)) * leg
		var swept := _planted_speed(player, skeleton, gait, [skeleton.find_bone("LeftToes"), skeleton.find_bone("RightToes")], 0.06)
		check(is_equal_approx(clip.length, 1.0) and clip.loop_mode == Animation.LOOP_LINEAR and absf(swept / shown - 1.0) < 0.25,
				"%s covers the ground its feet show (%.2f of %.2f m)" % [gait, swept, shown])
	tree.active = true
	check(player.get_animation("ko") == clips.get_animation("ko_female"), "the lynx falls her own way")
	for frame in 60:
		warrior.move_direction = Vector3.BACK
		warrior._physics_process(1.0 / 60.0)
	check(is_equal_approx(warrior._ground_speed, float(GameData.combat().movement.run_speed)), "a full stick runs at the run speed")
	warrior.play_combat("strike", 0.2)
	var hit := player.get_animation("strike").get_marker_time("impact")
	check(is_equal_approx(hit / float(tree.get("parameters/upper_rate/scale")), 0.2), "the blow lands when the damage does")
	check(not warrior._whole_body, "attacking on the run keeps the legs running")
	warrior.play_combat("stomp", 0.3)
	check(warrior._whole_body, "a stomp takes the legs as well")
	warrior.move_direction = Vector3.ZERO
	for frame in 90:
		warrior._physics_process(1.0 / 60.0)
	warrior.play_combat("strike", 0.2)
	check(warrior._whole_body, "attacking on the spot uses the whole body")
	warrior.health.take_damage(1e6)
	tree.advance(0.1)
	check(tree.get("parameters/life/current_state") == "down" and player.get_animation("ko").loop_mode == Animation.LOOP_NONE, "a beaten warrior stays down")
	warrior.setup("lynx", 1, 1.0)
	tree.advance(0.1)
	check(tree.get("parameters/life/current_state") == "up", "a fresh warrior stands")
	warrior.queue_free()


## Attack, dodge, swap, attack, pressed within a quarter of a second: all four happen, in order, and the
## roll is really seen.
func test_fast_actions() -> void:
	var combat: CombatSystem = CombatSystem.new()
	root.add_child(combat)
	for id: String in ["raccoon", "coyote", "black_rhino"]:
		var warrior: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
		warrior.warrior_id = id
		warrior.combat = combat
		root.add_child(warrior)
		var tree := warrior.get_node("AnimationTree") as AnimationTree
		tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var playback: AnimationNodeStateMachinePlayback = tree.get(warrior.PLAYBACK)
		var queue := ActionQueue.new()
		var done := []
		var start := func(action: String) -> void:
			done.append(action)
			match action:
				"slot1": check(warrior.try_slot(1), "%s attacks" % id)
				"dodge": check(warrior.try_dodge(), "%s dodges" % id)
				"swap":
					warrior.setup("lynx", 1, 1.0)
					warrior.enter()
		var presses := {0: "slot1", 5: "dodge", 10: "swap", 15: "slot1"}
		var rolled := 0
		for frame in 150:
			if presses.has(frame):
				queue.press(presses[frame])
			queue.update(1.0 / 60.0, warrior.blocker, start)
			warrior._physics_process(1.0 / 60.0)
			tree.advance(1.0 / 60.0)
			rolled += int(playback.get_current_node() == "dodge" and not tree.get("parameters/whole/active"))
		check(done == ["slot1", "dodge", "swap", "slot1"], "%s: every press plays, in order %s" % [id, done])
		check(rolled >= 20, "%s: the roll is seen for %d frames" % [id, rolled])
		check(warrior.global_position.length() > 4.0, "%s rolls away (%.1f m)" % [id, warrior.global_position.length()])
		warrior.queue_free()
	# Two rolls in a row are two rolls.
	var roller: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
	root.add_child(roller)
	roller.try_dodge()
	for frame in 90:
		if frame == 5:
			check(not roller.try_dodge() and roller.blocker("dodge") == ActionQueue.WAIT, "a roll is not cut short")
		if roller.blocker("dodge").is_empty() and frame < 40:
			roller.try_dodge()
		roller._physics_process(1.0 / 60.0)
	check(roller.global_position.length() > 9.0, "two quick rolls cover two rolls' ground (%.1f m)" % roller.global_position.length())
	roller.stamina = 0.0
	check(roller.blocker("dodge") == "Out of stamina", "says why it cannot dodge")
	roller.queue_free()
	var mashed := ActionQueue.new()
	for i in 10:
		mashed.press("slot1")
	check(mashed.size() == 1, "mashing a button does not pile up")
	mashed.update(10.0, func(_action: String) -> String: return ActionQueue.WAIT, Callable())
	check(mashed.size() == 0, "old presses are forgotten")
	combat.queue_free()


## Every squad member has its own stamina and cooldowns. They stay with it when it leaves the field and
## go on recovering there.
func test_own_condition() -> void:
	const TICK := 1.0 / 60.0
	var energy: Dictionary = GameData.energy().stamina
	var movement: Dictionary = GameData.combat().movement
	var full := float(energy.max)
	var stomp_s := float(GameData.combat().stomp.cooldown_s)
	var warrior: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
	warrior.warrior_id = "coyote"
	root.add_child(warrior)
	check(warrior.stamina == full and warrior.try_slot(2), "a warrior starts with full stamina and ready skills")
	warrior.stamina = 10.0
	warrior.setup("lynx", 1, 1.0)
	check(warrior.stamina == full and warrior.cooldown_left(2) == 0.0, "whoever comes in has its own stamina and skills")
	warrior.stamina = 40.0
	warrior.setup("coyote", 1, 1.0)
	check(is_equal_approx(warrior.stamina, 10.0) and is_equal_approx(warrior.cooldown_left(2), stomp_s), "swapping back and forth refills nothing")
	check(warrior.blocker("stomp").begins_with("Stomp is ready in"), "and the skill still says how long it takes")
	warrior.setup("lynx", 1, 1.0)
	check(is_equal_approx(warrior.stamina, 40.0), "for either of the two")
	for frame in 60 * 2:
		warrior._physics_process(TICK)
	warrior.setup("coyote", 1, 1.0)
	check(absf(warrior.stamina - 10.0 - 2.0 * float(energy.regen_per_s)) < 0.1 and absf(warrior.cooldown_left(2) - (stomp_s - 2.0)) < 0.01,
			"a resting warrior recovers for as long as it is away (%.1f stamina, stomp in %.2f s)" % [warrior.stamina, warrior.cooldown_left(2)])
	# The sprint button stays held through the swaps.
	var top_speed := func(id: String) -> float:
		warrior.setup(id, 1, 1.0)
		var fastest := 0.0
		for frame in 40:
			warrior._physics_process(TICK)
			fastest = maxf(fastest, warrior._ground_speed)
		return fastest
	warrior.stamina = 2.0
	warrior.move_direction = Vector3.BACK
	warrior.wants_sprint = true
	check(absf(top_speed.call("lynx") - float(movement.sprint_speed)) < 0.05, "a rested warrior sprints on")
	check(absf(top_speed.call("coyote") - float(movement.run_speed)) < 0.05 and warrior.is_winded(), "a tired one comes in running normally")
	check(absf(top_speed.call("lynx") - float(movement.sprint_speed)) < 0.05 and not warrior.is_winded(), "without tiring the other")
	warrior.wants_sprint = false
	warrior.buff_speed(0.5, 5.0)
	check(absf(top_speed.call("coyote") - float(movement.run_speed)) < 0.05, "being slowed stays with whoever was slowed")
	warrior.stamina = 0.0
	warrior.try_slot(2)
	warrior.refresh_squad()
	check(warrior.stamina == full and warrior.cooldown_left(2) == 0.0, "back at camp everyone is fresh")
	warrior.setup("lynx", 1, 1.0)
	check(warrior.stamina == full, "the others too")
	warrior.queue_free()


## Bites, claws, punches and wings land from where the warrior stands. Venom flies to its target, and the
## horn charge and the leap carry the warrior there. The next button waits until that is over, and what
## is still in the air keeps the strength of whoever sent it, also after a swap.
func test_attack_reach() -> void:
	var combat: CombatSystem = CombatSystem.new()
	root.add_child(combat)
	var hits := {}
	combat.hit_landed.connect(func(target: Node, amount: float, _by: Node) -> void: hits[target] = amount)
	var lanes: Array[Dictionary] = []
	# Warrior, metres to its target, two buttons, metres it has moved when the second one starts.
	for plan: Array in [["lynx", 1.7, "slot1", "dodge", 0.0], ["raccoon", 1.7, "slot1", "dodge", 0.0], ["coyote", 1.7, "slot1", "dodge", 0.0],
			["barn_owl", 3.0, "slot1", "dodge", 0.0], ["gila_monster", 5.0, "slot1", "swap", 0.0], ["black_rhino", 3.5, "slot1", "dodge", 4.0],
			["black_rhino", 3.5, "slot1", "swap", 4.0], ["lynx", 4.9, "skill", "swap", 3.9]]:
		var start := Vector3(lanes.size() * 40.0, 0, 0)
		var warrior: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
		warrior.warrior_id = plan[0]
		warrior.combat = combat
		root.add_child(warrior)
		warrior.global_position = start
		warrior.face(Vector3.BACK)
		var body := Node3D.new()
		root.add_child(body)
		body.global_position = start + Vector3.BACK * float(plan[1])
		var health: Node = Health.new()
		health.body = body
		body.add_child(health)
		health.setup(4000.0, 5.0, 10.0, "pack", "wild")
		var attack := CombatMath.attack_for(warrior.category, warrior.SLOTS[plan[2]])
		var queue := ActionQueue.new()
		queue.press(plan[2])
		queue.press(plan[3])
		lanes.append({"name": "%s %s, then %s" % [plan[0], plan[2], plan[3]], "warrior": warrior, "body": body, "health": health, "queue": queue, "start": start,
				"reach": plan[4], "moved": [], "damage": CombatMath.final_damage(CombatMath.raw_damage(warrior.health.attack, warrior.category, "pack", CombatSystem.combo_multiplier(attack, 0)), 5.0)})
	for frame in 80:
		for lane in lanes:
			lane.queue.update(1.0 / 60.0, lane.warrior.blocker, _start_in_lane.bind(lane))
		await physics_frame
	for lane in lanes:
		var moved: float = lane.moved[1] if lane.moved.size() == 2 else INF
		check(absf(moved - lane.reach) < (0.01 if lane.reach == 0.0 else 0.35), "%s: moved %.2f m, not %.1f m" % [lane.name, moved, lane.reach])
		check(is_equal_approx(hits.get(lane.health, 0.0), lane.damage), "%s: hits for %.1f, not %.1f" % [lane.name, hits.get(lane.health, 0.0), lane.damage])
		lane.warrior.queue_free()
		lane.body.queue_free()
	combat.queue_free()


## Nobody leans back: not in the world, and not in the lobby, in any habit. Ears change nothing at rest.
func test_standing() -> void:
	var clips := load(GameData.table("roster_manifest").rig.clip_library) as AnimationLibrary
	check(clips.get_animation("spin").length >= 2.5, "the whirlwind turns as long as it hits")
	var table: Dictionary = GameData.table("lobby_poses")
	for entry: Dictionary in GameData.warriors():
		var id: String = entry.id
		check(table.warriors.has(id), "%s has a stance of its own" % id)
		var pose: Dictionary = table.warriors[id]
		for part: Dictionary in [pose] + pose.habits:
			for side: String in ["left", "right"]:
				check(not part.has(side) or table.hands.has(part[side]), "%s: the hands know %s" % [id, part.get(side, "")])
			var bow := 0.0
			for bone: String in ["Hips", "Spine", "Chest"]:
				bow += float(pose.get("body", {}).get(bone, [0])[0]) + (float(part.get("body", {}).get(bone, [0])[0]) if part != pose else 0.0)
			check(bow >= 0.0, "%s never bends backwards (%.0f degrees)" % [id, bow])
		if not ResourceLoader.exists(entry.glb_path):
			continue
		var warrior: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
		warrior.warrior_id = id
		warrior.showcase = true
		root.add_child(warrior)
		for frame in 50:
			await process_frame
		var skeleton := warrior.find_child("GeneralSkeleton", true, false) as Skeleton3D
		var at := func(bone: String) -> Vector3: return skeleton.get_bone_global_pose(skeleton.find_bone(bone)).origin
		var feet: Vector3 = (at.call("LeftFoot") + at.call("RightFoot")) * 0.5
		var lean: Vector3 = at.call("Head") - feet
		check(rad_to_deg(atan2(lean.z, lean.y)) > -4.0, "%s stands straight (%.1f degrees)" % [id, rad_to_deg(atan2(lean.z, lean.y))])
		check((skeleton.find_bone("LeftEar") != -1) == pose.has("ears"), "%s has the ears it should" % id)
		warrior.queue_free()


## Pinching zooms within its limits, is remembered, and leaves walking and looking alone.
func test_zoom() -> void:
	const ViewZoom := preload("res://systems/view_zoom.gd")
	ViewZoom.path = TEST_SAVE_DIR.path_join("view.cfg")
	ViewZoom._percent = -1.0
	check(ViewZoom.percent() == 100 and is_equal_approx(ViewZoom.distance_scale(), 1.0), "the zoom starts at 100%")
	var hud: Control = (load("res://ui/hud.gd") as GDScript).new()
	hud.size = Vector2(1440, 648)
	root.add_child(hud)
	var turned := [0]
	hud.look_dragged.connect(func(_by: Vector2) -> void: turned[0] += 1)
	hud.pinched.connect(ViewZoom.change)
	hud.pinch_ended.connect(ViewZoom.keep)
	var send := func(event: InputEvent, finger: int, at: Vector2) -> void:
		event.index = finger
		event.position = at
		hud._input(event)
	var down := func(finger: int, at: Vector2, pressed: bool) -> void:
		var event := InputEventScreenTouch.new()
		event.pressed = pressed
		send.call(event, finger, at)
	for start: Vector2 in [Vector2(600, 300), Vector2(250, 500)]: # The second one is where the stick starts.
		ViewZoom._percent = 100.0
		down.call(0, start, true)
		down.call(1, start + Vector2(200, 0), true)
		send.call(InputEventScreenDrag.new(), 1, start + Vector2(260, 0))
		check(ViewZoom.percent() == 130 and turned[0] == 0 and hud.stick == Vector2.ZERO, "fingers apart from %s bring the warrior closer (%d%%)" % [start, ViewZoom.percent()])
		send.call(InputEventScreenDrag.new(), 1, start + Vector2(160, 0))
		check(ViewZoom.percent() == 80, "fingers together show more of the world (%d%%)" % ViewZoom.percent())
		down.call(0, start, false)
		down.call(1, start, false)
	ViewZoom._percent = -1.0
	check(ViewZoom.percent() == 80, "the phone remembers the zoom")
	ViewZoom.change(100.0)
	check(ViewZoom.percent() == int(ViewZoom.rules().max), "there is a closest")
	ViewZoom.change(0.001)
	check(ViewZoom.percent() == int(ViewZoom.rules().min), "and a furthest")
	hud.queue_free()


## The lynx's skill (executioner's bite) used with nobody near: it lunges ahead and bites what it reaches.
## With a target in reach it leaps at the target instead.
func test_lunge() -> void:
	var combat: CombatSystem = CombatSystem.new()
	root.add_child(combat)
	var hits := {}
	combat.hit_landed.connect(func(target: Node, amount: float, _by: Node) -> void: hits[target] = amount)
	var warrior: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
	warrior.warrior_id = "lynx"
	warrior.combat = combat
	root.add_child(warrior)
	warrior.global_position = Vector3.ZERO
	warrior.face(Vector3.BACK)
	warrior.stamina = 100.0
	var body := Node3D.new()
	root.add_child(body)
	body.global_position = Vector3(0, 0, 5.0) # Ahead, just beyond the bite's 4.5 m reach.
	var health: Node = Health.new()
	health.body = body
	body.add_child(health)
	health.setup(4000.0, 5.0, 10.0, "pack", "wild")
	check(combat.can_use(warrior, CombatMath.attack_for("fang", 3)), "nobody in reach at the start")
	check(warrior.try_slot(3), "the lynx's skill starts with nobody in reach")
	for frame in 90:
		await physics_frame
	check(warrior.global_position.distance_to(Vector3.ZERO) > 2.0, "it lunges forward (%.2f m)" % warrior.global_position.distance_to(Vector3.ZERO))
	check(hits.has(health), "and bites the target it reaches")
	check(warrior.cooldown_left(3) > 0.0, "the skill goes on cooldown")
	warrior.queue_free()
	body.queue_free()
	combat.queue_free()


func _start_in_lane(action: String, lane: Dictionary) -> void:
	var warrior: Node3D = lane.warrior
	lane.moved.append(warrior.global_position.distance_to(lane.start))
	match action:
		"dodge":
			warrior.try_dodge()
		"swap":
			warrior.setup("polar_bear", 1, 1.0)
			warrior.enter()
		_:
			warrior.try_slot(warrior.SLOTS[action])


func test_sprint() -> void:
	const TICK := 1.0 / 60.0
	var movement: Dictionary = GameData.combat().movement
	var warrior: Node3D = (load("res://characters/base_warrior.tscn") as PackedScene).instantiate()
	root.add_child(warrior)
	warrior.move_direction = Vector3.BACK
	warrior.wants_sprint = true
	for frame in 60 * 2:
		warrior._physics_process(TICK)
	check(is_equal_approx(warrior._ground_speed, float(movement.sprint_speed)), "holding sprint sprints")
	for frame in 60 * 8:
		warrior._physics_process(TICK)
	check(warrior.is_winded(), "sprinting uses up the stamina")
	var fastest := 0.0
	for frame in 60 * 10:
		warrior._physics_process(TICK)
		if frame > 10:
			fastest = maxf(fastest, warrior._ground_speed)
	check(absf(fastest - float(movement.run_speed)) < 0.05, "out of stamina it runs normally, even with sprint held (%.1f m/s)" % fastest)
	check(warrior.stamina > 50.0, "and gets its breath back")
	warrior.wants_sprint = false
	warrior._physics_process(TICK)
	warrior.wants_sprint = true
	for frame in 60:
		warrior._physics_process(TICK)
	check(absf(warrior._ground_speed - float(movement.sprint_speed)) < 0.05, "pressing sprint again sprints again")
	warrior.queue_free()


## Fingers anywhere outside the stick's corner turn the view, and near misses still press a button.
func test_touch() -> void:
	var hud: Hud = Hud.new()
	hud.size = Vector2(1440, 648)
	root.add_child(hud)
	var turned := [Vector2.ZERO]
	var pressed := []
	hud.look_dragged.connect(func(by: Vector2) -> void: turned[0] += by)
	hud.action_pressed.connect(func(action: String) -> void: pressed.append(action))
	var touch := func(finger: int, at: Vector2, down: bool) -> void:
		var event := InputEventScreenTouch.new()
		event.index = finger
		event.position = at
		event.pressed = down
		hud._input(event)
	var drag := func(finger: int, at: Vector2, by: Vector2) -> void:
		var event := InputEventScreenDrag.new()
		event.index = finger
		event.position = at
		event.relative = by
		hud._input(event)
	for at: Vector2 in [Vector2(720, 60), Vector2(300, 100), Vector2(500, 600), Vector2(720, 324), Vector2(1400, 250), Vector2(1000, 400)]:
		turned[0] = Vector2.ZERO
		touch.call(3, at, true)
		drag.call(3, at + Vector2(30, 20), Vector2(30, 20))
		touch.call(3, at, false)
		check(turned[0] == Vector2(30, 20), "dragging from %s turns the view" % at)
	touch.call(0, Vector2(130, 520), true)
	drag.call(0, Vector2(130, 440), Vector2(0, -80))
	check(hud.stick.is_equal_approx(Vector2.UP), "the stick walks")
	turned[0] = Vector2.ZERO
	touch.call(1, Vector2(900, 300), true)
	drag.call(1, Vector2(950, 300), Vector2(50, 0))
	touch.call(2, Vector2(200, 400), true)
	drag.call(2, Vector2(210, 400), Vector2(10, 0))
	check(turned[0] == Vector2(60, 0) and hud.stick.is_equal_approx(Vector2.UP), "looking works while walking, with any finger")
	pressed.clear()
	touch.call(4, hud._pad_center("slot1") + Vector2(-52, 10), true)
	touch.call(5, hud._pad_center("dodge"), true)
	check(pressed == ["slot1", "dodge"], "two thumbs press two buttons, near misses count %s" % [pressed])
	hud.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(hud.stick == Vector2.ZERO and hud._look_fingers.is_empty(), "leaving the game lets go of everything")
	hud.queue_free()
	await process_frame


func test_animal_motion() -> void:
	var rules: Dictionary = GameData.world().wildlife
	for id: String in rules.species:
		var animal := WildAnimal.new()
		animal.ground_height = func(at: Vector3) -> float: return at.z * 0.3
		animal.can_stand_at = func(at: Vector3) -> bool: return at.x < 3.0
		root.add_child(animal)
		animal.setup(id, 1.2)
		var player: AnimationPlayer = animal._anim
		check(player != null and WildAnimal.CLIPS.get_animation(id + "_attack").has_marker("impact"), "%s bites on time" % id)
		check(not animal._clip("hit").is_empty() and not animal._clip("death").is_empty(), "%s can flinch and fall" % id)
		if not rules.species[id].has("fly_height_m"):
			var skeleton := animal.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
			var paws := range(skeleton.get_bone_count()).filter(func(bone: int) -> bool:
				var bone_name := String(skeleton.get_bone_name(bone))
				return (bone_name.begins_with("front_") or bone_name.begins_with("back_")) and skeleton.get_bone_children(bone).is_empty() and "knee" not in bone_name)
			for gait: String in ["walk", "run"]:
				var shown := float(WildAnimal.CLIPS.get_animation("%s_%s" % [id, gait]).get_meta("natural_mps")) * 1.2
				var clip := "wild/%s_%s" % [id, gait]
				var swept := _planted_speed(player, skeleton, clip, paws) / player.get_animation(clip).length
				check(absf(swept / shown - 1.0) < 0.3, "%s %s covers the ground its paws show (%.2f of %.2f m/s)" % [id, gait, swept, shown])
		animal.global_position = Vector3.ZERO
		for frame in 240:
			animal.move(Vector3(0, 0, 8) - animal.global_position, float(rules.species[id].speed), 1.0 / 60.0)
		var gap := Vector2(animal.global_position.x, animal.global_position.z - 8.0).length()
		check(gap < 0.6 and is_equal_approx(animal.global_position.y, animal.global_position.z * 0.3), "%s arrives and stops (%.2f m off)" % [id, gap])
		check(rules.species[id].has("fly_height_m") or animal._model.rotation.x < -0.2, "%s leans into the slope" % id)
		for frame in 120:
			animal.move(Vector3(20, 0, 0), 5.0, 1.0 / 60.0)
		check(animal.global_position.x < 3.0, "%s stays where it can stand" % id)
		check(animal.attack() > 0.0 and animal.is_busy(), "%s stops to attack" % id)
		animal.die()
		check(animal.is_busy(), "%s lies still" % id)
		animal.queue_free()


## Runs into trees, cacti and stones of every region from random sides. Nobody may end up inside, and
## nobody may stay stuck.
func test_obstacles() -> void:
	var sampler := ChunkStreamer.Sampler.new(ChunkStreamer.WORLD_SIZE_KM)
	var size := float(GameData.world().streaming.chunk_size_m)
	var warrior: Node3D = load("res://characters/base_warrior.tscn").instantiate()
	root.add_child(warrior)
	var dice := RandomNumberGenerator.new()
	dice.seed = 5
	var kinds := {"stones": 0, "trunks": 0}
	for region: String in GameData.world().region_order:
		var center := sampler.region_center(region)
		var home := Vector2i(floori(center.x / size), floori(center.z / size))
		var obstacles := Obstacles.new()
		var solids := []
		for chunk: Vector2i in [home, home + Vector2i.RIGHT, home + Vector2i.DOWN, home + Vector2i.ONE]:
			var cells := PlantScatter.scatter(sampler, chunk, size, true)
			obstacles.set_chunk(chunk, cells)
			for cell: Dictionary in cells:
				solids.append_array(cell.solids)
		warrior.slide = obstacles.slide
		warrior.can_stand_at = func(at: Vector3) -> bool: return not obstacles.is_blocked(at)
		var inside := 0
		var stuck := 0
		for i in mini(60, solids.size()):
			var solid: Dictionary = solids[dice.randi_range(0, solids.size() - 1)]
			kinds["trunks" if solid.hull.is_empty() else "stones"] += 1
			var way := Vector2.from_angle(dice.randf() * TAU)
			var from: Vector2 = solid.at - way * (solid.reach + 3.0)
			warrior.global_position = obstacles.slide(Vector3(from.x, 0, from.y))
			if obstacles.is_blocked(warrior.global_position):
				continue # A gap too small to stand in.
			# Aims a little past the middle, as a player does, at the speed of a charge.
			var aim := Vector3(way.x, 0, way.y).rotated(Vector3.UP, 0.12)
			for step in 90:
				warrior._step(aim * 14.0 / 60.0)
				var at := Vector2(warrior.global_position.x, warrior.global_position.z)
				for other in obstacles._around(at, 0.0):
					if Geometry2D.is_point_in_polygon(at, other.hull) if not other.hull.is_empty() else at.distance_to(other.at) < other.reach:
						inside += 1
			var before := warrior.global_position
			for step in 30:
				warrior._step(Vector3(-way.x, 0, -way.y) * 5.0 / 60.0)
			if warrior.global_position.distance_to(before) < 0.5:
				stuck += 1
		check(inside == 0, "%s: nobody walks into a tree or stone (%d steps inside)" % [region, inside])
		check(stuck == 0, "%s: nobody sticks to one (%d stuck)" % [region, stuck])
	check(kinds.stones > 20 and kinds.trunks > 20, "both stones and trunks were tried %s" % kinds)
	warrior.queue_free()


## A hunt in the real world scene: wolves notice the player, run up, spread out, bite when their jaws
## close, give up when it gets away, and pay out once beaten.
func test_hunt() -> void:
	const TICK := 1.0 / 60.0
	var profile := make_profile("hunt_test", 5, ["raccoon"])
	profile.squad = ["raccoon"]
	profile.current_region = "jungle"
	SaveManager.current = profile
	change_scene_to_file("res://world/exploration.tscn")
	await scene_changed
	var world := current_scene
	var player: Node3D = world._player
	world.set_physics_process(false) # The test runs the clock itself.
	world._spawner.clear_all()
	var home: Vector3 = player.global_position + Vector3(0, 0, 8)
	world._spawner._register({"type": "normal", "species": "wild_wolf", "position": home, "members": {"m0": false, "m1": false, "m2": false}, "sizes": {"m0": 0.8, "m1": 1.0, "m2": 1.3}})
	check(world._actors.size() == 3, "three wolves stand in the world")
	var too_early := false
	var bitten := false
	var ran_through := false
	for frame in 60 * 8:
		var before: float = player.hp_ratio()
		var biting: bool = world._actors.any(func(actor: Dictionary) -> bool: return actor.bite_in > 0.0 and actor.bite_in <= TICK * 1.01)
		world._update_actors(TICK)
		bitten = bitten or player.hp_ratio() < before
		too_early = too_early or (player.hp_ratio() < before and not biting)
		player.set_hp_ratio(1.0) # Kept standing, or the wolves would leave.
		ran_through = ran_through or world._actors.any(func(actor: Dictionary) -> bool: return actor.node.global_position.distance_to(player.global_position) < actor.body_m)
	check(bitten and not too_early, "wolves bite, and only when their jaws close")
	check(not ran_through, "wolves stop in front of the player instead of running through")
	_check_surrounded(world, "wolf")

	world._spawner.spawn_pack("black_rhino", player.global_position + Vector3(0, 0, 9))
	var pack_leader: Dictionary = world._actors.filter(func(actor: Dictionary) -> bool: return actor.leader != null)[0]
	for frame in 60 * 8:
		world._update_actors(TICK)
		pack_leader.leader._physics_process(TICK)
		player.set_hp_ratio(1.0)
	_check_surrounded(world, "wolf or rhino")
	var leader_gap: float = pack_leader.node.global_position.distance_to(player.global_position)
	check(leader_gap > 0.7 and leader_gap < 1.8 and pack_leader.leader.move_direction == Vector3.ZERO, "the pack leader stops within reach (%.1f m)" % leader_gap)
	for encounter: Dictionary in world._spawner.encounters.values():
		if encounter.type == "pack":
			world._spawner._remove(encounter.id, "test")

	# The end of their territory, brought closer for the test. They turn back there, and do not change
	# their mind at every step.
	var wildlife: Dictionary = GameData.world().wildlife
	var real := [wildlife.leash_range_m, wildlife.rejoin_range_m]
	wildlife.leash_range_m = 8.0
	wildlife.rejoin_range_m = 5.0
	player.global_position += Vector3(0, 0, -8)
	var changes := 0
	for frame in 60 * 10:
		var minds: Array = world._actors.map(func(actor: Dictionary) -> bool: return actor.chasing)
		world._update_actors(TICK)
		player.set_hp_ratio(1.0)
		for i in minds.size():
			changes += int(minds[i] != world._actors[i].chasing)
	wildlife.leash_range_m = real[0]
	wildlife.rejoin_range_m = real[1]
	check(changes > 0 and changes < 60, "wolves turn back at the end of their territory without dithering (%d changes)" % changes)

	player.global_position += Vector3(0, 0, -40)
	for frame in 60 * 45:
		world._update_actors(TICK)
	check(player.hp_ratio() == 1.0 and world._actors.all(func(actor: Dictionary) -> bool: return actor.node.global_position.distance_to(actor.home) < 3.0), "they give up and walk home")
	var coins: int = profile.coins
	for actor: Dictionary in world._actors.duplicate():
		actor.health.take_damage(1e6, player.health, "bite")
	check(world._actors.is_empty() and world._spawner.encounters.is_empty() and profile.coins > coins, "beaten wolves pay out")

	# The biggest animal, standing where it stops to bite, is in reach of an attack on the spot. The
	# buttons go through the same queue as on the phone.
	world._spawner._register({"type": "normal", "species": "wild_rhino", "position": player.global_position + Vector3(5, 0, 0), "members": {"m0": false}, "sizes": {"m0": 1.32}})
	var rhino: Dictionary = world._actors[-1]
	for frame in 60 * 4:
		world._update_actors(TICK)
		player.set_hp_ratio(1.0)
	player.face(rhino.node.global_position - player.global_position)
	world._combat._melee(player, CombatMath.attack_for("fang", 1))
	check(rhino.health.ratio() < 1.0, "a bite reaches an animal without stepping forward")
	var rhino_gap: Vector3 = rhino.node.global_position - player.global_position
	check(Vector2(rhino_gap.x, rhino_gap.z).length() <= 1.8 + rhino.health.half_width(rhino_gap), "even the biggest rhino is in reach (%.1f m)" % rhino_gap.length())
	world._spawner._remove(rhino.encounter_id, "test")
	player.stamina = 100.0
	player.snap_to_ground()
	for action: String in ["slot1", "dodge", "jump"]:
		world._on_action(action)
	var seen := []
	for frame in 120:
		world._play_actions(TICK)
		player._physics_process(TICK)
		for state: String in (["slot1"] if player._move == "strike" or player._lockout > 0.0 else []) + (["dodge"] if player.is_rolling() else []) + (["jump"] if player.is_airborne() else []):
			if state not in seen:
				seen.append(state)
	check(seen == ["slot1", "dodge", "jump"], "attack, dodge and jump pressed at once all play %s" % [seen])
	_check_swaps(world, profile)
	unload_current_scene()
	SaveManager.current = {}


## Health, stamina and skills belong to each warrior, all the way from the swap button to the screen.
func _check_swaps(world: Node3D, profile: Dictionary) -> void:
	const TICK := 1.0 / 60.0
	var player: Node3D = world._player
	var full := float(GameData.energy().stamina.max)
	var flown := [false]
	var press := func(actions: Array, frames: int) -> void:
		for action: String in actions:
			world._on_action(action)
		for frame in frames:
			world._play_actions(TICK)
			player._physics_process(TICK)
			flown[0] = flown[0] or player.is_airborne()
		world._process(TICK)
	ShardUnlock.grant_warrior(profile, "coyote")
	profile.squad = ["raccoon", "coyote"]
	press.call([], 120)
	player.set_hp_ratio(0.4)
	player.stamina = 20.0
	press.call(["stomp", "swap"], 45)
	check(player.warrior_id == "coyote" and player.hp_ratio() == 1.0 and player.stamina == full, "the coyote comes in with its own health and stamina")
	check(world._hud._cooldowns.stomp == 0.0 and world._hud._stamina.value == 1.0, "the buttons and bars show the coyote's")
	check(world._hud._portrait.texture.resource_path.ends_with("/coyote.png"), "the coyote's face is by the health bar")
	press.call([], 30) # Until the next swap can start at once.
	player.set_hp_ratio(0.7)
	press.call(["swap"], 1)
	# On the field or off it, the raccoon has been recovering ever since its stomp.
	var since := (45 + 30 + 1) * TICK
	var stomp := CombatMath.attack_for("claw", 2)
	var stamina := 20.0 - CombatMath.attack_stamina("raccoon", stomp) + float(GameData.energy().stamina.regen_per_s) * since
	check(player.warrior_id == "raccoon" and is_equal_approx(player.hp_ratio(), 0.4), "the raccoon comes back as hurt as it left (%.2f)" % player.hp_ratio())
	check(absf(player.stamina - stamina) < 1.0, "and as tired, but for its rest (%.1f of %.1f)" % [player.stamina, stamina])
	check(absf(player.cooldown_left(2) - (float(stomp.cooldown_s) - since)) < 0.05 and world._hud._cooldowns.stomp > 0.5, "and its stomp is not ready yet (%.2f s)" % player.cooldown_left(2))
	press.call(["swap"], 30)
	check(player.warrior_id == "coyote" and is_equal_approx(player.hp_ratio(), 0.7), "so does the coyote")
	press.call([], 60)
	flown[0] = false
	press.call(["jump", "swap"], 90)
	check(flown[0] and player.warrior_id == "raccoon" and not player.is_airborne(), "a jump is not lost when swap is pressed right after it")
	_check_poison(world, profile, press)
	_check_cards(world, profile, press)
	player.stamina = 0.0
	world._activate_warrior("")
	check(player.stamina == full and player.cooldown_left(2) == 0.0 and is_equal_approx(player.hp_ratio(), 0.5), "a beaten squad starts fresh at camp")


## Five cards, and a tap brings in exactly the warrior that was tapped.
func _check_cards(world: Node3D, profile: Dictionary, press: Callable) -> void:
	var player: Node3D = world._player
	var hud: Hud = world._hud
	var squad := ["raccoon", "coyote", "lynx", "wolverine", "barn_owl"]
	for id: String in squad:
		if not profile.owned_warriors.has(id):
			ShardUnlock.grant_warrior(profile, id)
		profile.owned_warriors[id].hp_ratio = 0.8
	profile.squad = squad
	player.set_hp_ratio(0.8)
	press.call([], 60)
	var cards: Control = hud._squad
	check(cards._members.map(func(member: Dictionary) -> String: return member.id) == squad, "a card for each of the five")
	for i in 5:
		check(Rect2(Vector2.ZERO, hud.size).encloses(cards.card_rect(i)), "card %d is on the screen" % i)
		for pad: String in Hud.PADS:
			var center := hud._pad_center(pad)
			check(center.distance_to(center.clamp(cards.card_rect(i).position, cards.card_rect(i).end)) > Hud.PAD_TOUCH_RADIUS, "card %d keeps clear of %s" % [i, pad])
	var turned := [0.0]
	hud.look_dragged.connect(func(by: Vector2) -> void: turned[0] += by.length())
	var touch := func(index: int, slide: float, cancel := false) -> void:
		var at: Vector2 = cards.card_rect(index).get_center()
		hud._touch_down(7, at)
		for step in 4 if slide > 0.0 else 0:
			var drag := InputEventScreenDrag.new()
			drag.index = 7
			drag.position = hud.get_global_transform_with_canvas() * at
			drag.relative = Vector2(slide / 4.0, 0)
			hud._input(drag)
		hud._touch_up(7, not cancel)
		press.call([], 30)
	for i: int in [4, 2, 0, 3]:
		touch.call(i, 0.0)
		check(player.warrior_id == squad[i] and cards._members[i].active, "tapping card %d brings in the %s" % [i, squad[i]])
	touch.call(1, 5.0)
	check(player.warrior_id == "coyote", "a thumb that trembles still taps")
	touch.call(0, 200.0)
	check(player.warrior_id == "coyote" and turned[0] > 0.0, "sliding over a card looks around instead")
	touch.call(0, 0.0, true)
	touch.call(1, 0.0)
	check(player.warrior_id == "coyote", "a cancelled touch and the own card change nothing")
	player.health.add_dot(1.0, 9, 9.0, null, "poison")
	player.health.add_dot(1.0, 9, 9.0, null, "bleed")
	player.stamina = 5.0
	press.call([], 1)
	check(cards._members[1].effects == ["poison", "bleed"] and cards._members[1].stamina < 0.1, "a card shows poison, bleeding and stamina")
	touch.call(2, 0.0)
	check(cards._members[1].effects == ["poison", "bleed"] and cards._members[1].stamina < 0.5 and cards._members[2].effects.is_empty(), "also while its warrior rests")
	profile.owned_warriors.wolverine.hp_ratio = 0.0
	touch.call(3, 0.0)
	check(player.warrior_id == "lynx" and cards._members[3].hp == 0.0 and "knocked out" in hud._log.text, "a knocked out warrior stays out, and the game says why")
	press.call(["swap:raccoon", "slot1", "swap:barn_owl"], 90)
	check(player.warrior_id == "barn_owl", "taps wait their turn like every other button")


## Swapping out is no cure for poison, and does not pass it on.
func _check_poison(world: Node3D, profile: Dictionary, press: Callable) -> void:
	var player: Node3D = world._player
	var squad: Dictionary = profile.owned_warriors
	press.call([], 60)
	player.set_hp_ratio(1.0)
	var share: float = 20.0 / player.max_hp
	player.health.add_dot(20.0, 4, 4.0, null, "poison")
	press.call(["swap"], 1)
	var other: float = player.hp_ratio()
	check(player.warrior_id == "coyote" and player.health.dots().is_empty(), "whoever comes in is not poisoned")
	press.call([], 150)
	check(is_equal_approx(squad.raccoon.hp_ratio, 1.0 - 2.0 * share) and player.hp_ratio() == other, "poison goes on hurting the raccoon off the field, and only the raccoon (%.3f)" % squad.raccoon.hp_ratio)
	press.call(["swap"], 1)
	check(player.warrior_id == "raccoon" and is_equal_approx(player.hp_ratio(), 1.0 - 2.0 * share) and player.health.dots().size() == 1, "the raccoon is still poisoned when it comes back")
	for i in 5:
		player.health._process(0.5)
	check(is_equal_approx(player.hp_ratio(), 1.0 - 4.0 * share) and player.health.dots().is_empty(), "until the poison wears off, no tick lost or added")
	press.call([], 30)
	player.health.add_dot(20.0, 2, 1.0, null, "bleed")
	player.hp = 10.0
	press.call(["swap"], 60)
	check(squad.raccoon.hp_ratio == 0.0 and player.warrior_id == "coyote", "bleeding can knock out a resting warrior")
	press.call(["swap"], 30)
	check(player.warrior_id == "coyote", "who then cannot be swapped in")


## Everyone stands still in reach of the player, looks at it, and leaves room for the others.
func _check_surrounded(world: Node3D, who: String) -> void:
	var animals: Array = world._actors.filter(func(actor: Dictionary) -> bool: return actor.leader == null)
	var before := animals.map(func(actor: Dictionary) -> Vector3: return actor.node.global_position)
	world._update_actors(1.0 / 60.0)
	world._player.set_hp_ratio(1.0)
	var reach := float(GameData.world().wildlife.attack_range_m)
	var biting := animals.filter(func(actor: Dictionary) -> bool: return actor.node.global_position.distance_to(world._player.global_position) < actor.body_m + reach)
	check(biting.size() >= mini(animals.size(), 5), "enough of them stand in biting range (%d of %d)" % [biting.size(), animals.size()])
	for i in animals.size():
		var node: Node3D = animals[i].node
		var to_player: Vector3 = world._player.global_position - node.global_position
		check(node.global_position.distance_to(before[i]) < 0.02, "a %s that has arrived stands still" % who)
		check(to_player.length() < 9.0, "every %s joins in (%.1f m)" % [who, to_player.length()])
		check(node.global_basis.z.dot(to_player.normalized()) > 0.7, "every %s looks at the player" % who)
		for j in i:
			var room: float = node.global_position.distance_to(animals[j].node.global_position) / (animals[i].body_m + animals[j].body_m)
			check(room > 0.45, "no %s stands inside another (%.2f)" % [who, room])


## How fast feet move back under the body while they are down, in metres per second at normal speed.
## A foot counts as down in the lowest `share` of its path.
func _planted_speed(player: AnimationPlayer, skeleton: Skeleton3D, clip: String, feet: Array, share := 0.2) -> float:
	var length := player.get_animation(clip).length
	var paths := feet.map(func(_foot: int) -> Array: return [])
	player.play(clip)
	for i in 121:
		player.seek(length * i / 120.0, true)
		for f in feet.size():
			paths[f].append((skeleton.global_transform * skeleton.get_bone_global_pose(feet[f])).origin)
	var total := 0.0
	var count := 0
	for path: Array in paths:
		var heights := path.map(func(at: Vector3) -> float: return at.y)
		var limit: float = heights.min() + (heights.max() - heights.min()) * share
		for i in 120:
			if path[i].y < limit and path[i + 1].y < limit and path[i + 1].z < path[i].z:
				total += (path[i].z - path[i + 1].z) * 120.0
				count += 1
	return total / maxi(1, count)


func test_terrain() -> void:
	var sampler := ChunkStreamer.Sampler.new(ChunkStreamer.WORLD_SIZE_KM)
	var size := sampler.size_m
	var world := GameData.world()
	check(size == 30000.0, "the island is 30 km wide")
	# The height map keeps 16 bits: neighbouring metres differ by centimetres, not by steps.
	var jumps := 0
	var center := sampler.region_center("jungle")
	for i in 400:
		var a := sampler.raw_height(center.x + i * 0.5, center.z)
		var b := sampler.raw_height(center.x + i * 0.5 + 0.5, center.z)
		if absf(a - b) > 0.9:
			jumps += 1
	check(jumps == 0, "height map is smooth at half a metre (%d jumps)" % jumps)
	for region: String in sampler.biomes:
		var view: Array = world.regions[region].arrival_view
		var spot := sampler.region_center(region)
		check(spot.y > sampler.sea_y + 1.0 and not sampler.is_lava(spot.x, spot.z), "%s camp is dry, safe land" % region)
		check(Vector2(view[0], view[1]).distance_to(Vector2(world.regions[region].center[0], world.regions[region].center[1])) > 0.03, "%s faces a landmark" % region)
	# The map's lava rivers, crater and snow lakes are where the drawing put them.
	check(sampler.is_lava((0.776 - 0.5) * size, (0.241 - 0.5) * size), "the volcano crater holds lava")
	check(sampler.biome_at((0.45 - 0.5) * size, (0.14 - 0.5) * size) == "snow", "the lakes sit in the snow")
	check(not sampler.is_lava((0.55 - 0.5) * size, (0.17 - 0.5) * size), "and their ice carries")
	var weights := sampler.weights_at((0.25 - 0.5) * size, (0.40 - 0.5) * size)
	check(weights.r > 0.3, "jungle floor is grassy")
	var dunes := sampler.weights_at((0.5 - 0.5) * size, (0.80 - 0.5) * size)
	check(dunes.g > 0.5, "desert floor is sand")
	# What walkers are told about the ground is what the finest mesh shows.
	var streamer := ChunkStreamer.new()
	streamer.sampler = sampler
	var dice := RandomNumberGenerator.new()
	dice.seed = 3
	var apart := 0.0
	for i in 500:
		var spot := center + Vector3(dice.randf_range(-900, 900), 0, dice.randf_range(-900, 900))
		apart = maxf(apart, absf(streamer.ground_height(spot) - sampler.ground_height(spot.x, spot.z)))
	check(apart < 0.01, "walkers stand on the ground that is drawn (%.3f m off)" % apart)
	check(streamer._known.size() <= ChunkStreamer.KNOWN_MOST, "and it does not remember without end")
	streamer.free()


## Walks along every trail both ways, two metres at a time: nothing on them may be too steep, too deep or lava.
func test_trails() -> void:
	var streamer := ChunkStreamer.new()
	streamer.sampler = ChunkStreamer.Sampler.new(ChunkStreamer.WORLD_SIZE_KM)
	var size := streamer.sampler.size_m
	var steepest := 0.0
	var limit := float(GameData.combat().movement.max_climb_deg)
	var bad := {}
	var length := 0.0
	for trail: Array in GameData.table("trails").trails:
		var last := Vector3.INF
		for i in trail.size() - 1:
			var from := Vector2(trail[i][0] - 0.5, trail[i][1] - 0.5) * size
			var to := Vector2(trail[i + 1][0] - 0.5, trail[i + 1][1] - 0.5) * size
			var steps := maxi(1, ceili(from.distance_to(to) / 2.0))
			length += from.distance_to(to)
			for k in steps:
				var flat := from.lerp(to, float(k) / steps)
				var at := Vector3(flat.x, 0, flat.y)
				at.y = streamer.ground_height(at)
				if not streamer.is_firm(at):
					bad["not firm at %s" % [(flat / size + Vector2(0.5, 0.5)).snappedf(0.001)]] = true
				if last != Vector3.INF:
					var run := Vector2(at.x - last.x, at.z - last.z).length()
					if run > 0.5:
						var steep := rad_to_deg(atan(absf(at.y - last.y) / run))
						steepest = maxf(steepest, steep)
						if steep > limit - 4.0:
							bad["%.0f degrees at %s" % [steep, (flat / size + Vector2(0.5, 0.5)).snappedf(0.001)]] = true
				last = at
	streamer.free()
	check(bad.is_empty(), "every trail can be walked (%.0f km, steepest %.0f degrees) %s" % [length / 1000.0, steepest, bad.keys().slice(0, 12)])
	check(length > 60000.0, "trails lead across the island")
	# From every camp, gate and base plot a trail leads on.
	var ends: Array[Vector2] = []
	for trail: Array in GameData.table("trails").trails:
		for point: Array in trail:
			ends.append(Vector2(point[0], point[1]) * size)
	var places := {}
	for region: String in GameData.world().regions:
		var c: Array = GameData.world().regions[region].center
		places["%s camp" % region] = Vector2(c[0], c[1])
	for plot: Dictionary in GameData.kingdom().plots:
		var c: Array = GameData.world().regions[plot.region].center
		places[plot.id] = Vector2(c[0] + plot.offset[0], c[1] + plot.offset[1])
	for gate: Dictionary in GameData.table("gates").gates:
		places[gate.id] = Vector2(gate.at[0], gate.at[1])
	for place: String in places:
		var near := INF
		for end in ends:
			near = minf(near, end.distance_to(places[place] * size))
		check(near < 60.0, "a trail leads to %s (%.0f m away)" % [place, near])


func test_plants() -> void:
	var sampler := ChunkStreamer.Sampler.new(ChunkStreamer.WORLD_SIZE_KM)
	var chunk := Vector2i(floori((0.294 - 0.5) * sampler.size_m / 160.0), floori((0.40 - 0.5) * sampler.size_m / 160.0))
	var first := PlantScatter.scatter(sampler, chunk, 160.0, true)
	var again := PlantScatter.scatter(sampler, chunk, 160.0, true)
	var far := PlantScatter.scatter(sampler, chunk, 160.0, false)
	var trees := 0
	var cards := 0
	var same := true
	for i in first.size():
		for mesh: String in first[i].meshes:
			if mesh.begins_with("tree") or mesh.begins_with("giant"):
				@warning_ignore("integer_division")
				trees += first[i].meshes[mesh].size() / PlantScatter.STRIDE
			same = same and first[i].meshes[mesh] == again[i].meshes.get(mesh)
		cards += far[i].cards.size()
		same = same and far[i].cards == first[i].cards
	check(trees > 40, "a jungle chunk grows trees (%d)" % trees)
	check(same, "a chunk always grows the same plants, near or far")
	@warning_ignore("integer_division")
	check(cards / PlantScatter.STRIDE >= trees, "every tree has a distant card")
	for region: String in GameData.world().regions:
		for layer: String in GameData.world().regions[region].plants:
			for plant: Dictionary in GameData.world().regions[region].plants[layer]:
				check(_has_prop(plant.mesh), "%s %s mesh %s exists" % [region, layer, plant.mesh])


func _has_prop(mesh: String) -> bool:
	var state := PlantScatter.PROPS.get_state()
	for i in state.get_node_count():
		if state.get_node_name(i) == StringName(mesh + "_near"):
			return true
	return false


func test_graphics() -> void:
	check(int(ProjectSettings.get_setting("display/window/handheld/orientation")) == DisplayServer.SCREEN_SENSOR_LANDSCAPE, "phones hold the game in landscape")
	check(Messages.notch_width(Vector2i(2400, 1080), Rect2i(100, 0, 2300, 1080), 1440.0) == 60.0 and Messages.notch_width(Vector2i(2400, 1080), Rect2i(0, 0, 2400, 1080), 1440.0) == 0.0, "buttons keep clear of a camera notch")
	const GB := 1073741824
	check(GraphicsSettings.level_for_memory(4 * GB - 200 * 1048576) == "medium", "a 4 GB phone starts on medium")
	check(GraphicsSettings.level_for_memory(2 * GB) == "low", "a 2 GB phone starts on low")
	check(GraphicsSettings.level_for_memory(8 * GB) == "high", "an 8 GB phone starts on high")
	check(GraphicsSettings.level_for_memory(0) == "medium", "unknown memory starts on medium")
	for name: String in GraphicsSettings.rules().presets:
		var preset: Dictionary = GraphicsSettings.rules().presets[name]
		check(float(preset.min_render_scale) <= float(preset.render_scale) and float(preset.near_plants_m) < float(preset.far_plants_m), "%s preset is consistent" % name)
	var old_path := GraphicsSettings.path
	GraphicsSettings.path = "user://test_graphics.cfg"
	GraphicsSettings.choose("low")
	GraphicsSettings._choice = ""
	check(GraphicsSettings.choice() == "low" and GraphicsSettings.level() == "low", "the graphics choice is remembered")
	GraphicsSettings.choose(GraphicsSettings.AUTO)
	DirAccess.remove_absolute(GraphicsSettings.path)
	GraphicsSettings.path = old_path
	GraphicsSettings._choice = ""


func test_onboarding() -> void:
	var regions := {}
	for i in 60:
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
		var natives := GameData.warriors().filter(func(entry: Dictionary) -> bool: return entry.primary_biome == region and entry.rarity == "common")
		check(natives.is_empty() or GameData.warrior(starter).primary_biome == region, "native starter is offered first")
		check(resumed.choose_starter(starter).ok and resumed.profile.owned_warriors.has(starter), "starter joins the roster")
		check_error(resumed.choose_starter(starter), "wrong_step")
	check(regions.size() == GameData.world().region_order.size(), "a new player can land in any region")
	var offline := Onboarding.new(FixedAuth.new({"ok": false, "error": "offline"}))
	check_error(await offline.login(), "offline")

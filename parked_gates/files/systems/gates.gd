extends RefCounted
## The gates on the island. Behind each waits one of the sixteen characters as an Elite Beast. This has their
## rules: what unlocks a gate, when it opens again after a win, and what a win brings.
## The places are in data/gates.json and the numbers in data/gate_rules.json. What a player did with a gate
## is under "gates" in their save: {id: {"unlocked", "opens_at" (unix seconds), "wins"}}.

const GameData := preload("res://systems/game_data.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const Progression := preload("res://systems/progression.gd")
## How a fight would go, from the best to the worst.
const DANGERS: Array[String] = ["Easy", "Fair", "Hard", "Deadly"]

static var _all: Array[Dictionary] = []


static func rules() -> Dictionary:
	return GameData.table("gate_rules")


## Every gate: {"id", "warrior", "rarity", "region", "at" (0..1 across the map), "yaw" (radians, which way it
## looks), "number" (1 is the one closest to the camp), "of" (how many its character has), "level"}.
static func all() -> Array[Dictionary]:
	if _all.is_empty():
		var by_warrior := {}
		for place: Dictionary in GameData.table("gates").gates:
			var center: Array = GameData.world().regions[place.region].center
			var gate := {"id": place.id, "warrior": place.warrior, "rarity": GameData.warrior(place.warrior).rarity, "region": place.region,
					"at": Vector2(place.at[0], place.at[1]), "yaw": deg_to_rad(float(place.yaw))}
			gate.away = gate.at.distance_to(Vector2(center[0], center[1]))
			by_warrior.get_or_add(place.warrior, []).append(gate)
			_all.append(gate)
		for gates: Array in by_warrior.values():
			gates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.away < b.away)
			for i in gates.size():
				gates[i].number = i + 1
				gates[i].of = gates.size()
				gates[i].level = int(_nth(rules().levels[gates[i].rarity], i))
	return _all


static func find(id: String) -> Dictionary:
	for gate in all():
		if gate.id == id:
			return gate
	return {}


static func _nth(list: Array, i: int) -> float:
	return float(list[mini(i, list.size() - 1)])


## Such as "Snow Leopard's Gate".
static func title(gate: Dictionary) -> String:
	return "%s's Gate" % GameData.warrior(gate.warrior).display_name


## The colour of its fire tells how dangerous it is.
static func fire(gate: Dictionary) -> Color:
	var colors: Dictionary = rules().fire
	return Color(colors.get(gate.warrior, colors[gate.rarity]) as String)


static func size(gate: Dictionary) -> float:
	return float(rules().size[gate.rarity])


# --- Opening one ----------------------------------------------------------------

static func coins_to_unlock(gate: Dictionary) -> int:
	return int(_nth(rules().unlock_coins[gate.rarity], int(gate.number) - 1))


static func is_unlocked(profile: Dictionary, id: String) -> bool:
	return profile.gates.get(id, {}).get("unlocked", false)


## Breaks the chains for good.
static func unlock(profile: Dictionary, id: String) -> Dictionary:
	var gate := find(id)
	if gate.is_empty():
		return GameData.fail("unknown_gate")
	if is_unlocked(profile, id):
		return GameData.fail("gate_open")
	if gate.region not in profile.unlocked_regions:
		return GameData.fail("region_locked")
	if profile.level < gate.level:
		return GameData.fail("level_too_low", {"required": gate.level})
	var cost := coins_to_unlock(gate)
	if profile.coins < cost:
		return GameData.fail("not_enough_coins", {"cost": cost})
	profile.coins -= cost
	_own(profile, id).unlocked = true
	return GameData.ok()


static func _own(profile: Dictionary, id: String) -> Dictionary:
	return profile.gates.get_or_add(id, {"unlocked": false, "opens_at": 0, "wins": 0})


## Seconds until a gate that was beaten opens again.
static func rest_left(profile: Dictionary, id: String, now: int) -> int:
	# A clock that was turned back must not close a gate for years.
	var most := int(float(rules().rest_min[find(id).rarity]) * 60.0)
	return clampi(int(profile.gates.get(id, {}).get("opens_at", 0)) - now, 0, most)


# --- What a fight is like -------------------------------------------------------

## The villain: what a warrior of its kind has, and more.
static func villain_stats(warrior: String, level: int) -> Dictionary:
	var stats := CombatMath.warrior_stats(warrior, level)
	var rarity: String = GameData.warrior(warrior).rarity
	stats.max_hp *= float(rules().villain.health[rarity])
	stats.attack *= float(rules().villain.attack[rarity])
	return stats


## One of its minions: a wild animal of `size_`, but stronger, and growing with the level of the gate.
static func minion_stats(species: Dictionary, size_: float, level: int) -> Dictionary:
	var grown := 1.0 + float(GameData.combat().stat_growth_per_level) * (level - 1)
	return {
		"max_hp": CombatMath.animal_hp(species, size_) * float(rules().minions.health) * grown,
		"attack": CombatMath.animal_attack(species, size_) * float(rules().minions.attack) * grown,
		"defense": float(species.defense) * grown,
	}


## One of DANGERS for this squad as it is now: how long it needs to beat the villain, against how long the
## villain needs to beat all of them.
static func danger(profile: Dictionary, gate: Dictionary) -> String:
	var villain := villain_stats(gate.warrior, gate.level)
	var kind: String = GameData.warrior(gate.warrior).category
	var minions: float = rules().minions.count[gate.rarity] + rules().minions.called[gate.rarity] * rules().minions.calls_at[gate.rarity].size()
	var lasts := 0.0
	var harm := 0.0
	var standing := 0
	for id: String in profile.squad:
		var state: Dictionary = profile.owned_warriors[id]
		if state.hp_ratio <= 0.0:
			continue
		var own := CombatMath.warrior_stats(id, state.level)
		var own_kind: String = GameData.warrior(id).category
		lasts += own.max_hp * state.hp_ratio / CombatMath.damage(villain.attack, kind, own.defense, own_kind, 1.1)
		harm += CombatMath.damage(own.attack, own_kind, villain.defense, kind, 1.1)
		standing += 1
	if standing == 0:
		return DANGERS[-1]
	var blows: float = villain.max_hp / (harm / standing) * (1.0 + minions * 0.05)
	var odds: float = blows / lasts # Blows needed for each blow the squad can take.
	var limits: Array = rules().danger_below
	for i in limits.size():
		if odds < float(limits[i]):
			return DANGERS[i]
	return DANGERS[-1]


# --- The reward -----------------------------------------------------------------

## The villain is beaten: always some shards of its character, coins and experience. Then the gate sleeps.
static func claim(profile: Dictionary, id: String, now: int, rng: RandomNumberGenerator) -> Dictionary:
	var gate := find(id)
	if gate.is_empty():
		return GameData.fail("unknown_gate")
	if rest_left(profile, id, now) > 0:
		return GameData.fail("gate_asleep", {"seconds_left": rest_left(profile, id, now)})
	var shards := GameData.roll(rules().rewards.shards, rng)
	var coins := GameData.roll(rules().rewards.coins[gate.rarity], rng)
	ShardUnlock.add_unconverted(profile, gate.warrior, shards)
	profile.coins += coins
	var own := _own(profile, id)
	own.wins += 1
	own.opens_at = now + int(float(rules().rest_min[gate.rarity]) * 60.0)
	var source := "gate_" + String(gate.rarity)
	return GameData.ok({"warrior_id": gate.warrior, "shards": shards, "coins": coins, "meat": 0,
			"xp": int(GameData.economy().progression.player_xp[source]), "levels_gained": Progression.grant_player_xp(profile, source)})

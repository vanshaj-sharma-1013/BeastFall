extends RefCounted
## Damage formulas. All numbers come from data/combat_rules.json.

const GameData := preload("res://systems/game_data.gd")


## Relationship from a's point of view: "advantage", "disadvantage" or "neutral".
static func relation(a: String, b: String) -> String:
	var entry: Dictionary = GameData.combat().categories.get(a, {})
	if b in entry.get("strong_vs", []):
		return "advantage"
	if b in entry.get("weak_vs", []):
		return "disadvantage"
	return "neutral"


## A hit combines what the attacker deals with what the defender takes.
static func category_modifier(attacker: String, defender: String, situational := 1.0) -> float:
	var rules: Dictionary = GameData.combat()
	var dealt: float = rules.matchup[relation(attacker, defender)].dealt
	var taken: float = rules.matchup[relation(defender, attacker)].taken
	return clampf(dealt * taken * situational, rules.modifier_clamp.min, rules.modifier_clamp.max)


static func animal_hp(species: Dictionary, size: float) -> float:
	return float(species.max_hp) * pow(size, float(GameData.world().wildlife.size.hp_power))


static func animal_attack(species: Dictionary, size: float) -> float:
	return float(species.attack) * pow(size, float(GameData.world().wildlife.size.attack_power))


static func warrior_stats(warrior_id: String, level: int) -> Dictionary:
	var rules: Dictionary = GameData.combat()
	var rarity_id: String = GameData.warrior(warrior_id).rarity
	var scale: float = rules.rarities[rarity_id].stat_multiplier \
			* (1.0 + rules.stat_growth_per_level * (level - 1))
	return {
		"max_hp": rules.base_stats.max_hp * scale,
		"attack": rules.base_stats.attack * scale,
		"defense": rules.base_stats.defense * scale,
	}


## Damage before defense: attack x move multiplier x type advantage.
static func raw_damage(attack: float, attacker_category: String, defender_category: String, multiplier := 1.0) -> float:
	return attack * multiplier * category_modifier(attacker_category, defender_category)


## final = max(minimum, raw - defense), where armour-piercing hits ignore part of the defense.
static func final_damage(raw: float, defense: float, armor_pierce := 0.0) -> float:
	return maxf(float(GameData.combat().damage.minimum), raw - maxf(0.0, defense) * (1.0 - clampf(armor_pierce, 0.0, 1.0)))


static func damage(attack: float, attacker_category: String, defense: float,
		defender_category: String, power := 1.0) -> float:
	return final_damage(raw_damage(attack, attacker_category, defender_category, power), defense)


## The attack in a slot: 1 the type attack, 2 the shared stomp, 3 the type skill.
static func attack_for(category: String, slot: int) -> Dictionary:
	var rules: Dictionary = GameData.combat()
	if slot == 2:
		return rules.stomp
	return rules.kits.get(category, {}).get("slot%d" % slot, {})


static func attack_stamina(warrior_id: String, attack: Dictionary) -> float:
	return float(attack.get("stamina", 0.0)) * GameData.rarity(GameData.warrior(warrior_id).rarity).drain_multiplier


static func stamina_cost(warrior_id: String, action: String) -> float:
	var rarity_id: String = GameData.warrior(warrior_id).rarity
	return GameData.energy().stamina[action] * GameData.rarity(rarity_id).drain_multiplier

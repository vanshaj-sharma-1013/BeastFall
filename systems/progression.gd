extends RefCounted
## Player and warrior levelling. Player level is raised only by playing; nothing in
## the shop calls grant_player_xp, which keeps the squad energy cap out of reach of coins.

const GameData := preload("res://systems/game_data.gd")


static func player_xp_to_next(level: int) -> int:
	var rules: Dictionary = GameData.economy().progression
	return ceili(rules.xp_base * pow(rules.xp_growth, level - 1))


static func warrior_xp_to_next(level: int) -> int:
	var rules: Dictionary = GameData.economy().progression
	return ceili(rules.warrior_xp_base * pow(rules.warrior_xp_growth, level - 1))


## Grants XP for a configured source ("normal_kill", "pack_clear", ...). Returns levels gained.
static func grant_player_xp(profile: Dictionary, source: String) -> int:
	var rules: Dictionary = GameData.economy().progression
	var max_level := int(rules.max_level)
	var gained := 0
	profile.xp += int(rules.player_xp.get(source, 0))
	while profile.level < max_level and profile.xp >= player_xp_to_next(profile.level):
		profile.xp -= player_xp_to_next(profile.level)
		profile.level += 1
		gained += 1
	if profile.level >= max_level:
		profile.xp = 0
	return gained


static func can_gain_warrior_xp(profile: Dictionary, warrior_id: String) -> bool:
	return profile.owned_warriors.has(warrior_id) \
			and int(profile.owned_warriors[warrior_id].level) < int(profile.level)


## Warriors can never out-level the player.
static func grant_warrior_xp(profile: Dictionary, warrior_id: String, amount: int) -> void:
	var state: Dictionary = profile.owned_warriors[warrior_id]
	state.xp += amount
	while state.level < profile.level and state.xp >= warrior_xp_to_next(state.level):
		state.xp -= warrior_xp_to_next(state.level)
		state.level += 1
	if state.level >= profile.level:
		state.xp = 0

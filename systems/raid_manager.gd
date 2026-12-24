extends RefCounted
## Co-op raid lobby, validation and settlement. Member dictionaries are:
## {"profile": Dictionary, "warriors": Array[String]}. The server must own this in production.

signal party_changed

const GameData := preload("res://systems/game_data.gd")
const SquadEnergy := preload("res://systems/squad_energy.gd")
const KingdomBase := preload("res://systems/kingdom_base.gd")
const Progression := preload("res://systems/progression.gd")

var members: Array[Dictionary] = []


func join(profile: Dictionary) -> Dictionary:
	if members.size() >= int(GameData.kingdom().raid.max_players):
		return GameData.fail("party_full")
	if _find(profile.account_id) != -1:
		return GameData.fail("already_joined")
	members.append({"profile": profile, "warriors": []})
	party_changed.emit()
	return GameData.ok()


func leave(account_id: String) -> void:
	var index := _find(account_id)
	if index != -1:
		members.remove_at(index)
		party_changed.emit()


func set_warriors(account_id: String, warrior_ids: Array) -> Dictionary:
	var index := _find(account_id)
	if index == -1:
		return GameData.fail("not_in_party")
	members[index].warriors = warrior_ids.duplicate()
	party_changed.emit()
	return GameData.ok()


func validate() -> Dictionary:
	return validate_party(members)


func _find(account_id: String) -> int:
	return members.find_custom(func(m: Dictionary) -> bool: return m.profile.account_id == account_id)


## Checks party size, the 7-10 warrior total, and each player's contribution.
static func validate_party(party: Array) -> Dictionary:
	var rules: Dictionary = GameData.kingdom().raid
	var errors: Array[Dictionary] = []
	var total := 0
	var seen := {}
	if party.is_empty():
		errors.append({"code": "empty_party"})
	if party.size() > int(rules.max_players):
		errors.append({"code": "too_many_players", "limit": int(rules.max_players)})
	for member: Dictionary in party:
		var id: String = member.profile.account_id
		var count: int = member.warriors.size()
		total += count
		if seen.has(id):
			errors.append({"code": "duplicate_player", "player": id})
		seen[id] = true
		if count < int(rules.min_warriors_per_player):
			errors.append({"code": "under_player_contribution", "player": id})
		if count > int(rules.max_warriors_per_player):
			errors.append({"code": "over_player_contribution", "player": id, "limit": int(rules.max_warriors_per_player)})
		var squad := SquadEnergy.validate_squad(member.warriors, member.profile.level,
				member.profile.owned_warriors, int(rules.max_warriors_per_player))
		for error: Dictionary in squad.errors:
			if error.code in ["over_squad_size", "empty_squad"]:
				continue # Already reported as a contribution error.
			if error.code == "over_energy_cap" and not rules.enforce_player_energy_cap:
				continue
			error.player = id
			errors.append(error)
	if total < int(rules.min_raid_warriors):
		errors.append({"code": "under_min_raid_warriors", "count": total, "min": int(rules.min_raid_warriors)})
	if total > int(rules.max_raid_warriors):
		errors.append({"code": "over_max_raid_warriors", "count": total, "max": int(rules.max_raid_warriors)})
	return {"ok": errors.is_empty(), "errors": errors, "total_warriors": total}


static func can_attack(party: Array, defender: Dictionary, now: int) -> Dictionary:
	if String(defender.kingdom.plot_id).is_empty():
		return GameData.fail("target_has_no_base")
	if now < int(defender.kingdom.shield_until):
		return GameData.fail("target_shielded")
	for member: Dictionary in party:
		if member.profile.account_id == defender.account_id:
			return GameData.fail("cannot_raid_self")
	var validation := validate_party(party)
	if not validation.ok:
		return GameData.fail("invalid_party", {"errors": validation.errors})
	return GameData.ok()


## Settles a finished raid. `destruction` is 0..1. Loot scales with it and is split evenly;
## warriors and shards are never taken.
static func finish_raid(party: Array, defender: Dictionary, destruction: float, now: int) -> Dictionary:
	var allowed := can_attack(party, defender, now)
	if not allowed.ok:
		return allowed
	var rules: Dictionary = GameData.kingdom().raid
	var amount := clampf(destruction, 0.0, 1.0)
	var victory: bool = amount >= rules.victory_destruction
	var loot := {"coins": 0, "meat": 0}
	if victory:
		var fractions: Dictionary = rules.loot_fraction_at_full_destruction
		loot.coins = floori(defender.coins * fractions.coins * amount)
		loot.meat = floori(defender.meat * fractions.meat * amount)
		defender.coins -= loot.coins
		defender.meat -= loot.meat
		for building: Dictionary in KingdomBase.buildings_of(defender, "meat_factory"):
			var taken := floori(KingdomBase.pending_output(building, now) * fractions.factory_meat * amount)
			if taken > 0:
				KingdomBase.remove_pending(building, taken, now)
				loot.meat += taken
		defender.kingdom.shield_until = now + int(rules.shield_after_raid_s)
	for i in party.size():
		var profile: Dictionary = party[i].profile
		for resource: String in loot:
			# Leftover units go to the first members so nothing disappears.
			@warning_ignore("integer_division")
			profile[resource] += loot[resource] / party.size() + (1 if i < loot[resource] % party.size() else 0)
		if victory:
			Progression.grant_player_xp(profile, "raid_win")
	return GameData.ok({"victory": victory, "loot": loot})

extends RefCounted
## Squad energy caps. The cap depends on player level and nothing else.

const GameData := preload("res://systems/game_data.gd")


static func cap_for_level(level: int) -> int:
	var cap := 0
	for bracket: Dictionary in GameData.energy().level_caps:
		if level >= int(bracket.min_level):
			cap = maxi(cap, int(bracket.cap))
	return cap


static func total_energy(warrior_ids: Array) -> int:
	var total := 0
	for id: String in warrior_ids:
		total += int(GameData.warrior(id).get("energy_cost", 0))
	return total


## Validates a squad and reports every problem at once.
## `size_limit` overrides the standard queue size (raids use their own limit).
static func validate_squad(warrior_ids: Array, level: int, owned: Dictionary, size_limit := -1) -> Dictionary:
	var limit := size_limit if size_limit >= 0 else int(GameData.energy().max_squad_size)
	var cap := cap_for_level(level)
	var total := total_energy(warrior_ids)
	var errors: Array[Dictionary] = []
	if warrior_ids.is_empty():
		errors.append({"code": "empty_squad"})
	if warrior_ids.size() > limit:
		errors.append({"code": "over_squad_size", "size": warrior_ids.size(), "limit": limit})
	if total > cap:
		errors.append({"code": "over_energy_cap", "energy": total, "cap": cap})
	var seen := {}
	for id: String in warrior_ids:
		if GameData.warrior(id).is_empty():
			errors.append({"code": "unknown_warrior", "warrior_id": id})
		elif not owned.has(id):
			errors.append({"code": "warrior_locked", "warrior_id": id})
		if seen.has(id):
			errors.append({"code": "duplicate_warrior", "warrior_id": id})
		seen[id] = true
	return {"ok": errors.is_empty(), "errors": errors, "energy": total, "cap": cap, "size_limit": limit}


static func has_error(result: Dictionary, code: String) -> bool:
	return result.errors.any(func(entry: Dictionary) -> bool: return entry.code == code)

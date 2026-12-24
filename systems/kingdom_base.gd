extends RefCounted
## Kingdom plots and buildings. Building types come from data/kingdom_rules.json; a new
## "producer" needs only a JSON entry, and other roles can be added with register_building().

const GameData := preload("res://systems/game_data.gd")

static var _extra_buildings: Dictionary = {}


## Adds or overrides a building type at runtime (events, mods, tests).
static func register_building(type: String, definition: Dictionary) -> void:
	_extra_buildings[type] = definition


static func unregister_building(type: String) -> void:
	_extra_buildings.erase(type)


static func definition(type: String) -> Dictionary:
	return _extra_buildings.get(type, GameData.kingdom().buildings.get(type, {}))


static func available_buildings() -> Array[String]:
	var types: Array[String] = []
	for type: String in GameData.kingdom().buildings.keys() + _extra_buildings.keys():
		if definition(type).get("enabled", false) and type not in types:
			types.append(type)
	return types


static func is_unlocked(profile: Dictionary) -> bool:
	return profile.level >= int(GameData.kingdom().unlock_player_level)


static func plot(plot_id: String) -> Dictionary:
	for entry: Dictionary in GameData.kingdom().plots:
		if entry.id == plot_id:
			return entry
	return {}


## `occupied` lists plot ids other players hold, as reported by the server.
static func claim_plot(profile: Dictionary, plot_id: String, occupied: Array = []) -> Dictionary:
	if not is_unlocked(profile):
		return GameData.fail("level_too_low", {"required": int(GameData.kingdom().unlock_player_level)})
	if not String(profile.kingdom.plot_id).is_empty():
		return GameData.fail("plot_already_claimed")
	var entry := plot(plot_id)
	if entry.is_empty():
		return GameData.fail("unknown_plot")
	if entry.region not in profile.unlocked_regions:
		return GameData.fail("region_locked")
	if plot_id in occupied:
		return GameData.fail("plot_occupied")
	profile.kingdom.plot_id = plot_id
	profile.kingdom.region = entry.region
	return GameData.ok({"plot_id": plot_id})


static func buildings_of(profile: Dictionary, type: String) -> Array:
	return profile.kingdom.buildings.filter(func(b: Dictionary) -> bool: return b.type == type)


static func max_count(profile: Dictionary, type: String) -> int:
	var def := definition(type)
	if def.has("max_count_from_home"):
		var homes := buildings_of(profile, "home")
		return 0 if homes.is_empty() else int(level_data(homes[0])[def.max_count_from_home])
	return int(def.get("max_count", 0))


static func plot_tier(profile: Dictionary) -> int:
	var homes := buildings_of(profile, "home")
	return 0 if homes.is_empty() else int(level_data(homes[0]).plot_tier)


static func place_building(profile: Dictionary, type: String, now: int) -> Dictionary:
	var def := definition(type)
	if def.is_empty():
		return GameData.fail("unknown_building")
	if not def.get("enabled", false) or def.levels.is_empty():
		return GameData.fail("building_not_available")
	if String(profile.kingdom.plot_id).is_empty():
		return GameData.fail("no_plot")
	for required: String in def.get("requires", []):
		if buildings_of(profile, required).is_empty():
			return GameData.fail("missing_requirement", {"required": required})
	if buildings_of(profile, type).size() >= max_count(profile, type):
		return GameData.fail("building_limit")
	var cost := int(def.levels[0].cost_coins)
	if profile.coins < cost:
		return GameData.fail("not_enough_coins", {"cost": cost})
	profile.coins -= cost
	var building := {"id": int(profile.kingdom.next_building_id), "type": type, "level": 1, "collected_at": now}
	profile.kingdom.next_building_id += 1
	profile.kingdom.buildings.append(building)
	return GameData.ok({"building": building})


## Collects pending output first, so an upgrade never changes the rate of past production.
static func upgrade_building(profile: Dictionary, building_id: int, now: int) -> Dictionary:
	for building: Dictionary in profile.kingdom.buildings:
		if building.id != building_id:
			continue
		var levels: Array = definition(building.type).levels
		if building.level >= levels.size():
			return GameData.fail("max_level")
		var cost := int(levels[building.level].cost_coins)
		if profile.coins < cost:
			return GameData.fail("not_enough_coins", {"cost": cost})
		_collect_building(profile, building, now)
		profile.coins -= cost
		building.level += 1
		return GameData.ok({"building": building})
	return GameData.fail("unknown_building")


static func level_data(building: Dictionary) -> Dictionary:
	return definition(building.type).levels[int(building.level) - 1]


## Units waiting in a producer, from timestamps alone, so it also works while the app is closed.
## A clock set back in time yields nothing until it catches up.
static func pending_output(building: Dictionary, now: int) -> int:
	if definition(building.type).get("role", "") != "producer":
		return 0
	var data := level_data(building)
	var elapsed := maxi(0, now - int(building.collected_at))
	return mini(floori(elapsed * float(data.production_per_hour) / 3600.0), int(data.storage_cap))


static func pending_total(profile: Dictionary, output: String, now: int) -> int:
	var total := 0
	for building: Dictionary in profile.kingdom.buildings:
		if definition(building.type).get("output", "") == output:
			total += pending_output(building, now)
	return total


## Collects every producer. Returns {"collected": {resource: amount}}.
static func collect_all(profile: Dictionary, now: int) -> Dictionary:
	var collected := {}
	for building: Dictionary in profile.kingdom.buildings:
		var amount := _collect_building(profile, building, now)
		if amount > 0:
			var output: String = definition(building.type).output
			collected[output] = collected.get(output, 0) + amount
	return GameData.ok({"collected": collected})


## Takes `amount` out of a producer without crediting its owner (raid losses).
static func remove_pending(building: Dictionary, amount: int, now: int) -> void:
	var remaining := pending_output(building, now) - amount
	var rate: float = level_data(building).production_per_hour
	building.collected_at = now - ceili(maxi(0, remaining) * 3600.0 / rate)


static func _collect_building(profile: Dictionary, building: Dictionary, now: int) -> int:
	var amount := pending_output(building, now)
	if amount <= 0:
		return 0
	var data := level_data(building)
	profile[definition(building.type).output] += amount
	if amount >= int(data.storage_cap):
		building.collected_at = now
	else:
		# Keep the time already spent on the next unit.
		building.collected_at += ceili(amount * 3600.0 / float(data.production_per_hour))
	return amount

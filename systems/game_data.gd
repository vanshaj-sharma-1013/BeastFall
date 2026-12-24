extends RefCounted
## Read-only access to the tuning tables in res://data. Everything that affects
## balance is read through here, so designers never need to touch scripts.

const DATA_DIR := "res://data/"

static var _cache: Dictionary = {}


static func table(table_name: String) -> Dictionary:
	if not _cache.has(table_name):
		var path := DATA_DIR + table_name + ".json"
		var json := load(path) as JSON
		if json == null or not json.data is Dictionary:
			push_error("Missing or invalid data table: %s" % path)
			return {}
		_cache[table_name] = (json.data as Dictionary).duplicate(true)
	return _cache[table_name]


## Drops cached tables (used by tests that temporarily change a rule).
static func reload() -> void:
	_cache.clear()


static func combat() -> Dictionary:
	return table("combat_rules")


static func energy() -> Dictionary:
	return table("energy_rules")


static func economy() -> Dictionary:
	return table("economy_rules")


static func kingdom() -> Dictionary:
	return table("kingdom_rules")


static func world() -> Dictionary:
	return table("world_rules")


static func warriors() -> Array:
	return table("roster_manifest").get("warriors", [])


## Returns the manifest entry, or an empty dictionary for unknown ids.
static func warrior(id: String) -> Dictionary:
	for entry: Dictionary in warriors():
		if entry.id == id:
			return entry
	return {}


static func rarity(rarity_id: String) -> Dictionary:
	return combat().rarities.get(rarity_id, {})


## Rolls an inclusive integer from a {min, max, default} range.
## Without an rng the documented default is returned.
static func roll(value_range: Dictionary, rng: RandomNumberGenerator = null) -> int:
	if rng == null:
		return int(value_range.default)
	return rng.randi_range(int(value_range.min), int(value_range.max))


## Picks a key from {key: weight}. Returns "" when nothing has weight.
static func pick_weighted(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for key: String in weights:
		total += maxf(0.0, float(weights[key]))
	if total <= 0.0:
		return ""
	var target := rng.randf() * total
	var last := ""
	for key: String in weights:
		var weight := maxf(0.0, float(weights[key]))
		if weight <= 0.0:
			continue
		last = key
		target -= weight
		if target < 0.0:
			return key
	return last


static func ok(extra: Dictionary = {}) -> Dictionary:
	var result := {"ok": true, "error": ""}
	result.merge(extra, true)
	return result


static func fail(code: String, extra: Dictionary = {}) -> Dictionary:
	var result := {"ok": false, "error": code}
	result.merge(extra)
	return result

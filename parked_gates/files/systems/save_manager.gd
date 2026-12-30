extends RefCounted
## Local profile storage. Writes go to a temp file first and the previous save is
## kept as a backup, so a crash mid-write on a phone cannot destroy progress.

const GameData := preload("res://systems/game_data.gd")
const SCHEMA_VERSION := 1

static var save_dir := home().path_join("saves")
## The signed-in player's profile, shared by every scene.
static var current: Dictionary = {}


## Where this player's files are kept. To try the game with two players on one PC, start it a second
## time with "-- --player=2": that window gets files of its own. Release apps ignore this.
static func home() -> String:
	if OS.is_debug_build():
		for argument in OS.get_cmdline_user_args():
			if argument.begins_with("--player="):
				var folder := "user://player%d" % argument.get_slice("=", 1).to_int()
				DirAccess.make_dir_recursive_absolute(folder)
				return folder
	return "user://"


## A profile that came from the server.
static func from_json(data: Dictionary, account_id: String) -> Dictionary:
	var profile := _merge_defaults(_restore_ints(data), new_profile(account_id))
	profile.account_id = account_id
	return profile


static func new_profile(account_id: String) -> Dictionary:
	var start: Dictionary = GameData.economy().starting_balances
	return {
		"schema_version": SCHEMA_VERSION,
		"account_id": account_id,
		"display_name": "",
		"onboarding_complete": false,
		"level": 1,
		"xp": 0,
		"coins": int(start.coins),
		"meat": int(start.meat),
		"potions": {"health": int(start.potions.health), "xp": int(start.potions.xp)},
		# Unconverted shards can be contested in PvP. Converted ones never can.
		"shards": {"unconverted": {}, "converted": {}},
		"owned_warriors": {},
		"squad": [],
		"starter_region": "",
		"current_region": "",
		"unlocked_regions": [],
		"xp_potion": {"day": -1, "xp": 0},
		"shop": {"day": -1, "week": -1, "daily": {}, "weekly": {}, "warriors_bought": 0},
		"gates": {}, # See systems/gates.gd.
		"kingdom": {"plot_id": "", "region": "", "buildings": [], "next_building_id": 1, "shield_until": 0},
	}


static func new_warrior_state() -> Dictionary:
	return {"level": 1, "xp": 0, "hp_ratio": 1.0, "meat_ready_at": 0}


static func path_for(account_id: String) -> String:
	return save_dir.path_join(account_id.validate_filename() + ".json")


static func save(profile: Dictionary) -> Dictionary:
	if String(profile.get("account_id", "")).is_empty():
		return GameData.fail("missing_account_id")
	if DirAccess.make_dir_recursive_absolute(save_dir) != OK:
		return GameData.fail("save_dir_unavailable")
	var path := path_for(profile.account_id)
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return GameData.fail("save_open_failed")
	file.store_string(JSON.stringify(profile, "\t", true, true))
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		return GameData.fail("save_write_failed")
	# Only rotate a readable save into the backup, or a corrupt file would replace the good one.
	if not _read(path).is_empty():
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(path + ".bak")
		DirAccess.rename_absolute(path, path + ".bak")
	elif FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if DirAccess.rename_absolute(temp_path, path) != OK:
		return GameData.fail("save_rename_failed")
	return GameData.ok()


static func save_current() -> Dictionary:
	return save(current)


## Returns the stored profile, falling back to the backup, or {} if neither is usable.
static func load_profile(account_id: String) -> Dictionary:
	var path := path_for(account_id)
	for candidate: String in [path, path + ".bak"]:
		var data := _read(candidate)
		if not data.is_empty():
			return _merge_defaults(data, new_profile(account_id))
	return {}


## True when a save exists but neither it nor its backup can be read.
static func is_corrupt(account_id: String) -> bool:
	var path := path_for(account_id)
	var exists := FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")
	return exists and load_profile(account_id).is_empty()


## Lets any UI scene be run on its own (F6) with an unsaved development profile.
static func ensure_current() -> Dictionary:
	if current.is_empty():
		current = new_profile("dev_preview")
		current.display_name = "Dev Preview"
		current.starter_region = "jungle"
		current.current_region = "jungle"
		current.unlocked_regions = ["jungle"]
		current.owned_warriors["raccoon"] = new_warrior_state()
		current.squad = ["raccoon"]
	return current


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	return _restore_ints(json.data)


## JSON has only floats; whole numbers go back to int so counts stay exact.
static func _restore_ints(value: Variant) -> Variant:
	if value is Dictionary:
		for key: Variant in value:
			value[key] = _restore_ints(value[key])
	elif value is Array:
		for i in value.size():
			value[i] = _restore_ints(value[i])
	elif value is float and value == floorf(value) and absf(value) < 9.0e15:
		return int(value)
	return value


static func _merge_defaults(data: Dictionary, defaults: Dictionary) -> Dictionary:
	for key: String in defaults:
		var fallback: Variant = defaults[key]
		if not data.has(key) or not _same_kind(data[key], fallback):
			data[key] = fallback
		elif fallback is Dictionary:
			_merge_defaults(data[key], fallback)
	return data


static func _same_kind(a: Variant, b: Variant) -> bool:
	var numeric := [TYPE_INT, TYPE_FLOAT]
	return typeof(a) == typeof(b) or (typeof(a) in numeric and typeof(b) in numeric)

extends RefCounted
## Chooses the graphics preset. Presets live in data/graphics_rules.json, and the player's choice is
## kept on the device rather than in the save, because it belongs to the phone.

const GameData := preload("res://systems/game_data.gd")
const AUTO := "auto"

static var path := "user://graphics.cfg"
static var _choice := ""


static func rules() -> Dictionary:
	return GameData.table("graphics_rules")


## "auto" or a preset name.
static func choice() -> String:
	if _choice.is_empty():
		var file := ConfigFile.new()
		file.load(path) # A missing file just leaves the default.
		_choice = file.get_value("graphics", "preset", AUTO)
		if _choice != AUTO and not rules().presets.has(_choice):
			_choice = AUTO
	return _choice


static func choose(name: String) -> void:
	_choice = name
	var file := ConfigFile.new()
	file.set_value("graphics", "preset", name)
	var error := file.save(path)
	if error != OK:
		push_warning("Could not save the graphics choice: %s" % error_string(error))


## The preset name in use, after resolving "auto" from the phone's memory.
static func level() -> String:
	return choice() if choice() != AUTO else level_for_memory(OS.get_memory_info().physical)


static func level_for_memory(bytes: int) -> String:
	var auto: Dictionary = rules().auto
	var gigabytes := bytes / 1073741824.0
	if bytes <= 0:
		return auto.when_unknown
	if gigabytes < float(auto.low_below_gb):
		return "low"
	return "high" if gigabytes >= float(auto.high_from_gb) else "medium"


static func preset() -> Dictionary:
	return rules().presets[level()]

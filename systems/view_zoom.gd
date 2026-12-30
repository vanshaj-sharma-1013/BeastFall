extends RefCounted
## How close the camera is in the world, in percent. The player pinches to change it, and the phone
## remembers it (like the graphics choice), because it belongs to the screen and not to the save.

const GameData := preload("res://systems/game_data.gd")

static var path := "user://view.cfg"
static var _percent := -1.0


static func rules() -> Dictionary:
	return GameData.table("view_rules").zoom


static func percent() -> int:
	return roundi(_exact())


## Zooms by `ratio`: above 1 the warrior gets bigger, below 1 more of the world shows.
static func change(ratio: float) -> void:
	_percent = clampf(_exact() * ratio, float(rules().min), float(rules().max))


## Writes the zoom down. Called when the fingers let go, not for every small movement.
static func keep() -> void:
	var file := ConfigFile.new()
	file.set_value("view", "zoom", percent())
	var error := file.save(path)
	if error != OK:
		push_warning("Could not save the zoom: %s" % error_string(error))


## How far the camera stands from the warrior, compared with 100%.
static func distance_scale() -> float:
	return 100.0 / _exact()


static func _exact() -> float:
	if _percent < 0.0:
		var file := ConfigFile.new()
		file.load(path) # A missing file just leaves the default.
		_percent = clampf(float(file.get_value("view", "zoom", rules().default)), float(rules().min), float(rules().max))
	return _percent

extends Control
## World map overlay. Tap an unlocked region to travel, a locked one to unlock it.

signal closed
signal travel_requested(region: String)
signal region_unlocked(region: String)

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const FogMap := preload("res://systems/fog_of_war_map.gd")
const EconomyShop := preload("res://systems/economy_shop.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const Messages := preload("res://ui/messages.gd")

## Set by the world scene. Built on demand when this scene is run alone.
var sampler: ChunkStreamer.Sampler
var player_uv := Vector2(-1.0, -1.0)

@onready var _map: FogMap = %FogMap


func _ready() -> void:
	SaveManager.ensure_current()
	if sampler == null:
		sampler = ChunkStreamer.Sampler.new(6.0)
	%CloseButton.pressed.connect(closed.emit)
	_map.region_pressed.connect(_on_region_pressed)
	_refresh()


func _refresh() -> void:
	%Status.text = "Level %d   " % SaveManager.current.level
	_map.show_profile(SaveManager.current, sampler, player_uv)


func _on_region_pressed(region: String) -> void:
	var profile := SaveManager.current
	if FogMap.is_region_unlocked(profile, region):
		travel_requested.emit(region)
		return
	var result := EconomyShop.unlock_region(profile, region, "level")
	if not result.ok:
		%Message.text = Messages.describe(result)
		return
	SaveManager.save_current()
	%Message.text = "%s unlocked." % GameData.world().regions[region].display_name
	region_unlocked.emit(region)
	_refresh()

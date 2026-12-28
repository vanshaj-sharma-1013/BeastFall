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
const NearbyMap := preload("res://ui/nearby_map.gd")

## Set by the world scene. Built on demand when this scene is run alone.
var sampler: ChunkStreamer.Sampler
var player_uv := Vector2(-1.0, -1.0)
## What is around the player, for ui/nearby_map.gd. Without it only the whole island shows.
var look := Callable()

var _nearby: NearbyMap

@onready var _map: FogMap = %FogMap


func _ready() -> void:
	SaveManager.ensure_current()
	if sampler == null:
		sampler = ChunkStreamer.Sampler.new(6.0)
	%CloseButton.pressed.connect(closed.emit)
	_map.region_pressed.connect(_on_region_pressed)
	_map.draw.connect(_draw_frame)
	if look.is_valid():
		_nearby = NearbyMap.new()
		_nearby.look = look
		_nearby.world_size_m = sampler.size_m
		_map.add_child(_nearby)
		_map.resized.connect(_place_nearby)
		_place_nearby()
	_refresh()


## A gold frame around the island.
func _draw_frame() -> void:
	var side := Vector2.ONE * minf(_map.size.x, _map.size.y)
	_map.draw_style_box(get_theme_stylebox("panel", "Portrait"), Rect2((_map.size - side) * 0.5, side).grow(6.0))


## In the free space to the right of the island.
func _place_nearby() -> void:
	var free := (_map.size.x - minf(_map.size.x, _map.size.y)) * 0.5
	var side := minf(free - 16.0, _map.size.y - 26.0)
	_nearby.visible = side > 100.0
	_nearby.size = Vector2(side, side + 26.0)
	_nearby.position = Vector2(_map.size.x - side, (_map.size.y - side - 26.0) * 0.5)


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

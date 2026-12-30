extends Control
## World map overlay: the whole island, and what is close around the player. A tap on a camp, a gate or
## another player tells more about it and offers what can be done.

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
const InfoCard := preload("res://ui/info_card.gd")
const REFRESH_S := 0.5

## Set by the world scene. The lobby has none, and shows only the island.
var sampler: ChunkStreamer.Sampler
var player_uv := Vector2(-1.0, -1.0)
## What is around the player, see NearbyMap.look. It also says where the other players are.
var look := Callable()
var solids_around := Callable()
## func(id: int) -> Dictionary: the card of another player, see InfoCard.open().
var hunter_card := Callable()
## The button that takes the player to a region.
var travel_text := "Travel there"

var _nearby: NearbyMap
var _card := InfoCard.new()
var _shown := ["", null] # What the card is about: kind and id.
var _wait := 0.0

@onready var _side: Control = %Side


func _ready() -> void:
	SaveManager.ensure_current()
	%CloseButton.pressed.connect(closed.emit)
	%Island.picked.connect(open_card)
	%Island.draw.connect(func() -> void: %Island.draw_style_box(get_theme_stylebox("panel", "Portrait"), Rect2(Vector2.ZERO, %Island.size).grow(6.0)))
	_side.add_child(_card)
	_card.closed.connect(_show_card.bind({}))
	_card.acted.connect(func(action: Dictionary) -> void:
		if not action.get("stays", false):
			closed.emit())
	if look.is_valid():
		_nearby = NearbyMap.new()
		_nearby.look = look
		_nearby.sampler = sampler
		_nearby.solids_around = solids_around
		_nearby.picked.connect(func(id: int) -> void: open_card("hunter", id))
		_side.add_child(_nearby)
	else:
		%Hint.text = "Tap a camp to see more about it."
	_side.resized.connect(_place_side)
	_place_side()
	_refresh()
	if player_uv.x >= 0.0 and look.is_valid():
		%Island.look_at(player_uv, 1.6)


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0:
		_wait = REFRESH_S
		_refresh()


## The card, or else the ground around the player, fills the column beside the island.
func _place_side() -> void:
	if _nearby != null:
		var side := minf(_side.size.x, _side.size.y - 28.0)
		_nearby.size = Vector2(side, side + 28.0)
		_nearby.position = Vector2(_side.size.x - side, 0.0)
	_card.custom_minimum_size.x = _side.size.x
	_card.position = Vector2.ZERO
	_card.reset_size()


func _refresh() -> void:
	var profile := SaveManager.current
	%Status.text = "Level %d   " % profile.level
	%Island.show_regions(profile.unlocked_regions)
	%Island.me = player_uv
	var marks: Array[Dictionary] = []
	for region: String in GameData.world().region_order:
		var data: Dictionary = GameData.world().regions[region]
		var is_open := FogMap.is_region_unlocked(profile, region)
		marks.append({"kind": "camp", "id": region, "at": Vector2(data.center[0], data.center[1]), "is_open": is_open,
				"name": data.display_name if is_open else "%s\nLevel %d" % [data.display_name, data.unlock_level]})
	if look.is_valid():
		var view: Dictionary = look.call()
		%Island.me = sampler.to_uv(view.at.x, view.at.z)
		%Island.me_yaw = view.yaw
		for thing: Dictionary in view.things:
			if thing.kind == "hunter":
				marks.append({"kind": "hunter", "id": thing.id, "at": sampler.to_uv(thing.at.x, thing.at.z), "name": thing.name, "face": thing.warrior})
	%Island.marks = marks


## Tells more about a camp, a region or another player, and what can be done.
func open_card(kind: String, id: Variant) -> void:
	_shown = [kind, id]
	match kind:
		"hunter":
			_show_card(hunter_card.call(id) if hunter_card.is_valid() else {})
		_:
			_show_card(_region_card(id))


func _show_card(what: Dictionary) -> void:
	if what.is_empty():
		_card.hide()
	else:
		_card.open(what)
	%Hint.visible = not _card.visible
	if _nearby != null:
		_nearby.visible = not _card.visible


func _region_card(region: String) -> Dictionary:
	var profile := SaveManager.current
	var data: Dictionary = GameData.world().regions[region]
	if FogMap.is_region_unlocked(profile, region):
		return {"title": data.display_name, "text": data.about, "actions": [{"text": travel_text, "act": travel_requested.emit.bind(region), "gold": true}]}
	var is_ready: bool = profile.level >= int(data.unlock_level)
	return {"title": data.display_name, "text": "%s\n\nA storm keeps it closed to hunters below level %d.%s" % [data.about, data.unlock_level, "" if is_ready else " You are level %d." % profile.level],
			"actions": [{"text": "Unlock", "act": _unlock.bind(region), "gold": true, "enabled": is_ready, "stays": true}]}


func _unlock(region: String) -> void:
	var result := EconomyShop.unlock_region(SaveManager.current, region, "level")
	if not result.ok:
		%Message.text = Messages.describe(result)
		return
	SaveManager.save_current()
	%Message.text = "%s unlocked." % GameData.world().regions[region].display_name
	region_unlocked.emit(region)
	_refresh()
	open_card("camp", region)

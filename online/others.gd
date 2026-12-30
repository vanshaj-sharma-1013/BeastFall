extends Node3D
## The other players in this world. Their warriors walk and fight as their own phones tell it, a moment
## later. That is only for show, and nothing on this phone can hit them, except for the rival in a duel
## (online/duel.gd): then what this phone sees of their attacks is what hits its own player.

const GameData := preload("res://systems/game_data.gd")
const Wire := preload("res://online/wire.gd")
const Clock := preload("res://online/clock.gd")
const Track := preload("res://online/track.gd")
const RemoteHealth := preload("res://online/remote_health.gd")
const CombatSystem := preload("res://world/combat_system.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")
const RIVAL_TEAM := "duel_rival"
const NAME_COLOR := Color("#ffdf9c")
const RIVAL_COLOR := Color("#ff6a55")
## Nobody can be further above the level in their save than this.
const MOST_ABOVE := 5

## This phone's own player. Who is too far away from them is not drawn.
var viewer: Node3D
## Shows the attacks of the others. Without it they only wave their arms.
var combat: CombatSystem
## The number of the player this phone's own player fights against, or -1.
var rival := -1:
	set(value):
		var before := rival
		rival = value
		for id: int in [before, value]:
			if _others.has(id) and _others[id].body != null:
				_take_side(id)

## number -> {"name", "level", "clock", "track", "body", "down" (lies knocked out), "time", "state"}
var _others: Dictionary = {}
var _view_m := float(GameData.table("online_rules").world.view_m)


func add(id: int, called: String, level := 1) -> void:
	remove(id)
	_others[id] = {"name": called, "level": level, "clock": Clock.new(), "track": Track.new(), "body": null, "down": false, "time": -1, "state": {}}


func remove(id: int) -> void:
	if _others.has(id):
		_undress(_others[id])
		_others.erase(id)


func clear() -> void:
	for id: int in _others.keys():
		remove(id)


func has(id: int) -> bool:
	return _others.has(id)


func ids() -> Array:
	return _others.keys()


func name_of(id: int) -> String:
	return _others[id].name if _others.has(id) else ""


func level_of(id: int) -> int:
	return _others[id].level if _others.has(id) else 1


## The newest that is known: {} or {"time", "state"}.
func latest(id: int) -> Dictionary:
	var other: Dictionary = _others.get(id, {})
	return {} if other.is_empty() or other.state.is_empty() else {"time": other.time, "state": other.state}


func body_of(id: int) -> Warrior:
	return _others[id].body if _others.has(id) else null


## Where somebody was at `time` on their own clock, and perhaps what they did there.
func heard(id: int, time: int, state: Dictionary, move := {}) -> void:
	if not _others.has(id) or state.is_empty():
		return
	var other: Dictionary = _others[id]
	state.level = mini(state.level, other.level + MOST_ABOVE)
	if time > other.time:
		other.time = time
		other.state = state
		other.clock.heard(time)
	if move.is_empty():
		other.track.add_state(time, state)
	else:
		other.track.add_move(time, state, move)


## For the map, the compass and the card of a player. They know where everybody is, however far away.
func hunters() -> Array:
	var found := []
	for id: int in _others:
		var other: Dictionary = _others[id]
		if not other.state.is_empty():
			var at: Vector3 = other.body.global_position if other.body != null else other.state.at
			found.append({"at": at, "kind": "hunter", "name": other.name, "id": id, "level": other.level,
					"warrior": GameData.warriors()[other.state.warrior].id, "hp": other.state.hp})
	return found


func _physics_process(delta: float) -> void:
	for id: int in _others:
		var other: Dictionary = _others[id]
		if other.state.is_empty():
			continue
		var time: float = other.clock.shown(delta)
		var state: Dictionary = other.track.at(time)
		if state.is_empty():
			continue # Has only just arrived.
		var moves: Array = other.track.moves_until(time)
		if viewer != null and state.at.distance_to(viewer.global_position) > _view_m:
			_undress(other)
			continue
		for entry: Array in moves:
			_dress(id, other, entry[0])
			var move: Dictionary = entry[1]
			if other.body.has_move(move.move):
				other.body.play_combat(move.move, move.hits_in, move.rate)
				if move.slot > 0 and combat != null:
					combat.copy(other.body, move.slot, move.move)
		_dress(id, other, state)
		other.body.mirror(state.at, state.yaw, Wire.STANCES[state.stance])


## The right warrior with the right health.
func _dress(id: int, other: Dictionary, state: Dictionary) -> void:
	var warrior: String = GameData.warriors()[state.warrior].id
	if other.body == null:
		var body: Warrior = WARRIOR_SCENE.instantiate()
		body.is_mirror = true
		body.warrior_id = warrior
		body.level = state.level
		body.health.free()
		body.health = RemoteHealth.new()
		add_child(body)
		body.global_position = state.at
		var tag := Label3D.new()
		tag.name = "Tag"
		tag.text = other.name
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position.y = 2.35
		tag.fixed_size = true # As easy to read from afar as from close by.
		tag.pixel_size = 0.0014
		body.add_child(tag)
		other.body = body
		_take_side(id)
	elif other.body.warrior_id != warrior or (other.body.is_ko() and state.hp > 0.0):
		if combat != null:
			combat.forget(other.body)
		other.body.setup(warrior, state.level, state.hp)
		other.down = false
	if state.hp <= 0.0 and not other.down:
		other.down = true
		other.body.play_combat("ko")
	other.body.set_hp_ratio(state.hp)


func _undress(other: Dictionary) -> void:
	if other.body != null:
		other.body.queue_free()
		other.body = null
		other.down = false


## A friend is only shown. A rival can be hit, and hits.
func _take_side(id: int) -> void:
	var body: Warrior = _others[id].body
	var is_rival := id == rival
	body.change_team(RIVAL_TEAM if is_rival else "player")
	body.health.for_show = not is_rival
	if is_rival:
		body.health.add_to_group(&"health")
	else:
		body.health.remove_from_group(&"health")
	(body.get_node("Tag") as Label3D).modulate = RIVAL_COLOR if is_rival else NAME_COLOR

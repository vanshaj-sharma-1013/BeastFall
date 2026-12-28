extends Node3D
## The other players in this world. Their warriors walk and fight as their own phones tell it, a moment
## later. Nothing on this phone can hit them.

const GameData := preload("res://systems/game_data.gd")
const Wire := preload("res://online/wire.gd")
const Clock := preload("res://online/clock.gd")
const Track := preload("res://online/track.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")

## This phone's own player. Who is too far away from them is not drawn.
var viewer: Node3D

## number -> {"name", "clock", "track", "body", "down" (lies knocked out), "time", "state"}
var _others: Dictionary = {}
var _view_m := float(GameData.table("online_rules").world.view_m)


func add(id: int, called: String) -> void:
	remove(id)
	_others[id] = {"name": called, "clock": Clock.new(), "track": Track.new(), "body": null, "down": false, "time": -1, "state": {}}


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
	if time > other.time:
		other.time = time
		other.state = state
		other.clock.heard(time)
	if move.is_empty():
		other.track.add_state(time, state)
	else:
		other.track.add_move(time, state, move)


## For the map and the compass. They know where everybody is, however far away.
func hunters() -> Array:
	var found := []
	for other: Dictionary in _others.values():
		if not other.state.is_empty():
			var at: Vector3 = other.body.global_position if other.body != null else other.state.at
			found.append({"at": at, "kind": "hunter", "name": other.name})
	return found


func _physics_process(delta: float) -> void:
	for other: Dictionary in _others.values():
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
			_dress(other, entry[0])
			if other.body.has_move(entry[1].move):
				other.body.play_combat(entry[1].move, entry[1].hits_in, entry[1].rate)
		_dress(other, state)
		other.body.mirror(state.at, state.yaw, Wire.STANCES[state.stance])


## The right warrior with the right health.
func _dress(other: Dictionary, state: Dictionary) -> void:
	var warrior: String = GameData.warriors()[state.warrior].id
	if other.body == null:
		var body: Warrior = WARRIOR_SCENE.instantiate()
		body.is_mirror = true
		body.warrior_id = warrior
		body.level = state.level
		add_child(body)
		body.health.remove_from_group(&"health")
		body.global_position = state.at
		var tag := Label3D.new()
		tag.text = other.name
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position.y = 2.35
		tag.fixed_size = true # As easy to read from afar as from close by.
		tag.pixel_size = 0.0014
		tag.modulate = Color("#ffdf9c")
		body.add_child(tag)
		other.body = body
	elif other.body.warrior_id != warrior or (other.body.is_ko() and state.hp > 0.0):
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

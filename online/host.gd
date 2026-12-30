extends Node3D
## The door of this player's own world. While they play, their phone stays connected to their room, so
## that invites reach them. Friends who visit talk to this phone through it: it tells them what happens
## here, and the hunt here counts them in (online/shared_hunt.gd).

signal said(text: String)
## A visitor came or left.
signal changed
## News from the API, such as an invite: {"event", "code", "name", "level", ...}
signal alerted(what: Dictionary)
## Something a visitor says to this phone's player, see Wire.to().
signal told(id: int, message: StreamPeerBuffer)
## The room is closed for good, see Room.closed.
signal closed(reason: String)

const GameData := preload("res://systems/game_data.gd")
const Session := preload("res://online/session.gd")
const Wire := preload("res://online/wire.gd")
const Room := preload("res://online/room.gd")
const Others := preload("res://online/others.gd")
const SharedHunt := preload("res://online/shared_hunt.gd")
const Warrior := preload("res://characters/base_warrior.gd")
## A visitor whose phone says nothing at all for this long is not coming back.
const SILENT_MS := 60000

var player: Warrior
## The level of this phone's player.
var level := 1
## func() -> bool: the player is in a menu.
var is_away := Callable()
var hunt := SharedHunt.new()
var others := Others.new()
var room := Room.new()

## number -> {"code", "name", "level", "ready" (their game has said hello), "heard_at"}
var _visitors: Dictionary = {}
var _is_out := false


func _ready() -> void:
	others.viewer = player
	add_child(others)
	add_child(hunt)
	hunt.tell.connect(func(id: int, message: StreamPeerBuffer, urgent: bool) -> void: room.send(message, id, urgent))
	player.move_played.connect(_tell_own_move)
	room.is_host = true
	if not room.get_pass.is_valid():
		room.get_pass = Session.request.bind(get_tree(), HTTPClient.METHOD_POST, "/world/pass", "{}")
	room.event.connect(_on_event)
	room.received.connect(_on_message)
	room.due.connect(_tell_where_everybody_is)
	room.closed.connect(func(reason: String) -> void:
		_empty()
		closed.emit(reason))


func _exit_tree() -> void:
	room.stop(true)


func _process(_delta: float) -> void:
	room.update()


## Who is visiting: [{"code", "name", "level"}].
func visitors() -> Array:
	return _visitors.values().filter(func(visitor: Dictionary) -> bool: return visitor.ready)


## What the API calls this visitor.
func code_of(id: int) -> String:
	return _visitors[id].code if _visitors.has(id) else ""


## Something for one visitor from this phone's player.
func tell(id: int, message: StreamPeerBuffer) -> void:
	room.send(Wire.to(Wire.HOST, message), id, true)


## Closes the door while the player visits somebody else, and opens it again. The room stays connected
## for invites.
func set_out(is_out: bool) -> void:
	_is_out = is_out
	if is_out and not _visitors.is_empty():
		room.order({"do": "drop", "reason": "host_left"})
		_empty()
	room.order({"do": "busy", "value": is_out})


func _on_event(what: Dictionary) -> void:
	match what.event:
		"hello":
			# After losing the connection, those who are still there are told everything afresh.
			var before := _visitors.keys()
			var here: Array = what.get("visitors", [])
			for id: int in before:
				if not here.any(func(card: Dictionary) -> bool: return int(card.id) == id):
					_leave(id)
			for card: Dictionary in here:
				if int(card.id) not in before:
					_arrive(card)
			if _is_out:
				set_out(true)
		"arrived": _arrive(what)
		"left": _leave(int(what.id))
		_: alerted.emit(what)


func _arrive(card: Dictionary) -> void:
	if _is_out:
		room.order({"do": "drop", "id": int(card.id), "reason": "host_left"})
		return
	_visitors[int(card.id)] = {"code": str(card.code), "name": str(card.name).left(24), "level": int(card.level), "ready": false, "heard_at": Time.get_ticks_msec()}


## Their game is ready and speaks the same language.
func _welcome(id: int) -> void:
	var visitor: Dictionary = _visitors[id]
	if not visitor.ready:
		visitor.ready = true
		others.add(id, visitor.name, visitor.level)
		hunt.add_visitor(id, visitor.level)
		said.emit("%s is here." % visitor.name)
		changed.emit()
		for other: int in _the_rest(id):
			var news := Wire.message(Wire.ARRIVED)
			Wire.put_person(news, id, visitor.name, visitor.level)
			room.send(news, other)
	hunt.forget_what_is_known(id)
	var out := Wire.message(Wire.WELCOME)
	out.put_u16(Wire.VERSION)
	out.put_u16(id)
	out.put_u8(clampi(level, 1, 255))
	var rest := _the_rest(id)
	out.put_u8(rest.size())
	for other: int in rest:
		Wire.put_person(out, other, _visitors[other].name, _visitors[other].level)
	room.send(out, id, true)


func _leave(id: int) -> void:
	if not _visitors.has(id):
		return
	var visitor: Dictionary = _visitors[id]
	_visitors.erase(id)
	if visitor.ready:
		others.remove(id)
		hunt.remove_visitor(id)
		said.emit("%s left." % visitor.name)
		changed.emit()
		for other: int in _the_rest(id):
			var news := Wire.message(Wire.LEFT)
			news.put_u16(id)
			room.send(news, other)


func _empty() -> void:
	for id: int in _visitors.keys():
		_visitors.erase(id)
		others.remove(id)
		hunt.remove_visitor(id)


func _ready_ones() -> Array:
	return _visitors.keys().filter(func(id: int) -> bool: return _visitors[id].ready)


func _the_rest(but: int) -> Array:
	return _ready_ones().filter(func(id: int) -> bool: return id != but)


func _on_message(id: int, from: StreamPeerBuffer) -> void:
	if not _visitors.has(id):
		return
	_visitors[id].heard_at = Time.get_ticks_msec()
	var kind := from.get_u8()
	if kind == Wire.JOIN:
		if from.get_available_bytes() < 2 or from.get_u16() != Wire.VERSION:
			said.emit("%s has another version of the game. Both need the newest one." % _visitors[id].name)
			room.order({"do": "drop", "id": id, "reason": "update_needed"})
		else:
			_welcome(id)
	elif not _visitors[id].ready:
		return
	elif kind == Wire.TO and from.get_available_bytes() > 2:
		var who := from.get_u16()
		var message := Wire.open(from.get_data(from.get_available_bytes())[1])
		if who == Wire.HOST:
			told.emit(id, message)
		elif who in _the_rest(id):
			room.send(Wire.to(id, message), who, true)
	elif kind == Wire.BLOW and from.get_available_bytes() > 2:
		var animal := from.get_u16()
		var blow := Wire.get_blow(from)
		if not blow.is_empty():
			hunt.on_blow(id, animal, blow)
	elif kind in [Wire.STATE, Wire.MOVE] and from.get_available_bytes() > 4:
		var time := from.get_u32()
		var state := Wire.get_state(from)
		if state.is_empty():
			return
		hunt.update_visitor(id, state)
		var move := Wire.get_move(from) if kind == Wire.MOVE else {}
		others.heard(id, time, state, move)
		if not move.is_empty():
			_tell_move(id, time, state, move)


func _tell_own_move(move: String, hits_in: float, rate: float, slot: int) -> void:
	if not _visitors.is_empty():
		_tell_move(Wire.HOST, Time.get_ticks_msec(), _own_state(), {"move": move, "hits_in": hits_in, "rate": rate, "slot": slot})


func _tell_move(who: int, time: int, state: Dictionary, move: Dictionary) -> void:
	for id: int in _the_rest(who):
		var out := Wire.message(Wire.MOVE)
		_put_place(out, who, time, state)
		Wire.put_move(out, move.move, move.hits_in, move.rate, move.slot)
		room.send(out, id, true)


static func _put_place(out: StreamPeerBuffer, who: int, time: int, state: Dictionary) -> void:
	out.put_u16(who)
	out.put_u32(time)
	Wire.put_state(out, state)


func _own_state() -> Dictionary:
	return Wire.state_of(player, is_away.is_valid() and is_away.call())


func _tell_where_everybody_is() -> void:
	var now := Time.get_ticks_msec()
	for id: int in _visitors.keys():
		if now - _visitors[id].heard_at > SILENT_MS:
			_visitors[id].heard_at = now
			room.order({"do": "drop", "id": id, "reason": "silent"})
	var here := _ready_ones()
	if here.is_empty():
		return
	var own := _own_state()
	for id: int in here:
		var rest := here.filter(func(other: int) -> bool: return other != id and not others.latest(other).is_empty())
		var out := Wire.message(Wire.SNAPSHOT)
		out.put_u8(rest.size() + 1)
		_put_place(out, Wire.HOST, now, own)
		for other: int in rest:
			_put_place(out, other, others.latest(other).time, others.latest(other).state)
		room.send(out, id)
	hunt.send_herds()

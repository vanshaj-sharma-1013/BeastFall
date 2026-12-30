extends Node3D
## A visit to a friend's world. Their phone moves the animals and decides what every blow does
## (online/host.gd). This phone shows it, and tells what its own player does.

signal said(text: String)
## The friend's phone has let this player in. `at` is where the friend is.
signal entered(at: Vector3)
## The visit is over. See Worlds.GOODBYES for the reasons.
signal ended(reason: String)
## Something another player says to this phone's player, see Wire.to().
signal told(id: int, message: StreamPeerBuffer)

const GameData := preload("res://systems/game_data.gd")
const Session := preload("res://online/session.gd")
const Wire := preload("res://online/wire.gd")
const Room := preload("res://online/room.gd")
const Others := preload("res://online/others.gd")
const Herd := preload("res://online/herd.gd")
const Warrior := preload("res://characters/base_warrior.gd")
## How long to wait for a friend whose phone does not answer. It may still be opening their world.
const PATIENCE_MS := 45000
## Inside, news comes many times a second. After this much silence the connection must be broken.
const SILENT_MS := 6000
## A player who stands still says so only this often.
const STILL_MS := 300

var player: Warrior
## func() -> bool: the player is in a menu.
var is_away := Callable()
var herd := Herd.new()
var others := Others.new()
var room := Room.new()
var host_name := ""
## This phone's player has this number here.
var number := -1

var _is_in := false
var _is_welcome := false
var _host_is_here := false
var _heard_at := 0
var _told: Dictionary = {}
var _told_at := 0


func _ready() -> void:
	_heard_at = Time.get_ticks_msec()
	others.viewer = player
	herd.player = player
	add_child(others)
	add_child(herd)
	herd.struck.connect(_tell_blow)
	player.move_played.connect(_tell_move)
	if not room.get_pass.is_valid():
		room.get_pass = Session.request.bind(get_tree(), HTTPClient.METHOD_POST, "/visit/pass", "{}")
	room.event.connect(_on_event)
	room.received.connect(func(_from: int, message: StreamPeerBuffer) -> void: _on_message(message))
	room.due.connect(_tell_state)
	room.closed.connect(ended.emit)


func _exit_tree() -> void:
	room.stop()


func _process(_delta: float) -> void:
	room.update()
	var now := Time.get_ticks_msec()
	if now - _heard_at > PATIENCE_MS:
		room.stop()
		_heard_at = now
		ended.emit("host_silent")
	elif _is_welcome and _host_is_here and room.is_open() and now - _heard_at > SILENT_MS:
		_is_welcome = false
		room.reconnect(0.0)


## Something for one of the others from this phone's player.
func tell(id: int, message: StreamPeerBuffer) -> void:
	if _is_welcome:
		room.send(Wire.to(id, message), Wire.HOST, true)


## While the phone is asleep it hears nothing, and that is not the friend's fault.
func set_asleep(asleep: bool) -> void:
	room.set_asleep(asleep)
	_heard_at = Time.get_ticks_msec()


func _on_event(what: Dictionary) -> void:
	match what.event:
		"hello", "host":
			_is_welcome = false
			_host_is_here = what.get("here", false)
			if _host_is_here:
				var out := Wire.message(Wire.JOIN)
				out.put_u16(Wire.VERSION)
				room.send(out, Wire.HOST, true)
			elif _is_in:
				said.emit("%s lost the connection. Waiting a moment..." % host_name)


func _on_message(from: StreamPeerBuffer) -> void:
	_heard_at = Time.get_ticks_msec()
	var kind := from.get_u8()
	if kind == Wire.WELCOME:
		_on_welcome(from)
	if not _is_welcome or herd.on_message(kind, from):
		return
	match kind:
		Wire.SNAPSHOT:
			var at := Vector3.INF
			for i in from.get_u8() if from.get_available_bytes() > 0 else 0:
				var person := _get_place(from)
				if not person.is_empty():
					others.heard(person.id, person.time, person.state)
					if person.id == Wire.HOST:
						at = person.state.at
			if not _is_in and at.is_finite():
				_is_in = true
				entered.emit(at)
		Wire.MOVE:
			var person := _get_place(from)
			var move := Wire.get_move(from)
			if not person.is_empty() and not move.is_empty():
				others.heard(person.id, person.time, person.state, move)
		Wire.ARRIVED:
			var person := Wire.get_person(from)
			if not person.is_empty():
				others.add(person.id, person.name, person.level)
				said.emit("%s is here." % person.name)
		Wire.TO:
			if from.get_available_bytes() > 2:
				var who := from.get_u16()
				told.emit(who, Wire.open(from.get_data(from.get_available_bytes())[1]))
		Wire.LEFT:
			var id := from.get_u16() if from.get_available_bytes() >= 2 else 0
			if id != Wire.HOST and others.has(id):
				said.emit("%s left." % others.name_of(id))
				others.remove(id)


## The friend's phone tells everything from the start, now and after every lost connection.
func _on_welcome(from: StreamPeerBuffer) -> void:
	_is_welcome = true
	herd.clear()
	others.clear()
	if from.get_available_bytes() < 6:
		return
	from.get_u16()
	number = from.get_u16()
	others.add(Wire.HOST, host_name, from.get_u8())
	for i in from.get_u8():
		var person := Wire.get_person(from)
		if not person.is_empty():
			others.add(person.id, person.name, person.level)


static func _get_place(from: StreamPeerBuffer) -> Dictionary:
	if from.get_available_bytes() < 6 + Wire.STATE_BYTES:
		return {}
	var person := {"id": from.get_u16(), "time": from.get_u32(), "state": Wire.get_state(from)}
	return person if not person.state.is_empty() else {}


func _own_state(kind: int) -> StreamPeerBuffer:
	var out := Wire.message(kind)
	out.put_u32(Time.get_ticks_msec())
	Wire.put_state(out, Wire.state_of(player, is_away.is_valid() and is_away.call()))
	return out


func _tell_state() -> void:
	if not _is_welcome or not _is_in:
		return
	var state := Wire.state_of(player, is_away.is_valid() and is_away.call())
	var now := Time.get_ticks_msec()
	if state == _told and now - _told_at < STILL_MS:
		return
	_told = state
	_told_at = now
	room.send(_own_state(Wire.STATE))


func _tell_move(move: String, hits_in: float, rate: float, slot: int) -> void:
	if _is_welcome and _is_in:
		var out := _own_state(Wire.MOVE)
		Wire.put_move(out, move, hits_in, rate, slot)
		room.send(out, Wire.HOST, true)


func _tell_blow(animal: int, blow: Dictionary) -> void:
	if _is_welcome:
		var out := Wire.message(Wire.BLOW)
		out.put_u16(animal)
		Wire.put_blow(out, blow)
		room.send(out, Wire.HOST, true)

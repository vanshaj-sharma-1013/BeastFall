extends Node
## Stands in for the live rooms on Cloudflare (server/rooms/worker.js) while testing: the same messages,
## for phones that all run in this process. A phone says who it is in the address:
## ws://127.0.0.1:<port>/<owner or visitor>/<room>/<name>

const MOST_VISITORS := 3

## How long visitors wait for a host who lost the connection.
var host_away_ms := 2000
## Nothing gets through, as when a phone changes from Wi-Fi to mobile data.
var is_dead := false

var _tcp := TCPServer.new()
var _opening: Array[WebSocketPeer] = []
var _closing: Array[WebSocketPeer] = [] # Kept until the goodbye has arrived.
var _people: Array[Dictionary] = [] # {"socket", "role", "room", "id", "name", "busy"}
var _next_id := 1
var _left_at: Dictionary = {} # room -> when its host went away


func listen(port: int) -> Error:
	return _tcp.listen(port, "127.0.0.1")


## Cuts somebody off without a goodbye.
func cut_off(called: String) -> void:
	for person_: Dictionary in _people.duplicate():
		if person_.name == called:
			person_.socket.close(-1)
			_leave(person_)


func person(called: String) -> Dictionary:
	for someone in _people:
		if someone.name == called:
			return someone
	return {}


func _process(_delta: float) -> void:
	if is_dead:
		return
	while _tcp.is_connection_available():
		var socket := WebSocketPeer.new()
		if socket.accept_stream(_tcp.take_connection()) == OK:
			_opening.append(socket)
	for socket: WebSocketPeer in _opening.duplicate():
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_opening.erase(socket)
			var words := socket.get_requested_url().split("/")
			_enter(socket, words[-3], words[-2], words[-1])
		elif socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_opening.erase(socket)
	for socket: WebSocketPeer in _closing.duplicate():
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_closing.erase(socket)
	for someone: Dictionary in _people.duplicate():
		someone.socket.poll()
		while someone.socket.get_available_packet_count() > 0:
			var packet: PackedByteArray = someone.socket.get_packet()
			if someone.socket.was_string_packet():
				_obey(someone, packet.get_string_from_utf8())
			else:
				_pass_on(someone, packet)
		if someone.socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_leave(someone)
			if someone.role == "owner" and someone.socket.get_close_code() == 4000:
				_left_at[someone.room] = -host_away_ms
	for room: String in _left_at.keys():
		if Time.get_ticks_msec() - _left_at[room] > host_away_ms:
			_left_at.erase(room)
			for visitor in _in(room, "visitor"):
				_dismiss(visitor, "host_left")


func _in(room: String, role: String) -> Array:
	return _people.filter(func(someone: Dictionary) -> bool: return someone.room == room and someone.role == role)


func _tell(someone: Dictionary, event: Dictionary) -> void:
	someone.socket.send_text(JSON.stringify(event))


func _enter(socket: WebSocketPeer, role: String, room: String, called: String) -> void:
	var someone := {"socket": socket, "role": role, "room": room, "id": 0, "name": called, "busy": false}
	var owners := _in(room, "owner")
	var visitors := _in(room, "visitor")
	if role == "owner":
		for old: Dictionary in owners:
			_dismiss(old, "replaced")
		_left_at.erase(room)
		_people.append(someone)
		_tell(someone, {"event": "hello", "visitors": visitors.map(_card)})
		for visitor: Dictionary in visitors:
			_tell(visitor, {"event": "host", "here": true})
	elif visitors.size() >= MOST_VISITORS or (owners.is_empty() and visitors.is_empty()):
		_dismiss(someone, "room_full" if visitors.size() >= MOST_VISITORS else "host_left")
	else:
		someone.id = _next_id
		_next_id += 1
		_people.append(someone)
		_tell(someone, {"event": "hello", "id": someone.id, "host": room, "here": not owners.is_empty()})
		for owner_: Dictionary in owners:
			var news := _card(someone)
			news.event = "arrived"
			_tell(owner_, news)


static func _card(someone: Dictionary) -> Dictionary:
	return {"id": someone.id, "code": someone.name.to_upper(), "name": someone.name, "level": 7}


func _obey(someone: Dictionary, text: String) -> void:
	if text == "ping":
		someone.socket.send_text("pong")
		return
	var order: Dictionary = JSON.parse_string(text)
	if someone.role != "owner":
		return
	if order.do == "busy":
		someone.busy = order.value
	elif order.do == "drop":
		for visitor: Dictionary in _in(someone.room, "visitor"):
			if not order.has("id") or int(order.id) == visitor.id:
				_dismiss(visitor, order.reason)


func _pass_on(someone: Dictionary, packet: PackedByteArray) -> void:
	if someone.role == "visitor":
		for owner_: Dictionary in _in(someone.room, "owner"):
			var out := StreamPeerBuffer.new()
			out.put_u16(someone.id)
			out.put_data(packet)
			owner_.socket.send(out.data_array)
		return
	var at := 0
	while at + 6 <= packet.size():
		var end := at + 6 + packet.decode_u32(at + 2)
		for visitor: Dictionary in _in(someone.room, "visitor"):
			if visitor.id == packet.decode_u16(at):
				visitor.socket.send(packet.slice(at + 6, end))
		at = end


func _dismiss(someone: Dictionary, reason: String) -> void:
	_tell(someone, {"event": "goodbye", "reason": reason})
	someone.socket.close(4000, reason)
	_closing.append(someone.socket)
	_leave(someone)


func _leave(someone: Dictionary) -> void:
	if someone not in _people:
		return
	_people.erase(someone)
	if someone.role == "visitor":
		for owner_: Dictionary in _in(someone.room, "owner"):
			_tell(owner_, {"event": "left", "id": someone.id})
	elif _in(someone.room, "owner").is_empty():
		_left_at[someone.room] = Time.get_ticks_msec()
		for visitor: Dictionary in _in(someone.room, "visitor"):
			_tell(visitor, {"event": "host", "here": false})

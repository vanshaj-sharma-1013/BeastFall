extends RefCounted
## One phone's connection to a live room (server/rooms/worker.js), which passes messages on between the
## phones in it. It keeps itself alive and comes back after losing the connection. Nothing outside this
## file knows that it is a WebSocket.

## News from the room: "hello", "arrived", "left", "host", or something the API tells this player.
signal event(what: Dictionary)
## A message from another phone. `from` is the number of a visitor, or Wire.HOST.
signal received(from: int, message: StreamPeerBuffer)
## Time to say where everybody is. Everything that is sent meanwhile leaves in one packet.
signal due
## The connection broke. It is being made again.
signal lost
## The room does not want this phone any more, or there is no pass for it.
signal closed(reason: String)

const GameData := preload("res://systems/game_data.gd")
const Wire := preload("res://online/wire.gd")
const PING_EVERY_MS := 20000
const PONG_WITHIN_MS := 8000
const OPEN_WITHIN_MS := 12000
const RETRY_S: Array[float] = [0.5, 1.5, 3.0, 6.0, 12.0, 30.0]
## A blow does not wait for the next regular packet, but packets never follow each other faster than this.
const SOONEST_MS := 25
## With more than this still waiting to leave the phone, positions are skipped until it has caught up.
const CLOGGED_BYTES := 16384
## A phone may lose what reaches it together with a goodbye. So the last thing somebody says, such as who
## won a duel, gets this head start.
const HEAD_START_MS := 200
## Close code of the room's goodbye, and of a host's.
const GOODBYE := 4000
const PASSING_ERRORS := ["offline", "server_error", "too_many_requests"]
## When a player's own room closes for one of these reasons, they have to log in again.
const SIGNED_OUT := {
	"played_elsewhere": "You are playing on another device now.",
	"replaced": "You are playing on another device now.",
	"session_expired": "Please log in again.",
}
## Cloudflare turns away visitors that do not say what they are.
const USER_AGENT := "User-Agent: Mozilla/5.0 (compatible; Beastfall/1.0)"

## func() -> {"ok", "url", "pass"} or {"ok": false, "error"}. It may await.
var get_pass: Callable
## The host writes to several visitors, a visitor only to the host.
var is_host := false

var _socket: WebSocketPeer
var _asking := false
var _is_open := false
var _is_asleep := false
var _over := false
var _tries := 0
var _retry_at := 0
var _opened_at := 0
var _heard_at := 0
var _ping_at := 0
var _due_at := 0
var _sent_at := 0
var _urgent := false
var _outbox: Dictionary = {} # number -> messages
var _every_ms := int(1000.0 / float(GameData.table("online_rules").world.updates_per_s))


func is_open() -> bool:
	return _is_open


## Sent with the next regular packet, or right away when it is urgent.
func send(message: StreamPeerBuffer, to := Wire.HOST, urgent := false) -> void:
	if _is_open:
		_outbox.get_or_add(to, []).append(message)
		_urgent = _urgent or urgent


## Tells the room itself to do something. Only the host can.
func order(what: Dictionary) -> void:
	if _is_open:
		var socket := _socket
		_after_last_words(func() -> void:
			if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
				socket.send_text(JSON.stringify(what)))


## Call it every frame.
func update() -> void:
	var now := Time.get_ticks_msec()
	if _over or _is_asleep:
		return
	if _socket == null:
		if not _asking and now >= _retry_at:
			_open()
		return
	_socket.poll()
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN and not _is_open:
		_is_open = true
		_socket.set_no_delay(true)
		_ping_at = now
	_listen(now)
	if _socket == null:
		return
	if state == WebSocketPeer.STATE_CLOSED:
		if _socket.get_close_code() == GOODBYE: # The message before it got lost.
			_end(_socket.get_close_reason())
		else:
			reconnect()
	elif state == WebSocketPeer.STATE_CONNECTING:
		if now - _opened_at > OPEN_WITHIN_MS:
			reconnect()
	elif state == WebSocketPeer.STATE_OPEN:
		_speak(now)
		_keep_alive(now)


## A phone in somebody's pocket cannot play. Hanging up tells the others at once.
func set_asleep(asleep: bool) -> void:
	_is_asleep = asleep
	if asleep:
		if _urgent and _is_open: # Nothing runs any more in a moment, so it waits here.
			_send_outbox()
			OS.delay_msec(HEAD_START_MS)
		_hang_up()
	else:
		_tries = 0
		_retry_at = 0


## Leaves for good. When a host says goodbye, their visitors go home at once. Without it, they wait a
## while for the host to come back.
func stop(says_goodbye := false) -> void:
	_over = true
	_hang_up(GOODBYE if says_goodbye else 1000)


## Hangs up and tries again, for when the connection looks alive but is not.
func reconnect(after_s := -1.0) -> void:
	var was_open := _is_open
	_hang_up()
	if after_s < 0.0:
		after_s = RETRY_S[mini(_tries, RETRY_S.size() - 1)] * randf_range(0.8, 1.2)
		_tries += 1
	_retry_at = Time.get_ticks_msec() + int(after_s * 1000.0)
	if was_open:
		lost.emit()


func _hang_up(code := 1000) -> void:
	if _socket != null:
		var socket := _socket
		_after_last_words(func() -> void: socket.close(code))
	_socket = null
	_is_open = false
	_outbox.clear()


## Sends what is still waiting and does the rest a moment later. Without anything urgent it does it at once.
func _after_last_words(rest: Callable) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if _is_open and _urgent and not _outbox.is_empty():
		_send_outbox()
		tree.create_timer(HEAD_START_MS / 1000.0, true, false, true).timeout.connect(rest)
	else:
		rest.call()


func _end(reason: String) -> void:
	stop()
	closed.emit(reason)


func _open() -> void:
	_asking = true
	@warning_ignore("redundant_await")
	var answer: Dictionary = await get_pass.call()
	_asking = false
	if _over or _is_asleep:
		return
	if not answer.get("ok", false):
		if answer.get("error", "offline") in PASSING_ERRORS:
			reconnect()
		else:
			_end(answer.error)
		return
	_socket = WebSocketPeer.new()
	_socket.handshake_headers = PackedStringArray(["Authorization: Bearer %s" % answer["pass"], USER_AGENT])
	_opened_at = Time.get_ticks_msec()
	if _socket.connect_to_url(answer.url) != OK:
		reconnect()


func _listen(now: int) -> void:
	while _socket != null and _socket.get_available_packet_count() > 0:
		var packet := _socket.get_packet()
		_heard_at = now
		if _socket.was_string_packet():
			_on_text(packet.get_string_from_utf8())
			continue
		var from := Wire.HOST
		if is_host:
			if packet.size() < 2:
				continue
			from = packet.decode_u16(0)
			packet = packet.slice(2)
		for message in Wire.unpack(packet):
			if _socket != null:
				received.emit(from, message)


func _on_text(text: String) -> void:
	var what: Variant = JSON.parse_string(text) if text != "pong" else null
	if not what is Dictionary:
		return
	match what.get("event", ""):
		"goodbye":
			_end(str(what.get("reason", "")))
			return
		"hello":
			_tries = 0
	event.emit(what)


func _speak(now: int) -> void:
	if now >= _due_at:
		_due_at = now + _every_ms
		if _socket.get_current_outbound_buffered_amount() < CLOGGED_BYTES:
			due.emit()
			_urgent = true
	if _socket != null and _urgent and now - _sent_at >= SOONEST_MS:
		_send_outbox()


func _send_outbox() -> void:
	if _outbox.is_empty() or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_urgent = false
	_sent_at = Time.get_ticks_msec()
	if is_host:
		var out := StreamPeerBuffer.new()
		for to: int in _outbox:
			var part := Wire.pack(_outbox[to])
			out.put_u16(to)
			out.put_u32(part.size())
			out.put_data(part)
		_socket.send(out.data_array)
	else:
		_socket.send(Wire.pack(_outbox.values()[0]))
	_outbox.clear()


## A phone that changes from Wi-Fi to mobile data is not told that its connection is dead.
func _keep_alive(now: int) -> void:
	if _socket == null:
		return
	if now - _ping_at > PING_EVERY_MS:
		_ping_at = now
		_socket.send_text("ping")
	elif _heard_at < _ping_at and now - _ping_at > PONG_WITHIN_MS and now - _opened_at > PING_EVERY_MS:
		reconnect()

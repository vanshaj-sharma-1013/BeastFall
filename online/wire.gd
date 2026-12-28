extends RefCounted
## The messages between the phones of players who are in the same world. Both sides use this file, so
## change VERSION whenever a message or the order of the roster changes.
## The world belongs to the host, whose phone moves the animals. The others are visitors. Everybody has
## a number: the host is 0. Times are in milliseconds on the clock of whoever they are about.

const GameData := preload("res://systems/game_data.gd")
const VERSION := 3
const HOST := 0

## First byte of every message.
## Visitor to host: JOIN: the version. STATE: where they are. MOVE: their attack, flinch or knock-out.
## BLOW: they hit an animal.
## Host to visitor: WELCOME: the version and who else is here. ARRIVED, LEFT: another visitor.
## SNAPSHOT: where everybody is. MOVE: what somebody did. FOUND, GONE: an animal came into or went out of
## view. HERD: where the animals are. ACT: an animal attacks, flinches or falls. BLOW: an animal hit them.
## REWARD: they helped to beat something. PACK: where the nearest pack is.
enum { JOIN, WELCOME, STATE, SNAPSHOT, MOVE, ARRIVED, LEFT, FOUND, GONE, HERD, ACT, BLOW, REWARD, PACK }
## Kinds of blow.
enum { DAMAGE, DOT, STATUS }

const STANCES: Array[String] = ["ground", "dodge", "jump", "fall_loop", "land"]
const STATE_BYTES := 18
## Added to the stance of a player who is in a menu, whom the animals leave alone.
const AWAY := 128


static func message(kind: int) -> StreamPeerBuffer:
	var out := StreamPeerBuffer.new()
	out.put_u8(kind)
	return out


static func open(bytes: PackedByteArray) -> StreamPeerBuffer:
	var from := StreamPeerBuffer.new()
	from.data_array = bytes
	return from


static func put_state(out: StreamPeerBuffer, state: Dictionary) -> void:
	out.put_float(state.at.x)
	out.put_float(state.at.y)
	out.put_float(state.at.z)
	out.put_u16(roundi(fposmod(state.yaw, TAU) / TAU * 65535.0))
	out.put_u8(state.stance | (AWAY if state.get("away", false) else 0))
	out.put_u8(state.warrior)
	out.put_u8(clampi(state.level, 1, 255))
	out.put_u8(ceili(clampf(state.hp, 0.0, 1.0) * 255.0))


## {} when the message is too short or makes no sense.
static func get_state(from: StreamPeerBuffer) -> Dictionary:
	if from.get_available_bytes() < STATE_BYTES:
		return {}
	var at := Vector3(from.get_float(), from.get_float(), from.get_float())
	var state := {"at": at, "yaw": from.get_u16() / 65535.0 * TAU, "stance": from.get_u8(), "warrior": from.get_u8(),
			"level": from.get_u8(), "hp": from.get_u8() / 255.0}
	state.away = state.stance >= AWAY
	state.stance %= AWAY
	var sane: bool = at.is_finite() and at.length() < 100000.0 and state.stance < STANCES.size() and state.warrior < GameData.warriors().size()
	return state if sane else {}


static func put_move(out: StreamPeerBuffer, move: String, hits_in: float, rate: float) -> void:
	out.put_utf8_string(move)
	out.put_float(hits_in)
	out.put_float(rate)


static func get_move(from: StreamPeerBuffer) -> Dictionary:
	var move := get_text(from, 24)
	if move.is_empty() or from.get_available_bytes() < 8:
		return {}
	var hits_in := from.get_float()
	var rate := from.get_float()
	if not is_finite(hits_in) or not is_finite(rate):
		return {}
	return {"move": move, "hits_in": clampf(hits_in, 0.0, 5.0), "rate": clampf(rate, 0.1, 10.0)}


## A blow: DAMAGE has its type in "text", the amount before defense in "a", armour piercing in "b" and a
## "push". DOT: the type, damage per tick, ticks and seconds. STATUS: its name, seconds and strength.
static func put_blow(out: StreamPeerBuffer, blow: Dictionary) -> void:
	out.put_u8(blow.kind)
	out.put_utf8_string(blow.text)
	for number: float in [blow.a, blow.b, blow.c, blow.push.x, blow.push.z]:
		out.put_float(number)


static func get_blow(from: StreamPeerBuffer) -> Dictionary:
	if from.get_available_bytes() < 1:
		return {}
	var kind := from.get_u8()
	var text := get_text(from, 40)
	if kind > STATUS or from.get_available_bytes() < 20:
		return {}
	var blow := {"kind": kind, "text": text, "a": from.get_float(), "b": from.get_float(), "c": from.get_float()}
	blow.push = Vector3(from.get_float(), 0.0, from.get_float())
	var sane: bool = is_finite(blow.a) and is_finite(blow.b) and is_finite(blow.c) and blow.push.is_finite() and blow.a >= 0.0
	return blow if sane else {}


static func get_text(from: StreamPeerBuffer, most_bytes: int) -> String:
	if from.get_available_bytes() < 4:
		return ""
	var length := from.get_u32()
	if length > most_bytes or length > from.get_available_bytes():
		return ""
	return from.get_utf8_string(length)


## Everything about a warrior that others can see. "away" is a player whom the animals should leave alone.
static func state_of(warrior: Node3D, away := false) -> Dictionary:
	return {"at": warrior.global_position, "yaw": warrior.yaw(), "stance": maxi(0, STANCES.find(warrior.stance)),
			"warrior": GameData.warriors().find(GameData.warrior(warrior.warrior_id)), "level": warrior.level, "hp": warrior.hp_ratio(), "away": away}


## Puts messages together into one packet, each with its length in front.
static func pack(messages: Array) -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	for message_: StreamPeerBuffer in messages:
		out.put_u16(message_.get_size())
		out.put_data(message_.data_array)
	return out.data_array


static func unpack(packet: PackedByteArray) -> Array[StreamPeerBuffer]:
	var found: Array[StreamPeerBuffer] = []
	var at := 0
	while at + 2 < packet.size():
		var end := at + 2 + packet.decode_u16(at)
		if end == at + 2 or end > packet.size():
			break
		found.append(open(packet.slice(at + 2, end)))
		at = end
	return found

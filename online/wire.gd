extends RefCounted
## The messages between the phones of players who are in the same world. Both sides use this file, so
## change VERSION whenever a message or the order of the roster changes.
## The world belongs to the host, whose phone moves the animals. The others are visitors. Everybody has
## a number: the host is 0. Times are in milliseconds on the clock of whoever they are about.

const GameData := preload("res://systems/game_data.gd")
const VERSION := 5
const HOST := 0

## First byte of every message.
## Visitor to host: JOIN: the version. STATE: where they are. MOVE: their attack, flinch or knock-out.
## BLOW: they hit an animal.
## Host to visitor: WELCOME: the version and who else is here. ARRIVED, LEFT: another visitor.
## SNAPSHOT: where everybody is. MOVE: what somebody did. FOUND, GONE: an animal came into or went out of
## view. HERD: where the animals are. ACT: an animal attacks, flinches or falls. BLOW: an animal hit them.
## REWARD: they helped to beat something. PACK: where the nearest pack is.
## Both ways: TO: something from one player to another, see to(). The host passes it on between visitors.
enum { JOIN, WELCOME, STATE, SNAPSHOT, MOVE, ARRIVED, LEFT, FOUND, GONE, HERD, ACT, BLOW, REWARD, PACK, TO }
## What one player says to another about a duel (online/duel.gd).
## ASK. ANSWER: see Duel. READY: where they stand. SCORE: how their squad is doing, see put_squad().
## TIME: it is up, and whether the one who hears this has lost. OVER: whoever says this has lost, and drops
## these things. STOP: it is off.
enum { ASK, ANSWER, READY, SCORE, TIME, OVER, STOP }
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


## "slot" is the attack slot when the move is the start of an attack, otherwise 0.
static func put_move(out: StreamPeerBuffer, move: String, hits_in: float, rate: float, slot := 0) -> void:
	out.put_utf8_string(move)
	out.put_float(hits_in)
	out.put_float(rate)
	out.put_u8(slot)


static func get_move(from: StreamPeerBuffer) -> Dictionary:
	var move := get_text(from, 24)
	if move.is_empty() or from.get_available_bytes() < 9:
		return {}
	var hits_in := from.get_float()
	var rate := from.get_float()
	var slot := from.get_u8()
	if not is_finite(hits_in) or not is_finite(rate):
		return {}
	return {"move": move, "hits_in": clampf(hits_in, 0.0, 5.0), "rate": clampf(rate, 0.1, 10.0), "slot": slot if slot <= 3 else 0}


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


## A player as the others get to know them: their number, name and level.
static func put_person(out: StreamPeerBuffer, id: int, called: String, level: int) -> void:
	out.put_u16(id)
	out.put_u8(clampi(level, 1, 255))
	out.put_utf8_string(called)


static func get_person(from: StreamPeerBuffer) -> Dictionary:
	if from.get_available_bytes() < 7:
		return {}
	return {"id": from.get_u16(), "level": from.get_u8(), "name": get_text(from, 200).left(24)}


## Starts a message to one player. For the host, `who` is whom a visitor means. For a visitor, it is whom
## the message is from.
static func to(who: int, message_: StreamPeerBuffer) -> StreamPeerBuffer:
	var out := message(TO)
	out.put_u16(who)
	out.put_data(message_.data_array)
	return out


## How a squad is doing in a duel: warriors who can still fight, all of them, and the health they have left.
static func put_squad(out: StreamPeerBuffer, squad: Dictionary) -> void:
	out.put_u8(squad.standing)
	out.put_u8(squad.size)
	out.put_float(squad.share)


static func get_squad(from: StreamPeerBuffer) -> Dictionary:
	if from.get_available_bytes() < 6:
		return {}
	var squad := {"standing": from.get_u8(), "size": from.get_u8(), "share": from.get_float()}
	return squad if is_finite(squad.share) and squad.standing <= squad.size else {}


## Things that change hands: [{"type", "id", "amount"}].
static func put_items(out: StreamPeerBuffer, items: Array) -> void:
	out.put_u8(items.size())
	for item: Dictionary in items:
		out.put_utf8_string(item.type)
		out.put_utf8_string(item.id)
		out.put_u32(item.amount)


static func get_items(from: StreamPeerBuffer) -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for i in from.get_u8() if from.get_available_bytes() > 0 else 0:
		var item := {"type": get_text(from, 24), "id": get_text(from, 40), "amount": 0}
		if from.get_available_bytes() < 4:
			break
		item.amount = from.get_u32()
		items.append(item)
	return items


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

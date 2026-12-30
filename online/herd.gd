extends Node3D
## The animals and pack leaders of a friend's world, as a visitor's phone shows them. The friend's phone
## moves them (online/shared_hunt.gd). Blows go to that phone, and theirs come from it.

signal pack_seen(leader_id: String)
## This player helped to beat something: "normal_kill", "pack_member" or "pack_clear".
signal earned(kind: String, leader_id: String)
## A blow of this player's on one of the animals, to be sent.
signal struck(id: int, blow: Dictionary)

const GameData := preload("res://systems/game_data.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const Wire := preload("res://online/wire.gd")
const Clock := preload("res://online/clock.gd")
const Track := preload("res://online/track.gd")
const RemoteHealth := preload("res://online/remote_health.gd")
const CombatSystem := preload("res://world/combat_system.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const WildAnimal := preload("res://characters/wild_animal.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")
## A dodge avoids the poison of a bite too. It arrives together with the bite.
const SAME_BLOW_MS := 120
## The fewest bytes that a message of each kind can have.
const LEAST := {Wire.FOUND: 11 + Wire.STATE_BYTES, Wire.GONE: 2, Wire.HERD: 5, Wire.ACT: 6, Wire.BLOW: 6, Wire.REWARD: 7, Wire.PACK: 1}

var player: Warrior
var combat: CombatSystem
var ground_height := Callable()
## [{"node", "health", "id", "leader"}], like in world/hunt.gd.
var actors: Array[Dictionary] = []
## The nearest pack, for the compass.
var packs: Array[Dictionary] = []

var _by_id: Dictionary = {}
var _models: Dictionary = {} # Kept, so the next group appears without a hitch.
var _blows: Array[Dictionary] = []
var _clock := Clock.new()
var _groups: Dictionary = {} # animal -> its group
var _leaders: Dictionary = {} # group -> warrior that leads it
var _hit: Dictionary = {} # Animals this player has hit
var _hit_groups: Dictionary = {}
var _dodged_at := -INF


func clear() -> void:
	for id: int in _by_id.keys():
		_remove(id)
	packs.clear()
	_blows.clear()
	_clock = Clock.new()
	for known: Dictionary in [_groups, _leaders, _hit, _hit_groups]:
		known.clear()


## Returns false for messages that are not about the hunt.
func on_message(kind: int, from: StreamPeerBuffer) -> bool:
	if not LEAST.has(kind):
		return false
	if from.get_available_bytes() < LEAST[kind]:
		return true
	match kind:
		Wire.FOUND:
			_add(from)
		Wire.GONE:
			_remove(from.get_u16())
		Wire.HERD:
			var time := from.get_u32()
			_clock.heard(time)
			for i in from.get_u8():
				if from.get_available_bytes() < 2 + Wire.STATE_BYTES:
					break
				var id := from.get_u16()
				var state := Wire.get_state(from)
				if _by_id.has(id) and not state.is_empty():
					_by_id[id].track.add_state(time, state)
		Wire.ACT:
			var time := from.get_u32()
			var id := from.get_u16()
			var move := Wire.get_move(from)
			if _by_id.has(id) and not move.is_empty():
				_by_id[id].track.add_move(time, {}, move)
		Wire.BLOW:
			var blow := {"time": from.get_u32(), "id": from.get_u16()}
			blow.merge(Wire.get_blow(from))
			if blow.has("kind"):
				_blows.append(blow)
		Wire.REWARD:
			var id := from.get_u16()
			var leader := from.get_u8()
			_earn(id, leader, Wire.get_text(from, 24))
		Wire.PACK:
			packs.clear()
			if from.get_u8() > 0 and from.get_available_bytes() >= 9:
				var leader := from.get_u8()
				var at := Vector3(from.get_float(), 0.0, from.get_float())
				if leader < GameData.warriors().size() and at.is_finite():
					packs.append({"type": "pack", "id": 0, "leader_id": GameData.warriors()[leader].id, "position": at})
	return true


## Loot is rolled on this phone, and only for what its player really hit, whatever the host's phone says.
func _earn(id: int, leader: int, kind: String) -> void:
	var group: int = _groups.get(id, -1)
	var counts: bool = _hit_groups.erase(group) if kind == "pack_clear" else (kind in ["normal_kill", "pack_member"] and _hit.erase(id))
	if counts and leader < GameData.warriors().size():
		earned.emit(kind, _leaders.get(group, GameData.warriors()[leader].id))


## Shows everything as it was a moment ago.
func _physics_process(delta: float) -> void:
	var time := _clock.shown(delta)
	for id: int in _by_id.keys():
		var actor: Dictionary = _by_id[id]
		var state: Dictionary = actor.track.at(time)
		if not state.is_empty():
			actor.node.show()
			actor.health.set_ratio(state.hp)
			if actor.leader != null:
				actor.leader.mirror(state.at, state.yaw, Wire.STANCES[state.stance])
			else:
				actor.node.mirror(state.at, state.yaw)
		for entry: Array in actor.track.moves_until(time):
			_do(id, actor, entry[1])
	while not _blows.is_empty() and _blows[0].time <= time:
		_take(_blows.pop_front())


func _add(from: StreamPeerBuffer) -> void:
	var id := from.get_u16()
	var group := from.get_u16()
	var is_leader := from.get_u8() == 1
	var index := from.get_u8()
	var level := from.get_u8()
	var size := from.get_float()
	var state := Wire.get_state(from)
	var species_ids: Array = GameData.world().wildlife.species.keys()
	if state.is_empty() or _by_id.has(id) or index >= (GameData.warriors().size() if is_leader else species_ids.size()):
		return
	var health := RemoteHealth.new()
	var node: Node3D
	if is_leader:
		var leader: Warrior = WARRIOR_SCENE.instantiate()
		leader.warrior_id = GameData.warriors()[index].id
		leader.level = level
		leader.team = "wild"
		leader.is_mirror = true
		leader.health.free()
		leader.health = health
		health.for_show = true # The friend's phone says whom it hits.
		node = leader
		add_child(node)
		_leaders[group] = leader.warrior_id
		pack_seen.emit(leader.warrior_id)
	else:
		var species: Dictionary = GameData.world().wildlife.species[species_ids[index]]
		if not _models.has(species.model) and ResourceLoader.exists(species.model):
			_models[species.model] = load(species.model)
		var animal := WildAnimal.new()
		animal.ground_height = ground_height
		animal.setup(species_ids[index], size)
		node = animal
		add_child(node)
		health.name = "Health"
		health.body = node
		node.add_child(health)
		health.setup(CombatMath.animal_hp(species, size), float(species.defense), CombatMath.animal_attack(species, size), species.category, "wild")
		health.half_length = maxf(health.half_side, float(species.length_m) * size * 0.5)
	node.global_position = state.at
	node.hide() # Until its first position is due.
	_groups[id] = group
	health.passed_on.connect(func(blow: Dictionary, _attacker: Node) -> void:
		_hit[id] = true
		_hit_groups[group] = true
		struck.emit(id, blow))
	var actor := {"node": node, "health": health, "id": id, "leader": node if is_leader else null, "track": Track.new()}
	_by_id[id] = actor
	actors.append(actor)


func _do(id: int, actor: Dictionary, move: Dictionary) -> void:
	var falls: bool = move.move in ["die", "ko"]
	if actor.leader == null:
		actor.node.act(move.move, move.hits_in)
	elif actor.leader.has_move(move.move):
		actor.leader.play_combat(move.move, move.hits_in, move.rate)
		if move.slot > 0:
			combat.copy(actor.leader, move.slot, move.move)
	if falls: # It lies there for a moment. The animal then removes itself.
		actor.health.current_hp = 0.0
		_forget(id)
		if actor.leader != null:
			get_tree().create_timer(2.5).timeout.connect(actor.node.queue_free)


func _forget(id: int) -> void:
	actors.erase(_by_id[id])
	_by_id.erase(id)


func _remove(id: int) -> void:
	if _by_id.has(id):
		_by_id[id].node.queue_free()
		_forget(id)


## A blow of an animal or leader on this phone's player, who may have dodged it.
func _take(blow: Dictionary) -> void:
	var by: Node = _by_id[blow.id].health if _by_id.has(blow.id) else null
	var now := Time.get_ticks_msec()
	match blow.kind:
		Wire.DAMAGE:
			var dealt: float = player.health.take_damage(blow.a, by, blow.text, blow.push, blow.b)
			_dodged_at = now if dealt <= 0.0 else -INF
			if dealt > 0.0 and by != null and blow.text != "bite":
				combat.hit_landed.emit(player.health, dealt, by)
		Wire.DOT:
			if now - _dodged_at > SAME_BLOW_MS:
				player.health.add_dot(blow.a, int(blow.b), blow.c, by, blow.text)
		Wire.STATUS:
			if now - _dodged_at > SAME_BLOW_MS:
				player.health.add_status(blow.text, blow.a, blow.b)

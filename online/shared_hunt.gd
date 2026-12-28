extends Node
## Shares this player's hunt with their visitors. The animals live in the ordinary hunt on this phone
## (world/hunt.gd). Every visitor is a fighter in it like the player, hears about the animals near them,
## and says which ones they hit. Their own phone rolls their loot.

## Something for one visitor. Urgent things do not wait for the next regular packet.
signal tell(id: int, message: StreamPeerBuffer, urgent: bool)

const GameData := preload("res://systems/game_data.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const Spawner := preload("res://systems/wildlife_spawner.gd")
const Hunt := preload("res://world/hunt.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const PlantScatter := preload("res://world/plant_scatter.gd")
const Obstacles := preload("res://world/obstacles.gd")
const RemoteHealth := preload("res://online/remote_health.gd")
const Wire := preload("res://online/wire.gd")
const VIEW_M := 130.0
## An animal that is shown stays until it is this far away, so it does not flicker at the edge.
const LOSE_M := 150.0
const MOST_ANIMALS := 40
## Further than any attack reaches, with room for a slow connection.
const HIT_REACH_M := 18.0
## The damage a visitor can save up, in times their attack: two seconds of the strongest attacks on a whole pack.
const BUDGET := 50.0
## Animals leave a visitor alone who has not been heard for this long.
const SILENT_MS := 3000

var hunt: Hunt
var spawner: Spawner
var streamer: ChunkStreamer
## What stands in the way around this phone's own player.
var obstacles: Obstacles
## Regions this phone's own player may enter.
var open_regions: Array = []

## number -> {"fighter", "level", "warrior", "known": {animal's number: true}, "budget", "heard_at", "biome"}
var _visitors: Dictionary = {}
var _next_id := 1
var _second := 0.0
var _chunk_m := float(GameData.world().streaming.chunk_size_m)
## What stands in the way around visitors who are somewhere else.
var _far := Obstacles.new()
var _grown: Dictionary = {}
var _growing := Vector2i.ZERO
var _cells: Array = []
var _task := -1


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)


func has_visitors() -> bool:
	return not _visitors.is_empty()


func add_visitor(id: int, level: int) -> void:
	remove_visitor(id)
	var stand_in := Node3D.new()
	var health := RemoteHealth.new()
	health.name = "Health"
	health.body = stand_in
	stand_in.add_child(health)
	hunt.add_child(stand_in)
	health.passed_on.connect(_on_visitor_hurt.bind(id))
	_visitors[id] = {"fighter": {"node": stand_in, "health": health, "away": true}, "level": level, "warrior": "", "known": {}, "budget": 0.0, "heard_at": 0, "biome": ""}


func remove_visitor(id: int) -> void:
	if not _visitors.has(id):
		return
	var fighter: Dictionary = _visitors[id].fighter
	_visitors.erase(id)
	hunt.fighters.erase(fighter)
	for actor in hunt.actors:
		if actor.prey.get("health") == fighter.health:
			actor.prey = {}
		actor.helpers.erase(fighter.health)
	for encounter: Dictionary in spawner.encounters.values():
		encounter.get("helpers", {}).erase(fighter.health)
	fighter.node.queue_free()


func update_visitor(id: int, state: Dictionary) -> void:
	var visitor: Dictionary = _visitors[id]
	var fighter: Dictionary = visitor.fighter
	var warrior: String = GameData.warriors()[state.warrior].id
	# Nobody can be far above the level in their save.
	var level := mini(state.level, visitor.level + 5)
	if visitor.warrior != "%s %d" % [warrior, level]:
		visitor.warrior = "%s %d" % [warrior, level]
		var stats := CombatMath.warrior_stats(warrior, level)
		fighter.health.setup(stats.max_hp, stats.defense, stats.attack, GameData.warrior(warrior).category, "player")
		if fighter not in hunt.fighters:
			visitor.budget = stats.attack * BUDGET
	fighter.node.global_position = state.at
	fighter.health.set_ratio(state.hp)
	fighter.away = state.away
	visitor.heard_at = Time.get_ticks_msec()
	visitor.biome = streamer.sampler.biome_at(state.at.x, state.at.z)
	if fighter not in hunt.fighters:
		hunt.fighters.append(fighter)


## A visitor says they hit an animal. The numbers are theirs, so they are only believed as far as that
## warrior could really do it.
func on_blow(id: int, animal: int, blow: Dictionary) -> void:
	var visitor: Dictionary = _visitors[id]
	var fighter: Dictionary = visitor.fighter
	if fighter not in hunt.fighters or fighter.health.is_dead():
		return
	for actor in hunt.actors:
		if actor.get("shared_id", 0) != animal:
			continue
		var health: Node = actor.health
		if health.position().distance_to(fighter.node.global_position) > HIT_REACH_M + actor.body_m:
			return
		var most: float = fighter.health.attack * 6.0
		match blow.kind:
			Wire.DAMAGE:
				var amount := minf(blow.a, minf(most, visitor.budget))
				visitor.budget -= amount
				if amount > 0.0:
					health.take_damage(amount, fighter.health, blow.text, blow.push.limit_length(4.0), clampf(blow.b, 0.0, 0.5))
			Wire.DOT:
				if blow.text in ["bleed", "poison"]:
					var ticks := clampi(int(blow.b), 1, 5)
					var each := minf(blow.a, minf(most, visitor.budget) / ticks)
					visitor.budget -= each * ticks
					if each > 0.0:
						health.add_dot(each, ticks, clampf(blow.c, 0.01, 5.0), fighter.health, blow.text)
			Wire.STATUS:
				if blow.text in ["stagger", "marked", "slow", "guard_broken"]:
					health.add_status(blow.text, clampf(blow.a, 0.0, 4.0), clampf(blow.b, 0.0, 1.0 if blow.text != "slow" else 0.5))
		return


# --- Where animals can go -------------------------------------------------------

## Animals stay where at least one of the players can get at them.
func can_stand_at(pos: Vector3) -> bool:
	var biome := streamer.sampler.biome_at(pos.x, pos.z)
	return (biome in open_regions or _visitors.values().any(func(visitor: Dictionary) -> bool: return visitor.biome == biome)) \
			and streamer.is_firm(pos) and not obstacles.is_blocked(pos) and not _far.is_blocked(pos)


func slide(pos: Vector3) -> Vector3:
	return _far.slide(obstacles.slide(pos))


## The land around a visitor may not be loaded on this phone. What stands in the way there is worked
## out in the background, one chunk after the other.
func _grow_obstacles() -> void:
	if _task != -1:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_far.set_chunk(_growing, _cells)
		_grown[_growing] = true
	var wanted := {}
	for visitor: Dictionary in _visitors.values():
		if visitor.fighter in hunt.fighters:
			var at: Vector3 = visitor.fighter.node.global_position
			for x: int in [0, -1, 1]:
				for z: int in [0, -1, 1]:
					var chunk := Vector2i(floori(at.x / _chunk_m) + x, floori(at.z / _chunk_m) + z)
					if not streamer.is_detailed(chunk):
						wanted[chunk] = true
	for chunk: Vector2i in _grown.keys():
		if not wanted.has(chunk):
			_far.set_chunk(chunk, [])
			_grown.erase(chunk)
	for chunk: Vector2i in wanted:
		if not _grown.has(chunk):
			_growing = chunk
			var sampler := streamer.sampler
			_task = WorkerThreadPool.add_task(func() -> void: _cells = PlantScatter.scatter(sampler, chunk, _chunk_m, true), false, "Obstacles")
			return


# --- The hunt -------------------------------------------------------------------

## Moves everything on by `delta`. `me` is this phone's own player, as the spawner wants it.
func tick(delta: float, me: Dictionary) -> void:
	_grow_obstacles()
	_second += delta
	if _second >= 1.0:
		_second = 0.0
		for id: int in _visitors:
			var visitor: Dictionary = _visitors[id]
			visitor.budget = minf(visitor.budget + visitor.fighter.health.attack * 25.0, visitor.fighter.health.attack * BUDGET)
			_tell_about_pack(id)
	var hunters := [me]
	for id: int in _visitors:
		var visitor: Dictionary = _visitors[id]
		if visitor.fighter not in hunt.fighters:
			continue
		if Time.get_ticks_msec() - visitor.heard_at > SILENT_MS:
			visitor.fighter.away = true
		hunters.append({"id": id, "at": visitor.fighter.node.global_position, "biome": visitor.biome, "level": visitor.level,
				# The next region may be closed to this visitor.
				"can_spawn_at": func(spot: Vector3) -> bool: return streamer.sampler.biome_at(spot.x, spot.z) == visitor.biome and can_stand_at(spot)})
	spawner.tick_shared(delta, hunters)


## Everyone who hurt an animal is paid for it, and everyone who fought any of a pack for clearing it.
## Each rolls their own loot: helping a friend never costs anybody anything. Tells the visitors, and
## returns whether this phone's own player is one of them.
func share_defeat(actor: Dictionary, encounter: Dictionary, kind: String) -> bool:
	var helpers: Dictionary = encounter.get("helpers", {}) if kind == "pack_clear" else actor.helpers
	for id: int in _visitors:
		if not kind.is_empty() and helpers.has(_visitors[id].fighter.health):
			var out := Wire.message(Wire.REWARD)
			out.put_u16(actor.get("shared_id", 0))
			out.put_u8(maxi(0, GameData.warriors().find(GameData.warrior(encounter.get("leader_id", "")))))
			out.put_utf8_string(kind)
			tell.emit(id, out, true)
	return helpers.keys().any(func(who: Variant) -> bool: return not who is RemoteHealth)


## Gives an animal a number, the first time a visitor comes near it.
func _number(actor: Dictionary) -> int:
	if actor.has("shared_id"):
		return actor.shared_id
	var id := _next_id
	_next_id = _next_id % 65000 + 1
	actor.shared_id = id
	if actor.leader != null:
		actor.leader.move_played.connect(func(move: String, hits_in: float, rate: float) -> void: _tell_act(id, move, hits_in, rate))
	else:
		actor.node.acted.connect(func(move: String, seconds: float) -> void: _tell_act(id, move, seconds, 1.0))
	return id


func _tell_act(animal: int, move: String, hits_in: float, rate: float) -> void:
	for id: int in _visitors:
		if _visitors[id].known.has(animal):
			var out := Wire.message(Wire.ACT)
			out.put_u32(Time.get_ticks_msec())
			out.put_u16(animal)
			Wire.put_move(out, move, hits_in, rate)
			tell.emit(id, out, true)
			if move in ["die", "ko"]:
				_visitors[id].known.erase(animal)


func _on_visitor_hurt(blow: Dictionary, attacker: Node, id: int) -> void:
	var by := 0
	for actor in hunt.actors:
		if actor.health == attacker:
			by = actor.get("shared_id", 0)
	var out := Wire.message(Wire.BLOW)
	out.put_u32(Time.get_ticks_msec())
	out.put_u16(by)
	Wire.put_blow(out, blow)
	tell.emit(id, out, true)


func _tell_about_pack(id: int) -> void:
	var at: Vector3 = _visitors[id].fighter.node.global_position
	var ping := Spawner.bearing_to_nearest(spawner.encounters.values(), at)
	var out := Wire.message(Wire.PACK)
	var is_near: bool = ping.found and ping.distance_m < Spawner.PACK_FORGET_M
	out.put_u8(int(is_near))
	if is_near:
		out.put_u8(GameData.warriors().find(GameData.warrior(ping.leader_id)))
		out.put_float(spawner.encounters[ping.encounter_id].position.x)
		out.put_float(spawner.encounters[ping.encounter_id].position.z)
	tell.emit(id, out, false)


## Introduces animals that came near, takes leave of those that went, and says where the rest are.
func send_herds() -> void:
	for id: int in _visitors:
		var visitor: Dictionary = _visitors[id]
		if visitor.fighter not in hunt.fighters:
			continue
		var at: Vector3 = visitor.fighter.node.global_position
		var near := []
		for actor in hunt.actors:
			var distance: float = actor.node.global_position.distance_to(at)
			if distance < (LOSE_M if visitor.known.has(actor.get("shared_id", 0)) else VIEW_M):
				near.append([distance, _number(actor), actor])
		near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		near = near.slice(0, MOST_ANIMALS)
		var known := {}
		var out := Wire.message(Wire.HERD)
		out.put_u32(Time.get_ticks_msec())
		out.put_u8(near.size())
		for entry: Array in near:
			known[entry[1]] = true
			var state := _state_of(entry[2])
			if not visitor.known.has(entry[1]):
				_introduce(id, entry[1], entry[2], state)
			out.put_u16(entry[1])
			Wire.put_state(out, state)
		for animal: int in visitor.known:
			if not known.has(animal):
				var gone := Wire.message(Wire.GONE)
				gone.put_u16(animal)
				tell.emit(id, gone, false)
		visitor.known = known
		tell.emit(id, out, false)


## A visitor's phone starts afresh and has to be told about every animal again.
func forget_what_is_known(id: int) -> void:
	_visitors[id].known = {}


static func _state_of(actor: Dictionary) -> Dictionary:
	if actor.leader != null:
		return Wire.state_of(actor.leader)
	return {"at": actor.node.global_position, "yaw": actor.node.rotation.y, "stance": 0, "warrior": 0, "level": 1, "hp": actor.health.ratio()}


func _introduce(id: int, animal: int, actor: Dictionary, state: Dictionary) -> void:
	var out := Wire.message(Wire.FOUND)
	out.put_u16(animal)
	out.put_u16(actor.encounter_id % 65536)
	if actor.leader != null:
		out.put_u8(1)
		out.put_u8(GameData.warriors().find(GameData.warrior(actor.leader.warrior_id)))
		out.put_u8(clampi(actor.leader.level, 1, 255))
		out.put_float(1.0)
	else:
		out.put_u8(0)
		out.put_u8(GameData.world().wildlife.species.keys().find(actor.species))
		out.put_u8(1)
		out.put_float(actor.size)
	Wire.put_state(out, state)
	tell.emit(id, out, false)

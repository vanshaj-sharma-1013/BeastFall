extends Node3D
## The bodies and minds of the wild animals and pack leaders: how they notice players, run up, spread
## out, bite, give up and fall. It hunts everybody in "fighters": the player, and friends who are
## visiting this world (online/shared_hunt.gd).
## Which animals there are is decided by systems/wildlife_spawner.gd.

## An animal or leader was beaten. actor.helpers holds the health node of everyone who hurt it, and
## "summon" for the summons of the player on this phone.
signal defeated(actor: Dictionary)

const GameData := preload("res://systems/game_data.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const Spawner := preload("res://systems/wildlife_spawner.gd")
const Health := preload("res://systems/health.gd")
const CombatSystem := preload("res://world/combat_system.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const WildAnimal := preload("res://characters/wild_animal.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")
const CROWD := 40

## Who can be hunted: {"node": Node3D, "health": Node, "away": bool}. "away" is left alone, such as
## somebody who is in a menu.
var fighters: Array[Dictionary] = []
var actors: Array[Dictionary] = []
var combat: CombatSystem
var rng := RandomNumberGenerator.new()
var can_stand_at := Callable()
var ground_height := Callable()
var slide := Callable()
## Level of pack leaders whose encounter does not say otherwise.
var leader_level := 1

var _animal_scenes: Dictionary = {}
## Groups of defensive animals (like horses) that have been attacked and now fight back.
var _provoked: Dictionary = {}


func add_encounter(encounter: Dictionary) -> void:
	var spread: Dictionary = GameData.world().wildlife.packs.spread_m
	for member_id: String in encounter.members:
		var species: Dictionary = GameData.world().wildlife.species[encounter.species]
		var offset := Vector3.ZERO
		if encounter.type == "pack":
			offset = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * GameData.roll(spread, rng)
		elif encounter.members.size() > 1:
			offset = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU) * GameData.roll(GameData.world().wildlife.normal.group_spread_m, rng)
		# A member stuck in fog or water could never be beaten, which would block the payout.
		var spot: Vector3 = encounter.position + offset
		if not can_stand_at.call(spot):
			spot = encounter.position
		spot.y = ground_height.call(spot)
		var size: float = encounter.get("sizes", {}).get(member_id, 1.0)
		var body := _make_animal(encounter.species, size)
		add_child(body)
		body.global_position = spot
		body.rotation.y = randf() * TAU
		var health := Health.new()
		health.name = "Health"
		health.body = body
		body.add_child(health)
		health.setup(CombatMath.animal_hp(species, size), float(species.defense), CombatMath.animal_attack(species, size), species.category, "wild")
		var actor := {
			"node": body, "health": health, "encounter_id": encounter.id, "member_id": member_id, "home": body.global_position,
			"speed": float(species.speed), "cooldown": randf(), "leader": null, "chasing": false, "bite_in": 0.0,
			"place": Vector3.ZERO, "settled": false, "prey": {}, "helpers": {}, "species": encounter.species, "size": size,
			"aggressive": species.get("temperament", "aggressive") == "aggressive",
		}
		# Distances count from the nose.
		actor.body_m = float(species.length_m) * size * 0.5
		health.half_length = maxf(health.half_side, actor.body_m)
		actor.stand_m = float(GameData.world().wildlife.stand_off_m) + actor.body_m
		health.died.connect(func(_by: Node) -> void: _defeat(actor))
		health.knocked.connect(func(push: Vector3) -> void: combat.shove(body, push))
		var encounter_id: int = encounter.id
		health.damaged.connect(func(_amount: float, by: Node, type: String) -> void:
			_provoked[encounter_id] = true
			_note_helper(encounter, actor, by)
			if type not in ["bleed", "poison"]:
				body.flinch())
		health.status_added.connect(func(status: String, seconds: float) -> void:
			if status == "stagger":
				actor.bite_in = 0.0
				body.stagger(seconds))
		actors.append(actor)
	if encounter.type == "pack":
		var leader: Warrior = WARRIOR_SCENE.instantiate()
		leader.warrior_id = encounter.leader_id
		leader.level = int(encounter.get("level", leader_level))
		leader.team = "wild"
		leader.can_stand_at = can_stand_at
		leader.slide = slide
		leader.ground_height = ground_height
		leader.combat = combat
		add_child(leader)
		leader.global_position = encounter.position
		var actor := {
			"node": leader, "health": leader.health, "encounter_id": encounter.id, "member_id": Spawner.LEADER,
			"home": encounter.position, "speed": 5.0, "cooldown": 1.0, "leader": leader, "aggressive": true,
			"chasing": false, "bite_in": 0.0, "place": Vector3.ZERO, "prey": {}, "helpers": {}, "body_m": float(GameData.world().wildlife.warrior_body_m), "stand_m": float(GameData.world().wildlife.leader_stand_m),
		}
		leader.health.damaged.connect(func(_amount: float, by: Node, _type: String) -> void: _note_helper(encounter, actor, by))
		leader.health.died.connect(func(_by: Node) -> void: _defeat(actor))
		actors.append(actor)


func _make_animal(species: String, size := 1.0) -> WildAnimal:
	var body := WildAnimal.new()
	body.can_stand_at = can_stand_at
	body.ground_height = ground_height
	body.slide = slide
	var path: String = GameData.world().wildlife.species[species].model
	if not _animal_scenes.has(path) and ResourceLoader.exists(path):
		_animal_scenes[path] = load(path) # Kept, so the next group appears without a hitch.
	body.setup(species, size)
	return body


func remove_encounter(encounter: Dictionary) -> void:
	_provoked.erase(encounter.id)
	for actor in actors:
		if actor.encounter_id == encounter.id and is_instance_valid(actor.node):
			actor.node.queue_free()
	actors = actors.filter(func(a: Dictionary) -> bool: return a.encounter_id != encounter.id)


static func _note_helper(encounter: Dictionary, actor: Dictionary, by: Node) -> void:
	if by != null:
		# A summon may be gone by the time everybody is paid.
		var who: Variant = &"summon" if by.is_summon else by
		actor.helpers[who] = true
		encounter.get_or_add("helpers", {})[who] = true


static func _is_huntable(fighter: Dictionary) -> bool:
	return not fighter.health.is_dead() and not fighter.away


## The nearest player it can hunt. It only turns to another one who is clearly closer.
func _choose_prey(actor: Dictionary) -> Dictionary:
	var best := {}
	var nearest := INF
	for fighter in fighters:
		var distance: float = actor.node.global_position.distance_to(fighter.node.global_position)
		if not _is_huntable(fighter):
			distance += 100000.0
		elif is_same(actor.prey, fighter):
			distance *= 0.7
		if distance < nearest:
			nearest = distance
			best = fighter
	return best


func update(delta: float) -> void:
	var rules: Dictionary = GameData.world().wildlife
	var attackers := {} # fighter -> how many are at its throat
	if fighters.is_empty():
		return
	# A group notices a player together, and loses sight of it together.
	var sight := {}
	for actor in actors:
		actor.prey = _choose_prey(actor)
		sight[actor.encounter_id] = minf(sight.get(actor.encounter_id, INF), actor.node.global_position.distance_to(actor.prey.node.global_position))
	_surround_everyone()
	for actor in actors:
		var node: Node3D = actor.node
		var health: Node = actor.health
		actor.cooldown = maxf(0.0, actor.cooldown - delta)
		var prey: Dictionary = actor.prey
		var to_player: Vector3 = prey.node.global_position - node.global_position
		var distance := to_player.length()
		# Once it is after the player it does not give up at the first step out of range, and once it has
		# turned back it does not change its mind at every step.
		var notices: float = rules.give_up_range_m if actor.chasing else rules.aggro_range_m
		var roams: float = rules.leash_range_m if actor.chasing else rules.rejoin_range_m
		var chasing: bool = _is_huntable(prey) and sight[actor.encounter_id] < notices \
				and node.global_position.distance_to(actor.home) < roams \
				and (actor.aggressive or _provoked.has(actor.encounter_id))
		if chasing and not actor.chasing:
			actor.place = -to_player.normalized() * actor.stand_m
		actor.chasing = chasing
		var goal := Vector3.ZERO
		var close := false
		if health.has_status("stagger"):
			pass
		elif chasing:
			close = distance <= rules.attack_range_m + actor.body_m
			if actor.leader != null:
				if distance > actor.stand_m:
					goal = to_player
			else:
				# Once it stands in its place it does not shuffle about for every small change.
				goal = to_player + actor.place
				actor.settled = Vector2(goal.x, goal.z).length() < (0.6 if actor.settled else WildAnimal.ARRIVED_M)
				if actor.settled:
					goal = Vector3.ZERO
		elif node.global_position.distance_to(actor.home) > 2.0:
			goal = actor.home - node.global_position
		goal.y = 0.0
		if close:
			attackers[prey.node] = attackers.get(prey.node, 0) + 1
			if actor.cooldown <= 0.0 and attackers[prey.node] <= int(rules.max_simultaneous_attackers):
				actor.cooldown = rules.attack_interval_s
				if actor.leader != null:
					actor.leader.face(to_player)
					# Pack leaders mostly use their type attack and sometimes stomp.
					actor.leader.try_slot(2 if randf() < 0.2 else 1)
				else:
					actor.bite_in = maxf(0.01, node.attack())
		if actor.leader != null:
			actor.leader.speed_scale = 0.75
			actor.leader.move_direction = goal.normalized() if goal.length() > 0.1 else Vector3.ZERO
			continue
		if actor.bite_in > 0.0:
			actor.bite_in -= delta
			if actor.bite_in <= 0.0 and distance <= rules.bite_reach_m + actor.body_m:
				_animal_bite(health, prey.health)
		var pace: float = actor.speed if chasing else node.stroll_speed()
		node.move(goal, pace * (1.0 - health.status_value("slow")), delta)
		if chasing and goal == Vector3.ZERO or actor.bite_in > 0.0:
			node.face(to_player, delta)
	_keep_apart(delta)


func _surround_everyone() -> void:
	for fighter in fighters:
		_surround(fighter.node)


## Gives everyone who is after a player a place to stand: on its own side and next to the others.
## Whoever does not fit around the player waits in a second row.
func _surround(player: Node3D) -> void:
	var share := float(GameData.world().wildlife.motion.spacing) * 1.1
	var coming := actors.filter(func(actor: Dictionary) -> bool: return actor.chasing and actor.prey.node == player)
	for actor in coming:
		var from_player: Vector3 = actor.node.global_position - player.global_position
		actor.bearing = atan2(from_player.x, from_player.z)
		actor.gap = from_player.length() - actor.stand_m if actor.leader == null else 0.0
	coming.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.gap < b.gap)
	var behind := 0.0
	while not coming.is_empty():
		var row: Array[Dictionary] = []
		var taken := 0.0
		for actor: Dictionary in coming:
			actor.radius = actor.stand_m + behind
			actor.half_turn = actor.body_m * share / actor.radius
			if row.is_empty() or taken + actor.half_turn * 2.0 < TAU:
				taken += actor.half_turn * 2.0
				row.append(actor)
		coming = coming.filter(func(actor: Dictionary) -> bool: return actor not in row)
		_spread_row(row)
		behind += row.reduce(func(longest: float, actor: Dictionary) -> float: return maxf(longest, actor.body_m), 0.0) * 2.2


## Neighbours in a row push each other along until nobody is in anybody's way.
func _spread_row(row: Array[Dictionary]) -> void:
	row.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.bearing < b.bearing)
	var last := row.size() - 1
	for actor in row:
		actor.turn = actor.bearing
	for step in 6 if last > 0 else 0:
		for i in row.size():
			var a := row[i]
			var b := row[0 if i == last else i + 1]
			var missing: float = a.half_turn + b.half_turn - (b.turn - a.turn + (TAU if i == last else 0.0))
			if missing > 0.0:
				a.turn -= missing * 0.5
				b.turn += missing * 0.5
	for actor in row:
		# At most a sixth of the way round at a time, so nobody cuts through the player.
		var turn: float = actor.bearing + clampf(actor.turn - actor.bearing, -1.0, 1.0)
		actor.place = Vector3(sin(turn), 0.0, cos(turn)) * actor.radius


## Eases apart bodies that stand too close together: a group spreads out around the player, and nobody
## stands inside anybody else. Only animals give way.
func _keep_apart(delta: float) -> void:
	var room := float(GameData.world().wildlife.warrior_body_m)
	var bodies: Array = actors + fighters.map(func(fighter: Dictionary) -> Dictionary: return {"node": fighter.node, "leader": fighter.node, "body_m": room})
	if bodies.size() <= CROWD:
		_ease_apart(bodies, delta)
		return
	# Comparing everybody with everybody is too slow with several players, so only those in the same patch of land.
	var patches := {}
	for body: Dictionary in bodies:
		patches.get_or_add(Vector2i((Vector2(body.node.global_position.x, body.node.global_position.z) / 25.0).floor()), []).append(body)
	for patch: Array in patches.values():
		_ease_apart(patch, delta)


func _ease_apart(bodies: Array, delta: float) -> void:
	var spacing := float(GameData.world().wildlife.motion.spacing)
	for i in bodies.size():
		for j in range(i + 1, bodies.size()):
			var a: Dictionary = bodies[i]
			var b: Dictionary = bodies[j]
			var apart: Vector3 = a.node.global_position - b.node.global_position
			apart.y = 0.0
			var gap := apart.length()
			var missing: float = (a.body_m + b.body_m) * spacing - gap
			if missing <= 0.0:
				continue
			var step := (apart / gap if gap > 0.01 else Vector3.RIGHT.rotated(Vector3.UP, i)) * missing * minf(0.5, 4.0 * delta)
			for push: Array in [[a, step], [b, -step]]:
				if push[0].leader != null:
					continue
				# Those at the front are not shoved into the player by the ones behind.
				var inward: Vector3 = push[0].prey.node.global_position - push[0].node.global_position
				inward.y = 0.0
				if inward.length() < push[0].stand_m + WildAnimal.ARRIVED_M:
					push[1] -= inward.normalized() * maxf(0.0, push[1].dot(inward.normalized()))
				var next: Vector3 = push[0].node.global_position + push[1]
				if can_stand_at.call(next):
					next.y = ground_height.call(next)
					push[0].node.global_position = next


## Wild animals have no attack kit: a plain bite at their own attack value.
func _animal_bite(animal: Node, prey: Node) -> void:
	prey.take_damage(CombatMath.raw_damage(animal.attack, animal.category, prey.category), animal, "bite")


func _defeat(actor: Dictionary) -> void:
	if not actor in actors:
		return
	actors.erase(actor)
	if actor.leader != null:
		actor.leader.move_direction = Vector3.ZERO
		get_tree().create_timer(2.5).timeout.connect(actor.node.queue_free)
	else:
		actor.node.die()
	defeated.emit(actor)

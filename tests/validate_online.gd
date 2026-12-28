extends SceneTree
## Players in each other's worlds, without the internet. Run from the project root:
##   godot --headless --path . -s tests/validate_online.gd
## Add -- and the names of some parts (see _initialize) to run only those. Parts can run side by side.

const GameData := preload("res://systems/game_data.gd")
const Spawner := preload("res://systems/wildlife_spawner.gd")
const ChunkStreamer := preload("res://world/chunk_streamer.gd")
const CombatSystem := preload("res://world/combat_system.gd")
const Hunt := preload("res://world/hunt.gd")
const Obstacles := preload("res://world/obstacles.gd")
const Wire := preload("res://online/wire.gd")
const Clock := preload("res://online/clock.gd")
const Room := preload("res://online/room.gd")
const Host := preload("res://online/host.gd")
const Visit := preload("res://online/visit.gd")
const Invites := preload("res://online/invites.gd")
const Worlds := preload("res://online/worlds.gd")
const Warrior := preload("res://characters/base_warrior.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")
const StandInRooms := preload("res://tests/stand_in_rooms.gd")
const PORT := 17777

var _port := PORT
var _rooms := StandInRooms.new()
var _streamer := ChunkStreamer.new()
## In the middle of the jungle, where all of this happens.
var _here := Vector3.ZERO
var _checks := 0
var _failures := 0


func _initialize() -> void:
	await process_frame
	var parts := {"rules": _test_rules, "meeting": _test_meeting, "hunt": _test_shared_hunt, "lost": _test_lost_connections, "trip": _test_there_and_back}
	var wanted := OS.get_cmdline_user_args()
	_port += parts.keys().find(wanted[0]) if not wanted.is_empty() else 0
	root.add_child(_streamer)
	_here = _streamer.sampler.region_center("jungle")
	root.add_child(_rooms)
	check(_rooms.listen(_port) == OK, "the rooms open")
	for part: String in parts:
		if wanted.is_empty() or part in wanted:
			await parts[part].call()
	print("%d checks, %d failed" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


# --- Messages, without a connection ---------------------------------------------

func _test_rules() -> void:
	_test_messages()
	_test_clock()
	_test_questions()


func _test_messages() -> void:
	var state := {"at": Vector3(1.5, -2, 300), "yaw": -1.0, "stance": 2, "warrior": 3, "level": 9, "hp": 0.001, "away": true}
	var out := Wire.message(Wire.STATE)
	Wire.put_state(out, state)
	var from := Wire.open(out.data_array)
	check(from.get_u8() == Wire.STATE and from.get_available_bytes() == Wire.STATE_BYTES, "a position has the expected size")
	var back := Wire.get_state(from)
	check(back.at == state.at and absf(wrapf(back.yaw + 1.0, -PI, PI)) < 0.001 and back.stance == 2 and back.level == 9 and back.away, "a position arrives as it was sent")
	check(back.hp > 0.0, "nearly dead is not dead")
	check(Wire.get_state(Wire.open(PackedByteArray([1, 2, 3]))).is_empty(), "half a message is refused")
	state.at = Vector3(NAN, 0, 0)
	out = Wire.message(Wire.STATE)
	Wire.put_state(out, state)
	from = Wire.open(out.data_array)
	from.get_u8()
	check(Wire.get_state(from).is_empty(), "nonsense is refused")
	from = Wire.open(PackedByteArray([255, 255, 255, 255, 65]))
	check(Wire.get_text(from, 100) == "", "a text cannot claim to be longer than it is")
	var packet := Wire.pack([out, Wire.message(Wire.JOIN)])
	var messages := Wire.unpack(packet)
	check(messages.size() == 2 and messages[0].data_array == out.data_array and messages[1].get_u8() == Wire.JOIN, "messages that travel together come apart again")
	check(Wire.unpack(packet.slice(0, packet.size() - 1)).size() == 1 and Wire.unpack(PackedByteArray([0, 0, 0, 0])).is_empty(), "and a torn packet does no harm")


func _test_clock() -> void:
	var clock := Clock.new()
	var ahead := 1000000 # Their phone has been on for much longer.
	clock.heard(Time.get_ticks_msec() + ahead)
	var behind := Time.get_ticks_msec() + ahead - clock.shown(0.016)
	check(absf(behind - Clock.LEAST_BEHIND_MS) < 3.0, "on a good connection others are shown %d ms late" % roundi(behind))
	clock.heard(Time.get_ticks_msec() + ahead - 250)
	for i in 300:
		clock.shown(0.016)
	behind = Time.get_ticks_msec() + ahead - clock.shown(0.016)
	check(behind > 300.0 and behind < Clock.MOST_BEHIND_MS + 5.0, "on a bad one %d ms" % roundi(behind))


func _test_questions() -> void:
	var invites := Invites.new()
	root.add_child(invites)
	var heard := []
	invites.said.connect(func(text: String) -> void: heard.append(text))
	invites.go_wanted.connect(func(called: String) -> void: heard.append("go to " + called))
	invites.on_event({"event": "invited", "id": "i1", "kind": "invite", "code": "ANA", "name": "Ana", "level": 4.0})
	invites.on_event({"event": "invited", "id": "i1", "kind": "invite", "code": "ANA", "name": "Ana", "level": 4.0})
	check(invites.count() == 1 and invites.question().text == "Ana (level 4) invites you to their world.", "an invite that comes twice is asked about once")
	invites.on_event({"event": "accepted", "kind": "ask", "code": "BEN", "name": "Ben", "level": 2.0})
	check(invites.question().id == "i1", "one question after the other")
	invites.take_list([])
	check(invites.count() == 0, "the list of the API counts")
	invites._questions[0].until = 0
	invites._process(0.1)
	check(invites.question().kind == "go" and "Ben" in invites.question().text, "a question goes away after a while")
	invites.answer(invites.question(), true)
	invites.on_event({"event": "accepted", "kind": "invite", "code": "BEN", "name": "Ben", "level": 2.0})
	invites.on_event({"event": "declined", "kind": "ask", "code": "BEN", "name": "Ben", "level": 2.0})
	check(heard == ["go to Ben", "Ben is coming.", "Ben can't right now."] and invites.question().is_empty(), "news from friends: %s" % [heard])
	invites.free()


# --- Two or more phones ---------------------------------------------------------

func _pass(role: String, room: String, called: String) -> Callable:
	return func() -> Dictionary: return {"ok": true, "url": "ws://127.0.0.1:%d/%s/%s/%s" % [_port, role, room, called], "pass": "signed"}


func _body(warrior: String, at: Vector3) -> Warrior:
	var body: Warrior = WARRIOR_SCENE.instantiate()
	body.warrior_id = warrior
	body.ground_height = _streamer.ground_height
	root.add_child(body)
	body.global_position = at
	body.snap_to_ground()
	return body


## A player at home, with the animals of their world. "loot" lists what they were paid for.
func _open_world(called: String, warrior: String, at: Vector3) -> Dictionary:
	var world := {"name": called, "host": Host.new(), "hunt": Hunt.new(), "spawner": Spawner.new(), "loot": [], "runs": false}
	var host: Host = world.host
	var hunt: Hunt = world.hunt
	var spawner: Spawner = world.spawner
	host.player = _body(warrior, at)
	host.room.get_pass = _pass("owner", called, called)
	host.hunt.hunt = hunt
	host.hunt.spawner = spawner
	host.hunt.streamer = _streamer
	host.hunt.obstacles = Obstacles.new()
	host.hunt.open_regions = GameData.world().region_order
	hunt.combat = CombatSystem.new()
	hunt.combat.ground_height = _streamer.ground_height
	hunt.can_stand_at = host.hunt.can_stand_at
	hunt.ground_height = _streamer.ground_height
	hunt.slide = host.hunt.slide
	hunt.fighters.append({"node": host.player, "health": host.player.health, "away": false})
	hunt.defeated.connect(func(actor: Dictionary) -> void:
		var profile := {"coins": 0, "meat": 0, "xp": 0, "level": 1, "shards": {}, "stats": {}, "owned_warriors": {}}
		spawner.report_defeat(profile, actor.encounter_id, actor.member_id, func(encounter: Dictionary, kind: String) -> bool:
			if host.hunt.share_defeat(actor, encounter, kind) and not kind.is_empty():
				world.loot.append(kind)
			return false))
	spawner.encounter_spawned.connect(hunt.add_encounter)
	spawner.encounter_removed.connect(func(encounter: Dictionary, _reason: String) -> void: hunt.remove_encounter(encounter))
	hunt.add_child(hunt.combat)
	host.add_child(spawner)
	host.add_child(hunt)
	var step := func() -> void:
		if world.runs:
			host.hunt.tick(1.0 / 60.0, {"id": 0, "at": host.player.global_position, "biome": "jungle", "level": 1, "can_spawn_at": func(_at: Vector3) -> bool: return false})
			hunt.update(1.0 / 60.0)
	physics_frame.connect(step)
	host.tree_exiting.connect(func() -> void: physics_frame.disconnect(step))
	root.add_child(host)
	return world


## Somebody who comes to the world of `room`. "ended" is why the visit was over, "earned" the loot.
func _visit(room: String, called: String, warrior: String, at: Vector3) -> Dictionary:
	var guest := {"name": called, "visit": Visit.new(), "entered": Vector3.INF, "ended": "", "earned": [], "said": []}
	var visit: Visit = guest.visit
	visit.player = _body(warrior, at)
	visit.host_name = room
	visit.room.get_pass = _pass("visitor", room, called)
	visit.herd.combat = CombatSystem.new()
	visit.herd.ground_height = _streamer.ground_height
	visit.add_child(visit.herd.combat)
	visit.entered.connect(func(where: Vector3) -> void: guest.entered = where)
	visit.ended.connect(func(reason: String) -> void: guest.ended = reason)
	visit.said.connect(func(text: String) -> void: guest.said.append(text))
	visit.herd.earned.connect(func(kind: String, leader: String) -> void: guest.earned.append([kind, leader]))
	root.add_child(visit)
	return guest


func _is_in(guest: Dictionary) -> bool:
	return guest.entered.is_finite()


## How the host's phone shows a visitor.
func _seen(world: Dictionary, called: String) -> Warrior:
	for id: int in world.host.others.ids():
		if world.host.others.name_of(id) == called:
			return world.host.others.body_of(id)
	return null


## How a visitor's phone shows somebody.
func _seen_by(guest: Dictionary, called: String) -> Warrior:
	for id: int in guest.visit.others.ids():
		if guest.visit.others.name_of(id) == called:
			return guest.visit.others.body_of(id)
	return null


func _go_away(world: Dictionary) -> void:
	world.host.player.queue_free()
	world.host.queue_free()


func _leave(guest: Dictionary) -> void:
	guest.visit.player.queue_free()
	guest.visit.queue_free()


func _test_meeting() -> void:
	var early := _visit("Ana", "Early", "lynx", _here)
	await _until(func() -> bool: return not early.ended.is_empty())
	check(early.ended == "host_left", "nobody gets into the world of somebody who is not playing (%s)" % early.ended)
	_leave(early)

	var ana := _open_world("Ana", "lynx", _here)
	await _until(func() -> bool: return ana.host.room.is_open())
	var ben := _visit("Ana", "Ben", "raccoon", _here + Vector3(5, 0, 0))
	await _until(func() -> bool: return _is_in(ben) and _seen(ana, "Ben") != null and _seen_by(ben, "Ana") != null)
	check(_is_in(ben) and ben.entered.distance_to(ana.host.player.global_position) < 0.1, "Ben is let in and told where Ana is")
	check(_seen(ana, "Ben") != null and _seen(ana, "Ben").warrior_id == "raccoon", "Ana sees Ben's raccoon")
	check(_seen_by(ben, "Ana") != null and _seen_by(ben, "Ana").warrior_id == "lynx", "Ben sees Ana's lynx")
	if _seen(ana, "Ben") == null or _seen_by(ben, "Ana") == null:
		return
	check(_seen(ana, "Ben").get_children().any(func(child: Node) -> bool: return child is Label3D and child.text == "Ben"), "with his name")
	check(not _seen(ana, "Ben").health.is_in_group(&"health"), "nothing here can hit him")
	check(ana.host.visitors().size() == 1 and ana.host.visitors()[0].name == "Ben", "Ana's list of visitors has him")

	ben.visit.player.move_direction = Vector3.RIGHT
	await _wait(1.0)
	ben.visit.player.move_direction = Vector3.ZERO
	await _wait(0.8)
	check(ben.visit.player.global_position.x > _here.x + 7.0, "Ben ran off")
	check(_seen(ana, "Ben").global_position.distance_to(ben.visit.player.global_position) < 0.1, "and Ana sees him where he is")
	check(absf(wrapf(_seen(ana, "Ben").yaw() - ben.visit.player.yaw(), -PI, PI)) < 0.05, "facing the same way")

	var shown := {"ana": [], "ben": []}
	_seen(ana, "Ben").move_played.connect(func(move: String, _hits_in: float, _rate: float) -> void: shown.ana.append(move))
	_seen_by(ben, "Ana").move_played.connect(func(move: String, _hits_in: float, _rate: float) -> void: shown.ben.append(move))
	check(ben.visit.player.try_slot(1) and ana.host.player.try_slot(1), "both attack")
	await _until(func() -> bool: return not shown.ana.is_empty() and not shown.ben.is_empty())
	await _wait(0.4)
	check(shown.ana == ["slash_1"] and shown.ben == ["bite"], "and see each other do it, once: %s" % [shown])
	await _wait(0.6)
	ben.visit.player.setup("coyote", 3, 0.5)
	ben.visit.player.enter()
	await _until(func() -> bool: return _seen(ana, "Ben").warrior_id == "coyote")
	await _wait(0.4)
	check(_seen(ana, "Ben").warrior_id == "coyote" and absf(_seen(ana, "Ben").hp_ratio() - 0.5) < 0.01, "a swap shows the new warrior and its health")
	ben.visit.player.health.take_damage(1e6)
	await _until(func() -> bool: return _seen(ana, "Ben").is_ko())
	check(_seen(ana, "Ben").is_ko(), "a knock-out shows")
	ben.visit.player.setup("raccoon", 1, 1.0)
	await _until(func() -> bool: return not _seen(ana, "Ben").is_ko())
	check(not _seen(ana, "Ben").is_ko(), "and so does getting up")

	var cora := _visit("Ana", "Cora", "barn_owl", _here + Vector3(0, 0, 4))
	await _until(func() -> bool: return _seen(ana, "Cora") != null and _seen_by(ben, "Cora") != null and _seen_by(cora, "Ben") != null and _seen_by(cora, "Ana") != null)
	check(_seen_by(ben, "Cora") != null and _seen_by(ben, "Cora").warrior_id == "barn_owl", "a third player is seen by everybody")
	check(_seen_by(cora, "Ben") != null and _seen_by(cora, "Ana") != null and "Cora is here." in ben.said, "and sees everybody")
	cora.visit.player.global_position = _here + Vector3(1000, 0, 0)
	await _until(func() -> bool: return _seen(ana, "Cora") == null and _seen_by(ben, "Cora") == null)
	check(_seen(ana, "Cora") == null and _seen_by(ben, "Cora") == null, "whoever is far away is not drawn")
	check(ben.visit.others.hunters().any(func(who: Dictionary) -> bool: return who.name == "Cora" and who.at.x > _here.x + 900.0), "but the map knows where they are")
	cora.visit.player.global_position = _here + Vector3(0, 0, 4)
	await _until(func() -> bool: return _seen(ana, "Cora") != null)
	check(_seen(ana, "Cora") != null, "until they come back")

	var dan := _visit("Ana", "Dan", "lynx", _here)
	await _until(func() -> bool: return _is_in(dan))
	var eva := _visit("Ana", "Eva", "lynx", _here)
	await _until(func() -> bool: return not eva.ended.is_empty())
	check(_is_in(dan) and eva.ended == "room_full", "four players are the most (%s)" % eva.ended)
	_leave(cora)
	_leave(dan)
	_leave(eva)
	await _until(func() -> bool: return ana.host.visitors().size() == 1 and ben.visit.others.ids().size() == 1, 1.5)
	check(ana.host.visitors().size() == 1 and ben.visit.others.ids().size() == 1, "leaving is seen at once")

	var old := Room.new()
	var heard := []
	old.get_pass = _pass("visitor", "Ana", "Old")
	old.event.connect(func(what: Dictionary) -> void:
		if what.event == "hello":
			var hello := Wire.message(Wire.JOIN)
			hello.put_u16(Wire.VERSION - 1)
			old.send(hello, Wire.HOST, true))
	old.closed.connect(func(reason: String) -> void: heard.append(reason))
	await _until(func() -> bool:
		old.update()
		return not heard.is_empty())
	check(heard == ["update_needed"], "an old version of the game is told to update: %s" % [heard])

	_go_away(ana)
	await _until(func() -> bool: return not ben.ended.is_empty(), 1.5)
	check(ben.ended == "host_left", "when the host goes, the visit is over at once (%s)" % ben.ended)
	_leave(ben)
	await process_frame


## Two players and one group of animals: both see the same ones, both hurt them, both are bitten, and
## both are paid.
func _test_shared_hunt() -> void:
	var ana := _open_world("Ana", "lynx", _here)
	await _until(func() -> bool: return ana.host.room.is_open())
	var ben := _visit("Ana", "Ben", "raccoon", _here + Vector3(3, 0, 0))
	var hunt: Hunt = ana.hunt
	var spawner: Spawner = ana.spawner
	var herd: Visit.Herd = ben.visit.herd
	await _until(func() -> bool: return _is_in(ben) and hunt.fighters.size() == 2)
	check(hunt.fighters.size() == 2, "Ben counts in Ana's hunt")
	spawner._register({"type": "normal", "species": "wild_wolf", "position": _here + Vector3(1, 0, 7), "members": {"m0": false, "m1": false}, "sizes": {"m0": 3.0, "m1": 3.2}})
	await _until(func() -> bool: return herd.actors.size() == 2)
	check(herd.actors.size() == 2 and hunt.actors.size() == 2, "both see the same two wolves")
	if herd.actors.size() != 2:
		return
	var his: Dictionary = herd.actors[0]
	var hers: Dictionary = hunt.actors.filter(func(actor: Dictionary) -> bool: return actor.get("shared_id") == his.id)[0]
	await _until(func() -> bool: return his.node.visible)
	check(his.node.visible and hers.node.global_position.distance_to(his.node.global_position) < 0.1, "in the same place")

	his.health.take_damage(60.0, ben.visit.player.health, "claw")
	await _until(func() -> bool: return hers.health.ratio() < 1.0 and his.health.ratio() < 1.0)
	check(hers.health.ratio() < 1.0 and hers.health.ratio() > 0.0, "Ana's wolf feels what Ben did (%.2f)" % hers.health.ratio())
	check(absf(his.health.ratio() - hers.health.ratio()) < 0.02, "and he sees it (%.2f)" % his.health.ratio())
	his.health.take_damage(1e9, ben.visit.player.health, "cheat")
	await _wait(0.4)
	check(not hers.health.is_dead(), "nobody hits harder than their warrior can (%.2f)" % hers.health.ratio())
	ben.visit.player.global_position = _here + Vector3(60, 0, 0)
	await _wait(0.4)
	var before: float = hers.health.current_hp
	his.health.take_damage(50.0, ben.visit.player.health, "claw")
	await _wait(0.3)
	check(hers.health.current_hp == before, "or from too far away")
	ben.visit.player.global_position = _here + Vector3(3, 0, 0)

	ana.runs = true
	await _until(func() -> bool: return ana.host.player.hp_ratio() < 1.0 and ben.visit.player.hp_ratio() < 1.0, 10.0)
	check(ana.host.player.hp_ratio() < 1.0 or ben.visit.player.hp_ratio() < 1.0, "wolves bite the players they reach")
	ana.host.player.global_position = _here + Vector3(200, 0, 0)
	await _until(func() -> bool: return ben.visit.player.hp_ratio() < 0.9, 8.0)
	check(ben.visit.player.hp_ratio() < 0.9, "Ben's phone hears about bites (%.2f)" % ben.visit.player.hp_ratio())
	ana.runs = false
	ana.host.player.global_position = _here
	spawner.clear_all("test")
	await _until(func() -> bool: return herd.actors.is_empty())
	check(herd.actors.is_empty(), "animals that leave are gone for everybody")

	ana.host.player.set_hp_ratio(1.0)
	ben.visit.player.set_hp_ratio(1.0)
	check(ana.loot.is_empty() and ben.earned.is_empty(), "nobody is paid for animals that got away")
	await _wait(0.3)
	spawner._register({"type": "normal", "species": "wild_fox", "position": _here + Vector3(1, 0, 5), "members": {"m0": false}, "sizes": {"m0": 1.0}})
	await _until(func() -> bool: return herd.actors.size() == 1 and herd.actors[0].node.visible)
	hunt.actors[0].health.take_damage(5.0, ana.host.player.health, "bite")
	for blow in 15:
		if not herd.actors.is_empty():
			herd.actors[0].health.take_damage(40.0, ben.visit.player.health, "claw")
		await _wait(0.1)
	await _until(func() -> bool: return not ben.earned.is_empty())
	check(ana.loot == ["normal_kill"] and ben.earned.size() == 1 and ben.earned[0][0] == "normal_kill", "both helped, so both get loot, once: %s %s" % [ana.loot, ben.earned])
	check(herd.actors.is_empty() and spawner.encounters.is_empty(), "and the fox is gone")

	ana.loot.clear()
	ben.earned.clear()
	spawner.spawn_pack("coyote", _here + Vector3(0, 0, 20), 3)
	var size := hunt.actors.size()
	await _until(func() -> bool: return herd.actors.size() == size and herd.actors.all(func(actor: Dictionary) -> bool: return actor.node.visible))
	var leaders := herd.actors.filter(func(actor: Dictionary) -> bool: return actor.leader != null)
	check(leaders.size() == 1 and leaders[0].leader.warrior_id == "coyote" and leaders[0].leader.level == 3, "a pack comes with its leader")
	check(ben.visit.herd.on_message(Wire.REWARD, _reward(leaders[0].id, "pack_clear")) and ben.earned.is_empty(), "no loot for somebody who did not fight, whatever the other phone says")
	ben.visit.player.global_position = _here + Vector3(0, 0, 16)
	await _wait(0.4)
	leaders[0].health.take_damage(10.0, ben.visit.player.health, "claw")
	await _until(func() -> bool: return leaders[0].health.ratio() < 1.0)
	for actor: Dictionary in hunt.actors.duplicate():
		actor.health.take_damage(1e6, ana.host.player.health, "test")
	await _until(func() -> bool: return ["pack_clear", "coyote"] in ben.earned)
	check(ben.earned == [["pack_clear", "coyote"]], "clearing it pays shards to who fought: %s" % [ben.earned])
	check(ana.loot.count("pack_clear") == 1, "and to Ana: %s" % [ana.loot])
	await _until(func() -> bool: return ben.visit.herd.packs.is_empty(), 3.0)

	_leave(ben)
	await _until(func() -> bool: return hunt.fighters.size() == 1)
	check(hunt.fighters.size() == 1 and not ana.host.hunt.has_visitors(), "nobody is hunted after leaving")
	_go_away(ana)
	await process_frame


func _reward(animal: int, kind: String) -> StreamPeerBuffer:
	var out := StreamPeerBuffer.new()
	out.put_u16(animal)
	out.put_u8(0)
	out.put_utf8_string(kind)
	return Wire.open(out.data_array)


func _test_lost_connections() -> void:
	var ana := _open_world("Ana", "lynx", _here)
	await _until(func() -> bool: return ana.host.room.is_open())
	var ben := _visit("Ana", "Ben", "raccoon", _here + Vector3(3, 0, 0))
	await _until(func() -> bool: return _is_in(ben) and _seen(ana, "Ben") != null)
	ana.spawner._register({"type": "normal", "species": "wild_wolf", "position": _here + Vector3(1, 0, 40), "members": {"m0": false}, "sizes": {"m0": 1.0}})
	await _until(func() -> bool: return ben.visit.herd.actors.size() == 1)
	var where: Vector3 = ben.entered

	_rooms.cut_off("Ana")
	await _until(func() -> bool: return ben.said.size() > 0)
	check(ben.said == ["Ana lost the connection. Waiting a moment..."], "Ben is told: %s" % [ben.said])
	await _until(func() -> bool: return ana.host.room.is_open() and ben.visit.herd.actors.size() == 1 and _seen_by(ben, "Ana") != null)
	await _wait(0.5)
	check(ana.host.room.is_open() and ana.host.visitors().size() == 1, "Ana's phone comes back, and Ben is still there")
	check(ben.visit.herd.actors.size() == 1 and _seen_by(ben, "Ana") != null and ben.ended.is_empty(), "everything goes on")
	check(ben.entered == where and ana.hunt.fighters.size() == 2, "nobody has to walk back or is counted twice")

	_rooms.cut_off("Ben")
	await _until(func() -> bool: return ana.host.visitors().is_empty())
	check(ana.hunt.fighters.size() == 1, "animals leave somebody alone who lost the connection")
	await _until(func() -> bool: return ana.host.visitors().size() == 1 and ben.visit.herd.actors.size() == 1)
	check(ana.host.visitors().size() == 1 and ben.visit.herd.actors.size() == 1, "and he comes back too")

	ben.visit.set_asleep(true)
	await _until(func() -> bool: return ana.host.visitors().is_empty(), 1.5)
	check(ana.host.visitors().is_empty(), "a phone that goes into a pocket leaves at once")
	ben.visit.set_asleep(false)
	await _until(func() -> bool: return ana.host.visitors().size() == 1)
	check(ana.host.visitors().size() == 1, "and is back when it comes out")

	_rooms.is_dead = true # Wi-Fi gone. Nobody is told.
	await _wait(7.0)
	_rooms.is_dead = false
	await _until(func() -> bool: return ana.host.visitors().size() == 1 and _seen(ana, "Ben") != null and ben.visit.herd.actors.size() == 1, 8.0)
	check(ben.ended.is_empty() and ana.host.visitors().size() == 1 and ben.visit.herd.actors.size() == 1, "a dead connection is noticed and made again (%s)" % ben.ended)

	ana.host.room.stop()
	await _until(func() -> bool: return not ben.ended.is_empty(), 5.0)
	check(ben.ended == "host_left", "a host who does not come back ends the visit (%s)" % ben.ended)
	_leave(ben)
	_go_away(ana)
	await process_frame


## The whole way: from home into a friend's world and back.
func _test_there_and_back() -> void:
	var ana := _open_world("Ana", "lynx", _here)
	var spot := _here + Vector3(300, 0, 100)
	var body := _body("raccoon", spot)
	var worlds := Worlds.new()
	var seen := {"moved": [], "said": []}
	worlds.player = body
	worlds.combat = CombatSystem.new()
	worlds.add_child(worlds.combat)
	worlds.host.room.get_pass = _pass("owner", "Ben", "Ben")
	worlds.visit_pass = _pass("visitor", "Ana", "Ben")
	worlds.host.hunt.hunt = Hunt.new()
	worlds.host.hunt.add_child(worlds.host.hunt.hunt)
	worlds.host.hunt.spawner = Spawner.new()
	worlds.host.hunt.add_child(worlds.host.hunt.spawner)
	worlds.host.hunt.streamer = _streamer
	worlds.host.hunt.obstacles = Obstacles.new()
	worlds.moved.connect(func(at: Vector3) -> void:
		seen.moved.append(at)
		body.global_position = at + Vector3(2, 0, 0))
	worlds.said.connect(func(text: String) -> void: seen.said.append(text))
	root.add_child(worlds)
	await _until(func() -> bool: return worlds.host.room.is_open() and ana.host.room.is_open())
	var cora := _visit("Ben", "Cora", "lynx", spot)
	await _until(func() -> bool: return _is_in(cora) and worlds.hunters().size() == 1)
	check(worlds.is_hosting() and not worlds.is_visiting() and worlds.visitors().size() == 1 and worlds.hunters().size() == 1, "Cora visits Ben")

	var home := body.global_position
	worlds.go("Ana")
	await _until(func() -> bool: return worlds.is_visiting() and not cora.ended.is_empty())
	check(cora.ended == "host_left" and not worlds.is_hosting(), "Ben goes to Ana, so Cora has to go home (%s)" % cora.ended)
	check(worlds.is_visiting() and seen.moved.size() == 1 and seen.moved[0].distance_to(ana.host.player.global_position) < 1.0, "Ben is next to Ana")
	check(_rooms.person("Ben").busy, "his friends can see that he is out")
	_leave(cora)
	cora = _visit("Ben", "Cora", "lynx", spot)
	await _until(func() -> bool: return not cora.ended.is_empty())
	check(cora.ended == "host_left", "and nobody gets into his empty world")
	_leave(cora)

	worlds.go_home()
	check(not worlds.is_visiting() and seen.moved.size() == 2 and seen.moved[1].distance_to(home) < 0.5, "going home brings him back to where he was")
	await _until(func() -> bool: return ana.host.visitors().is_empty() and not _rooms._people.any(func(who: Dictionary) -> bool: return who.busy))
	check(ana.host.visitors().is_empty(), "and Ana sees him leave")

	worlds.go("Ana")
	await _until(func() -> bool: return worlds.is_visiting() and ana.host.visitors().size() == 1)
	ana.host.room.order({"do": "drop", "reason": "host_left"})
	await _until(func() -> bool: return not worlds.is_visiting())
	check(not worlds.is_visiting() and seen.moved.size() == 4 and seen.moved[3].distance_to(seen.moved[1] + Vector3(2, 0, 0)) < 0.5, "when Ana closes her world he is home again")
	check(seen.said[-1] == "Ana closed their world. You are back in your own.", "and told why: %s" % seen.said[-1])
	_go_away(ana)
	await _wait(0.2)
	worlds.go("Ana")
	await _until(func() -> bool: return worlds.visit == null)
	check(seen.said[-1] == "Ana is not at home right now." and seen.moved.size() == 4, "a friend who is away is not visited: %s" % seen.said[-1])
	worlds.queue_free()
	body.queue_free()
	await process_frame


# --- Tools ----------------------------------------------------------------------

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _until(condition: Callable, most := 4.0) -> void:
	var end := Time.get_ticks_msec() + most * 1000.0
	while not condition.call() and Time.get_ticks_msec() < end:
		await process_frame


func check(passed: bool, what: String) -> void:
	_checks += 1
	if not passed:
		_failures += 1
		print("FAIL ", what)

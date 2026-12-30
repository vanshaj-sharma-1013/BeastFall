extends Node3D
## Whose world this player is in. Everybody has a world of their own, which friends may visit, and may
## visit theirs after an invite or a yes. world/exploration.gd runs the player and the animals, and asks
## this node about everything that has to do with other people.

signal said(text: String)
## The player has to go there: next to a friend, or back to where they were.
signal moved(at: Vector3)
## Loot from a friend's world: see Herd.earned.
signal earned(kind: String, leader_id: String)
signal pack_seen(leader_id: String)
## The login on this phone has ended.
signal signed_out(why: String)
## The player goes to a friend, so menus have to close.
signal set_out
## Somebody came, left, invited or answered.
signal changed

const Session := preload("res://online/session.gd")
const Host := preload("res://online/host.gd")
const Visit := preload("res://online/visit.gd")
const Invites := preload("res://online/invites.gd")
const Duel := preload("res://online/duel.gd")
const Wire := preload("res://online/wire.gd")
## Why a visit ended.
const GOODBYES := {
	"": "You are back in your own world.",
	"host_left": "%s closed their world. You are back in your own.",
	"not_home": "%s is not at home right now.",
	"host_silent": "%s does not answer. You are in your own world.",
	"sent_home": "%s sent you home.",
	"room_full": "%s's world is full. Four hunters is the most.",
	"update_needed": "You and %s need the same version of the game. Update it and try again.",
	"visit_over": "%s has not let you in. Ask again.",
	"replaced": "You went on in another window.",
	"rooms_not_set_up": "Playing together is not ready yet.",
}

var player: Visit.Warrior
var combat: Visit.Herd.CombatSystem
## func() -> bool: the player is in a menu.
var is_away := Callable()
var host := Host.new()
var invites := Invites.new()
var duel := Duel.new()
## The level of this phone's player, for the others.
var level := 1:
	set(value):
		level = value
		host.level = value
## Null while the player is at home and not on the way to anybody.
var visit: Visit
## Where a visit gets its pass from, see Room.get_pass. Only tests set it.
var visit_pass := Callable()

## Where the player was at home. INF while they are there.
var _home := Vector3.INF


func _ready() -> void:
	host.player = player
	host.is_away = is_away
	host.others.combat = combat
	host.told.connect(duel.on_message)
	host.said.connect(said.emit)
	host.changed.connect(changed.emit)
	host.alerted.connect(invites.on_event)
	host.closed.connect(_on_host_closed)
	add_child(host)
	invites.said.connect(said.emit)
	invites.changed.connect(changed.emit)
	invites.go_wanted.connect(go)
	invites.letting_in.connect(go_home)
	add_child(invites)
	duel.player = player
	duel.others = others
	duel.own_number = func() -> int: return visit.number if is_visiting() else Wire.HOST
	duel.said.connect(said.emit)
	duel.tell.connect(func(who: int, message: StreamPeerBuffer) -> void:
		if is_visiting():
			visit.tell(who, message)
		else:
			host.tell(who, message))
	add_child(duel)
	if Invites.destination.is_empty():
		invites.look()
	else:
		go(Invites.destination)
		Invites.destination = ""


## In a friend's world.
func is_visiting() -> bool:
	return _home.is_finite()


## At home, with visitors.
func is_hosting() -> bool:
	return not is_visiting() and host.hunt.has_visitors()


## Who is visiting this player: [{"code", "name", "level"}].
func visitors() -> Array:
	return host.visitors()


func others() -> Host.Others:
	return visit.others if is_visiting() else host.others


## The other players here, for the map and the compass.
func hunters() -> Array:
	return others().hunters()


## Everything about one of them, see Others.hunters(). {} when they are gone.
func hunter(id: int) -> Dictionary:
	for person: Dictionary in hunters():
		if person.id == id:
			return person
	return {}


## Sends a visitor home. They only come back after a new invite.
func send_home(id: int) -> void:
	var called := host.others.name_of(id)
	var result := await Session.request(get_tree(), HTTPClient.METHOD_DELETE, "/visitors/%s" % host.code_of(id))
	if not result.ok:
		said.emit("%s could not be sent home. Try again." % called)


## Goes to a friend who said yes.
func go(called: String) -> void:
	set_out.emit()
	duel.quit()
	if visit != null:
		_drop_visit()
	visit = Visit.new()
	visit.host_name = called
	visit.room.get_pass = visit_pass
	visit.player = player
	visit.is_away = is_away
	visit.herd.combat = combat
	visit.others.combat = combat
	visit.told.connect(duel.on_message)
	visit.herd.ground_height = player.ground_height
	visit.said.connect(said.emit)
	visit.entered.connect(_on_entered)
	visit.ended.connect(_on_ended)
	visit.herd.earned.connect(earned.emit)
	visit.herd.pack_seen.connect(pack_seen.emit)
	host.set_out(true)
	add_child(visit)
	said.emit("On the way to %s..." % called)
	changed.emit()


func _drop_visit() -> void:
	visit.ended.disconnect(_on_ended)
	visit.room.stop()
	visit.queue_free()
	visit = null


func go_home() -> void:
	if visit != null:
		duel.quit()
		_on_ended("")


func _on_entered(at: Vector3) -> void:
	if not is_visiting():
		_home = player.global_position
	said.emit("You are in %s's world." % visit.host_name)
	moved.emit(at)
	changed.emit()


func _on_ended(reason: String) -> void:
	if reason != "room_full": # The next time they have to say yes again.
		Session.request(get_tree(), HTTPClient.METHOD_DELETE, "/visit")
	if reason == "host_left" and not is_visiting():
		reason = "not_home"
	var text: String = GOODBYES.get(reason, "The visit to %s did not work. Try again.")
	said.emit(text % visit.host_name if "%s" in text else text)
	var home := _home
	_home = Vector3.INF
	_drop_visit()
	host.set_out(false)
	if home.is_finite():
		moved.emit(home)
	changed.emit()


func _on_host_closed(reason: String) -> void:
	if Host.Room.SIGNED_OUT.has(reason):
		signed_out.emit(Host.Room.SIGNED_OUT[reason])
	elif reason != "rooms_not_set_up": # Hunting alone needs no room.
		push_warning("The room was closed: %s" % reason)


# --- The phone ------------------------------------------------------------------

## A phone in somebody's pocket cannot play. Hanging up tells the others at once.
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_RESUMED]:
		duel.quit()
		host.room.set_asleep(what == NOTIFICATION_APPLICATION_PAUSED)
		if visit != null:
			visit.set_asleep(what == NOTIFICATION_APPLICATION_PAUSED)

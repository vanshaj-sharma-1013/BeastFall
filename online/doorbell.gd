extends Node
## The door of the player's own world while they are in the lobby, so that friends reach them there too.
## In the world online/host.gd looks after it.

## A friend stands at the door, so the world has to open.
signal rang(called: String)
## See Room.closed.
signal closed(reason: String)

const Session := preload("res://online/session.gd")
const Room := preload("res://online/room.gd")
const Invites := preload("res://online/invites.gd")

var room := Room.new()
var invites := Invites.new()


func _ready() -> void:
	add_child(invites)
	invites.look()
	room.is_host = true
	room.get_pass = Session.request.bind(get_tree(), HTTPClient.METHOD_POST, "/world/pass", "{}")
	room.event.connect(_on_event)
	room.closed.connect(closed.emit)


func _exit_tree() -> void:
	room.stop()


func _process(_delta: float) -> void:
	room.update()


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_RESUMED]:
		room.set_asleep(what == NOTIFICATION_APPLICATION_PAUSED)


func _on_event(what: Dictionary) -> void:
	match what.event:
		"arrived":
			rang.emit(str(what.name).left(24))
		"hello":
			for card: Dictionary in what.get("visitors", []):
				rang.emit(str(card.name).left(24))
		_:
			invites.on_event(what)

extends Control
## Friends: the code that others find this player by, invites that wait for an answer, and who can be
## invited or visited. Opens in the lobby and in the world.

signal closed

const Session := preload("res://online/session.gd")
const Invites := preload("res://online/invites.gd")
const Messages := preload("res://ui/messages.gd")
const REFRESH_S := 15.0
const STATES := {"home": "Playing now", "visiting": "Visiting somebody", "away": "Not playing"}

## Null while the player is not online.
var invites: Invites
## online/worlds.gd, or null in the lobby.
var worlds: Node

## What the API said last: {"code", "friends", "invites", "visit", ...}.
var _list: Dictionary = {}
var _wait := REFRESH_S
var _is_busy := false
## Code of the friend whose "Remove" was tapped once.
var _doubted := ""


func _ready() -> void:
	%CloseButton.pressed.connect(closed.emit)
	%CopyButton.pressed.connect(_copy)
	%InviteButton.pressed.connect(func() -> void: _write("invite", %CodeEdit.text))
	%AskButton.pressed.connect(func() -> void: _write("ask", %CodeEdit.text))
	%Codes.visible = invites != null
	if invites == null:
		%Message.text = "You are playing without a connection. Log in again to meet friends."
		return
	invites.said.connect(_say)
	invites.changed.connect(_look_soon)
	if worlds != null:
		worlds.said.connect(_say)
		worlds.changed.connect(_look_soon)
	%Message.text = "Looking for your friends..."
	_look()


func _process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0.0 and invites != null:
		_look()


func _look_soon() -> void:
	_wait = minf(_wait, 0.2)


func _look() -> void:
	if _is_busy:
		_look_soon()
		return
	_wait = REFRESH_S
	_is_busy = true
	var list := await Session.request(get_tree(), HTTPClient.METHOD_GET, "/friends")
	_is_busy = false
	if not list.ok:
		_say(Messages.describe(list))
		return
	if _list.is_empty():
		_say("" if list.rooms else Messages.TEXT.rooms_not_set_up)
	_list = list
	if list.invites.size() != invites.count():
		invites.take_list(list.invites)
		_wait = REFRESH_S # That was this list.
	_show()


func _say(text: String) -> void:
	%Message.text = text


# --- What is shown ------------------------------------------------------------

func _show() -> void:
	%Code.text = "%s-%s" % [str(_list.code).left(4), str(_list.code).substr(4)]
	var is_visiting: bool = worlds != null and worlds.is_visiting()
	%InviteButton.disabled = is_visiting
	Messages.clear(%List)
	for invite: Dictionary in _list.invites:
		var is_invite: bool = invite.kind == "invite"
		_card(invite, "Invites you to their world" if is_invite else "Asks to join your world", [
			Messages.button("Go" if is_invite else "Let them in", _answer.bind(invite, true)),
			Messages.button("Not now", _answer.bind(invite, false)),
			Messages.button("Never", _remove.bind(invite))], true)
	if _list.visit is Dictionary and not is_visiting:
		_card(_list.visit, "Lets you into their world", [
			Messages.button("Go", func() -> void: invites.go_wanted.emit(str(_list.visit.name))),
			Messages.button("Not now", _do.bind(HTTPClient.METHOD_DELETE, "/visit"))], true)
	for friend: Dictionary in _list.friends:
		_show_friend(friend, is_visiting)
	if _list.friends.is_empty() and _list.invites.is_empty():
		%List.add_child(Messages.label("Nobody here yet. Give a friend your code, or type theirs above. They have to say yes before anybody can visit."))
		%List.get_child(-1).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _show_friend(friend: Dictionary, is_visiting: bool) -> void:
	if is_visiting and _list.visit is Dictionary and _list.visit.code == friend.code:
		_card(friend, "You are in their world", [Messages.button("Go home", _go_home)], true)
	elif worlds != null and worlds.visitors().any(func(visitor: Dictionary) -> bool: return visitor.code == friend.code):
		_card(friend, "Here in your world", [Messages.button("Send home", _do.bind(HTTPClient.METHOD_DELETE, "/visitors/%s" % friend.code))], true)
	else:
		_card(friend, STATES.get(friend.state, STATES.away), [
			Messages.button("Invite", _write.bind("invite", friend.code), not is_visiting),
			Messages.button("Ask to join", _write.bind("ask", friend.code)),
			Messages.button("Sure?" if _doubted == friend.code else "Remove", _remove.bind(friend))])


func _card(who: Dictionary, about: String, buttons: Array, lit := false) -> void:
	var called := str(who.name).left(24)
	var lines := VBoxContainer.new()
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lines.add_theme_constant_override("separation", 0)
	var title := Messages.label(called)
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override("font_size", 21)
	lines.add_child(title)
	var text := Messages.label("Level %d  •  %s" % [int(who.level), about])
	text.add_theme_font_size_override("font_size", 14)
	lines.add_child(text)
	Messages.card(%List, [Messages.portrait(called, "", 44.0), lines] + buttons, lit)


# --- Buttons ------------------------------------------------------------------

func _copy() -> void:
	if not _list.is_empty():
		DisplayServer.clipboard_set(%Code.text)
		_say("Copied. Send it to your friend.")


## "invite": come to my world. "ask": may I come to yours?
func _write(kind: String, code: String) -> void:
	if code.strip_edges().is_empty():
		_say("Type in your friend's code first.")
		return
	var result := await _do(HTTPClient.METHOD_POST, "/invites", JSON.stringify({"code": code, "kind": kind}))
	if not result.ok:
		return
	%CodeEdit.text = ""
	if result.visit is Dictionary:
		invites.go_wanted.emit(str(result.visit.name))
	elif result.agreed:
		_say("%s is coming." % result.name)
	elif result.state == "away":
		_say("%s is not playing now. They can still answer in the next 10 minutes." % result.name)
	else:
		_say("%s gets your message now. Wait for their answer." % result.name)


func _answer(invite: Dictionary, yes: bool) -> void:
	invites.answer({"kind": invite.kind, "called": str(invite.name).left(24), "id": str(invite.id)}, yes)


## A friend is asked about twice. After that they can only come back when the player invites them.
func _remove(who: Dictionary) -> void:
	if _doubted != who.code and _list.friends.any(func(friend: Dictionary) -> bool: return friend.code == who.code):
		_doubted = who.code
		_show()
		return
	await _do(HTTPClient.METHOD_DELETE, "/friends/%s" % who.code)


func _go_home() -> void:
	closed.emit()
	worlds.go_home()


func _do(method: HTTPClient.Method, path: String, body := "") -> Dictionary:
	_doubted = ""
	var result := await Session.request(get_tree(), method, path, body)
	_say("" if result.ok else Messages.describe(result))
	_look_soon()
	return result

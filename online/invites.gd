extends Node
## Invites, and questions from friends who want to come. They reach the player in the lobby
## (online/doorbell.gd) and in the world (online/worlds.gd).

signal said(text: String)
## An invite came or was answered.
signal changed
## The player goes to this friend's world. The friend said yes, or invited them.
signal go_wanted(called: String)
## The player lets somebody into their own world, so they have to be at home.
signal letting_in

const Session := preload("res://online/session.gd")
const Messages := preload("res://ui/messages.gd")
## A question stays on the screen this long. After that, an invite can still be answered under "Friends".
const ASK_MS := 30000
## The API forgets an invite after this.
const LASTS_MS := 600000

## Set in the lobby: the friend to go to as soon as the player's own world is open.
static var destination := ""

## What the player is being asked: {"kind": "invite", "ask" or "go", "called" (who it is about), "id",
## "text", "accept", "until"}.
var _questions: Array[Dictionary] = []
var _waiting: Dictionary = {} # id of an invite -> when it is gone


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	_questions = _questions.filter(func(old: Dictionary) -> bool: return now < old.until)
	for id: String in _waiting.keys():
		if now > _waiting[id]:
			_waiting.erase(id)
			changed.emit()


## How many invites wait for an answer.
func count() -> int:
	return _waiting.size()


## The question to show now, or {}.
func question() -> Dictionary:
	return _questions[0] if not _questions.is_empty() else {}


## The invites that the API knows about. Those that came while the player was away are asked now.
func take_list(list: Array, ask := false) -> void:
	var before := _waiting
	_waiting = {}
	for invite: Dictionary in list:
		_waiting[str(invite.id)] = before.get(str(invite.id), Time.get_ticks_msec() + LASTS_MS)
		if ask:
			_ask_about(invite)
	changed.emit()


func look() -> void:
	var list := await Session.request(get_tree(), HTTPClient.METHOD_GET, "/friends")
	if list.ok:
		take_list(list.invites, true)


## News from the player's own room.
func on_event(what: Dictionary) -> void:
	var called := str(what.get("name", "")).left(24)
	match what.event:
		"invited":
			_ask_about(what)
		"accepted":
			if what.get("kind") == "invite":
				said.emit("%s is coming." % called)
			else:
				_ask("go", called, "%s lets you in. Go to their world now?" % called, "Go")
		"declined":
			said.emit("%s can't right now." % called)
		_:
			return
	changed.emit()


## Answers a question, or an invite from the list: {"kind", "called", "id"}.
func answer(asked: Dictionary, yes: bool) -> void:
	_questions = _questions.filter(func(old: Dictionary) -> bool: return old.id != asked.id or old.called != asked.called)
	if asked.kind == "go":
		if yes:
			go_wanted.emit(asked.called)
		return
	_waiting.erase(asked.id)
	changed.emit()
	if yes and asked.kind == "ask":
		letting_in.emit()
	var result := await Session.request(get_tree(), HTTPClient.METHOD_POST, "/invites/%s/answer" % asked.id, JSON.stringify({"yes": yes}))
	if not result.ok:
		said.emit(Messages.describe(result))
	elif result.get("visit") is Dictionary:
		go_wanted.emit(str(result.visit.name))
	elif yes:
		said.emit("%s can come in now." % asked.called)


func _ask_about(invite: Dictionary) -> void:
	var called := str(invite.name).left(24)
	var is_invite: bool = invite.kind == "invite"
	var text := "%s (level %d) invites you to their world." if is_invite else "%s (level %d) asks to join your world."
	_waiting[str(invite.id)] = Time.get_ticks_msec() + LASTS_MS
	_ask("invite" if is_invite else "ask", called, text % [called, int(invite.level)], "Go" if is_invite else "Let them in", str(invite.id))


func _ask(kind: String, called: String, text: String, accept: String, id := "") -> void:
	_questions = _questions.filter(func(old: Dictionary) -> bool: return old.text != text)
	_questions.append({"kind": kind, "called": called, "id": id, "text": text, "accept": accept, "until": Time.get_ticks_msec() + ASK_MS})

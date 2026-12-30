extends Node
## Fights between two players in the same world. One asks and the other says yes, both get into place, and
## after a countdown their warriors can hurt each other. Every phone looks after its own player: it works
## out what the rival's attacks do to them, and says so when their squad is beaten. The loser's phone also
## picks what they drop, and sends it to the winner. The numbers are under "pvp" in data/economy_rules.json.

signal said(text: String)
## Something for the phone of the player with this number. It starts with one of Wire.ASK to Wire.STOP.
signal tell(who: int, message: StreamPeerBuffer)
## The player has to go there: next to the one who said yes.
signal called_over(at: Vector3)
## A question, the countdown or the fight began or ended.
signal changed
## It is over. `items` is what changed hands.
signal won(called: String, items: Array[Dictionary])
signal lost(called: String, items: Array[Dictionary])

const GameData := preload("res://systems/game_data.gd")
const PvpLoot := preload("res://systems/pvp_loot.gd")
const Wire := preload("res://online/wire.gd")
const Others := preload("res://online/others.gd")
const Warrior := preload("res://characters/base_warrior.gd")
enum { FREE, ASKING, ASKED, GATHERING, COUNTING, FIGHTING }
## Answers.
enum { NO, YES, BUSY }
const OWN_TEAM := "duel_me"
const SCORE_EVERY_MS := 1000
## When nothing is heard for this long, the connection is gone. Then nobody wins.
const SILENT_MS := 8000
## The loser's phone gets this long to say so when the time is up. Loot that is still on its way when both
## fall together is waited for just as long.
const LAST_WORD_MS := 5000
## Squads whose health differs by less than this are equally good when the time is up.
const EVEN := 0.02

var player: Warrior
## func() -> Others: the players around this one.
var others := Callable()
## func() -> int: the number of this phone's player.
var own_number := Callable()
## func() -> bool: the player cannot answer a question now, such as in a menu.
var is_busy := Callable()
## func() -> bool: the ground around the player has loaded.
var has_arrived := Callable()
## func() -> {"standing", "size", "share"}: how this player's squad is doing.
var own_squad := Callable()
## func(how: String) -> Array[Dictionary]: takes what the player drops out of their bags, see PvpLoot.drop().
var drop := Callable()

var state := FREE
var rival := -1
var rival_name := ""
var rival_squad := {}
## The middle of the ring in which they fight.
var middle := Vector3.INF

var _until := 0 # When the present state has lasted long enough.
var _heard_at := 0
var _score_at := 0
var _is_ready := false
var _their_place := Vector3.INF
var _is_judged := false
var _question := {}
## number -> when they may be asked again.
var _refused: Dictionary = {}
## Whom this player has just lost against, and until when their last word may still arrive.
var _last_rival := -1
var _last_word_until := 0


static func rules() -> Dictionary:
	return GameData.economy().pvp


## From the countdown to the end. Both stay in the ring, and animals leave them alone.
func is_on() -> bool:
	return state in [COUNTING, FIGHTING]


func seconds_left() -> int:
	return maxi(0, ceili((_until - Time.get_ticks_msec()) / 1000.0))


## Nobody leaves the ring before it is over. Somebody who is outside can only go back in.
func is_inside(at: Vector3) -> bool:
	var reach := maxf(float(rules().ring_radius_m), _flat(player.global_position, middle))
	return not is_on() or _flat(at, middle) <= reach


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Asking ---------------------------------------------------------------------

## Asks somebody for a duel.
func ask(who: int) -> void:
	var called: String = others.call().name_of(who)
	var wait: int = _refused.get(who, 0) - Time.get_ticks_msec()
	if state == ASKED and who == rival:
		answer(true) # They were quicker.
	elif state != FREE:
		said.emit("One duel at a time.")
	elif wait > 0:
		said.emit("%s said no. You can ask again in %d s." % [called, ceili(wait / 1000.0)])
	else:
		_begin(ASKING, who)
		_say(Wire.ASK)
		said.emit("You challenge %s. Waiting for an answer..." % called)


## The question to show now, or {}.
func question() -> Dictionary:
	return _question if state == ASKED else {}


func answer(yes: bool) -> void:
	if state != ASKED:
		return
	_say_byte(Wire.ANSWER, YES if yes else NO)
	if yes:
		_gather()
	else:
		_end()


func _begin(new_state: int, who: int) -> void:
	state = new_state
	rival = who
	rival_name = others.call().name_of(who)
	rival_squad = {"standing": 1, "size": 1, "share": 1.0}
	_until = Time.get_ticks_msec() + int(float(rules().request_timeout_s) * 1000.0)
	_is_ready = false
	_is_judged = false
	_their_place = Vector3.INF
	changed.emit()


func _end() -> void:
	if state == FIGHTING:
		player.change_team("player")
		others.call().rival = -1
	state = FREE
	rival = -1
	middle = Vector3.INF
	changed.emit()


## Calls everything off without a winner. `why` may have a %s for the rival's name.
func _call_off(why := "") -> void:
	var text := why % rival_name if "%s" in why else why
	_end()
	if not text.is_empty():
		said.emit(text)


## The player leaves the world or the game. In the middle of a fight that is giving up.
func quit() -> void:
	if state == FIGHTING:
		lose()
	elif state != FREE:
		_say(Wire.STOP)
		_end()


# --- What the other phone says --------------------------------------------------

func on_message(who: int, from: StreamPeerBuffer) -> void:
	var what := from.get_u8() if from.get_available_bytes() > 0 else -1
	if what == Wire.ASK:
		_on_asked(who)
		return
	if what == Wire.OVER and state == FREE and who == _last_rival and Time.get_ticks_msec() < _last_word_until:
		won.emit(others.call().name_of(who), Wire.get_items(from)) # Both fell at the same moment.
		_last_rival = -1
		return
	if state == FREE or who != rival:
		return
	_heard_at = Time.get_ticks_msec()
	match what:
		Wire.ANSWER:
			if state == ASKING and from.get_available_bytes() > 0:
				_on_answer(from.get_u8())
		Wire.READY:
			if state == GATHERING and from.get_available_bytes() >= 12:
				var at := Vector3(from.get_float(), from.get_float(), from.get_float())
				if at.is_finite():
					_their_place = at
					_count_down()
		Wire.SCORE:
			var squad := Wire.get_squad(from)
			if not squad.is_empty():
				rival_squad = squad
		Wire.TIME:
			if state == FIGHTING and from.get_available_bytes() > 0:
				if from.get_u8() == 1:
					lose()
				else:
					_call_off("The time is up, and you are equally good. Nobody wins.")
		Wire.OVER:
			if is_on():
				var called := rival_name
				var items := Wire.get_items(from)
				_end()
				won.emit(called, items)
		Wire.STOP:
			_call_off("%s does not want to fight any more." if state > ASKED else "")


func _on_asked(who: int) -> void:
	if state == ASKING and who == rival: # Both had the same idea.
		_gather(own_number.call() > rival)
	elif state != FREE or is_busy.call() or not others.call().has(who):
		var out := StreamPeerBuffer.new()
		out.put_u8(Wire.ANSWER)
		out.put_u8(BUSY)
		tell.emit(who, out)
	else:
		_begin(ASKED, who)
		_question = {"kind": "duel", "text": "%s (level %d) challenges you to a duel.\nWhoever loses drops some of their things." % [rival_name, others.call().level_of(who)], "accept": "Fight"}


func _on_answer(said_what: int) -> void:
	match said_what:
		YES:
			_gather(true)
		NO:
			_refused[rival] = Time.get_ticks_msec() + int(float(rules().decline_cooldown_s) * 1000.0)
			_call_off("%s does not want to fight right now.")
		_:
			_call_off("%s is busy. Try again in a moment.")


# --- Getting into place ---------------------------------------------------------

## They fight where the one who was asked stands. The other goes there, unless they are close already.
func _gather(goes := false) -> void:
	state = GATHERING
	_until = Time.get_ticks_msec() + int(float(rules().gather_timeout_s) * 1000.0)
	said.emit("Get ready to fight %s!" % rival_name)
	changed.emit()
	if goes and not _is_near():
		called_over.emit(others.call().latest(rival).state.at)


func _is_near() -> bool:
	var news: Dictionary = others.call().latest(rival)
	return news.is_empty() or player.global_position.distance_to(news.state.at) <= float(rules().near_m)


func _count_down() -> void:
	if not _is_ready or not _their_place.is_finite():
		return
	middle = (player.global_position + _their_place) * 0.5
	state = COUNTING
	_until = Time.get_ticks_msec() + int(float(rules().countdown_s) * 1000.0)
	_heard_at = Time.get_ticks_msec()
	changed.emit()


func _fight() -> void:
	state = FIGHTING
	_until = Time.get_ticks_msec() + int(float(rules().time_limit_s) * 1000.0)
	player.change_team(OWN_TEAM)
	others.call().rival = rival
	changed.emit()


# --- Every frame ----------------------------------------------------------------

func _process(_delta: float) -> void:
	if state == FREE:
		return
	var now := Time.get_ticks_msec()
	if not others.call().has(rival):
		_call_off("%s is gone. Nobody wins." if state > ASKED else "")
		return
	if is_on():
		if now >= _score_at:
			_score_at = now + SCORE_EVERY_MS
			var out := StreamPeerBuffer.new()
			out.put_u8(Wire.SCORE)
			Wire.put_squad(out, own_squad.call())
			tell.emit(rival, out)
		if now - _heard_at > SILENT_MS:
			_call_off("The connection to %s was lost. Nobody wins.")
			return
	match state:
		ASKING:
			if now > _until:
				_say(Wire.STOP)
				_call_off("%s does not answer.")
		ASKED:
			if now > _until + 2000: # The one who asked gives up first, and says so.
				_end()
		GATHERING:
			if now > _until:
				_say(Wire.STOP)
				_call_off("You and %s did not find each other.")
			elif not _is_ready and has_arrived.call() and _is_near():
				_is_ready = true
				var out := StreamPeerBuffer.new()
				out.put_u8(Wire.READY)
				for number: float in [player.global_position.x, player.global_position.y, player.global_position.z]:
					out.put_float(number)
				tell.emit(rival, out)
				_count_down()
		COUNTING:
			if now >= _until:
				_fight()
		FIGHTING:
			if now >= _until:
				_judge(now)


## The time is up. The phone of the player with the lower number compares the squads.
func _judge(now: int) -> void:
	if now > _until + LAST_WORD_MS:
		_call_off("The time is up. Nobody wins.")
	elif own_number.call() < rival and not _is_judged:
		_is_judged = true
		var ahead: float = own_squad.call().share - rival_squad.share
		if ahead < -EVEN:
			lose()
			return
		_say_byte(Wire.TIME, 1 if ahead > EVEN else 0)
		if ahead <= EVEN:
			_call_off("The time is up, and you are equally good. Nobody wins.")


# --- The end --------------------------------------------------------------------

## This player's squad is beaten, or they give up.
func lose() -> void:
	if state != FIGHTING:
		return
	var items: Array[Dictionary] = drop.call(PvpLoot.outcome(rival_squad.share))
	var out := StreamPeerBuffer.new()
	out.put_u8(Wire.OVER)
	Wire.put_items(out, items)
	tell.emit(rival, out)
	var called := rival_name
	_last_rival = rival
	_last_word_until = Time.get_ticks_msec() + LAST_WORD_MS
	_end()
	lost.emit(called, items)


func _say(what: int) -> void:
	var out := StreamPeerBuffer.new()
	out.put_u8(what)
	tell.emit(rival, out)


func _say_byte(what: int, value: int) -> void:
	var out := StreamPeerBuffer.new()
	out.put_u8(what)
	out.put_u8(value)
	tell.emit(rival, out)

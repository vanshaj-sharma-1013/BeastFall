extends Node
## Sends the save to the cloud while the game is open: every now and then, and soon after something worth
## keeping happened. Every time costs a bit of the free server, so never many in a row.

## Another device went on with this account, so this one must stop.
signal taken_over
signal session_ended

const GameData := preload("res://systems/game_data.gd")
const Session := preload("res://online/session.gd")

var _rules := GameData.table("online_rules")
var _wait := float(_rules.cloud_save_every_s)
var _rest := 0.0


## Something worth keeping happened, such as loot.
func soon() -> void:
	_wait = minf(_wait, maxf(2.0, _rest))


func _process(delta: float) -> void:
	_wait -= delta
	_rest -= delta
	if _wait <= 0.0:
		_wait = float(_rules.cloud_save_every_s)
		_rest = float(_rules.cloud_save_gap_s)
		_push()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		soon()


func _push() -> void:
	var result := await Session.push(get_tree())
	if not is_inside_tree() or result.ok:
		return
	match result.error:
		"played_elsewhere": taken_over.emit()
		"session_expired": session_ended.emit()
		"offline", "too_many_requests": pass # Tried again next time.
		_: push_warning("Cloud save failed: %s" % result.error)

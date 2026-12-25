extends RefCounted
## Remembers buttons pressed while the warrior is still busy and plays them in the order they were
## pressed, so attack, dodge, swap, attack in quick succession all happen. Pressing the button that is
## already last in line again does not add it twice, or mashing would go on after the finger stops.
## Sizes and times are in data/combat_rules.json under "input".

const GameData := preload("res://systems/game_data.gd")
## What a blocker says when the action only has to wait for a moment.
const WAIT := "wait"

var _waiting: Array[Dictionary] = []


func press(action: String) -> void:
	var rules: Dictionary = GameData.combat().input
	if not _waiting.is_empty() and _waiting[-1].action == action:
		_waiting[-1].left = float(rules.keep_s)
	elif _waiting.size() < int(rules.queue_size):
		_waiting.append({"action": action, "left": float(rules.keep_s)})


## Starts whatever can start now. blocker(action) gives "" when it can, WAIT when it has to wait, or the
## reason it is refused. Returns that reason, for a message on screen.
func update(delta: float, blocker: Callable, start: Callable) -> String:
	for press_ in _waiting:
		press_.left -= delta
	_waiting = _waiting.filter(func(press_: Dictionary) -> bool: return press_.left > 0.0)
	if _waiting.is_empty():
		return ""
	var action: String = _waiting[0].action
	var reason: String = blocker.call(action)
	if reason == WAIT:
		return ""
	_waiting.pop_front()
	if reason.is_empty():
		start.call(action)
	return reason


func clear() -> void:
	_waiting.clear()


func size() -> int:
	return _waiting.size()

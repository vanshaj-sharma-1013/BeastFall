extends RefCounted
## Where somebody was and what they did, as told by another phone. It is shown a moment late (see
## online/clock.gd), so there is always a next position to move to.

## Nobody walks this far between two updates, so they must have travelled.
const JUMP_M := 12.0

var _states: Array = [] # [time, state], oldest first
var _moves: Array = [] # [time, state or {}, move]


## Positions that are already known come along with news about others. They are skipped.
func add_state(time: int, state: Dictionary) -> void:
	if _states.is_empty() or time > _states[-1][0]:
		_states.append([time, state])


func add_move(time: int, state: Dictionary, move: Dictionary) -> void:
	if not state.is_empty():
		add_state(time, state)
	_moves.append([time, state, move])


## The state at `time`, between two known positions. {} when nothing is known that early.
func at(time: float) -> Dictionary:
	while _states.size() > 1 and _states[1][0] <= time:
		_states.pop_front()
	if _states.is_empty() or _states[0][0] > time:
		return {}
	var state: Dictionary = _states[0][1].duplicate()
	if _states.size() > 1 and state.at.distance_to(_states[1][1].at) < JUMP_M:
		var next: Dictionary = _states[1][1]
		var part := clampf(inverse_lerp(_states[0][0], _states[1][0], time), 0.0, 1.0)
		state.at = state.at.lerp(next.at, part)
		state.yaw = lerp_angle(state.yaw, next.yaw, part)
	return state


## What was done up to `time`: [[state, move]...]. Each is handed out once.
func moves_until(time: float) -> Array:
	var due := []
	while not _moves.is_empty() and _moves[0][0] <= time:
		var entry: Array = _moves.pop_front()
		due.append([entry[1], entry[2]])
	return due

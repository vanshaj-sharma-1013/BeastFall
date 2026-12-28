extends RefCounted
## The clock of another phone, and how late its news arrives. Things are shown a moment behind, so there
## is always a next position to move to: a short moment on a good connection, a longer one on a bad one.

const LEAST_BEHIND_MS := 110.0
const MOST_BEHIND_MS := 500.0
## Time between two positions, and a little room.
const STEP_MS := 100.0

var _gap := -INF # Their clock minus ours, going by the quickest messages.
var _late := 0.0 # How much longer than the quickest ones messages have taken lately.
var _behind := LEAST_BEHIND_MS


## News from `time` on their clock has just arrived.
func heard(time: int) -> void:
	var gap := float(time - Time.get_ticks_msec())
	_gap = gap if gap > _gap else lerpf(_gap, gap, 0.002)
	var late := _gap - gap
	_late = maxf(late, lerpf(_late, late, 0.02))


## The moment on their clock to show now. Call it once a frame: it speeds up or slows down a little
## instead of jumping when the connection changes.
func shown(delta: float) -> float:
	_behind = move_toward(_behind, clampf(_late + STEP_MS, LEAST_BEHIND_MS, MOST_BEHIND_MS), delta * 120.0)
	return Time.get_ticks_msec() + _gap - _behind

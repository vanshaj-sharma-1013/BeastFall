extends SkeletonModifier3D
## The life of a warrior in the lobby: how it stands, what it does with its hands, where it looks, and its
## ears. It starts from the straight standing pose of the model itself, so nobody leans or crouches, and
## adds breathing, a slow shift of weight and the habits from data/lobby_poses.json. Only the lobby and the
## warrior browser use it (`showcase` in base_warrior.gd); in the world warriors move as before.
##
## Places and directions are in metres on the standing model: x to its left, y up, z to its front.

const Ears := preload("res://characters/ears.gd")
const FLICK_S := 0.34
const SIDES := ["Left", "Right"]
## A leg this straight looks relaxed; fully stretched looks like a doll.
const STRAIGHT := 0.998
const BREATHS_PER_S := 0.24
## The head follows whoever looks at the warrior this far round.
const WATCH_DEG := 55.0

## Func() -> bool: whether a combat move plays. The pose lets go meanwhile.
var busy := Callable()

var _pose: Dictionary = {}
var _hands: Dictionary = {}
var _clock := randf() * 10.0
var _look := Vector3.ZERO # Degrees the head is turned now, and where it is turning.
var _look_goal := Vector3.ZERO
var _look_in := 1.5
var _watching := true
var _habit: Dictionary = {}
var _habit_in := 3.0
var _habit_left := 0.0
var _habit_share := 0.0
var _flick_in := [1.0, 1.6]
var _flick_left := [0.0, 0.0]
var _swivel := [0.0, 0.0]


func setup(id: String, table: Dictionary) -> void:
	_pose = table.warriors.get(id, {})
	_hands = table.hands
	_habit_in = randf_range(2.5, 5.0)
	influence = 0.0


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or _pose.is_empty() or skeleton.find_bone("Hips") == -1:
		return
	influence = move_toward(influence, 0.0 if busy.is_valid() and busy.call() else 1.0, delta * 2.6)
	_clock += delta
	_choose(skeleton, delta)
	var share := smoothstep(0.0, 1.0, _habit_share)
	skeleton.reset_bone_poses()
	_place_body(skeleton, share)
	_place_legs(skeleton)
	for i in 2:
		_place_hand(skeleton, i, share)
	_move_ears(skeleton, delta)


## Decides where to look and when to do one of its habits.
func _choose(skeleton: Skeleton3D, delta: float) -> void:
	_look_in -= delta
	if _look_in <= 0.0:
		var glance: Array = _pose.get("glance", [15, 5, 3])
		_look_goal = Vector3(randf_range(-1, 1) * float(glance[1]), randf_range(-1, 1) * float(glance[0]), randf_range(-1, 1) * float(glance[2]))
		_watching = randf() < float(_pose.get("watches", 0.55))
		var every: Array = _pose.get("glance_every", [1.8, 4.5])
		_look_in = randf_range(every[0], every[1])
	var goal := _to_viewer(skeleton) if _watching else _look_goal
	_look = _look.lerp(goal, 1.0 - exp(-float(_pose.get("glance_speed", 4.0)) * delta))
	var habits: Array = _pose.get("habits", [])
	if _habit_left > 0.0:
		_habit_left -= delta
	elif not habits.is_empty():
		_habit_in -= delta
		if _habit_in <= 0.0:
			_habit = habits.pick_random()
			_habit_left = float(_habit.get("hold_s", 2.0))
			_habit_in = randf_range(4.0, 8.0)
	_habit_share = move_toward(_habit_share, 1.0 if _habit_left > 0.0 else 0.0, delta / 0.6)


## Eyes on the player, also while they turn the warrior round. Looks ahead when they are behind it.
func _to_viewer(skeleton: Skeleton3D) -> Vector3:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return Vector3.ZERO
	var way := skeleton.global_transform.affine_inverse() * camera.global_position - skeleton.get_bone_global_rest(skeleton.find_bone("Head")).origin
	var side := rad_to_deg(atan2(way.x, way.z))
	if absf(side) > WATCH_DEG * 2.0:
		return Vector3.ZERO
	return Vector3(-rad_to_deg(atan2(way.y, Vector2(way.x, way.z).length())) * 0.6, clampf(side, -WATCH_DEG, WATCH_DEG), 0.0)


func _place_body(skeleton: Skeleton3D, share: float) -> void:
	var sway := sin(_clock * TAU * float(_pose.get("sway_hz", 0.13)))
	var breath := sin(_clock * TAU * BREATHS_PER_S)
	var hips := skeleton.find_bone("Hips")
	var at := skeleton.get_bone_global_pose(hips)
	at.origin += _vector(_pose.get("hips_at", [0, 0, 0])) + Vector3(sway * float(_pose.get("sway_m", 0.012)), 0, 0)
	skeleton.set_bone_global_pose(hips, at)
	for bone: String in ["Hips", "Spine", "Chest", "Neck", "Head"]:
		var turn := _vector(_pose.get("body", {}).get(bone, [0, 0, 0]))
		turn += _vector(_habit.get("body", {}).get(bone, [0, 0, 0])) * share
		match bone:
			"Hips":
				turn.z += sway * float(_pose.get("sway_deg", 1.0))
			"Spine":
				turn.z -= sway * float(_pose.get("sway_deg", 1.0)) * 1.4
			"Chest":
				turn.x -= breath * 0.7
			"Neck":
				turn += _look * 0.4 * (1.0 - share) + Vector3(breath * 0.5, 0, 0)
			"Head":
				turn += _look * 0.6 * (1.0 - share)
				turn.x += float(_habit.get("nod", 0.0)) * share * sin(_clock * 9.0)
		_tilt(skeleton, bone, turn)
	for side: String in SIDES:
		_tilt(skeleton, side + "Shoulder", Vector3(0, 0, (1.3 if side == "Left" else -1.3) * breath))


## Turns a bone by `degrees` about the model's own axes.
func _tilt(skeleton: Skeleton3D, bone: String, degrees: Vector3) -> void:
	var index := skeleton.find_bone(bone)
	if index == -1 or degrees == Vector3.ZERO:
		return
	var pose := skeleton.get_bone_global_pose(index)
	pose.basis = Basis.from_euler(degrees * (PI / 180.0)) * pose.basis
	skeleton.set_bone_global_pose(index, pose)


## Both feet flat on the floor and the legs straight: the hips stand as high as the longer way allows.
func _place_legs(skeleton: Skeleton3D) -> void:
	var stance: Dictionary = _pose.get("stance", {})
	var goals: Array[Transform3D] = []
	var rise := INF
	for i in 2:
		var outward := 1.0 if i == 0 else -1.0
		var foot := skeleton.get_bone_global_rest(skeleton.find_bone(SIDES[i] + "Foot"))
		var spot: Array = stance.get(["left", "right"][i], [0.17, 0.0, 12.0]) # Aside, ahead, and degrees the toes point out.
		foot.origin = Vector3(outward * float(spot[0]), foot.origin.y, foot.origin.z + float(spot[1]))
		foot.basis = Basis(Vector3.UP, deg_to_rad(outward * float(spot[2]))) * foot.basis
		goals.append(foot)
		var joint := skeleton.get_bone_global_pose(skeleton.find_bone(SIDES[i] + "UpperLeg")).origin
		var leg := (skeleton.get_bone_rest(skeleton.find_bone(SIDES[i] + "LowerLeg")).origin.length() \
				+ skeleton.get_bone_rest(skeleton.find_bone(SIDES[i] + "Foot")).origin.length()) * STRAIGHT
		var aside := Vector2(joint.x - foot.origin.x, joint.z - foot.origin.z).length()
		rise = minf(rise, foot.origin.y + sqrt(maxf(0.01, leg * leg - aside * aside)) - joint.y)
	var hips := skeleton.find_bone("Hips")
	var at := skeleton.get_bone_global_pose(hips)
	at.origin.y += rise
	skeleton.set_bone_global_pose(hips, at)
	for i in 2:
		_reach(skeleton, SIDES[i] + "UpperLeg", SIDES[i] + "LowerLeg", SIDES[i] + "Foot", goals[i].origin, goals[i].basis * Vector3.BACK)
		_turn_to(skeleton, SIDES[i] + "Foot", goals[i].basis)


## Puts a hand where the stance, or the habit, wants it.
func _place_hand(skeleton: Skeleton3D, side: int, share: float) -> void:
	var which: String = ["left", "right"][side]
	var own := _hand(_pose, which)
	if own.is_empty():
		return
	var spot := _spot(skeleton, own, side)
	if share > 0.0 and _habit.has(which):
		var other := _spot(skeleton, _hand(_habit, which), side)
		for i in spot.size():
			spot[i] = spot[i].lerp(other[i], share)
	var prefix: String = SIDES[side]
	_reach(skeleton, prefix + "UpperArm", prefix + "LowerArm", prefix + "Hand", spot[0], spot[1])
	# The hand in the T-pose points sideways with its palm down.
	var out := Vector3(1.0 if side == 0 else -1.0, 0, 0)
	var fingers := spot[2].normalized()
	var palm := (spot[3] - fingers * spot[3].dot(fingers)).normalized()
	var turn := Basis(fingers, palm, fingers.cross(palm)) * Basis(out, Vector3.DOWN, out.cross(Vector3.DOWN)).inverse()
	_turn_to(skeleton, prefix + "Hand", turn * skeleton.get_bone_global_rest(skeleton.find_bone(prefix + "Hand")).basis)


## Where a hand is, where its elbow points, and where fingers and palm face, as the body stands now.
func _spot(skeleton: Skeleton3D, hand: Dictionary, side: int) -> Array[Vector3]:
	var mirror := Vector3(1.0 if side == 0 else -1.0, 1.0, 1.0)
	var holder := skeleton.find_bone(hand.get("with", "Chest"))
	var carried := skeleton.get_bone_global_pose(holder) * skeleton.get_bone_global_rest(holder).affine_inverse()
	var at := _vector(hand.at)
	if hand.get("hangs", false): # In arm lengths from the shoulder, so it suits short and long arms.
		var prefix: String = SIDES[side]
		var arm := skeleton.get_bone_rest(skeleton.find_bone(prefix + "LowerArm")).origin.length() + skeleton.get_bone_rest(skeleton.find_bone(prefix + "Hand")).origin.length()
		at = skeleton.get_bone_global_rest(skeleton.find_bone(prefix + "UpperArm")).origin * mirror + at * arm
	at += _vector(hand.get("moves", [0, 0, 0])) * sin(_clock * TAU * float(hand.get("moves_hz", 0.3)) + PI * side)
	return [carried * (at * mirror), carried.basis * (_vector(hand.elbow) * mirror),
			carried.basis * (_vector(hand.fingers) * mirror), carried.basis * (_vector(hand.palm) * mirror)]


func _hand(from: Dictionary, which: String) -> Dictionary:
	var named: Variant = from.get(which, {})
	return _hands.get(named, {}) if named is String else named


## Bends a limb of two bones so that its end is at `goal`, with the elbow or knee towards `bend`.
func _reach(skeleton: Skeleton3D, upper: String, lower: String, end: String, goal: Vector3, bend: Vector3) -> void:
	var a := skeleton.find_bone(upper)
	var b := skeleton.find_bone(lower)
	var c := skeleton.find_bone(end)
	var upper_m := skeleton.get_bone_rest(b).origin.length()
	var lower_m := skeleton.get_bone_rest(c).origin.length()
	var from := skeleton.get_bone_global_pose(a).origin
	var line := goal - from
	var far := clampf(line.length(), absf(upper_m - lower_m) + 0.01, (upper_m + lower_m) * 0.999)
	line = line.normalized()
	var side := (bend - line * bend.dot(line)).normalized()
	var along := (upper_m * upper_m - lower_m * lower_m + far * far) / (2.0 * far)
	_point(skeleton, a, b, from + line * along + side * sqrt(maxf(0.0, upper_m * upper_m - along * along)))
	_point(skeleton, b, c, from + line * far)


func _point(skeleton: Skeleton3D, bone: int, child: int, at: Vector3) -> void:
	var pose := skeleton.get_bone_global_pose(bone)
	var now := (skeleton.get_bone_global_pose(child).origin - pose.origin).normalized()
	pose.basis = Basis(Quaternion(now, (at - pose.origin).normalized())) * pose.basis
	skeleton.set_bone_global_pose(bone, pose)


func _turn_to(skeleton: Skeleton3D, bone: String, basis_: Basis) -> void:
	var index := skeleton.find_bone(bone)
	var pose := skeleton.get_bone_global_pose(index)
	pose.basis = basis_
	skeleton.set_bone_global_pose(index, pose)


## Ears turn a little towards sounds only they hear, and flick now and then, each on its own.
func _move_ears(skeleton: Skeleton3D, delta: float) -> void:
	var spec: Dictionary = _pose.get("ears", {})
	for i in 2:
		var bone := skeleton.find_bone(Ears.BONES[i])
		if bone == -1:
			return
		_flick_in[i] -= delta
		if _flick_in[i] <= 0.0:
			var every: Array = spec.get("flick_every", [1.5, 4.0])
			_flick_in[i] = randf_range(every[0], every[1]) if randf() < 0.75 else FLICK_S + 0.05 # Sometimes twice.
			_flick_left[i] = FLICK_S
		_flick_left[i] = maxf(0.0, _flick_left[i] - delta)
		var done: float = 1.0 - _flick_left[i] / FLICK_S
		var flick := sin(TAU * done) * (1.0 - done * 0.5) * float(spec.get("flick_deg", 24.0))
		_swivel[i] = lerpf(_swivel[i], sin(_clock * 0.9 + i * 2.1) * 9.0 + _look.y * 0.2, 1.0 - exp(-5.0 * delta))
		var outward := -1.0 if i == 0 else 1.0
		var turn := Basis(Vector3.BACK, deg_to_rad(outward * flick)) * Basis(Vector3.UP, deg_to_rad(_swivel[i]))
		skeleton.set_bone_pose_rotation(bone, (skeleton.get_bone_rest(bone).basis * turn).get_rotation_quaternion())


static func _vector(numbers: Array) -> Vector3:
	return Vector3(numbers[0], numbers[1], numbers[2])

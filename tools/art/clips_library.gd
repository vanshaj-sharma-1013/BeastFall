extends SceneTree
## Builds characters/animations/humanoid_clips.res, the moves every warrior shares.
##
## The sources are Mixamo files named after our moves (tools/art/mixamo/<move>.fbx). A move whose
## file is missing uses its stand-in, and if that is missing too it keeps the clip the library
## already has, so files can be added one at a time. build_clips.sh runs this.
##
## Every move is cut and timed with a "map": a list of [seconds in the game, seconds in the source]
## points. The source may run backwards. "hit" is when the blow lands; it is stored in the clip as
## the marker "impact", and the game stretches the clip so it always falls on the attack's windup.
##
## Walking gaits become one cycle of exactly 1 s, all in step with each other, so they can be mixed
## freely. The clip remembers how far one cycle carries the body ("stride", in leg lengths), which
## the game uses to turn ground speed into step rate. That is what keeps the feet from sliding.
##
## Each combat move is also saved as "<move>_upper" for use on top of walking or running.

const SOURCES := "res://characters/animations/source/"
const LIBRARY := "res://characters/animations/humanoid_clips.res"
const REFERENCE := "res://characters/models/raccoon.glb"
const FPS := 30.0
const CYCLE_KEYS := 36
const UPPER_BODY := ["Spine", "Chest", "UpperChest", "Neck", "Head", "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
		"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand"]
## The most the spine takes over from turning hips when only the upper body plays a move.
const MAX_SPINE_TURN_DEG := 55.0
## How close to the ground each joint may come (metres), so nothing sinks into it.
const CLEARANCE := {"LeftToes": 0.0, "RightToes": 0.0, "LeftFoot": 0.055, "RightFoot": 0.055, "Hips": 0.12, "Chest": 0.13,
		"UpperChest": 0.13, "Head": 0.10, "LeftHand": 0.04, "RightHand": 0.04, "LeftLowerArm": 0.05, "RightLowerArm": 0.05,
		"LeftLowerLeg": 0.06, "RightLowerLeg": 0.06}

## Options: map, hit, loop, gait (how much faster than normal a planted foot passes under the body,
## the rest of the cycle becoming hang time), hop (extra height while hanging, metres), air ([take-off, landing] in the source: the jump
## itself is taken out), pin (0 to 1, how firmly the hips stay over the body's own position), whole (the legs belong to the move for this long after the hit, even when
## the warrior is moving), stand_in ({file, and any options to use instead}).
const MOVES := {
	"idle_loop": {"loop": true},
	"walk_loop": {"gait": 1.0},
	"run_loop": {"gait": 1.22, "hop": 0.02},
	"sprint_loop": {"gait": 1.5, "hop": 0.04},
	"dodge": {"map": [[0.0, 0.42], [0.34, 1.30], [0.56, 1.70]], "pin": 0.85},
	"jump": {"map": [[0.0, 0.42], [0.06, 0.53], [0.38, 0.84]], "air": [0.53, 1.12]},
	"fall_loop": {"loop": true, "hang": true},
	"land": {"file": "jump", "map": [[0.0, 1.13], [0.10, 1.30], [0.46, 1.75]], "air": [0.53, 1.12]},
	# Reactions.
	"hit_react": {"map": [[0.0, 0.22], [0.09, 0.42], [0.26, 0.84], [0.50, 1.25]]},
	"ko": {"map": [[0.0, 0.18], [0.22, 0.60], [0.50, 1.42], [0.66, 1.95], [0.98, 2.57], [1.65, 3.50]]},
	"ko_female": {"map": [[0.0, 0.20], [0.24, 0.55], [0.55, 0.95], [1.15, 1.86], [1.50, 2.40]]},
	"swap_in": {"map": [[0.0, 0.10], [0.13, 0.30], [0.32, 0.62], [0.76, 1.45], [1.10, 1.95]]},
	# Attacks. A bite reaches out with open arms, snaps shut on the hit, holds, then lets go.
	"bite": {"map": [[0.0, 2.84], [0.06, 2.78], [0.22, 2.28], [0.34, 2.18], [0.52, 2.72], [0.80, 3.35]], "hit": 0.22},
	"strike": {"stand_in": {"file": "punch-cross", "map": [[0.0, 0.12], [0.18, 0.31], [0.29, 0.46], [0.58, 1.12]], "hit": 0.18}},
	"slash_1": {"stand_in": {"file": "sword-regular-a", "map": [[0.0, 0.05], [0.14, 0.24], [0.30, 0.34], [0.64, 0.41]], "hit": 0.14}},
	"slash_2": {"stand_in": {"file": "sword-regular-b", "map": [[0.0, 0.05], [0.14, 0.26], [0.30, 0.37], [0.64, 0.46]], "hit": 0.14}},
	"slash_3": {"stand_in": {"file": "sword-regular-c", "map": [[0.0, 0.42], [0.14, 0.66], [0.30, 0.82], [0.66, 1.42]], "hit": 0.14}},
	"spit": {"stand_in": {"file": "two-handed-overhead-slam", "map": [[0.0, 0.26], [0.10, 0.42], [0.22, 0.72], [0.36, 0.86], [0.66, 1.40]], "hit": 0.22}},
	"charge": {"whole": 0.32, "stand_in": {"file": "shield-dash-rm", "map": [[0.0, 0.0], [0.12, 0.14], [0.44, 0.50], [0.80, 0.90]], "hit": 0.12}},
	"gust": {"stand_in": {"file": "bite", "map": [[0.0, 2.40], [0.18, 2.72], [0.34, 2.86], [0.62, 3.40]], "hit": 0.18}},
	"stomp": {"whole": 0.18, "stand_in": {"file": "attack-ground-pound", "map": [[0.0, 0.04], [0.24, 0.24], [0.45, 0.62], [0.62, 0.77], [0.92, 0.84]], "hit": 0.45}},
	"leap_strike": {"whole": 0.18, "stand_in": {"file": "jump-attack", "map": [[0.0, 0.42], [0.18, 0.62], [0.35, 0.92], [0.50, 1.14], [0.64, 1.32], [1.05, 1.95]], "hit": 0.50}},
	"spin": {"whole": 0.70, "stand_in": {"file": "kick-spin", "map": [[0.0, 0.10], [0.70, 1.02]], "hit": 0.0}},
	"throw": {"stand_in": {"file": "overhandthrow", "map": [[0.0, 0.03], [0.30, 0.37], [0.48, 0.58], [0.88, 1.18]], "hit": 0.30}},
	"slam": {"whole": 0.20, "stand_in": {"file": "two-handed-overhead-slam", "map": [[0.0, 0.10], [0.24, 0.48], [0.45, 0.80], [0.68, 1.02], [1.15, 1.55]], "hit": 0.45}},
	"volley": {"stand_in": {"file": "power-burst", "map": [[0.0, 1.55], [0.30, 2.40], [0.52, 2.80], [0.95, 3.40]], "hit": 0.30}},
	"howl": {"stand_in": {"file": "swap_in", "map": [[0.0, 0.14], [0.30, 0.66], [0.72, 1.42], [1.05, 1.95]], "hit": 0.30}},
}
## Moves that never play on top of running.
const WHOLE_ONLY := ["idle_loop", "walk_loop", "run_loop", "sprint_loop", "dodge", "jump", "fall_loop", "land", "ko", "ko_female"]

var _bones: PackedStringArray
var _parents: PackedInt32Array
var _rest: Array[Transform3D] = []
var _scale := 1.0


func _initialize() -> void:
	_read_reference()
	var library := AnimationLibrary.new()
	var before: AnimationLibrary = load(LIBRARY) if ResourceLoader.exists(LIBRARY) else null
	for move: String in MOVES:
		var recipe: Dictionary = MOVES[move]
		var from := "Mixamo"
		var source := _source(recipe.get("file", move), ["fbx"])
		if source == null and recipe.has("stand_in"):
			from = "stand-in"
			recipe = recipe.merged(recipe.stand_in, true)
			source = _source(recipe.file, ["glb", "fbx"])
		if source == null:
			if before != null and before.has_animation(move):
				for name: String in [move, move + "_upper"]:
					if before.has_animation(name):
						library.add_animation(name, before.get_animation(name))
				print("%-12s kept as it was" % move)
			else:
				push_error("%s: no file and nothing in the library" % move)
			continue
		var clip: Animation
		if recipe.has("gait"):
			clip = _gait(move, source, float(recipe.gait), float(recipe.get("hop", 0.0)))
		else:
			if not recipe.has("map"):
				recipe = recipe.merged(_find_timing(move, source) if not recipe.get("loop", false) else {"map": [[0.0, 0.0], [source.length, source.length]]})
			clip = _retimed(source, recipe)
		clip.loop_mode = Animation.LOOP_LINEAR if recipe.get("loop", false) or recipe.has("gait") else Animation.LOOP_NONE
		clip.set_meta("from", from)
		if recipe.has("hit"):
			clip.add_marker("impact", float(recipe.hit))
		if recipe.has("whole"):
			clip.set_meta("whole", float(recipe.whole))
		library.add_animation(move, clip)
		if move not in WHOLE_ONLY:
			library.add_animation(move + "_upper", _upper(clip))
		print("%-12s %-9s %.2f s%s%s" % [move, from, clip.length, "  hit at %.2f" % recipe.hit if recipe.has("hit") else "",
				"  stride %.2f leg lengths" % clip.get_meta("stride") if clip.has_meta("stride") else ""])
	var error := ResourceSaver.save(library, LIBRARY, ResourceSaver.FLAG_COMPRESS)
	print("saved: %s, %d clips, %d KB" % [error_string(error), library.get_animation_list().size(), FileAccess.get_file_as_bytes(LIBRARY).size() / 1024])
	quit(0 if error == OK else 1)


func _source(file: String, extensions: Array) -> Animation:
	for extension: String in extensions:
		var path := "%s%s.%s" % [SOURCES, file, extension]
		if not ResourceLoader.exists(path):
			continue
		var scene := (load(path) as PackedScene).instantiate()
		var player := scene.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		var clip := player.get_animation(player.get_animation_list()[0])
		scene.free()
		return clip
	return null


# --- Poses -----------------------------------------------------------------------------------------
# A pose is bone name -> Quaternion, plus "@" -> the hips' position (Godot stores it divided by the
# skeleton's size, so it fits every warrior).

func _read_reference() -> void:
	var model := (load(REFERENCE) as PackedScene).instantiate()
	var skeleton := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_scale = skeleton.motion_scale
	for i in skeleton.get_bone_count():
		_bones.append(skeleton.get_bone_name(i))
		_parents.append(skeleton.get_bone_parent(i))
		_rest.append(skeleton.get_bone_rest(i))
	model.free()


func _pose(clip: Animation, time: float) -> Dictionary:
	var pose := {}
	for track in clip.get_track_count():
		var bone := String(clip.track_get_path(track).get_concatenated_subnames())
		if bone not in _bones:
			continue
		match clip.track_get_type(track):
			Animation.TYPE_ROTATION_3D: pose[bone] = clip.rotation_track_interpolate(track, time)
			Animation.TYPE_POSITION_3D when bone == "Hips": pose["@"] = clip.position_track_interpolate(track, time)
	return pose


## Where every joint is, in metres on the reference warrior.
func _joints(pose: Dictionary) -> Dictionary:
	var found := {}
	var placed: Array[Transform3D] = []
	for i in _bones.size():
		var local := _rest[i]
		if pose.has(_bones[i]):
			local.basis = Basis(pose[_bones[i]] as Quaternion)
		if _bones[i] == "Hips" and pose.has("@"):
			local.origin = pose["@"] * _scale
		placed.append(local if _parents[i] < 0 else placed[_parents[i]] * local)
		found[_bones[i]] = placed[i].origin
	return found


func _write(poses: Array, times: Array, length: float) -> Animation:
	var clip := Animation.new()
	clip.length = length
	clip.step = 1.0 / FPS
	for bone in _bones:
		if not (poses[0] as Dictionary).has(bone):
			continue
		var track := clip.add_track(Animation.TYPE_ROTATION_3D)
		clip.track_set_path(track, "%GeneralSkeleton:" + bone)
		var last := Quaternion.IDENTITY
		for k in poses.size():
			var turn: Quaternion = poses[k][bone].normalized()
			if turn.dot(last) < 0.0:
				turn = -turn
			last = turn
			clip.rotation_track_insert_key(track, times[k], turn)
	var hips := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(hips, "%GeneralSkeleton:Hips")
	for k in poses.size():
		clip.position_track_insert_key(hips, times[k], poses[k]["@"])
	clip.optimize(0.002, 0.002, 4)
	return clip


# --- One-off moves ---------------------------------------------------------------------------------

func _retimed(source: Animation, recipe: Dictionary) -> Animation:
	var points: Array = recipe.map
	var length: float = points[-1][0]
	var count := maxi(2, ceili(length * FPS) + 1)
	var poses := []
	var times := []
	for k in count:
		var time := minf(k / FPS, length)
		times.append(time)
		poses.append(_pose(source, clampf(_mapped(points, time), 0.0, source.length)))
	_keep_in_place(poses, times, recipe.get("loop", false), float(recipe.get("pin", 0.0)))
	if recipe.has("air"):
		_take_out_jump(poses, times, points, recipe.air)
	if recipe.get("hang", false):
		_hang(poses)
	else:
		_lift_above_ground(poses, times)
	return _write(poses, times, length)


## Smooth curve through the points without overshooting (monotone cubic).
func _mapped(points: Array, time: float) -> float:
	var n := points.size()
	if time <= points[0][0]:
		return points[0][1]
	if time >= points[n - 1][0]:
		return points[n - 1][1]
	var i := 0
	while time > points[i + 1][0]:
		i += 1
	var slope := func(k: int) -> float: return (points[k + 1][1] - points[k][1]) / (points[k + 1][0] - points[k][0])
	var tangent := func(k: int) -> float:
		if k == 0:
			return slope.call(0)
		if k == n - 1:
			return slope.call(n - 2)
		var a: float = slope.call(k - 1)
		var b: float = slope.call(k)
		if a * b <= 0.0:
			return 0.0
		var wa: float = points[k][0] - points[k - 1][0]
		var wb: float = points[k + 1][0] - points[k][0]
		return 3.0 * (wa + wb) / ((2.0 * wb + wa) / a + (wb + 2.0 * wa) / b)
	var h: float = points[i + 1][0] - points[i][0]
	var u := (time - float(points[i][0])) / h
	return (2 * u * u * u - 3 * u * u + 1) * points[i][1] + (u * u * u - 2 * u * u + u) * h * tangent.call(i) \
			+ (-2 * u * u * u + 3 * u * u) * points[i + 1][1] + (u * u * u - u * u) * h * tangent.call(i + 1)


## The game moves the body, so a move may shift its weight but not wander off.
func _keep_in_place(poses: Array, times: Array, looping: bool, pin: float) -> void:
	var first: Vector3 = poses[0]["@"]
	var last: Vector3 = poses[-1]["@"]
	var drift := Vector3(last.x - first.x, 0.0, last.z - first.z)
	var middle := Vector3.ZERO
	for pose: Dictionary in poses:
		middle += pose["@"] / poses.size()
	for k in poses.size():
		var at: Vector3 = poses[k]["@"] - drift * (times[k] / times[-1])
		var centre := middle - drift * 0.5 if looping else first
		poses[k]["@"] = Vector3((at.x - centre.x) * (1.0 - pin), at.y, (at.z - centre.z) * (1.0 - pin))


## Takes the leap itself out of a jump and leaves the pose.
func _take_out_jump(poses: Array, times: Array, points: Array, air: Array) -> void:
	var duration: float = air[1] - air[0]
	for k in poses.size():
		var u := (_mapped(points, times[k]) - float(air[0])) / duration
		if u > 0.0 and u < 1.0:
			poses[k]["@"].y -= 9.81 * duration * duration / 8.0 * 4.0 * u * (1.0 - u)


## Hanging in the air: the hips stay near standing height.
func _hang(poses: Array) -> void:
	var middle := 0.0
	for pose: Dictionary in poses:
		middle += pose["@"].y / poses.size()
	for pose: Dictionary in poses:
		pose["@"].y += 1.0 - middle


func _lift_above_ground(poses: Array, times: Array) -> void:
	var lift := PackedFloat32Array()
	for pose: Dictionary in poses:
		var joints := _joints(pose)
		var need := 0.0
		for bone: String in CLEARANCE:
			if joints.has(bone):
				need = maxf(need, float(CLEARANCE[bone]) - joints[bone].y)
		lift.append(need / _scale)
	for k in poses.size():
		var most := 0.0
		var sum := 0.0
		for d in [-2, -1, 0, 1, 2]:
			var near := lift[clampi(k + d, 0, lift.size() - 1)]
			most = maxf(most, near)
			sum += near / 5.0
		poses[k]["@"].y += maxf(lift[k], (most + sum) * 0.5)


## Timing for an attack file nobody has tuned yet: the hit is where the fastest hand, foot or head
## slows down again after its fastest moment.
func _find_timing(move: String, source: Animation) -> Dictionary:
	var rules := JSON.parse_string(FileAccess.get_file_as_string("res://data/combat_rules.json")) as Dictionary
	var windup := 0.2
	var lockout := 0.5
	var attacks: Array = [rules.stomp]
	for kit: Dictionary in rules.kits.values():
		attacks.append_array(kit.values())
	for attack: Dictionary in attacks:
		if move == str(attack.animation) or (attack.animation is Array and move in attack.animation):
			windup = maxf(0.1, float(attack.get("impact_s", attack.windup_s)))
			lockout = float(attack.lockout_s)
	var step := 1.0 / 60.0
	var speeds := PackedFloat32Array()
	var before := {}
	for i in int(source.length / step) + 1:
		var joints := _joints(_pose(source, i * step))
		var fastest := 0.0
		for bone: String in ["LeftHand", "RightHand", "LeftToes", "RightToes", "Head"]:
			if before.has(bone):
				fastest = maxf(fastest, ((joints[bone] - joints.Hips) - before[bone]).length() / step)
			before[bone] = joints[bone] - joints.Hips
		speeds.append(fastest)
	var peak := 0
	for i in speeds.size():
		if speeds[i] > speeds[peak]:
			peak = i
	var hit := peak
	while hit < speeds.size() - 1 and speeds[hit] > speeds[peak] * 0.4:
		hit += 1
	var start := peak
	while start > 0 and speeds[start] > speeds[peak] * 0.15:
		start -= 1
	var begin := maxf(0.0, minf(start * step - 0.12, hit * step - windup))
	var finish := minf(source.length, hit * step + maxf(0.5, (lockout - windup) * 1.4))
	print("%-12s timing found by itself: starts %.2f, hits %.2f, ends %.2f of %.2f s. Look at it before keeping it." % [move, begin, hit * step, finish, source.length])
	return {"map": [[0.0, begin], [windup, hit * step], [windup + 0.1, minf(finish, hit * step + 0.1)], [maxf(lockout + 0.15, windup + 0.3), finish]], "hit": windup}


# --- Walking, running, sprinting ---------------------------------------------------------------------

func _gait(move: String, source: Animation, quicker: float, hop: float) -> Animation:
	const N := 480
	var poses := []
	var joints := []
	for i in N + 1:
		poses.append(_pose(source, source.length * i / N))
		joints.append(_joints(poses[i]))
	var travel: float = joints[N].Hips.z - joints[0].Hips.z
	var natural := travel / source.length
	# A foot is planted while it hardly moves over the ground and its toes are low.
	var planted := PackedFloat32Array()
	var foot_down := {"Left": [], "Right": []}
	for i in N:
		var down := false
		for side: String in ["Left", "Right"]:
			var toe_speed := absf(joints[i + 1][side + "Toes"].z - joints[i][side + "Toes"].z) * N / source.length
			var heel_speed := absf(joints[i + 1][side + "Foot"].z - joints[i][side + "Foot"].z) * N / source.length
			var toe_low: bool = joints[i][side + "Toes"].y < 0.05
			var heel_low: bool = joints[i][side + "Foot"].y < 0.12
			var holds: bool = (toe_low and toe_speed < natural * 0.3) or (heel_low and heel_speed < natural * 0.3)
			foot_down[side].append(holds)
			down = down or holds
		planted.append(1.0 if down else 0.0)
	planted = _blurred(planted, N / 60)
	# Find how slowly the rest of the cycle must run for the whole to still last one cycle.
	var slow := 0.2
	var fast := 1.0
	var rate := PackedFloat32Array()
	for attempt in 40:
		var hang := (slow + fast) * 0.5
		rate.clear()
		var total := 0.0
		for i in N:
			rate.append(lerpf(hang, quicker, planted[i]))
			total += 1.0 / rate[i] / N
		if total > 1.0:
			slow = hang
		else:
			fast = hang
	var reached := PackedFloat32Array([0.0]) # Moment in the new cycle at which each source sample is shown.
	for i in N:
		reached.append(reached[i] + 1.0 / rate[i] / N)
	# Start the cycle when the left foot is furthest ahead of the right one, by its main wave.
	var wave := Vector2.ZERO
	for i in N:
		var ahead: float = joints[i].LeftFoot.z - joints[i].RightFoot.z
		var angle := TAU * reached[i] / reached[N]
		wave += Vector2(cos(angle), sin(angle)) * ahead * (reached[i + 1] - reached[i])
	var shift := fposmod(wave.angle() / TAU, 1.0)
	var out := []
	var times := []
	var shown := [] # Source sample shown by each key.
	var sway := 0.0
	for pose: Dictionary in poses:
		sway += pose["@"].x / poses.size()
	for k in CYCLE_KEYS + 1:
		var phase := fposmod(float(k % CYCLE_KEYS) / CYCLE_KEYS + shift, 1.0) * reached[N]
		var i := reached.bsearch(phase, false) - 1
		i = clampi(i, 0, N - 1)
		var at := (i + clampf((phase - reached[i]) / (reached[i + 1] - reached[i]), 0.0, 1.0)) / N
		var pose := _pose(source, source.length * at)
		pose["@"] = Vector3(pose["@"].x - sway, pose["@"].y + hop * (1.0 - planted[i]) / _scale, pose["@"].z - poses[0]["@"].z - travel / _scale * at)
		out.append(pose)
		shown.append(i)
		times.append(float(k) / CYCLE_KEYS)
	_centre(out)
	_lift_above_ground(out, times)
	var clip := _write(out, times, 1.0)
	# The body must cover exactly what a planted foot sweeps backwards under it.
	var swept := 0.0
	var counted := 0
	for k in CYCLE_KEYS:
		var here := _joints(out[k])
		var next := _joints(out[k + 1])
		for side: String in ["Left", "Right"]:
			if foot_down[side][shown[k]] and foot_down[side][shown[(k + 1) % CYCLE_KEYS]]:
				var part := side + ("Toes" if here[side + "Toes"].y < 0.03 else "Foot")
				swept += (here[part].z - next[part].z) * CYCLE_KEYS
				counted += 1
	var stride := swept / counted
	clip.set_meta("stride", stride / _joints({}).LeftUpperLeg.y)
	print("%-12s one natural cycle is %.2f m in %.2f s; now %.2f m, a foot is down %.0f%% of the time" % [move, travel, source.length, stride, 100.0 * _mean(planted)])
	return clip


func _centre(poses: Array) -> void:
	var middle := 0.0
	for k in poses.size() - 1:
		middle += poses[k]["@"].z / (poses.size() - 1)
	for pose: Dictionary in poses:
		pose["@"].z -= middle


func _blurred(values: PackedFloat32Array, reach: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in values.size():
		var sum := 0.0
		for d in range(-reach, reach + 1):
			sum += values[posmod(i + d, values.size())]
		out.append(sum / (2 * reach + 1))
	return out


func _mean(values: PackedFloat32Array) -> float:
	var sum := 0.0
	for value in values:
		sum += value
	return sum / values.size()


# --- Upper body only -----------------------------------------------------------------------------------

## The same move without hips and legs. The turn the hips would have made goes into the spine,
## spread over its three joints, so a swing still points the right way while the legs run.
func _upper(clip: Animation) -> Animation:
	var out := clip.duplicate(true) as Animation
	var hips := out.find_track("%GeneralSkeleton:Hips", Animation.TYPE_ROTATION_3D)
	var spine := []
	for bone: String in ["Spine", "Chest", "UpperChest"]:
		spine.append(out.find_track("%GeneralSkeleton:" + bone, Animation.TYPE_ROTATION_3D))
	if hips != -1 and -1 not in spine:
		var keys := maxi(2, ceili(clip.length * FPS) + 1)
		var turned := [[], [], []]
		for k in keys:
			var time := minf(k / FPS, clip.length)
			var turn := clip.rotation_track_interpolate(hips, time).normalized()
			if turn.w < 0.0:
				turn = -turn
			var angle := rad_to_deg(turn.get_angle())
			if angle > MAX_SPINE_TURN_DEG:
				turn = Quaternion.IDENTITY.slerp(turn, MAX_SPINE_TURN_DEG / angle)
			var plain := Quaternion.IDENTITY
			var done := Quaternion.IDENTITY
			for i in 3:
				plain = plain * clip.rotation_track_interpolate(spine[i], time)
				var want := Quaternion.IDENTITY.slerp(turn, (i + 1) / 3.0) * plain
				turned[i].append((done.inverse() * want).normalized())
				done = want
		for i in 3:
			for k in range(out.track_get_key_count(spine[i]) - 1, -1, -1):
				out.track_remove_key(spine[i], k)
			for k in keys:
				out.rotation_track_insert_key(spine[i], minf(k / FPS, clip.length), turned[i][k])
	for track in range(out.get_track_count() - 1, -1, -1):
		if out.track_get_type(track) != Animation.TYPE_ROTATION_3D or String(out.track_get_path(track).get_concatenated_subnames()) not in UPPER_BODY:
			out.remove_track(track)
	return out

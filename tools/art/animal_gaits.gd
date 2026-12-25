extends SceneTree
## Builds characters/animals/gaits.res: every animal's walk and run, matched to how fast it moves,
## its attack cut so the game can time the snap, and a flinch for animals that came without one.
##
## The clips inside the animal files were made for bodies of other sizes, so the animals glide while
## their legs shuffle. Here every leg is re-timed from its hip: while its paw is down it sweeps back
## at one steady speed, the same for all four, wide enough for the animal's speed in
## data/world_rules.json. The rest of the step keeps its own shape. Each clip remembers the ground
## speed it shows ("natural_mps", for an animal of normal size), and the game plays it faster or
## slower to match. Animals stroll home a little quicker than their walk shows.
##
## Run after animals_blender.py or after changing an animal's speed:
##   godot --headless --path <project> -s <this file>

const LIBRARY := "res://characters/animals/gaits.res"
const KEYS := 48
## Running at full speed takes about this many steps a second. Small animals need more.
const RUN_STEPS_PER_S := 2.8
## How far a leg swings from straight down: always this far in a walk, at most this far in a run.
## The lizards' legs are so short that they swing further, and they throw their back and tail from
## side to side as well.
const SWING_DEG := {"walk": 27.0, "run": 42.0}
const LOW_SWING_DEG := {"walk": 40.0, "run": 56.0}
const LOW_BODY_WAVE := {"walk": 1.4, "run": 2.6}
## Share of a running step in which a paw may be down. Less makes longer leaps.
const RUN_PAW_DOWN := 0.25
## Attack clips start this long before the snap, which is marked "impact".
const ATTACK_RUN_UP := 0.42


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var rules: Dictionary = (load("res://data/world_rules.json") as JSON).data.wildlife
	var library := AnimationLibrary.new()
	for id: String in rules.species:
		var species: Dictionary = rules.species[id]
		var model := (load(species.model) as PackedScene).instantiate() as Node3D
		root.add_child(model)
		var player := model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		var skeleton := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var attack := _attack(player, skeleton)
		library.add_animation(id + "_attack", attack)
		if not player.has_animation("hit"):
			library.add_animation(id + "_hit", _flinch(player, skeleton))
		print("%-17s bite lands %.2f s into %.2f s" % [id, attack.get_marker_time("impact"), attack.length])
		for gait: String in ["walk", "run"] if not species.has("fly_height_m") else []:
			var source := player.get_animation(gait)
			var legs := _legs(skeleton, source)
			var low := skeleton.find_bone("tail_6") != -1 # The lizards.
			var clip := source.duplicate(true) as Animation
			clip.loop_mode = Animation.LOOP_LINEAR
			var trial := "trial_" + gait
			player.get_animation_library("").add_animation(trial, clip)
			if gait == "run":
				_leap(player, skeleton, trial, clip, legs)
			var shown := _plant(player, skeleton, trial, clip, legs, INF if gait == "walk" else float(species.speed) / (RUN_STEPS_PER_S * clip.length),
					(LOW_SWING_DEG if low else SWING_DEG)[gait])
			if low:
				_wave(clip, LOW_BODY_WAVE[gait])
			player.get_animation_library("").remove_animation(trial)
			clip.set_meta("natural_mps", shown)
			library.add_animation("%s_%s" % [id, gait], clip)
			print("%-17s %-4s shows %.2f m/s in %.2f s steps" % [id, gait, shown, clip.length])
		model.queue_free()
		await process_frame
	print("saved: ", error_string(ResourceSaver.save(library, LIBRARY, ResourceSaver.FLAG_COMPRESS)), ", ", FileAccess.get_file_as_bytes(LIBRARY).size() / 1024, " KB")
	quit()


## The attack from shortly before the head reaches furthest forward.
func _attack(player: AnimationPlayer, skeleton: Skeleton3D) -> Animation:
	var source := player.get_animation("attack")
	var snap := 0.0
	var furthest := -INF
	for i in KEYS + 1:
		var at := source.length * i / KEYS
		_show(player, "attack", at)
		var reach := -INF
		for bone in skeleton.get_bone_count():
			if "head" in String(skeleton.get_bone_name(bone)) or "mouth" in String(skeleton.get_bone_name(bone)):
				reach = maxf(reach, (skeleton.global_transform * skeleton.get_bone_global_pose(bone)).origin.z)
		if reach > furthest + 0.001 and at > 0.15:
			furthest = reach
			snap = at
	var start := maxf(0.0, snap - ATTACK_RUN_UP)
	var clip := source.duplicate(true) as Animation
	for track in clip.get_track_count():
		var kind := clip.track_get_type(track)
		var times := [0.0]
		for k in source.track_get_key_count(track):
			if source.track_get_key_time(track, k) > start + 0.001:
				times.append(source.track_get_key_time(track, k) - start)
		for k in range(clip.track_get_key_count(track) - 1, -1, -1):
			clip.track_remove_key(track, k)
		for at: float in times:
			match kind:
				Animation.TYPE_ROTATION_3D: clip.rotation_track_insert_key(track, at, source.rotation_track_interpolate(track, start + at))
				Animation.TYPE_POSITION_3D: clip.position_track_insert_key(track, at, source.position_track_interpolate(track, start + at))
				Animation.TYPE_SCALE_3D: clip.scale_track_insert_key(track, at, source.scale_track_interpolate(track, start + at))
	clip.length = source.length - start
	clip.loop_mode = Animation.LOOP_NONE
	clip.add_marker("impact", snap - start)
	return clip


## A quick recoil through the neck and head, from the standing pose.
func _flinch(player: AnimationPlayer, skeleton: Skeleton3D) -> Animation:
	var clip := player.get_animation("idle").duplicate(true) as Animation
	clip.length = 0.38
	clip.loop_mode = Animation.LOOP_NONE
	_show(player, "idle", 0.0)
	var to_world := skeleton.global_transform.basis.get_rotation_quaternion()
	for track in range(clip.get_track_count() - 1, -1, -1):
		var bone_name := String(clip.track_get_path(track).get_concatenated_subnames())
		var bone := skeleton.find_bone(bone_name)
		var kind := clip.track_get_type(track)
		if bone == -1 or kind not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D]:
			clip.remove_track(track)
			continue
		var turned := kind == Animation.TYPE_ROTATION_3D
		var still: Variant = clip.rotation_track_interpolate(track, 0.0) if turned else clip.position_track_interpolate(track, 0.0)
		for k in range(clip.track_get_key_count(track) - 1, -1, -1):
			clip.track_remove_key(track, k)
		var recoil := {"head": Vector2(-24, 14), "spine_4": Vector2(-9, 6), "spine_5": Vector2(-9, 6), "neck": Vector2(-9, 6), "spine_2": Vector2(5, 5)}
		if turned and recoil.has(bone_name):
			var above := to_world * skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis.get_rotation_quaternion()
			var push: Vector2 = recoil[bone_name]
			var jerk := Quaternion(Vector3.RIGHT, deg_to_rad(push.x)) * Quaternion(Vector3.UP, deg_to_rad(push.y))
			var hurt := (above.inverse() * jerk * above * (still as Quaternion)).normalized()
			clip.rotation_track_insert_key(track, 0.0, still)
			clip.rotation_track_insert_key(track, 0.08, hurt)
			clip.rotation_track_insert_key(track, 0.16, (still as Quaternion).slerp(hurt, 0.7))
			clip.rotation_track_insert_key(track, 0.38, still)
		elif turned:
			clip.rotation_track_insert_key(track, 0.0, still)
		else:
			clip.position_track_insert_key(track, 0.0, still)
	return clip


## Each leg: its paw (the last bone), the joint it swings from and the joint that keeps the paw level.
func _legs(skeleton: Skeleton3D, clip: Animation) -> Array[Dictionary]:
	var legs: Array[Dictionary] = []
	for bone in skeleton.get_bone_count():
		var bone_name := String(skeleton.get_bone_name(bone))
		if not (bone_name.begins_with("front_") or bone_name.begins_with("back_")) or not skeleton.get_bone_children(bone).is_empty() or "knee" in bone_name:
			continue
		var top := -1
		var level := -1
		var up := skeleton.get_bone_parent(bone)
		while up != -1:
			var up_name := String(skeleton.get_bone_name(up))
			if not (up_name.begins_with("front_") or up_name.begins_with("back_")):
				break
			var turns := _turns(clip, up_name)
			if turns > 15.0:
				top = up
				if level == -1:
					level = up
			up = skeleton.get_bone_parent(up)
		if top != -1 and level != top:
			legs.append({"paw": bone, "top": top, "level": level})
	return legs


func _turns(clip: Animation, bone_name: String) -> float:
	var most := 0.0
	for track in clip.get_track_count():
		if clip.track_get_type(track) == Animation.TYPE_ROTATION_3D and String(clip.track_get_path(track).get_concatenated_subnames()) == bone_name:
			var first := clip.rotation_track_interpolate(track, 0.0)
			for i in KEYS:
				most = maxf(most, rad_to_deg(first.angle_to(clip.rotation_track_interpolate(track, clip.length * i / KEYS))))
	return most


func _show(player: AnimationPlayer, clip_name: String, at: float) -> void:
	player.play(clip_name)
	player.seek(at, true)
	player.pause()


## Shortens the time each paw is down, so the animal leaps from step to step instead of shuffling.
func _leap(player: AnimationPlayer, skeleton: Skeleton3D, clip_name: String, clip: Animation, legs: Array[Dictionary]) -> void:
	var frames := _paws(player, skeleton, clip_name, clip, legs)
	for l in legs.size():
		var step := _paw_down(frames, l)
		var keys := int(RUN_PAW_DOWN * KEYS)
		if step.keys <= keys:
			continue
		var first: int = step.first + (step.keys - keys) / 2 # Still centred on the same beat.
		var bone: int = legs[l].paw
		while bone != -1 and (String(skeleton.get_bone_name(bone)).begins_with("front_") or String(skeleton.get_bone_name(bone)).begins_with("back_")):
			var track := clip.find_track(NodePath("%s:%s" % [_skeleton_path(clip), skeleton.get_bone_name(bone)]), Animation.TYPE_ROTATION_3D)
			if track != -1:
				var turns: Array[Quaternion] = []
				turns.resize(KEYS)
				for n in KEYS:
					var from: float = float(n) * step.keys / keys if n <= keys else step.keys + float(n - keys) * (KEYS - step.keys) / (KEYS - keys)
					turns[(first + n) % KEYS] = clip.rotation_track_interpolate(track, fposmod((step.first + from) / KEYS, 1.0) * clip.length)
				_replace(clip, skeleton.get_bone_name(bone), turns)
			bone = skeleton.get_bone_parent(bone)


func _skeleton_path(clip: Animation) -> String:
	return String(clip.track_get_path(0).get_concatenated_names())


## Re-times each leg so its paw, while down, moves back at `speed` or as fast as the leg can reach.
## Returns the ground speed the finished clip shows.
func _plant(player: AnimationPlayer, skeleton: Skeleton3D, clip_name: String, clip: Animation, legs: Array[Dictionary], speed: float, most_deg: float) -> float:
	var to_world := skeleton.global_transform.basis.get_rotation_quaternion()
	var side := (to_world.inverse() * Vector3.RIGHT).normalized() # The body's sideways axis, in the skeleton's space.
	var frames := _paws(player, skeleton, clip_name, clip, legs)
	# When each paw is down, and how fast the slowest leg allows.
	var steps := []
	for l in legs.size():
		var step := _paw_down(frames, l)
		var reach_most: float = sin(deg_to_rad(most_deg)) * step.length
		speed = minf(speed, 2.0 * reach_most / (step.keys * clip.length / KEYS))
		steps.append(step)
	for l in legs.size():
		var step: Dictionary = steps[l]
		var sweep: float = speed * step.keys * clip.length / KEYS
		# Centred where the leg already stood, but never past its reach.
		var room: float = sin(deg_to_rad(most_deg)) * step.length - sweep * 0.5
		var middle := clampf(step.middle, -room, room)
		var top_keys: Array[Quaternion] = []
		var level_keys: Array[Quaternion] = []
		top_keys.resize(KEYS)
		level_keys.resize(KEYS)
		var lifts: float = frames[(step.first + step.keys) % KEYS][l].reach
		var lands: float = frames[step.first][l].reach
		for n in KEYS:
			var i: int = (step.first + n) % KEYS
			var f: Dictionary = frames[i][l]
			var reach := 0.0
			if n <= step.keys:
				reach = middle + sweep * (0.5 - float(n) / step.keys)
			else: # In the air: the original path, moved to start and end where the paw now does.
				var share := smoothstep(0.0, 1.0, float(n - step.keys) / (KEYS - step.keys))
				reach = f.reach + lerpf(middle - sweep * 0.5 - lifts, middle + sweep * 0.5 - lands, share)
			var now := asin(clampf(f.reach / f.length, -1.0, 1.0))
			var then := asin(clampf(reach / f.length, -0.95, 0.95))
			var extra := Quaternion(side, now - then) # Turning about +X by a negative angle swings the paw forward.
			top_keys[i] = (f.parent.inverse() * extra * f.top_turn).normalized()
			level_keys[i] = ((extra * f.above_level).inverse() * f.level_turn).normalized()
		_replace(clip, skeleton.get_bone_name(legs[l].top), top_keys)
		_replace(clip, skeleton.get_bone_name(legs[l].level), level_keys)
	return speed


## Where every paw is, and how its leg's joints are turned, through one cycle.
func _paws(player: AnimationPlayer, skeleton: Skeleton3D, clip_name: String, clip: Animation, legs: Array[Dictionary]) -> Array:
	var frames := []
	for i in KEYS:
		_show(player, clip_name, clip.length * i / KEYS)
		var frame := []
		for leg in legs:
			var paw: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(leg.paw)).origin
			var top: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(leg.top)).origin
			frame.append({"reach": paw.z - top.z, "high": paw.y, "length": Vector2(paw.z - top.z, top.y - paw.y).length(),
					"parent": skeleton.get_bone_global_pose(skeleton.get_bone_parent(leg.top)).basis.get_rotation_quaternion(),
					"top_turn": skeleton.get_bone_global_pose(leg.top).basis.get_rotation_quaternion(),
					"above_level": skeleton.get_bone_global_pose(skeleton.get_bone_parent(leg.level)).basis.get_rotation_quaternion(),
					"level_turn": skeleton.get_bone_global_pose(leg.level).basis.get_rotation_quaternion()})
		frames.append(frame)
	return frames


## The longest stretch in which a paw is near the ground and moving back under the body.
func _paw_down(frames: Array, l: int) -> Dictionary:
	var low := INF
	var high := -INF
	for frame: Array in frames:
		low = minf(low, frame[l].high)
		high = maxf(high, frame[l].high)
	var best := {"first": 0, "keys": 0}
	for first in KEYS:
		var keys := 0
		while keys < KEYS - 4:
			var here: Dictionary = frames[(first + keys) % KEYS][l]
			var next: Dictionary = frames[(first + keys + 1) % KEYS][l]
			if here.high > low + (high - low) * 0.35 or next.reach > here.reach + 0.0005:
				break
			keys += 1
		if keys > best.keys:
			best = {"first": first, "keys": keys}
	var middle := 0.0
	var length := INF
	for n in best.keys + 1:
		var here: Dictionary = frames[(best.first + n) % KEYS][l]
		middle += here.reach / (best.keys + 1)
		length = minf(length, here.length)
	best.middle = middle
	best.length = length
	return best


## Makes the side-to-side wave through the back and tail `stronger` times as wide.
func _wave(clip: Animation, stronger: float) -> void:
	for track in clip.get_track_count():
		var bone_name := String(clip.track_get_path(track).get_concatenated_subnames())
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D or not (bone_name.begins_with("tail_") or bone_name.begins_with("spine_")):
			continue
		var middle := clip.rotation_track_interpolate(track, 0.0)
		for k in range(1, KEYS):
			var turn := clip.rotation_track_interpolate(track, clip.length * k / KEYS)
			middle = middle.slerp(turn, 1.0 / (k + 1))
		for k in clip.track_get_key_count(track):
			var away: Quaternion = middle.inverse() * (clip.track_get_key_value(track, k) as Quaternion)
			clip.track_set_key_value(track, k, (middle * Quaternion.IDENTITY.slerpni(away, stronger)).normalized())


func _replace(clip: Animation, bone_name: String, keys: Array[Quaternion]) -> void:
	for track in clip.get_track_count():
		if clip.track_get_type(track) != Animation.TYPE_ROTATION_3D or String(clip.track_get_path(track).get_concatenated_subnames()) != bone_name:
			continue
		for k in range(clip.track_get_key_count(track) - 1, -1, -1):
			clip.track_remove_key(track, k)
		for k in KEYS + 1:
			clip.rotation_track_insert_key(track, clip.length * k / KEYS, keys[k % KEYS])
		return

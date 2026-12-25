extends RefCounted
## Stand-in body and animations used until a warrior's .glb exists. It has the same bones and
## animation names as the real models, so gameplay code does not care which one is loaded.

const GameData := preload("res://systems/game_data.gd")
const BoneValidator := preload("res://characters/bone_validator.gd")

const CATEGORY_COLORS := {
	"fang": Color("#c8743a"), "claw": Color("#7d6a58"), "wing": Color("#d6cfb8"),
	"horn": Color("#6f7682"), "venom": Color("#6f9440"), "pack": Color("#9a8f86"),
}
const RARITY_COLORS := {
	"common": Color("#b8bcc2"), "rare": Color("#3f8fe0"), "epic": Color("#a24be0"), "legendary": Color("#f0a92c"),
}
## bone -> [box size, offset from the joint, uses the rarity colour]
const PARTS := {
	"Hips": [Vector3(0.32, 0.20, 0.21), Vector3(0, 0.02, 0), true],
	"Spine": [Vector3(0.29, 0.20, 0.19), Vector3(0, 0.07, 0), false],
	"Chest": [Vector3(0.43, 0.30, 0.25), Vector3(0, 0.11, 0), false],
	"Head": [Vector3(0.19, 0.25, 0.22), Vector3(0, 0.125, 0.015), false],
	"LeftUpperArm": [Vector3(0.30, 0.13, 0.13), Vector3(0.14, 0, 0), false],
	"LeftLowerArm": [Vector3(0.27, 0.10, 0.10), Vector3(0.13, 0, 0), true],
	"LeftHand": [Vector3(0.17, 0.06, 0.10), Vector3(0.08, 0, 0), false],
	"RightUpperArm": [Vector3(0.30, 0.13, 0.13), Vector3(-0.14, 0, 0), false],
	"RightLowerArm": [Vector3(0.27, 0.10, 0.10), Vector3(-0.13, 0, 0), true],
	"RightHand": [Vector3(0.17, 0.06, 0.10), Vector3(-0.08, 0, 0), false],
	"LeftUpperLeg": [Vector3(0.17, 0.44, 0.18), Vector3(0, -0.21, 0), false],
	"LeftLowerLeg": [Vector3(0.12, 0.42, 0.13), Vector3(0, -0.21, 0), false],
	"LeftFoot": [Vector3(0.11, 0.08, 0.25), Vector3(0, -0.04, 0.06), true],
	"RightUpperLeg": [Vector3(0.17, 0.44, 0.18), Vector3(0, -0.21, 0), false],
	"RightLowerLeg": [Vector3(0.12, 0.42, 0.13), Vector3(0, -0.21, 0), false],
	"RightFoot": [Vector3(0.11, 0.08, 0.25), Vector3(0, -0.04, 0.06), true],
}

## Poses are bone -> Vector2(swing about X, lift about Z) in degrees. Arms start from the
## T-pose, so -75 / +75 lift hangs the left / right arm at the side.
const STAND := {"LeftUpperArm": Vector2(0, -75), "RightUpperArm": Vector2(0, 75), "LeftLowerArm": Vector2(-15, 0), "RightLowerArm": Vector2(-15, 0)}

static var _library: AnimationLibrary


static func build(entry: Dictionary) -> Node3D:
	var model := Node3D.new()
	var skeleton := BoneValidator.build_placeholder_skeleton()
	model.add_child(skeleton)
	var body := _material(CATEGORY_COLORS[entry.category])
	var trim := _material(RARITY_COLORS[entry.rarity])
	for bone: String in PARTS:
		var part: Array = PARTS[bone]
		var attachment := BoneAttachment3D.new()
		skeleton.add_child(attachment)
		attachment.bone_name = bone
		var box := BoxMesh.new()
		box.size = part[0]
		box.material = trim if part[2] else body
		var mesh := MeshInstance3D.new()
		mesh.mesh = box
		mesh.position = part[1]
		attachment.add_child(mesh)
	return model


## Built once and shared by every placeholder warrior.
static func animations() -> AnimationLibrary:
	if _library != null:
		return _library
	_library = AnimationLibrary.new()
	_add("idle_loop", [0.0, 1.0, 2.0], [{}, {"Head": Vector2(4, 0)}, {}], true)
	# How far each gait carries the body per cycle, in leg lengths, as for the real clips.
	_add_gait("walk_loop", 1.8, 22.0, 3.0)
	_add_gait("run_loop", 3.6, 38.0, 8.0)
	_add_gait("sprint_loop", 4.8, 54.0, 18.0)
	var tuck := {"Spine": Vector2(45, 0), "Head": Vector2(25, 0), "LeftUpperLeg": Vector2(-70, 0), "RightUpperLeg": Vector2(-40, 0), "LeftLowerLeg": Vector2(95, 0), "RightLowerLeg": Vector2(80, 0)}
	_add("dodge", [0.0, 0.25, 0.6], [{}, tuck, {}])
	_add("charge", [0.0, 0.15, 0.35], [{}, tuck, {}])
	var leap := {"LeftUpperLeg": Vector2(-55, 0), "LeftLowerLeg": Vector2(75, 0), "RightUpperLeg": Vector2(-15, 0), "RightLowerLeg": Vector2(35, 0), "LeftUpperArm": Vector2(-35, -45), "RightUpperArm": Vector2(-35, 45)}
	_add("jump", [0.0, 0.25, 0.85], [{}, leap, leap])
	var drop := {"LeftUpperLeg": Vector2(-25, 0), "LeftLowerLeg": Vector2(35, 0), "RightUpperLeg": Vector2(-8, 0), "RightLowerLeg": Vector2(20, 0), "LeftUpperArm": Vector2(0, -30), "RightUpperArm": Vector2(0, 30)}
	var drop_b := {"LeftUpperLeg": Vector2(-18, 0), "LeftLowerLeg": Vector2(28, 0), "RightUpperLeg": Vector2(-12, 0), "RightLowerLeg": Vector2(26, 0), "LeftUpperArm": Vector2(0, -22), "RightUpperArm": Vector2(0, 22)}
	_add("fall_loop", [0.0, 0.5, 1.0], [drop, drop_b, drop], true)
	var crouch := {"LeftUpperLeg": Vector2(-60, 0), "RightUpperLeg": Vector2(-60, 0), "LeftLowerLeg": Vector2(95, 0), "RightLowerLeg": Vector2(95, 0), "Spine": Vector2(25, 0)}
	_add("land", [0.0, 0.1, 0.45], [{}, crouch, {}], false, [0.0, -0.22, 0.0])
	_add("atk_light_1", [0.0, 0.1, 0.2, 0.4], [{}, {"RightUpperArm": Vector2(40, 60), "Spine": Vector2(-6, 0)}, {"RightUpperArm": Vector2(-95, 80), "RightLowerArm": Vector2(0, 0), "Spine": Vector2(12, 0)}, {}])
	_add("atk_light_2", [0.0, 0.1, 0.2, 0.4], [{}, {"LeftUpperArm": Vector2(40, -60), "Spine": Vector2(-6, 0)}, {"LeftUpperArm": Vector2(-95, -80), "LeftLowerArm": Vector2(0, 0), "Spine": Vector2(12, 0)}, {}])
	_add("atk_light_3", [0.0, 0.15, 0.28, 0.55], [{}, {"RightUpperLeg": Vector2(25, 0), "Spine": Vector2(-10, 0)}, {"RightUpperLeg": Vector2(-95, 0), "Spine": Vector2(-18, 0)}, {}])
	_add("atk_heavy", [0.0, 0.3, 0.45, 0.9], [{}, {"LeftUpperArm": Vector2(-165, -75), "RightUpperArm": Vector2(-165, 75), "Spine": Vector2(-20, 0)}, {"LeftUpperArm": Vector2(-50, -75), "RightUpperArm": Vector2(-50, 75), "Spine": Vector2(45, 0)}, {}])
	_add("hit_react", [0.0, 0.08, 0.3], [{}, {"Spine": Vector2(-18, 0), "Head": Vector2(-15, 0)}, {}])
	var fallen := {"Hips": Vector2(-88, 0), "LeftUpperArm": Vector2(0, -35), "RightUpperArm": Vector2(0, 35)}
	_add("ko", [0.0, 0.5, 4.0], [{}, fallen, fallen], false, [0.0, -0.84, -0.84])
	_add("swap_in", [0.0, 0.2, 0.5], [tuck, {"LeftUpperArm": Vector2(0, 20), "RightUpperArm": Vector2(0, -20)}, {}])
	_add_breathing()
	# The attack clips reuse the stand-in's few poses.
	for alias: Array in [["bite", "atk_light_1"], ["strike", "atk_light_2"], ["slash_1", "atk_light_1"], ["slash_2", "atk_light_2"],
			["slash_3", "atk_light_3"], ["spit", "atk_light_1"], ["gust", "atk_heavy"], ["stomp", "atk_heavy"],
			["leap_strike", "atk_heavy"], ["spin", "atk_light_3"], ["throw", "atk_light_2"], ["slam", "atk_heavy"], ["volley", "atk_heavy"], ["howl", "swap_in"]]:
		_library.add_animation(alias[0], _library.get_animation(alias[1]))
	return _library


## One cycle lasts exactly a second and starts with the left leg forward, like the real clips.
static func _add_gait(animation: String, leg_lengths: float, swing: float, lean: float) -> void:
	var stride := func(s: float) -> Dictionary:
		return {
			"Spine": Vector2(lean, 0),
			"LeftUpperLeg": Vector2(-swing * s, 0), "RightUpperLeg": Vector2(swing * s, 0),
			"LeftLowerLeg": Vector2(swing * (0.4 if s > 0 else 1.0), 0), "RightLowerLeg": Vector2(swing * (1.0 if s > 0 else 0.4), 0),
			"LeftUpperArm": Vector2(swing * s, -75), "RightUpperArm": Vector2(-swing * s, 75),
			"LeftLowerArm": Vector2(-70, 0), "RightLowerArm": Vector2(-70, 0),
		}
	_add(animation, [0.0, 0.5, 1.0], [stride.call(1.0), stride.call(-1.0), stride.call(1.0)], true)
	_library.get_animation(animation).set_meta("stride", leg_lengths)


static func _add(animation_name: String, times: Array, poses: Array, looping := false, hip_drop: Array = []) -> void:
	var animation := Animation.new()
	animation.length = times[-1]
	animation.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE
	for bone: String in PARTS:
		var track := animation.add_track(Animation.TYPE_ROTATION_3D)
		animation.track_set_path(track, "Skeleton3D:" + bone)
		for i in times.size():
			var pose: Vector2 = poses[i].get(bone, STAND.get(bone, Vector2.ZERO))
			animation.rotation_track_insert_key(track, times[i], _rotation(pose))
	if not hip_drop.is_empty():
		var track := animation.add_track(Animation.TYPE_POSITION_3D)
		animation.track_set_path(track, "Skeleton3D:Hips")
		for i in times.size():
			animation.position_track_insert_key(track, times[i], BoneValidator.BIPED.Hips[1] + Vector3.UP * hip_drop[i])
	_library.add_animation(animation_name, animation)


static func _add_breathing() -> void:
	var animation := Animation.new()
	animation.length = 3.2
	animation.loop_mode = Animation.LOOP_LINEAR
	for bone: String in ["Chest", "Neck"]:
		var degrees := -3.0 if bone == "Chest" else 2.0
		var track := animation.add_track(Animation.TYPE_ROTATION_3D)
		animation.track_set_path(track, "Skeleton3D:" + bone)
		animation.rotation_track_insert_key(track, 0.0, Quaternion.IDENTITY)
		animation.rotation_track_insert_key(track, 1.4, _rotation(Vector2(degrees, 0)))
		animation.rotation_track_insert_key(track, 3.2, Quaternion.IDENTITY)
	_library.add_animation("breathing_add", animation)


static func _rotation(pose: Vector2) -> Quaternion:
	return Quaternion(Vector3.RIGHT, deg_to_rad(pose.x)) * Quaternion(Vector3.BACK, deg_to_rad(pose.y))


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	return material

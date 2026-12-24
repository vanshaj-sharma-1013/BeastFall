extends RefCounted
## Checks that a warrior model follows the shared biped rig: required bones, hierarchy,
## T-pose, and the expected animations. Bone names follow Godot's SkeletonProfileHumanoid.
## Tail bones are neither required nor rejected.

const GameData := preload("res://systems/game_data.gd")

## bone -> [parent, T-pose offset from the parent in metres]. The offsets also build the
## placeholder rig, which stands 7.5 heads tall.
const BIPED := {
	"Hips": ["", Vector3(0.0, 0.98, 0.0)],
	"Spine": ["Hips", Vector3(0.0, 0.13, 0.0)],
	"Chest": ["Spine", Vector3(0.0, 0.17, 0.0)],
	"Neck": ["Chest", Vector3(0.0, 0.26, 0.0)],
	"Head": ["Neck", Vector3(0.0, 0.085, 0.0)],
	"LeftUpperArm": ["Chest", Vector3(0.20, 0.19, 0.0)],
	"LeftLowerArm": ["LeftUpperArm", Vector3(0.30, 0.0, 0.0)],
	"LeftHand": ["LeftLowerArm", Vector3(0.27, 0.0, 0.0)],
	"RightUpperArm": ["Chest", Vector3(-0.20, 0.19, 0.0)],
	"RightLowerArm": ["RightUpperArm", Vector3(-0.30, 0.0, 0.0)],
	"RightHand": ["RightLowerArm", Vector3(-0.27, 0.0, 0.0)],
	"LeftUpperLeg": ["Hips", Vector3(0.11, -0.05, 0.0)],
	"LeftLowerLeg": ["LeftUpperLeg", Vector3(0.0, -0.43, 0.0)],
	"LeftFoot": ["LeftLowerLeg", Vector3(0.0, -0.42, 0.0)],
	"RightUpperLeg": ["Hips", Vector3(-0.11, -0.05, 0.0)],
	"RightLowerLeg": ["RightUpperLeg", Vector3(0.0, -0.43, 0.0)],
	"RightFoot": ["RightLowerLeg", Vector3(0.0, -0.42, 0.0)],
}
const T_POSE_TOLERANCE_DEG := 12.0


## Returns {"ok", "errors": Array[String], "warnings": Array[String]}.
static func validate_skeleton(skeleton: Skeleton3D) -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []
	if skeleton == null:
		return {"ok": false, "errors": ["no Skeleton3D found"], "warnings": warnings}
	for bone: String in BIPED:
		var index := skeleton.find_bone(bone)
		if index == -1:
			errors.append("missing bone: %s" % bone)
			continue
		var parent: String = BIPED[bone][0]
		if not parent.is_empty() and skeleton.find_bone(parent) != -1 and not _is_descendant(skeleton, index, parent):
			errors.append("%s is not below %s" % [bone, parent])
	if errors.is_empty():
		_check_t_pose(skeleton, errors)
	return {"ok": errors.is_empty(), "errors": errors, "warnings": warnings}


static func validate_animations(player: AnimationPlayer, set_name: String) -> Dictionary:
	var errors: Array[String] = []
	for animation: String in required_animations(set_name):
		if player == null or not player.has_animation(animation):
			errors.append("missing animation: %s" % animation)
	return {"ok": errors.is_empty(), "errors": errors, "warnings": [] as Array[String]}


static func required_animations(set_name: String) -> Array[String]:
	var names: Array[String] = []
	var groups: Dictionary = GameData.table("roster_manifest").animation_sets.get(set_name, {})
	for group: Array in groups.values():
		names.append_array(group)
	return names


## Validates a roster entry's model file, its sockets and animations.
static func validate_warrior(warrior_id: String) -> Dictionary:
	var entry := GameData.warrior(warrior_id)
	if entry.is_empty() or not ResourceLoader.exists(entry.glb_path):
		return {"ok": false, "errors": ["model not found: %s" % entry.get("glb_path", warrior_id)], "warnings": []}
	var model := (load(entry.glb_path) as PackedScene).instantiate()
	var skeleton := find_node_of_type(model, "Skeleton3D") as Skeleton3D
	var result := validate_skeleton(skeleton)
	for bone: String in entry.sockets.values():
		if skeleton != null and skeleton.find_bone(bone) == -1:
			result.errors.append("socket bone missing: %s" % bone)
	# Animations may live in a shared library, so their absence is only a warning.
	var player := find_node_of_type(model, "AnimationPlayer") as AnimationPlayer
	result.warnings.append_array(validate_animations(player, entry.animation_set).errors)
	result.ok = result.errors.is_empty()
	model.free()
	return result


static func find_node_of_type(root: Node, type: String) -> Node:
	if root.is_class(type):
		return root
	for child in root.get_children():
		var found := find_node_of_type(child, type)
		if found != null:
			return found
	return null


static func build_placeholder_skeleton() -> Skeleton3D:
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	for bone: String in BIPED:
		var index := skeleton.add_bone(bone)
		var parent: String = BIPED[bone][0]
		if not parent.is_empty():
			skeleton.set_bone_parent(index, skeleton.find_bone(parent))
		skeleton.set_bone_rest(index, Transform3D(Basis.IDENTITY, BIPED[bone][1]))
	skeleton.reset_bone_poses()
	return skeleton


static func _is_descendant(skeleton: Skeleton3D, index: int, ancestor: String) -> bool:
	var current := skeleton.get_bone_parent(index)
	while current != -1:
		if skeleton.get_bone_name(current) == ancestor:
			return true
		current = skeleton.get_bone_parent(current)
	return false


static func _check_t_pose(skeleton: Skeleton3D, errors: Array[String]) -> void:
	var left := _direction(skeleton, "LeftUpperArm", "LeftHand")
	var right := _direction(skeleton, "RightUpperArm", "RightHand")
	for arm: Array in [["left", left], ["right", right]]:
		var tilt := absf(rad_to_deg(asin(clampf((arm[1] as Vector3).y, -1.0, 1.0))))
		if tilt > T_POSE_TOLERANCE_DEG:
			errors.append("not a T-pose: %s arm is %d degrees off horizontal" % [arm[0], roundi(tilt)])
	if left.dot(right) > -0.9:
		errors.append("not a T-pose: arms do not point in opposite directions")
	for side: String in ["Left", "Right"]:
		var leg := _direction(skeleton, side + "UpperLeg", side + "Foot")
		if rad_to_deg(leg.angle_to(Vector3.DOWN)) > T_POSE_TOLERANCE_DEG * 1.5:
			errors.append("not a T-pose: %s leg is not vertical" % side.to_lower())


static func _direction(skeleton: Skeleton3D, from: String, to: String) -> Vector3:
	var a := skeleton.get_bone_global_rest(skeleton.find_bone(from)).origin
	var b := skeleton.get_bone_global_rest(skeleton.find_bone(to)).origin
	return a.direction_to(b)

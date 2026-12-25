extends SceneTree
## Bone maps: Mixamo, Mesh2Motion (Unreal-style names) and our own humanoid rig (names already match the profile).
func _initialize() -> void:
	var profile := SkeletonProfileHumanoid.new()
	var same := BoneMap.new()
	same.profile = profile
	for name: String in ["Hips", "Spine", "Chest", "UpperChest", "Neck", "Head", "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes", "RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"]:
		same.set_skeleton_bone_name(name, name)
	print(ResourceSaver.save(same, "res://characters/animations/map_humanoid.tres"))
	var ue := BoneMap.new()
	ue.profile = profile
	var m := {"Root": "root", "Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_02", "UpperChest": "spine_03", "Neck": "neck_01", "Head": "head"}
	for side: Array in [["Left", "l"], ["Right", "r"]]:
		for pair: Array in [["Shoulder", "clavicle"], ["UpperArm", "upperarm"], ["LowerArm", "lowerarm"], ["Hand", "hand"], ["UpperLeg", "thigh"], ["LowerLeg", "calf"], ["Foot", "foot"], ["Toes", "ball"]]:
			m[side[0] + pair[0]] = "%s_%s" % [pair[1], side[1]]
	for key: String in m:
		ue.set_skeleton_bone_name(key, m[key])
	print(ResourceSaver.save(ue, "res://characters/animations/map_m2m.tres"))
	var mixamo := BoneMap.new()
	mixamo.profile = profile
	var names := {"Hips": "Hips", "Spine": "Spine", "Chest": "Spine1", "UpperChest": "Spine2", "Neck": "Neck", "Head": "Head"}
	for side: String in ["Left", "Right"]:
		for pair: Array in [["Shoulder", "Shoulder"], ["UpperArm", "Arm"], ["LowerArm", "ForeArm"], ["Hand", "Hand"], ["UpperLeg", "UpLeg"], ["LowerLeg", "Leg"], ["Foot", "Foot"], ["Toes", "ToeBase"]]:
			names[side + pair[0]] = side + pair[1]
	for key: String in names:
		mixamo.set_skeleton_bone_name(key, "mixamorig_" + names[key])
	print(ResourceSaver.save(mixamo, "res://characters/animations/map_mixamo.tres"))
	quit()

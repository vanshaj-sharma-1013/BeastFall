extends RefCounted
## Stands a warrior up straight. Some of the supplied bodies carry their shoulders behind their hips, and
## every move is recorded for a body that stands straight, so those warriors leaned back in all of them.
## This turns the spine forward once, when the model loads. The moves, the skin and the look of the head,
## arms and legs stay as they are, and it costs nothing while playing.
## How many degrees each warrior needs is "upright_deg" in data/roster_manifest.json.

## How much of the turn each part of the back has made, from the belt up to the shoulders.
const SHARE := {"Spine": 0.45, "Chest": 0.8, "UpperChest": 1.0}


static func straighten(model: Node, skeleton: Skeleton3D, degrees: float) -> void:
	if skeleton == null or is_zero_approx(degrees):
		return
	var turns := {}
	for bone: String in SHARE:
		var index := skeleton.find_bone(bone)
		if index == -1:
			continue
		var facing := skeleton.get_bone_global_rest(index).basis.orthonormalized()
		turns[bone] = facing.inverse() * Basis(Vector3.RIGHT, deg_to_rad(degrees * SHARE[bone])) * facing
	for bone: String in turns: # What hangs on the back moves along: the next joint, the neck, the shoulders.
		for child in skeleton.get_bone_children(skeleton.find_bone(bone)):
			var rest := skeleton.get_bone_rest(child)
			rest.origin = turns[bone] * rest.origin
			skeleton.set_bone_rest(child, rest)
			skeleton.set_bone_pose_position(child, rest.origin)
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.skin == null:
			continue
		var skin := mesh.skin.duplicate() as Skin # The file's own one is shared.
		for bind in skin.get_bind_count():
			var bone := skin.get_bind_name(bind)
			if bone.is_empty() and skin.get_bind_bone(bind) >= 0:
				bone = skeleton.get_bone_name(skin.get_bind_bone(bind))
			if turns.has(String(bone)):
				skin.set_bind_pose(bind, Transform3D(turns[String(bone)], Vector3.ZERO) * skin.get_bind_pose(bind))
		mesh.skin = skin

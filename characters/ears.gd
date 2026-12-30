extends RefCounted
## Gives a warrior ears that can move. The supplied models are one skin without ear bones, so this adds two
## bones to the head and hands them the skin of the ears. At rest the model looks exactly as supplied.

const BONES := ["LeftEar", "RightEar"]


## `spec` is the "ears" of a warrior in data/lobby_poses.json: where the left ear starts ("base") and ends
## ("tip") in metres from the head's joint, and how wide it is ("radius"). The right one mirrors it.
static func attach(model: Node, skeleton: Skeleton3D, spec: Dictionary) -> bool:
	var body := model.find_child("Body", true, false) as MeshInstance3D
	var head := skeleton.find_bone("Head")
	if spec.is_empty() or body == null or body.skin == null or head == -1 or skeleton.find_bone(BONES[0]) != -1:
		return false
	var head_bind := -1
	for bind in body.skin.get_bind_count():
		if body.skin.get_bind_name(bind) == &"Head" or body.skin.get_bind_bone(bind) == head:
			head_bind = bind
	if head_bind == -1:
		return false
	var facing := skeleton.get_bone_global_rest(head).basis.inverse() # The model's axes, as the head's joint sees them.
	var skin := body.skin.duplicate() as Skin
	var to_head := skin.get_bind_pose(head_bind)
	var first := skin.get_bind_count()
	for side in 2:
		var place := Transform3D(facing, facing * (_vector(spec.base) * Vector3(1.0 if side == 0 else -1.0, 1.0, 1.0)))
		var bone := skeleton.add_bone(BONES[side])
		skeleton.set_bone_parent(bone, head)
		skeleton.set_bone_rest(bone, place)
		skeleton.reset_bone_pose(bone)
		skin.add_named_bind(BONES[side], place.affine_inverse() * to_head)
	var material := body.get_active_material(0)
	body.mesh = _with_ears(body.mesh, Transform3D(facing.inverse(), Vector3.ZERO) * to_head, first, _vector(spec.base), _vector(spec.tip), float(spec.radius))
	body.skin = skin
	body.set_surface_override_material(0, material)
	return true


## The same mesh, with the skin of the ears tied to the two new bones: loosely at the root, fully at the tip.
static func _with_ears(mesh: Mesh, to_head: Transform3D, first: int, base: Vector3, tip: Vector3, radius: float) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var spots: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / spots.size()
	var along := tip - base
	var lowest := minf(base.y, tip.y) - radius * 1.5
	for i in spots.size():
		var spot := to_head * spots[i]
		if spot.y < lowest:
			continue
		var from_base := Vector3(absf(spot.x), spot.y, spot.z) - base
		var share := from_base.dot(along) / along.length_squared()
		var beside := (from_base - along * share).length()
		var ear := smoothstep(-0.05, 0.55, share) * (1.0 - smoothstep(radius, radius * 1.35, beside))
		if ear <= 0.0:
			continue
		var least := i * per
		for slot in per:
			if weights[i * per + slot] < weights[least]:
				least = i * per + slot
		var kept := 1.0 - weights[least]
		for slot in per:
			weights[i * per + slot] *= (1.0 - ear) / maxf(kept, 0.001)
		bones[least] = first + (0 if spot.x > 0.0 else 1)
		weights[least] = ear
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0)
	out.surface_set_material(0, mesh.surface_get_material(0))
	return out


static func _vector(numbers: Array) -> Vector3:
	return Vector3(numbers[0], numbers[1], numbers[2])

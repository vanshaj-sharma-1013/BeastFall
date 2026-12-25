extends SkeletonModifier3D
## Puts the feet on uneven ground. The clips are made for a flat floor, so on a slope one foot would
## hang in the air and the other would sink in. After each frame of animation this moves both feet by
## the difference in ground height, bends the knees to match and lowers the hips if a leg is too short.
## Only the player's own warrior uses it, to keep the cost down on phones.

## The furthest a foot is moved up or down, in metres.
const REACH := 0.45
## How far the sole may tilt with the slope.
const MAX_TILT_DEG := 35.0

## func(position: Vector3) -> float, from the world.
var ground_height := Callable()
## The warrior. Its position is the ground level the clips assume.
var body: Node3D
## 1 on the ground, 0 in the air.
var grip := 1.0
## 0 standing to 1 running. A runner's hips stay steady instead of dipping with every step.
var moving := 0.0

var _legs: Array[Dictionary] = []
var _hips := -1
var _drop := 0.0


## Returns false when the skeleton lacks the bones it needs.
func prepare(skeleton: Skeleton3D) -> bool:
	_legs.clear()
	_hips = skeleton.find_bone("Hips")
	for side: String in ["Left", "Right"]:
		var leg := {"thigh": skeleton.find_bone(side + "UpperLeg"), "shin": skeleton.find_bone(side + "LowerLeg"), "foot": skeleton.find_bone(side + "Foot"),
				"rise": 0.0, "tilt": Quaternion.IDENTITY}
		if -1 in leg.values():
			return false
		_legs.append(leg)
	return _hips != -1


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or body == null or not ground_height.is_valid() or _legs.is_empty() or grip <= 0.01:
		return
	var to_world := skeleton.global_transform
	var to_skeleton := to_world.affine_inverse()
	var up := (to_skeleton.basis * Vector3.UP).normalized()
	var floor_y := body.global_position.y
	var quick := 1.0 - exp(-22.0 * delta)
	var lowest := 0.0
	for leg: Dictionary in _legs:
		var ankle: Transform3D = skeleton.get_bone_global_pose(leg.foot)
		leg.ankle = ankle
		var at := to_world * ankle.origin
		var here: float = ground_height.call(at)
		leg.rise = lerpf(leg.rise, clampf(here - floor_y, -REACH, REACH), quick)
		# Slope under the foot, from the ground a little ahead and to the side.
		var slope := Vector3(here - float(ground_height.call(at + Vector3(0.12, 0, 0))), 0.12, here - float(ground_height.call(at + Vector3(0, 0, 0.12)))).normalized()
		var tilt := Quaternion(Vector3.UP, slope)
		if rad_to_deg(tilt.get_angle()) > MAX_TILT_DEG:
			tilt = Quaternion.IDENTITY.slerp(tilt, MAX_TILT_DEG / rad_to_deg(tilt.get_angle()))
		leg.tilt = leg.tilt.slerp(tilt, quick)
		lowest = minf(lowest, leg.rise)
	_drop = lerpf(_drop, lowest * lerpf(1.0, 0.35, moving), 1.0 - exp(-12.0 * delta))
	var hips := skeleton.get_bone_pose_position(_hips)
	skeleton.set_bone_pose_position(_hips, hips + up * _drop * grip)
	for leg: Dictionary in _legs:
		_reach(skeleton, leg, leg.ankle.origin + up * leg.rise * grip, to_world.basis.get_rotation_quaternion())


## Two-bone leg: turns thigh and shin so the ankle lands on `target`, keeping the knee's direction.
func _reach(skeleton: Skeleton3D, leg: Dictionary, target: Vector3, turned: Quaternion) -> void:
	var thigh: Transform3D = skeleton.get_bone_global_pose(leg.thigh)
	var shin: Transform3D = skeleton.get_bone_global_pose(leg.shin)
	var foot: Transform3D = skeleton.get_bone_global_pose(leg.foot)
	var a := thigh.origin
	var b := shin.origin
	var c := foot.origin
	var upper := a.distance_to(b)
	var lower := b.distance_to(c)
	var span := clampf(a.distance_to(target), absf(upper - lower) + 0.01, (upper + lower) * 0.998)
	var to_foot := (c - a).normalized()
	var axis := (c - a).cross(b - a)
	axis = axis.normalized() if axis.length() > 0.0005 else -thigh.basis.x.normalized()
	var hip_now := acos(clampf(to_foot.dot((b - a).normalized()), -1.0, 1.0))
	var knee_now := acos(clampf((a - b).normalized().dot((c - b).normalized()), -1.0, 1.0))
	var hip_new := acos(clampf((upper * upper + span * span - lower * lower) / (2.0 * upper * span), -1.0, 1.0))
	var knee_new := acos(clampf((upper * upper + lower * lower - span * span) / (2.0 * upper * lower), -1.0, 1.0))
	var bend := Quaternion(axis, hip_new - hip_now)
	var fold := Quaternion(axis, knee_new - knee_now)
	var aim := Quaternion(to_foot, (target - a).normalized())
	var thigh_turn := aim * bend * thigh.basis.get_rotation_quaternion()
	var shin_turn := aim * bend * fold * shin.basis.get_rotation_quaternion()
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(leg.thigh)).basis.get_rotation_quaternion()
	# The sole tilts with the ground; `turned` brings the world slope into the skeleton's own space.
	var tilt: Quaternion = turned.inverse() * Quaternion.IDENTITY.slerp(leg.tilt, grip) * turned
	var foot_turn := tilt * foot.basis.get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(leg.thigh, (parent.inverse() * thigh_turn).normalized())
	skeleton.set_bone_pose_rotation(leg.shin, (thigh_turn.inverse() * shin_turn).normalized())
	skeleton.set_bone_pose_rotation(leg.foot, (shin_turn.inverse() * foot_turn).normalized())

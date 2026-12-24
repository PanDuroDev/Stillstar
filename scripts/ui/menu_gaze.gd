class_name MenuGaze
extends SkeletonModifier3D
## Turns the character's head, with a little of her chest and her eyes, toward the camera of
## an open menu or toward the entry that the player touches, as far as a neck goes without
## strain. It is added for the portrait and freed with it.

const BONES := {&"J_Bip_C_UpperChest": 0.12, &"J_Bip_C_Neck": 0.33, &"J_Bip_C_Head": 0.55}
const EYES: Array[StringName] = [&"J_Adj_L_FaceEye", &"J_Adj_R_FaceEye"]
## In degrees.
const FARTHEST := 58.0
const EYES_FARTHEST := 9.0
const PACE := 5.0
## The head goes to a new entry this fast; the eyes are there before it.
const FOLLOW := 7.0
const EYES_FOLLOW := 16.0

## Where she looks, in the world.
var point: Vector3

var _weight: float = 0.0
var _head_way := Vector3.ZERO
var _eye_way := Vector3.ZERO


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	_weight = lerpf(_weight, 1.0, 1.0 - exp(-PACE * delta))
	var head := skeleton.find_bone(&"J_Bip_C_Head")
	var wanted := skeleton.get_bone_global_pose(head).origin.direction_to(
		skeleton.global_transform.affine_inverse() * point
	)
	if _head_way == Vector3.ZERO:
		_head_way = wanted
		_eye_way = wanted
	_head_way = _head_way.slerp(wanted, 1.0 - exp(-FOLLOW * delta)).normalized()
	_eye_way = _eye_way.slerp(wanted, 1.0 - exp(-EYES_FOLLOW * delta)).normalized()

	var turn := Quaternion(_ahead(skeleton, head), _head_way)
	var angle := deg_to_rad(LookPose.soft_limit(rad_to_deg(turn.get_angle()), FARTHEST))
	if angle > 0.001:
		for bone_name: StringName in BONES:
			var part := Quaternion(turn.get_axis().normalized(), angle * BONES[bone_name] * _weight)
			LookPose.turn_bone(skeleton, skeleton.find_bone(bone_name), part)
	var rest := Quaternion(_ahead(skeleton, head), _eye_way)
	var roll := minf(rest.get_angle(), deg_to_rad(EYES_FARTHEST)) * _weight
	if roll > 0.001:
		for bone_name in EYES:
			var eye := skeleton.find_bone(bone_name)
			if eye >= 0:
				LookPose.turn_bone(skeleton, eye, Quaternion(rest.get_axis().normalized(), roll))


## Where the face points now. At rest the character looks along +Z of her skeleton.
func _ahead(skeleton: Skeleton3D, head: int) -> Vector3:
	var turned := skeleton.get_bone_global_pose(head).basis.orthonormalized()
	return (turned * (skeleton.get_bone_global_rest(head).basis.orthonormalized().inverse() * Vector3.BACK)).normalized()

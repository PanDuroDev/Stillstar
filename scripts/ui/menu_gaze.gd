class_name MenuGaze
extends SkeletonModifier3D
## Turns the character's neck and head toward the camera of an open menu, as far as a neck
## goes without strain. It is added for the portrait and freed with it.

const BONES := {&"J_Bip_C_Neck": 0.35, &"J_Bip_C_Head": 0.65}
const FARTHEST := deg_to_rad(42.0)
const PACE := 5.0

var eye: Node3D

var _weight: float = 0.0


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or eye == null:
		return
	_weight = lerpf(_weight, 1.0, 1.0 - exp(-PACE * delta))
	var head := skeleton.find_bone(&"J_Bip_C_Head")
	var pose := skeleton.get_bone_global_pose(head)
	# At rest the character looks along +Z of her skeleton.
	var ahead := pose.basis.orthonormalized() * (skeleton.get_bone_global_rest(head).basis.orthonormalized().inverse() * Vector3.BACK)
	var wanted := (skeleton.global_transform.affine_inverse() * eye.global_position - pose.origin).normalized()
	var turn := Quaternion(ahead.normalized(), wanted)
	var angle := minf(turn.get_angle(), FARTHEST)
	if angle < 0.001:
		return
	for bone_name: StringName in BONES:
		var bone := skeleton.find_bone(bone_name)
		var share: float = BONES[bone_name]
		var part := Quaternion(turn.get_axis().normalized(), angle * share * _weight)
		var now := skeleton.get_bone_global_pose(bone)
		skeleton.set_bone_global_pose(bone, Transform3D(Basis(part) * now.basis, now.origin))

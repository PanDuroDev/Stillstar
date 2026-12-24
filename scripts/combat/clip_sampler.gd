class_name ClipSampler
extends RefCounted
## Reads where a bone is at any moment of a clip, without playing it. Strikes use it to
## follow the blade between physics ticks, so no frame rate lets a fast cut skip a target.

const FRAME_RATE := 60.0

var _animation: Animation
var _rests: Array[Transform3D] = []
var _rotations := PackedInt32Array()
var _positions := PackedInt32Array()


func _init(animation: Animation, skeleton: Skeleton3D, bone_name: StringName) -> void:
	_animation = animation
	var bone := skeleton.find_bone(bone_name)
	while bone >= 0:
		var path := NodePath("%s:%s" % [skeleton.name, skeleton.get_bone_name(bone)])
		_rests.append(skeleton.get_bone_rest(bone))
		_rotations.append(animation.find_track(path, Animation.TYPE_ROTATION_3D))
		_positions.append(animation.find_track(path, Animation.TYPE_POSITION_3D))
		bone = skeleton.get_bone_parent(bone)


## The bone in the skeleton's space.
func at(time: float) -> Transform3D:
	var result := Transform3D.IDENTITY
	for index in range(_rests.size()):
		var local := _rests[index]
		if _rotations[index] >= 0:
			local.basis = Basis(_animation.rotation_track_interpolate(_rotations[index], time))
		if _positions[index] >= 0:
			local.origin = _animation.position_track_interpolate(_positions[index], time)
		result = local * result
	return result


## How far a clip has carried the body, in the character's space, where forwards is +Z.
static func travel_at(animation: Animation, time: float) -> Vector3:
	if not animation.has_meta(&"travel"):
		return Vector3.ZERO
	var travel: PackedVector2Array = animation.get_meta(&"travel")
	var frame := clampf(time * FRAME_RATE, 0.0, travel.size() - 1.0)
	var before := int(frame)
	var point := travel[before].lerp(travel[mini(before + 1, travel.size() - 1)], frame - before)
	return Vector3(point.x, 0.0, point.y)

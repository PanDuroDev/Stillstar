class_name PoseOverlay
extends SkeletonModifier3D
## Lays part of another clip over the playing one: arms that keep hold of a weapon, or a
## whole upper body that aims, fires, and reloads while the legs run. It can then turn the
## spine until the weapon points where the player aims.

enum Part { NONE, ARMS, UPPER }

const SPINE: Array[StringName] = [&"J_Bip_C_Spine", &"J_Bip_C_Chest", &"J_Bip_C_UpperChest"]
const WEAPON := &"Weapon"
const MAXIMUM_TURN := deg_to_rad(100.0)
## The arms' part of the gun's rise or fall; the spine takes the rest and the sideways turn.
const ARM_RISE := 0.5
const MAXIMUM_ARM_RISE := deg_to_rad(30.0)

var aim_point: Vector3
## 0 leaves the pose alone, 1 points the weapon exactly at the aim point.
var aim_target: float = 0.0
var time: float = 0.0

var _animation: Animation
var _part := Part.NONE
var _blend: float = 0.15
var _mix: float = 1.0
var _aim_weight: float = 0.0
var _parts: PackedInt32Array
var _tracks: Dictionary[int, int] = {}
var _weights: Dictionary[int, float] = {}
var _shown: Dictionary[int, Quaternion] = {}
var _from: Dictionary[int, Quaternion] = {}


func _ready() -> void:
	var skeleton := get_skeleton()
	for bone in range(skeleton.get_bone_count()):
		var name := skeleton.get_bone_name(bone)
		var parent := skeleton.get_bone_parent(bone)
		var part := _parts[parent] if parent >= 0 else Part.NONE
		if name.ends_with("_Shoulder") and name.begins_with("J_Bip"):
			part = Part.ARMS
		elif name in SPINE and part == Part.NONE:
			part = Part.UPPER
		_parts.append(part)


func show_clip(animation: Animation, part: Part, blend: float = 0.15) -> void:
	_blend = maxf(blend, 0.001)
	_part = part
	if _animation == animation:
		return
	_from = _shown.duplicate()
	_mix = 0.0
	_animation = animation
	_tracks.clear()
	for track in range(animation.get_track_count()):
		if animation.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var bone := get_skeleton().find_bone(animation.track_get_path(track).get_subname(0))
		if bone >= 0 and _parts[bone] != Part.NONE:
			_tracks[bone] = track


func hide_clip(blend: float = 0.2) -> void:
	_blend = maxf(blend, 0.001)
	_part = Part.NONE


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or _animation == null:
		return
	var step := delta / _blend
	_mix = move_toward(_mix, 1.0, step)
	for bone: int in _tracks:
		var is_covered := _part == Part.UPPER or (_part == Part.ARMS and _parts[bone] == Part.ARMS)
		var weight := move_toward(_weights.get(bone, 0.0), 1.0 if is_covered else 0.0, step)
		_weights[bone] = weight
		if weight <= 0.0:
			_shown.erase(bone)
			continue
		var pose := _animation.rotation_track_interpolate(_tracks[bone], time)
		if _mix < 1.0 and _from.has(bone):
			pose = _from[bone].slerp(pose, smoothstep(0.0, 1.0, _mix))
		_shown[bone] = pose
		var under := skeleton.get_bone_pose_rotation(bone)
		skeleton.set_bone_pose_rotation(bone, under.slerp(pose, smoothstep(0.0, 1.0, weight)))
	_aim_weight = move_toward(_aim_weight, aim_target, delta * 8.0)
	if _aim_weight > 0.0:
		_point_weapon(skeleton, smoothstep(0.0, 1.0, _aim_weight))


func _point_weapon(skeleton: Skeleton3D, weight: float) -> void:
	var weapon := skeleton.find_bone(WEAPON)
	var target := skeleton.global_transform.affine_inverse() * aim_point
	var gun := skeleton.get_bone_global_pose(weapon)
	var rise := asin(gun.origin.direction_to(target).y) - asin(gun.basis.y.normalized().y)
	LookPose.raise_arms(skeleton, clampf(rise * ARM_RISE, -MAXIMUM_ARM_RISE, MAXIMUM_ARM_RISE) * weight)
	for index in range(SPINE.size()):
		var held := skeleton.get_bone_global_pose(weapon)
		var barrel := held.basis.y.normalized()
		var wanted := held.origin.direction_to(target)
		var axis := barrel.cross(wanted)
		if axis.length_squared() < 1e-8:
			return
		var angle := minf(barrel.angle_to(wanted), MAXIMUM_TURN) * weight
		# Each joint takes an equal share of what is left.
		var turn := Quaternion(axis.normalized(), angle / (SPINE.size() - index))
		var bone := skeleton.find_bone(SPINE[index])
		LookPose.turn_bone(skeleton, bone, turn)

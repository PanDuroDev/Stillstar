class_name TurnSteps
extends SkeletonModifier3D
## Keeps the feet of a standing character on the ground while her body turns, and lets them
## step after it one at a time, so that nobody spins like a figure on a plate.

## A foot was put down: -1 for the left one, 1 for the right one.
signal stepped(side: float)

const LEGS: Array[Array] = [
	[&"J_Bip_L_UpperLeg", &"J_Bip_L_LowerLeg", &"J_Bip_L_Foot"],
	[&"J_Bip_R_UpperLeg", &"J_Bip_R_LowerLeg", &"J_Bip_R_Foot"],
]
const STEP_TIME := 0.17
const LIFT := 0.065
## A foot steps once the body has turned this many degrees away from it.
const STEP_FROM := 19.0
## In a turn that goes on it lands up to this far ahead, and the body passes over it.
const FARTHEST_LEAD := 32.0
## After the turn a foot this far off steps back into the stance; a nearer one slides.
const SMALL_LAG := 9.0
const SLIDE := 40.0
const RELEASE_TIME := 0.12

## While one clip fades into another, toes may sink into the ground by this much before they are lifted.
const SINK := 0.01

## True while she is on the ground, so nothing of her may be under it.
var is_grounded: bool = false
## True while she stands on the ground and nothing else moves her legs.
var is_standing: bool = false

var _is_active: bool = false
var _weight: float = 0.0
var _last_yaw: float = 0.0
var _speed: float = 0.0
## The feet in the world, and the way each is on in its step.
var _planted: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _from: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
## The feet from the skeleton, to let go of them when she walks away.
var _shown: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _stepping: int = -1
var _progress: float = 0.0


func is_turning() -> bool:
	return _is_active


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or delta <= 0.0:
		return
	_keep_steps(skeleton, delta)
	if is_grounded:
		_lift_feet(skeleton)


func _lift_feet(skeleton: Skeleton3D) -> void:
	for leg in LEGS:
		var foot := skeleton.find_bone(leg[2])
		var toes := skeleton.find_bone(String(leg[2]).replace("Foot", "ToeBase"))
		var depth := maxf(
			skeleton.get_bone_global_rest(toes).origin.y - skeleton.get_bone_global_pose(toes).origin.y,
			skeleton.get_bone_global_rest(foot).origin.y - skeleton.get_bone_global_pose(foot).origin.y,
		) - SINK
		if depth > 0.0:
			_reach(skeleton, leg, skeleton.get_bone_global_pose(foot).orthonormalized().translated(Vector3.UP * depth))


func _keep_steps(skeleton: Skeleton3D, delta: float) -> void:
	var here := skeleton.global_transform.orthonormalized()
	var yaw := here.basis.get_euler().y
	var turned := rad_to_deg(angle_difference(_last_yaw, yaw))
	_last_yaw = yaw
	_speed = turned / delta
	var feet: Array[Transform3D] = []
	for leg in LEGS:
		feet.append(here * skeleton.get_bone_global_pose(skeleton.find_bone(leg[2])).orthonormalized())
	if not is_standing:
		_is_active = false
		_stepping = -1
	elif not _is_active and absf(turned) > 0.05 and absf(turned) < 60.0:
		_is_active = true
		_weight = 1.0
		for foot in range(2):
			# Where it stood before the body began to turn.
			_planted[foot] = _turned(feet[foot], here.origin, -turned)
	if _is_active:
		_advance(feet, here.origin, delta)
	else:
		_weight = move_toward(_weight, 0.0, delta / RELEASE_TIME)
		if _weight <= 0.0:
			return
	for foot in range(2):
		if _is_active:
			_shown[foot] = here.affine_inverse() * _placed(foot)
		var own := here.affine_inverse() * feet[foot]
		_reach(skeleton, LEGS[foot], own.interpolate_with(_shown[foot], smoothstep(0.0, 1.0, _weight)))


func _advance(feet: Array[Transform3D], middle: Vector3, delta: float) -> void:
	var is_still := absf(_speed) < 8.0
	if _stepping >= 0:
		_progress += delta / STEP_TIME
		if _progress < 1.0:
			_planted[_stepping] = _turned(feet[_stepping], middle, _lead())
			return
		_planted[_stepping] = _turned(feet[_stepping], middle, _lead())
		stepped.emit(-1.0 if _stepping == 0 else 1.0)
		_stepping = -1
	var lags := [_lag(0, feet), _lag(1, feet)]
	# The foot on the inside of the turn opens it; then the one that is farthest behind goes.
	var next := 0 if absf(lags[0]) > absf(lags[1]) + 0.5 or (absf(absf(lags[0]) - absf(lags[1])) <= 0.5 and _speed > 0.0) else 1
	if absf(lags[next]) > (SMALL_LAG if is_still else STEP_FROM):
		_stepping = next
		_progress = 0.0
		_from[next] = _planted[next]
		return
	if not is_still:
		return
	var is_home := true
	for foot in range(2):
		var left := maxf(absf(lags[foot]) / SLIDE, _planted[foot].origin.distance_to(feet[foot].origin) / 0.15)
		if left > delta:
			is_home = false
			_planted[foot] = _planted[foot].interpolate_with(feet[foot], delta / left)
	if is_home:
		_is_active = false
		_weight = 0.0


## The foot now: on the ground, or on its way through the air.
func _placed(foot: int) -> Transform3D:
	if foot != _stepping:
		return _planted[foot]
	var way := _from[foot].interpolate_with(_planted[foot], smoothstep(0.0, 1.0, _progress))
	way.origin.y += sin(PI * _progress) * LIFT
	return way


## How far ahead of the body a step lands, in degrees.
func _lead() -> float:
	return clampf(_speed * STEP_TIME, -FARTHEST_LEAD, FARTHEST_LEAD)


## How far the body has turned away from a foot on the ground, in degrees.
func _lag(foot: int, feet: Array[Transform3D]) -> float:
	var turn := feet[foot].basis * _planted[foot].basis.inverse()
	return rad_to_deg(turn.get_euler().y)


static func _turned(foot: Transform3D, middle: Vector3, degrees: float) -> Transform3D:
	var turn := Basis(Vector3.UP, deg_to_rad(degrees))
	return Transform3D(turn * foot.basis, middle + turn * (foot.origin - middle))


## Bends hip and knee until the foot is at its place.
func _reach(skeleton: Skeleton3D, leg: Array, foot: Transform3D) -> void:
	var hip := skeleton.find_bone(leg[0])
	var knee := skeleton.find_bone(leg[1])
	var ankle := skeleton.find_bone(leg[2])
	var top := skeleton.get_bone_global_pose(hip).origin
	var middle := skeleton.get_bone_global_pose(knee).origin
	var end := skeleton.get_bone_global_pose(ankle)
	var thigh := top.distance_to(middle)
	var shin := middle.distance_to(end.origin)
	var way := foot.origin - top
	var length := clampf(way.length(), absf(thigh - shin) + 0.01, (thigh + shin) * 0.9995)
	way = way.normalized()
	# The knee points where it did, turned half as far as the foot.
	var along := top.direction_to(end.origin)
	var out := (middle - top).slide(along)
	if out.length() < 0.005:
		out = end.basis.z.slide(along)
	var twist := (foot.basis * end.basis.inverse()).get_euler().y * 0.5
	out = out.rotated(Vector3.UP, twist).slide(way).normalized()
	var ahead := (thigh * thigh + length * length - shin * shin) / (2.0 * length)
	var bent := top + way * ahead + out * sqrt(maxf(thigh * thigh - ahead * ahead, 0.0))
	LookPose.turn_bone(skeleton, hip, Quaternion(top.direction_to(middle), top.direction_to(bent)))
	middle = skeleton.get_bone_global_pose(knee).origin
	end = skeleton.get_bone_global_pose(ankle)
	LookPose.turn_bone(skeleton, knee, Quaternion(middle.direction_to(end.origin), middle.direction_to(top + way * length)))
	var now := skeleton.get_bone_global_pose(ankle).basis.get_rotation_quaternion()
	LookPose.turn_bone(skeleton, ankle, foot.basis.get_rotation_quaternion() * now.inverse())

class_name LookPose
extends SkeletonModifier3D
## Turns the head, the chest, and a held gun towards where the player looks, as far as a body
## comfortably can. Beyond that they stop, and with the view behind them they face ahead again,
## so nothing twists or snaps around.

## A neck turns about 80 degrees to each side and 45 up and down; these stay well inside.
const HEAD_YAW := 60.0
const HEAD_UP := 32.0
const HEAD_DOWN := 30.0
const GUN_YAW := 45.0
const GUN_UP := 32.0
const GUN_DOWN := 22.0
## The view is this far round when the head starts to face ahead again, and when it does.
const LET_GO := 105.0
const AHEAD := 165.0
## The chest's part of the head's turn when it carries no gun.
const CHEST_SHARE := 0.2
## The chest's part of a gun's rise; the arms take the rest.
const CHEST_RISE := 0.35
const NECK_SHARE := 0.45
## How fast each follows, per second: the head leads and the heavier gun comes after.
const HEAD_PACE := 11.0
const GUN_PACE := 7.0
const WEIGHT_PACE := 5.0
const NECK := &"J_Bip_C_Neck"
const HEAD := &"J_Bip_C_Head"
const UPPER_ARMS: Array[StringName] = [&"J_Bip_L_UpperArm", &"J_Bip_R_UpperArm"]

## Where the player looks and where the body faces, in the world.
var look := Vector3.FORWARD
var ahead := Vector3.FORWARD
## The camera hangs above the character, so looking level means looking down by this much.
var level_pitch: float = 0.0
var head_target: float = 0.0
var gun_target: float = 0.0
## A raised gun turns the chest itself, through PoseOverlay.
var chest_target: float = 1.0

## Current yaw and pitch in degrees; left and up are positive.
var head_turn := Vector2.ZERO
var gun_turn := Vector2.ZERO

var _head_weight: float = 0.0
var _gun_weight: float = 0.0
var _chest_weight: float = 1.0


## The part of a view's yaw and pitch, in degrees, that a body part follows.
static func limited(view: Vector2, yaw: float, up: float, down: float) -> Vector2:
	var hold := 1.0 - smoothstep(LET_GO, AHEAD, absf(view.x))
	return Vector2(soft_limit(view.x, yaw), soft_limit(view.y, up if view.y > 0.0 else down)) * hold


## Follows fully at first, then eases into the limit instead of stopping dead.
static func soft_limit(angle: float, limit: float) -> float:
	var free := limit * 0.6
	var size := absf(angle)
	if size <= free:
		return angle
	var rest := limit - free
	return signf(angle) * (free + rest * (1.0 - exp((free - size) / rest)))


## Yaw and pitch of a direction, in degrees, as seen from one that faces ahead.
static func angles_between(from: Vector3, to: Vector3) -> Vector2:
	var level := Vector3(to.x, 0.0, to.z)
	var yaw := 0.0
	if level.length_squared() > 1e-6:
		yaw = rad_to_deg(Vector3(from.x, 0.0, from.z).signed_angle_to(level, Vector3.UP))
	return Vector2(yaw, rad_to_deg(asin(clampf(to.normalized().y, -1.0, 1.0))))


## Turns a bone, and all that hangs on it, by a rotation in the skeleton's space.
static func turn_bone(skeleton: Skeleton3D, bone: int, turn: Quaternion) -> void:
	var above := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis
	var own := skeleton.get_bone_global_pose(bone).basis
	skeleton.set_bone_pose_rotation(
		bone, above.get_rotation_quaternion().inverse() * turn * own.get_rotation_quaternion()
	)


## Raises both arms about the line through their shoulders, so the hands keep their distance
## and both stay on the gun.
static func raise_arms(skeleton: Skeleton3D, radians: float) -> void:
	var left := skeleton.find_bone(UPPER_ARMS[0])
	var right := skeleton.find_bone(UPPER_ARMS[1])
	var line := skeleton.get_bone_global_pose(left).origin.direction_to(
		skeleton.get_bone_global_pose(right).origin
	)
	var turn := Quaternion(line, radians)
	turn_bone(skeleton, left, turn)
	turn_bone(skeleton, right, turn)


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	_head_weight = move_toward(_head_weight, head_target, delta * WEIGHT_PACE)
	_gun_weight = move_toward(_gun_weight, gun_target, delta * WEIGHT_PACE)
	_chest_weight = move_toward(_chest_weight, chest_target, delta * WEIGHT_PACE)
	var view := angles_between(ahead, look)
	view.y -= level_pitch
	head_turn = head_turn.lerp(
		limited(view, HEAD_YAW, HEAD_UP, HEAD_DOWN), 1.0 - exp(-HEAD_PACE * delta)
	)
	var gun_wanted := limited(view, GUN_YAW, GUN_UP, GUN_DOWN)
	# The pistol's stance points a little upwards already.
	var barrel := skeleton.get_bone_global_pose(skeleton.find_bone(PoseOverlay.WEAPON)).basis.y
	gun_wanted.y -= maxf(rad_to_deg(asin(clampf(barrel.normalized().y, -1.0, 1.0))), 0.0)
	gun_turn = gun_turn.lerp(gun_wanted, 1.0 - exp(-GUN_PACE * delta))
	if _head_weight <= 0.0 and _gun_weight <= 0.0:
		return

	var forward := (skeleton.global_basis.inverse() * ahead).normalized()
	var side := forward.cross(Vector3.UP).normalized()
	var gun := gun_turn * _gun_weight
	var glance := head_turn.x * CHEST_SHARE * _head_weight * _chest_weight
	_turn_chest(skeleton, side, Vector2(lerpf(glance, gun_turn.x, _gun_weight), gun.y * CHEST_RISE))
	if absf(gun.y) > 0.01:
		raise_arms(skeleton, deg_to_rad(gun.y * (1.0 - CHEST_RISE)))
	if _head_weight > 0.0:
		_turn_head(skeleton, forward, side)


func _turn_chest(skeleton: Skeleton3D, side: Vector3, degrees: Vector2) -> void:
	if degrees.length_squared() < 1e-4:
		return
	var share := degrees / PoseOverlay.SPINE.size()
	var turn := Quaternion(Vector3.UP, deg_to_rad(share.x)) * Quaternion(side, deg_to_rad(share.y))
	for bone_name in PoseOverlay.SPINE:
		turn_bone(skeleton, skeleton.find_bone(bone_name), turn)


## The neck and the head share what is left between the head's pose and the wanted turn.
func _turn_head(skeleton: Skeleton3D, forward: Vector3, side: Vector3) -> void:
	var head := skeleton.find_bone(HEAD)
	var wanted := _facing(side, head_turn)
	# A body that lies or rolls has no level view to keep.
	var chest := skeleton.find_bone(PoseOverlay.SPINE[-1])
	var upright := smoothstep(0.1, 0.6, (skeleton.get_bone_global_pose(chest).basis * skeleton.get_bone_global_rest(chest).basis.inverse()).y.normalized().y)
	for part: Array in [[NECK, NECK_SHARE], [HEAD, 1.0]]:
		var rest := skeleton.get_bone_global_rest(head).basis
		var faces := skeleton.get_bone_global_pose(head).basis * rest.inverse() * forward
		var now := _facing(side, angles_between(forward, faces))
		var turn := (wanted * now.inverse()).normalized()
		var weight: float = part[1] * smoothstep(0.0, 1.0, _head_weight) * upright
		turn_bone(skeleton, skeleton.find_bone(part[0]), Quaternion.IDENTITY.slerp(turn, weight))


func _facing(side: Vector3, degrees: Vector2) -> Quaternion:
	return Quaternion(Vector3.UP, deg_to_rad(degrees.x)) * Quaternion(side, deg_to_rad(degrees.y))

class_name BodyMotion
extends SkeletonModifier3D
## Fits the played clip to the place and to the forces on the body, one part at a time:
##
## - each foot stands on its own piece of ground and tilts with it, and the hips come down for the
##   lower one (Unreal's Foot Placement and Slope Warping do the same);
## - a foot that carries the body stays where it landed (contact lock of Holden's Motion-Matching);
## - steps grow longer with the speed and not only faster (Unreal's Stride Warping);
## - the body leans against its own acceleration: tan(lean) = a / g;
## - the trunk leans into a slope, a blow bends the spine, and effort shows in the breath;
## - a hand rests on a wall that is close beside her.
##
## docs/body_motion.md lists the sources and says which numbers are tuned by eye.

const HIPS := &"J_Bip_C_Hips"
const ARMS: Array[Array] = [
	[&"J_Bip_L_UpperArm", &"J_Bip_L_LowerArm", &"J_Bip_L_Hand"],
	[&"J_Bip_R_UpperArm", &"J_Bip_R_LowerArm", &"J_Bip_R_Hand"],
]
const GRAVITY := 9.8
## Ground this far above or below the body's own is a ledge and no place for a foot.
const REACH_UP := 0.5
const REACH_DOWN := 0.55
const LOWEST_HIPS := 0.38
## How far the hips of a walker come down for a leg that is too short for its step.
const SHORT_LEG := 0.025
## A stair climbed at once may leave them this far behind for a moment.
const FARTHEST_BEHIND := 0.6
const STEEPEST_FOOT := 32.0
## A foot is on the ground below this clearance, in metres of the clip, and off it above the second.
const CONTACT := 0.025
const FREE := 0.16
## A held foot lets go once the body has left it this far behind.
const LET_GO := 0.28
## A clip's foot stands below the first speed over the ground, in m/s, and swings above the second.
const STANDS := 1.0
const SWINGS := 2.0
## It is lifted by this part of the way it then has to make up, so that it steps and does not slide.
const CATCH_UP_LIFT := 0.35
const LIFT_TIME := 0.07
const FOOT_HALF_LIFE := 0.035
const LOCK_HALF_LIFE := 0.06
## Metres per second at most when the hips come up again.
const RISE_SPEED := 1.2
const HIPS_HALF_LIFE := 0.07
const LEAN_HALF_LIFE := 0.17
const PIVOT := 0.85
const MOST_LEAN_SIDE := 11.0
const MOST_LEAN_AHEAD := 9.0
## The trunk's share of a slope, and its limit in degrees.
const SLOPE_SHARE := 0.4
const MOST_SLOPE_LEAN := 10.0
## The hips take this part of a way to the side, the soles this one, and the paths of the feet all of it.
const HIPS_ASIDE := 0.3
const SOLES_ASIDE := 0.6
const MOST_ASIDE := 1.05
const ASIDE_HALF_LIFE := 0.1
## Beyond the first angle the legs run backwards, and below the second ahead again.
const BACK_FROM := 100.0
const BACK_UNTIL := 80.0
## Each foot goes this much farther out in a walk backwards: 14 cm between the feet, and not 9.
const BACK_WIDTH := 0.025
const HIT_HALF_LIFE := 0.1
const MOST_HIT := 16.0
## Breaths a second at rest and out of breath, and the seconds to tire and to recover.
const CALM_BREATH := 0.25
const FAST_BREATH := 0.62
const TIRE_TIME := 9.0
const RECOVER_TIME := 22.0
const BREATH_DEGREES := 1.7
const WALL_REACH := 0.6
const HAND_HALF_LIFE := 0.12
const PALM := 0.075
const FINGERS: Array[String] = ["Index", "Middle", "Ring", "Little"]
## How far a hand goes out for something, and how long it stays there.
const ARM_REACH := 0.5
## For a handle farther from the shoulder than the first, the chest goes along, in full at the second.
const LEAN_FROM := 0.42
const LEAN_FULL := 0.56
const REACH_LEAN := 12.0
const REACH_TURN := 24.0
const REACH_SECONDS := 0.45
## A resting finger is never quite straight.
const FINGER_BEND := 8.0
## And round a handle.
const HANDLE_BEND := 38.0

# What the owner knows about its body, set before each frame.
var velocity := Vector3.ZERO
var is_grounded: bool = false
## True while a gait plays, whose feet stand still for a part of each step.
var is_walking: bool = false
## How far the way over the ground lies beside the way she faces, in radians. The one clip that runs
## ahead is turned for it, as in Unreal's Orientation Warping.
var side_way: float = 0.0
## Whether the legs run backwards. Backward steps are wider.
var is_backing: bool = false
## 1 while the clip belongs to nobody else; a blow or a raised gun must not be bent.
var freedom: float = 1.0
## How much longer than in the clip each step is.
var stride: float = 1.0
## How hard the body works: 0 at rest, 1 in a sprint or a fight.
var effort: float = 0.0
var may_touch_walls: bool = false
var body: CollisionObject3D

## How tired she is, from 0 to 1.
var exertion: float = 0.0

var _freedom: float = 0.0
var _contact_weight: float = 0.0
var _ground: PackedFloat32Array = [0.0, 0.0]
var _ground_speed: PackedFloat32Array = [0.0, 0.0]
var _normals: PackedVector3Array = [Vector3.UP, Vector3.UP]
var _knows_ground: bool = false
var _is_held: Array[bool] = [false, false]
var _held_at: PackedVector3Array = [Vector3.ZERO, Vector3.ZERO]
var _toe_at: PackedVector3Array = [Vector3.ZERO, Vector3.ZERO]
var _slip: PackedVector3Array = [Vector3.ZERO, Vector3.ZERO]
## How long each foot has been free, in seconds.
var _free_time: PackedFloat32Array = [1.0, 1.0]
var _slip_speed: PackedVector3Array = [Vector3.ZERO, Vector3.ZERO]
var _drop: float = 0.0
var _drop_speed: float = 0.0
var _last_height: float = 0.0
var _last_velocity := Vector3.ZERO
var _pull := Vector3.ZERO
var _pull_speed := Vector3.ZERO
var _stride: float = 1.0
var _slope: float = 0.0
var _side_way: float = 0.0
var _width: float = 0.0
var _blow := Vector3.ZERO
var _blow_speed := Vector3.ZERO
var _breath: float = 0.0
var _touch: PackedFloat32Array = [0.0, 0.0]
var _touch_speed: PackedFloat32Array = [0.0, 0.0]
## The hand that goes out for something, and for how long.
var _reach_side: int = 0
## Whether each hand lies on a handle, and not on a wall.
var _is_on_handle: Array[bool] = [false, false]
var _reach_left: float = 0.0
var _reach_at: Vector3
var _wall_at: PackedVector3Array = [Vector3.ZERO, Vector3.ZERO]
var _wall_normal: PackedVector3Array = [Vector3.ZERO, Vector3.ZERO]


## A blow bends the spine the way it goes; `degrees` is how far at most.
func strike(push: Vector3, degrees: float) -> void:
	var level := Vector3(push.x, 0.0, push.z)
	if level.length_squared() < 1e-6:
		return
	# The peak of a critically damped spring that starts with a speed w is w / (e * y).
	var speed := deg_to_rad(minf(degrees, MOST_HIT)) * exp(1.0) * PoseInertia.damping(HIT_HALF_LIFE)
	_blow_speed = (_blow_speed + Vector3.UP.cross(level.normalized()) * speed).limit_length(deg_to_rad(MOST_HIT) * exp(1.0) * PoseInertia.damping(HIT_HALF_LIFE))


## Takes a way over the ground apart: whether the legs go backwards for it, and how far it then still
## lies to the side.
func set_way(faces: Vector3, way: Vector3, may_back: bool) -> void:
	var angle := faces.signed_angle_to(way, Vector3.UP)
	is_backing = may_back and absf(angle) > deg_to_rad(BACK_UNTIL if is_backing else BACK_FROM)
	if is_backing:
		angle = wrapf(angle + PI, -PI, PI)
	side_way = clampf(angle, -MOST_ASIDE, MOST_ASIDE)


## The knees give after a fall onto the run: the hips come down by this much at most.
func land(depth: float) -> void:
	_drop_speed -= depth * exp(1.0) * PoseInertia.damping(HIPS_HALF_LIFE)


## Forgets the last place, after the body was put somewhere else.
func reset() -> void:
	_knows_ground = false
	_is_held.fill(false)
	_slip.fill(Vector3.ZERO)
	_slip_speed.fill(Vector3.ZERO)
	_drop = 0.0
	_drop_speed = 0.0
	_pull = Vector3.ZERO
	_pull_speed = Vector3.ZERO
	_last_velocity = velocity


## The part of a change of speed that longer steps take; faster steps take the rest. People use both
## alike in a walk, and mostly longer steps in a run.
static func stride_for(pace: float, is_running: bool) -> float:
	return clampf(pow(maxf(pace, 0.01), 0.7 if is_running else 0.5), 0.75, 1.3)


## The lean, in degrees, that balances an acceleration on two feet.
static func lean_for(acceleration: float) -> float:
	return rad_to_deg(atan(acceleration / GRAVITY))


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or not skeleton.is_inside_tree():
		return
	# Godot also asks for pictures without time, when a clip begins. They look like the last one.
	delta = clampf(delta, 0.0, 0.05)
	var here := skeleton.global_transform
	var size := maxf(here.basis.y.length(), 0.01)
	if absf(here.origin.y - _last_height) > 1.0:
		reset()
	_freedom = move_toward(_freedom, freedom, delta * 6.0)
	_contact_weight = move_toward(_contact_weight, 1.0 if is_grounded else 0.0, delta * 8.0)
	_stride = lerpf(_stride, stride if is_walking else 1.0, 1.0 - exp(-10.0 * delta))
	_turn_steps(skeleton, delta)
	var lean := _follow_forces(skeleton, delta)
	var feet := _place_feet(skeleton, here, size, delta)
	_move_hips(skeleton, here, size, lean, feet, delta)
	_bend_spine(skeleton, here, delta)
	for foot in range(2):
		if not feet[foot].is_equal_approx(skeleton.get_bone_global_pose(skeleton.find_bone(TurnSteps.LEGS[foot][2])).orthonormalized()):
			TurnSteps.reach(skeleton, TurnSteps.LEGS[foot], feet[foot])
	_touch_walls(skeleton, here, size, delta)
	_last_height = here.origin.y


## Turns the steps of a gait to the way over the ground. Hips and soles follow in part, and the spine
## turns back, so that chest, arms, and gun stay where they were.
func _turn_steps(skeleton: Skeleton3D, delta: float) -> void:
	var share := 1.0 - pow(0.5, delta / ASIDE_HALF_LIFE)
	_side_way = lerpf(_side_way, side_way if is_walking and is_grounded else 0.0, share)
	_width = lerpf(_width, BACK_WIDTH if is_walking and is_backing else 0.0, share)
	if absf(_side_way) < 0.01 and _width < 0.001:
		return
	var hips := skeleton.find_bone(HIPS)
	var middle := skeleton.get_bone_global_pose(hips).origin
	var feet: Array[Transform3D] = []
	for foot in range(2):
		var pose := skeleton.get_bone_global_pose(skeleton.find_bone(TurnSteps.LEGS[foot][2])).orthonormalized()
		var out := (pose.origin - middle).rotated(Vector3.UP, _side_way)
		pose.origin = middle + out + Vector3.RIGHT.rotated(Vector3.UP, _side_way) * (_width if foot == 0 else -_width)
		pose.basis = Basis(Vector3.UP, _side_way * SOLES_ASIDE) * pose.basis
		feet.append(pose)
	var turned := skeleton.get_bone_global_pose(hips)
	turned.basis = Basis(Vector3.UP, _side_way * HIPS_ASIDE) * turned.basis
	skeleton.set_bone_global_pose(hips, turned)
	var back := Quaternion(Vector3.UP, -_side_way * HIPS_ASIDE / PoseOverlay.SPINE.size())
	for bone_name in PoseOverlay.SPINE:
		LookPose.turn_bone(skeleton, skeleton.find_bone(bone_name), back)
	for foot in range(2):
		TurnSteps.reach(skeleton, TurnSteps.LEGS[foot], feet[foot])


## The turn of the whole body about its feet that its acceleration asks for.
func _follow_forces(skeleton: Skeleton3D, delta: float) -> Quaternion:
	var level := Vector3(velocity.x, 0.0, velocity.z)
	var push := (level - _last_velocity) / delta if is_grounded and delta > 0.0 else Vector3.ZERO
	_last_velocity = level
	var wanted := push.limit_length(GRAVITY)
	var spring := PoseInertia.damping(LEAN_HALF_LIFE)
	var fade := exp(-spring * delta)
	var gap := _pull - wanted
	var speed := _pull_speed + gap * spring
	_pull = wanted + fade * (gap + speed * delta)
	_pull_speed = fade * (_pull_speed - speed * spring * delta)
	var turn := skeleton.global_basis.orthonormalized().inverse()
	var own := turn * _pull
	var side := LookPose.soft_limit(lean_for(own.x), MOST_LEAN_SIDE)
	var ahead := LookPose.soft_limit(lean_for(own.z), MOST_LEAN_AHEAD)
	var way := Vector3(side, 0.0, ahead) * _freedom * _contact_weight
	if way.length_squared() < 1e-4:
		return Quaternion.IDENTITY
	return Quaternion(Vector3.UP.cross(way).normalized(), deg_to_rad(way.length()))


## Where both feet belong, seen from the skeleton.
func _place_feet(skeleton: Skeleton3D, here: Transform3D, size: float, delta: float) -> Array[Transform3D]:
	var feet: Array[Transform3D] = []
	var space := get_world_3d().direct_space_state if _contact_weight > 0.0 else null
	var middle := skeleton.get_bone_global_pose(skeleton.find_bone(HIPS)).origin
	var travel := here.basis.orthonormalized().inverse() * Vector3(velocity.x, 0.0, velocity.z)
	travel = travel.normalized() if travel.length_squared() > 0.01 else Vector3.ZERO
	for foot in range(2):
		var ankle_bone := skeleton.find_bone(TurnSteps.LEGS[foot][2])
		var toe_bone := skeleton.find_bone(String(TurnSteps.LEGS[foot][2]).replace("Foot", "ToeBase"))
		var pose := skeleton.get_bone_global_pose(ankle_bone).orthonormalized()
		var toe := skeleton.get_bone_global_pose(toe_bone).origin
		var ankle_rest := skeleton.get_bone_global_rest(ankle_bone).origin.y
		var clearance := minf(toe.y - skeleton.get_bone_global_rest(toe_bone).origin.y, pose.origin.y - ankle_rest)
		var on_ground := (1.0 - smoothstep(CONTACT, FREE, clearance)) * _contact_weight
		# While one clip goes over into another, as in the frame of a landing, toes may come below the ground.
		if is_grounded:
			pose.origin.y += maxf(-clearance - TurnSteps.SINK, 0.0)
		var longer := travel * travel.dot(pose.origin - middle) * (_stride - 1.0) * _contact_weight
		pose.origin += longer
		pose.origin += here.basis.orthonormalized().inverse() * _hold_foot(foot, here, toe + longer, clearance, delta) / size
		if space != null:
			_feel_ground(foot, space, here * (pose.origin + (toe - pose.origin) * 0.4), here.origin.y, on_ground, delta)
			var rise := (_ground[foot] - here.origin.y) / size * _contact_weight
			var normal := (here.basis.orthonormalized().inverse() * _normals[foot]).normalized()
			var tilt := Quaternion(Vector3.UP, normal)
			var angle := tilt.get_angle()
			if angle > 0.001:
				tilt = Quaternion.IDENTITY.slerp(tilt, minf(1.0, deg_to_rad(STEEPEST_FOOT) / angle) * on_ground)
				pose.basis = Basis(tilt) * pose.basis
				pose.origin += (tilt * Vector3.UP - Vector3.UP) * ankle_rest
			pose.origin.y += rise
		feet.append(pose)
	_knows_ground = space != null
	return feet


## How far, in the world, a foot has to move to stay where it landed.
func _hold_foot(foot: int, here: Transform3D, toe: Vector3, clearance: float, delta: float) -> Vector3:
	var at := here * toe
	at.y = 0.0
	# A foot may also swing low over the ground; only one that has nearly stopped has landed.
	if delta <= 0.0:
		return _slip[foot]
	var pace := at.distance_to(_toe_at[foot]) / delta
	_toe_at[foot] = at
	var can_hold := is_grounded and is_walking and clearance < CONTACT and pace < (SWINGS if _is_held[foot] else STANDS)
	if _is_held[foot]:
		_slip[foot] = _held_at[foot] - at
		if not can_hold or _slip[foot].length() > LET_GO:
			_is_held[foot] = false
			_free_time[foot] = 0.0
			_slip_speed[foot] = Vector3.ZERO
	elif can_hold and _slip[foot].length() < 0.03:
		_is_held[foot] = true
		_held_at[foot] = at + _slip[foot]
	if not _is_held[foot]:
		var spring := PoseInertia.damping(LOCK_HALF_LIFE)
		var fade := exp(-spring * delta)
		var speed := _slip_speed[foot] + _slip[foot] * spring
		_slip[foot] = fade * (_slip[foot] + speed * delta)
		_slip_speed[foot] = fade * (_slip_speed[foot] - speed * spring * delta)
	_free_time[foot] += delta
	var lift := 0.0 if _is_held[foot] else CATCH_UP_LIFT * smoothstep(0.0, LIFT_TIME, _free_time[foot])
	return _slip[foot] + Vector3.UP * _slip[foot].length() * lift


func _feel_ground(foot: int, space: PhysicsDirectSpaceState3D, at: Vector3, level: float, on_ground: float, delta: float) -> void:
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(at.x, level + REACH_UP, at.z), Vector3(at.x, level - REACH_DOWN, at.z), 1,
		[body.get_rid()] if body != null else []
	)
	var hit := space.intersect_ray(query)
	var height := level
	var normal := Vector3.UP
	if not hit.is_empty() and (hit.normal as Vector3).y > 0.5:
		height = hit.position.y
		normal = hit.normal
	if not _knows_ground:
		_ground[foot] = height
		_ground_speed[foot] = 0.0
		_normals[foot] = normal
		return
	# A foot on the ground must be right at once; one in the air may take its time.
	var spring := PoseInertia.damping(FOOT_HALF_LIFE * (1.0 - 0.6 * on_ground))
	var fade := exp(-spring * delta)
	var gap := _ground[foot] - height
	var speed := _ground_speed[foot] + gap * spring
	_ground[foot] = height + fade * (gap + speed * delta)
	_ground_speed[foot] = fade * (_ground_speed[foot] - speed * spring * delta)
	_normals[foot] = _normals[foot].lerp(normal, 1.0 - exp(-18.0 * delta)).normalized()


## Leans the body over its feet, and lowers it until the lower foot reaches its ground.
func _move_hips(skeleton: Skeleton3D, here: Transform3D, size: float, lean: Quaternion, feet: Array[Transform3D], delta: float) -> void:
	var hips := skeleton.find_bone(HIPS)
	var pose := skeleton.get_bone_global_pose(hips)
	var wanted := 0.0
	var short := 0.0
	for foot in range(2):
		var leg: Array = TurnSteps.LEGS[foot]
		var top := skeleton.get_bone_global_pose(skeleton.find_bone(leg[0])).origin
		var knee := skeleton.get_bone_global_pose(skeleton.find_bone(leg[1])).origin
		var ankle := skeleton.get_bone_global_pose(skeleton.find_bone(leg[2])).origin
		var rise := (_ground[foot] - here.origin.y) / size
		# How near the ground the clip has this foot decides how much it says.
		var height := feet[foot].origin.y - rise - skeleton.get_bone_global_rest(skeleton.find_bone(leg[2])).origin.y
		var says := 1.0 - smoothstep(CONTACT, FREE, height)
		wanted = minf(wanted, rise * says)
		# A leg may not be longer than it is; the clip's own stretch is allowed.
		var length := maxf((top.distance_to(knee) + knee.distance_to(ankle)) - 0.012, top.distance_to(ankle))
		var gap := feet[foot].origin - _leant(lean, pose.origin.y) * top
		var level := Vector2(gap.x, gap.z).length()
		short = minf(short, gap.y + sqrt(maxf(length * length - level * level, 0.0)) - rise * says)
	# In a run the heel comes up early instead: hips that sink with every step would look lame.
	wanted = maxf(wanted + maxf(short, -SHORT_LEG if is_walking else -LOWEST_HIPS), -LOWEST_HIPS) * _contact_weight
	# The body climbs a stair in one frame. The hips keep their height and follow.
	var jump := (here.origin.y - _last_height) / size
	if absf(jump - velocity.y * delta) > 0.04 + Vector2(velocity.x, velocity.z).length() * delta:
		_drop = clampf(_drop - jump, -FARTHEST_BEHIND, FARTHEST_BEHIND)
	var spring := PoseInertia.damping(HIPS_HALF_LIFE)
	var fade := exp(-spring * delta)
	var off := _drop - wanted
	var speed := _drop_speed + off * spring
	# On stairs the clip lifts the hips too, and both together would throw them up.
	_drop = minf(wanted + fade * (off + speed * delta), _drop + RISE_SPEED * delta)
	_drop_speed = fade * (_drop_speed - speed * spring * delta)
	if absf(_drop) < 0.0005 and lean.is_equal_approx(Quaternion.IDENTITY):
		return
	pose = _leant(lean, pose.origin.y) * pose
	pose.origin.y += _drop
	skeleton.set_bone_global_pose(hips, pose)


## The lean turns about a point between feet and hips. About the feet alone the hips would lurch ahead
## of the capsule and leave the coat behind.
static func _leant(lean: Quaternion, hips: float) -> Transform3D:
	var pivot := Vector3.UP * hips * PIVOT
	return Transform3D(Basis(lean), pivot - lean * pivot)


## Slope, blows, and breath, shared by the joints of the spine. The head keeps its own level.
func _bend_spine(skeleton: Skeleton3D, here: Transform3D, delta: float) -> void:
	var turn := here.basis.orthonormalized().inverse()
	var ground := (_normals[0] + _normals[1]).normalized() if is_grounded else Vector3.UP
	var ahead := turn * ground
	# Uphill the normal leans back towards her.
	var steep := rad_to_deg(atan2(-ahead.z, ahead.y)) if is_walking else 0.0
	_slope = lerpf(_slope, LookPose.soft_limit(steep * SLOPE_SHARE, MOST_SLOPE_LEAN), 1.0 - exp(-5.0 * delta))

	var spring := PoseInertia.damping(HIT_HALF_LIFE)
	var fade := exp(-spring * delta)
	var speed := _blow_speed + _blow * spring
	_blow = fade * (_blow + speed * delta)
	_blow_speed = fade * (_blow_speed - speed * spring * delta)

	exertion = lerpf(exertion, effort, 1.0 - exp(-delta / (TIRE_TIME if effort > exertion else RECOVER_TIME)))
	_breath = fmod(_breath + delta * lerpf(CALM_BREATH, FAST_BREATH, exertion), 1.0)
	# Two parts of a breath go in and three go out.
	var air := smoothstep(0.0, 0.4, _breath) - smoothstep(0.4, 1.0, _breath)
	var chest := -air * BREATH_DEGREES * maxf(exertion - 0.08, 0.0) * _freedom

	var bent := turn * _blow + Vector3(deg_to_rad(_slope * _freedom + chest), 0.0, 0.0)
	if bent.length_squared() < 1e-7:
		return
	var share := PoseInertia.turned_by(bent / PoseOverlay.SPINE.size())
	for bone_name in PoseOverlay.SPINE:
		LookPose.turn_bone(skeleton, skeleton.find_bone(bone_name), share)
	LookPose.turn_bone(skeleton, skeleton.find_bone(LookPose.HEAD), PoseInertia.turned_by(Vector3(deg_to_rad(-_slope * _freedom * 0.7 - chest), 0.0, 0.0)))


## A hand goes out to a place in the world, such as the handle of a door, and comes back. One that is
## too far away is only pointed at. The left hand goes where the right one holds a weapon.
func reach_for(point: Vector3, only_left: bool) -> void:
	_reach_side = 0 if only_left or (global_transform.affine_inverse() * point).x > 0.0 else 1
	_reach_left = REACH_SECONDS
	_reach_at = point


func is_reaching() -> bool:
	return _reach_left > 0.0


func _touch_walls(skeleton: Skeleton3D, here: Transform3D, size: float, delta: float) -> void:
	_reach_left = maxf(_reach_left - delta, 0.0)
	if _is_on_handle[_reach_side] and _touch[_reach_side] > 0.01:
		_lean_to_handle(skeleton, here, size)
	for side in range(2):
		var arm: Array = ARMS[side]
		var wanted := 0.0
		var shoulder := skeleton.get_bone_global_pose(skeleton.find_bone(arm[0])).origin
		var out := Vector3.RIGHT if side == 0 else Vector3.LEFT
		if _reach_left > 0.0 and side == _reach_side:
			var start := here * shoulder
			_wall_at[side] = start + (_reach_at - start).limit_length(ARM_REACH * size)
			_wall_normal[side] = ((start - _reach_at) * Vector3(1.0, 0.0, 1.0)).normalized()
			_is_on_handle[side] = true
			wanted = 1.0
		elif may_touch_walls and is_grounded and _freedom > 0.9:
			var from := here * (shoulder - Vector3.UP * 0.06)
			var way := (here.basis.orthonormalized() * (out + Vector3.BACK * 0.45)).normalized()
			var query := PhysicsRayQueryParameters3D.create(from, from + way * WALL_REACH * size, 1, [body.get_rid()] if body != null else [])
			var hit := get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty() and hit.collider is StaticBody3D and absf((hit.normal as Vector3).y) < 0.3:
				var amount := 1.0 if _touch[side] < 0.02 else 1.0 - exp(-14.0 * delta)
				_wall_at[side] = _wall_at[side].lerp(hit.position, amount)
				_wall_normal[side] = _wall_normal[side].lerp(hit.normal, amount).normalized()
				_is_on_handle[side] = false
				wanted = 1.0
		var spring := PoseInertia.damping(HAND_HALF_LIFE)
		var fade := exp(-spring * delta)
		var gap := _touch[side] - wanted
		var speed := _touch_speed[side] + gap * spring
		_touch[side] = wanted + fade * (gap + speed * delta)
		_touch_speed[side] = fade * (_touch_speed[side] - speed * spring * delta)
		if _touch[side] > 0.01:
			_lay_hand(skeleton, here, arm, out, side)


## The shoulder comes forward and the chest down, while the head keeps looking ahead.
func _lean_to_handle(skeleton: Skeleton3D, here: Transform3D, size: float) -> void:
	var shoulder := here * skeleton.get_bone_global_pose(skeleton.find_bone(ARMS[_reach_side][0])).origin
	var need := clampf(inverse_lerp(LEAN_FROM, LEAN_FULL, shoulder.distance_to(_reach_at) / size), 0.0, 1.0)
	var weight := need * smoothstep(0.0, 1.0, _touch[_reach_side])
	var turn := deg_to_rad(REACH_TURN) * weight * (-1.0 if _reach_side == 0 else 1.0)
	var share := PoseInertia.turned_by(Vector3(deg_to_rad(REACH_LEAN) * weight, turn, 0.0) / PoseOverlay.SPINE.size())
	for bone_name in PoseOverlay.SPINE:
		LookPose.turn_bone(skeleton, skeleton.find_bone(bone_name), share)
	LookPose.turn_bone(skeleton, skeleton.find_bone(LookPose.HEAD), PoseInertia.turned_by(Vector3(0.0, -turn, 0.0)))


## The palm lies flat on the wall with the fingers up and ahead, and the elbow hangs. Over a handle
## it comes from above, with the fingers round it.
func _lay_hand(skeleton: Skeleton3D, here: Transform3D, arm: Array, out: Vector3, side: int) -> void:
	var inward := here.affine_inverse()
	var is_on_handle := _is_on_handle[side]
	var normal := (inward.basis * _wall_normal[side]).normalized()
	var fingers := (Vector3.UP + Vector3.BACK * 0.55).slide(normal).normalized()
	if is_on_handle:
		fingers = (-normal + Vector3.DOWN * 0.2).normalized()
		normal = (Vector3.UP + out * 0.35).slide(fingers).normalized()
	var hand := skeleton.find_bone(arm[2])
	# At rest the arms point outwards with the palms down.
	var rest := Basis(out, Vector3.UP, out.cross(Vector3.UP))
	var laid := Basis(fingers, normal, fingers.cross(normal))
	var pose := skeleton.get_bone_global_pose(hand).orthonormalized()
	var target := Transform3D(
		laid * rest.inverse() * skeleton.get_bone_global_rest(hand).basis.orthonormalized(),
		inward * _wall_at[side] + normal * 0.028 - fingers * PALM
	)
	var weight := smoothstep(0.0, 1.0, _touch[side])
	for finger in FINGERS:
		for joint in range(1, 4):
			var bone := skeleton.find_bone("J_Bip_%s_%s%d" % ["L" if side == 0 else "R", finger, joint])
			if bone < 0:
				continue
			# At rest the fingers are straight. They curl about the axis across the hand.
			var bend := Quaternion(Vector3.BACK, deg_to_rad(HANDLE_BEND if is_on_handle else FINGER_BEND) * (-1.0 if side == 0 else 1.0))
			var turn := skeleton.get_bone_global_rest(bone).basis.get_rotation_quaternion()
			var open := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion() * (turn.inverse() * bend * turn)
			skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone).slerp(open, weight))
	TurnSteps.reach(skeleton, arm, pose.interpolate_with(target, weight), (Vector3.DOWN + Vector3.FORWARD * 0.35 + out * 0.3) * weight)

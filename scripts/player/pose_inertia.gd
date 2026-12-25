class_name PoseInertia
extends SkeletonModifier3D
## Carries the body's own movement over from one clip into the next.
##
## A cross-fade shows the mean of two clips, so a fast arm goes limp in the middle of it. Here the new
## clip plays at once, and what the old one was doing is laid on top of it: how far each joint is away
## and how fast it still turns. Both die out like a critically damped spring.
## After D. Holden, "Spring-It-On" and Motion-Matching/spring.h (MIT).

const FASTEST := 14.0
const FASTEST_SHIFT := 3.0
## Offsets smaller than this, in radians, are over.
const DONE := 0.0008

var _clips: AnimationMixer
var _bones: PackedInt32Array
var _movers: PackedInt32Array
var _now: Array[Quaternion] = []
var _before: Array[Quaternion] = []
var _spots: PackedVector3Array
var _spots_before: PackedVector3Array
## Rotation left over from the last clip and its speed; the same for the bones that move.
var _off: PackedVector3Array
var _spin: PackedVector3Array
var _shift: PackedVector3Array
var _drift: PackedVector3Array
var _since: float = 0.0
var _last_span: float = 1.0 / 60.0
var _half_life: float = 0.1
var _is_pending := false
## The clips set a new pose since the last picture. They may do so more than once before one.
var _is_fresh := false
var _knows_speed := true
var _is_active := false


func setup(clips: AnimationMixer) -> void:
	_clips = clips
	var skeleton := get_skeleton()
	for bone in range(skeleton.get_bone_count()):
		var bone_name := skeleton.get_bone_name(bone)
		if bone_name.begins_with("J_Bip") or bone_name == PoseOverlay.WEAPON:
			_bones.append(bone)
			_now.append(skeleton.get_bone_pose_rotation(bone))
	for bone_name: StringName in [BodyMotion.HIPS, PoseOverlay.WEAPON]:
		_movers.append(skeleton.find_bone(bone_name))
		_spots.append(skeleton.get_bone_pose_position(_movers[-1]))
	_before = _now.duplicate()
	_spots_before = _spots.duplicate()
	_off.resize(_bones.size())
	_spin.resize(_bones.size())
	_shift.resize(_movers.size())
	_drift.resize(_movers.size())
	clips.mixer_applied.connect(func() -> void: _is_fresh = true)


## Call together with the start of another clip. `half_life` is the time to lose half of the rest.
func begin(half_life: float) -> void:
	_half_life = maxf(half_life, 0.01)
	_is_pending = true


## Forget what was before: for a body that was put somewhere else.
func cut() -> void:
	_is_pending = false
	_is_active = false
	_off.fill(Vector3.ZERO)
	_spin.fill(Vector3.ZERO)
	_shift.fill(Vector3.ZERO)
	_drift.fill(Vector3.ZERO)


## Keeps the last two poses of the clip itself. Its speed is the difference between them.
func _note_pose(skeleton: Skeleton3D) -> void:
	var span := maxf(_since, 1.0 / 240.0)
	_since = 0.0
	_is_fresh = false
	if _is_pending:
		_take_over(skeleton, span)
		_is_pending = false
		return
	for index in range(_bones.size()):
		_before[index] = _now[index]
		_now[index] = skeleton.get_bone_pose_rotation(_bones[index])
	for index in range(_movers.size()):
		_spots_before[index] = _spots[index]
		_spots[index] = skeleton.get_bone_pose_position(_movers[index])
	_last_span = span
	if not _knows_speed:
		# The second picture of the new clip tells its own speed, which is not the old one's.
		_knows_speed = true
		for index in range(_bones.size()):
			_spin[index] -= (turn_between(_before[index], _now[index]) / span).limit_length(FASTEST)
		for index in range(_movers.size()):
			_drift[index] -= ((_spots[index] - _spots_before[index]) / span).limit_length(FASTEST_SHIFT)


func _take_over(skeleton: Skeleton3D, span: float) -> void:
	for index in range(_bones.size()):
		var pose := skeleton.get_bone_pose_rotation(_bones[index])
		var speed := (turn_between(_before[index], _now[index]) / _last_span).limit_length(FASTEST)
		var shown := turned_by(_off[index]) * _now[index] if _is_active else _now[index]
		_spin[index] = (_spin[index] + speed if _is_active else speed)
		_off[index] = turn_between(pose, shown)
		_now[index] = pose
		_before[index] = pose
	for index in range(_movers.size()):
		var spot := skeleton.get_bone_pose_position(_movers[index])
		var speed := ((_spots[index] - _spots_before[index]) / _last_span).limit_length(FASTEST_SHIFT)
		_drift[index] = _drift[index] + speed if _is_active else speed
		_shift[index] = _spots[index] + (_shift[index] if _is_active else Vector3.ZERO) - spot
		_spots[index] = spot
		_spots_before[index] = spot
	_last_span = span
	_knows_speed = false
	_is_active = true


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null:
		return
	_since += delta
	if delta > 0.0:
		if _is_fresh:
			_note_pose(skeleton)
		if _is_active:
			_fade(delta)
	elif _is_pending:
		# A picture without time, while the clips are still on their way to the new pose.
		for index in range(_bones.size()):
			skeleton.set_bone_pose_rotation(_bones[index], turned_by(_off[index]) * _now[index])
		for index in range(_movers.size()):
			skeleton.set_bone_pose_position(_movers[index], _spots[index] + _shift[index])
		return
	if not _is_active:
		return
	for index in range(_bones.size()):
		if _off[index].length_squared() > DONE * DONE:
			skeleton.set_bone_pose_rotation(
				_bones[index], (turned_by(_off[index]) * skeleton.get_bone_pose_rotation(_bones[index])).normalized()
			)
	for index in range(_movers.size()):
		skeleton.set_bone_pose_position(_movers[index], skeleton.get_bone_pose_position(_movers[index]) + _shift[index])


func _fade(delta: float) -> void:
	var pull := damping(_half_life)
	var fade := exp(-pull * delta)
	var most := 0.0
	for index in range(_bones.size()):
		var speed := _spin[index] + _off[index] * pull
		_off[index] = fade * (_off[index] + speed * delta)
		_spin[index] = fade * (_spin[index] - speed * pull * delta)
		most = maxf(most, _off[index].length_squared())
	for index in range(_movers.size()):
		var speed := _drift[index] + _shift[index] * pull
		_shift[index] = fade * (_shift[index] + speed * delta)
		_drift[index] = fade * (_drift[index] - speed * pull * delta)
		most = maxf(most, _shift[index].length_squared())
	if most < DONE * DONE and _knows_speed:
		cut()


## The rate of a critically damped spring that loses half of its way in this time.
static func damping(half_life: float) -> float:
	return 2.0 * log(2.0) / (half_life + 1e-5)


## The shorter turn from one rotation to another, as an axis times radians.
static func turn_between(from: Quaternion, to: Quaternion) -> Vector3:
	var turn := (to * from.inverse()).normalized()
	if turn.w < 0.0:
		turn = -turn
	var way := Vector3(turn.x, turn.y, turn.z)
	var size := way.length()
	return way * 2.0 if size < 1e-6 else way * (2.0 * atan2(size, turn.w) / size)


static func turned_by(turn: Vector3) -> Quaternion:
	var angle := turn.length()
	return Quaternion.IDENTITY if angle < 1e-7 else Quaternion(turn / angle, angle)

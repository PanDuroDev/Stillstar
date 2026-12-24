class_name PetRig
extends RefCounted
## Moves the bones of a cat, dog, or rabbit. A foot on the ground stays where it was put until
## its next step, so the paws never slide, whatever the speed or the turn.

class Leg:
	var bones: PackedInt32Array
	var is_front: bool
	var side: float
	## Rest places of the four joints: hip, knee, heel, and toe.
	var joints: PackedVector3Array
	var lengths: Vector2
	var rests: Array[Quaternion] = []
	## When in the stride this foot lands, for walking, trotting, and bounding.
	var beats: Vector3
	var planted: Vector3
	var lifted_from: Vector3
	var landing: Vector3
	var swing: float = -1.0
	var swing_time: float = 0.2
	var was_down: bool = true

## Species -> sizes in metres: stride at a walk and at a run, the lift of a paw, the drop of the
## hips and the lean when sitting, and speeds where the gait changes.
const KINDS := {
	&"cat": {"stride": Vector2(0.42, 0.92), "lift": 0.055, "sit_drop": 0.142, "sit_lean": 0.66, "hind_forward": 0.10, "trot": 1.0, "bound": 2.4, "sit_shift": -0.045},
	&"dog": {"stride": Vector2(0.56, 1.10), "lift": 0.075, "sit_drop": 0.20, "sit_lean": 0.62, "hind_forward": 0.11, "trot": 1.0, "bound": 2.9, "sit_shift": -0.055},
	&"rabbit": {"stride": Vector2(0.30, 0.82), "lift": 0.05, "sit_drop": 0.028, "sit_lean": 0.34, "hind_forward": 0.02, "trot": 0.0, "bound": 0.0, "sit_shift": 0.0},
}
const LEG_BONES := ["Upper", "Lower", "Foot"]
const TAIL_BONES := 4

## What the body should do now. The brain writes these, and the rig eases towards them.
var sit: float = 0.0
var look := Vector2.ZERO
var tilt: float = 0.0
var wag: float = 0.0
var fear: float = 0.0
var nibble: float = 0.0

var legs: Array[Leg] = []
## The speed at which paws touch the ground, for soft step sounds.
var steps_taken: int = 0

var _skeleton: Skeleton3D
var _kind: Dictionary
var _species: StringName
var _hips: int
var _chest: int
var _head: int
var _ears: PackedInt32Array
var _tail: PackedInt32Array
var _rest: Array[Transform3D] = []
var _phase: float = 0.0
var _clock: float = 0.0
var _sit: float = 0.0
var _look := Vector2.ZERO
var _tilt: float = 0.0
var _wag: float = 0.0
var _fear: float = 0.0
var _nibble: float = 0.0
var _slope: float = 0.0
var _height: float = 0.0
var _speed: float = 0.0
var _bend: float = 0.0
var _gait := Vector3.ZERO
var _flick: float = 0.0
var _until_flick: float = 2.0
var _flick_ear: int = 0


func setup(species: StringName, skeleton: Skeleton3D, seed_value: float) -> void:
	_skeleton = skeleton
	_species = species
	_kind = KINDS[species]
	_clock = seed_value
	for bone in range(skeleton.get_bone_count()):
		_rest.append(skeleton.get_bone_global_rest(bone))
	_hips = skeleton.find_bone("Hips")
	_chest = skeleton.find_bone("Chest")
	_head = skeleton.find_bone("Head")
	_ears = PackedInt32Array([skeleton.find_bone("EarR"), skeleton.find_bone("EarL")])
	for index in range(TAIL_BONES):
		var bone := skeleton.find_bone("Tail%d" % (index + 1))
		if bone >= 0:
			_tail.append(bone)
	# Feet land in a cat's order at a walk: hind, front on the same side, then the other side.
	var walk := {"HindL": 0.0, "FrontL": 0.23, "HindR": 0.5, "FrontR": 0.73}
	var trot := {"HindL": 0.0, "FrontL": 0.5, "HindR": 0.5, "FrontR": 0.0}
	var bound := {"HindL": 0.0, "FrontL": 0.44, "HindR": 0.06, "FrontR": 0.56}
	for name: String in walk:
		var leg := Leg.new()
		leg.is_front = name.begins_with("Front")
		leg.side = 1.0 if name.ends_with("R") else -1.0
		for part: String in LEG_BONES:
			var bone := skeleton.find_bone(name.left(-1) + part + name.right(1))
			leg.bones.append(bone)
			leg.joints.append(_rest[bone].origin)
			leg.rests.append(_rest[bone].basis.get_rotation_quaternion())
		leg.joints.append(_toe_of(leg))
		leg.lengths = Vector2(leg.joints[0].distance_to(leg.joints[1]), leg.joints[1].distance_to(leg.joints[2]))
		leg.beats = Vector3(walk[name], trot[name], bound[name])
		legs.append(leg)


## Leaf bones have no end of their own in the file, so the ball of the foot is reckoned from
## the heel: straight ahead of it, on the ground.
func _toe_of(leg: Leg) -> Vector3:
	var heel := leg.joints[2]
	return Vector3(heel.x, 0.0, heel.z - heel.y * (0.6 if leg.is_front else 0.75))


## Puts all four paws down at once, as when the pet first appears.
func stand_at(place: Transform3D, floor_at: Callable) -> void:
	for leg in legs:
		var spot := place * _home(leg)
		spot.y = floor_at.call(spot)
		leg.planted = spot
		leg.swing = -1.0


func paw_position(index: int) -> Vector3:
	return legs[index].planted


func is_paw_down(index: int) -> bool:
	return legs[index].swing < 0.0


func advance(delta: float, place: Transform3D, speed: float, turning: float, floor_at: Callable) -> void:
	_clock += delta
	var ease_fast := 1.0 - exp(-delta * 9.0)
	var ease_slow := 1.0 - exp(-delta * 4.5)
	_sit = lerpf(_sit, sit, ease_slow)
	_look = _look.lerp(look, 1.0 - exp(-delta * 6.0))
	_tilt = lerpf(_tilt, tilt, ease_slow)
	_wag = lerpf(_wag, wag, ease_slow)
	_fear = lerpf(_fear, fear, ease_fast)
	_nibble = lerpf(_nibble, nibble, ease_slow)
	_speed = lerpf(_speed, speed, ease_fast)
	_bend = lerpf(_bend, clampf(turning * 0.16, -0.4, 0.4), ease_slow)
	_step(delta, place, speed, turning, floor_at)
	_pose(delta, place)


# --- Steps ----------------------------------------------------------------------


func _home(leg: Leg) -> Vector3:
	var home := leg.joints[3]
	if not leg.is_front:
		home.z -= float(_kind["hind_forward"]) * _sit
		home.x += leg.side * 0.012 * _sit
	elif _species != &"rabbit":
		home.x *= 1.0 - 0.18 * _sit
	return home


func _step(delta: float, place: Transform3D, speed: float, turning: float, floor_at: Callable) -> void:
	var strides: Vector2 = _kind["stride"]
	var bound_speed: float = _kind["bound"]
	var quick := clampf((speed - 0.4) / 3.2, 0.0, 1.0)
	var stride := lerpf(strides.x, strides.y, quick)
	var is_bounding := speed >= bound_speed
	var is_trotting := not is_bounding and speed >= float(_kind["trot"])
	var wish := Vector3(0, 0, 1) if is_bounding else (Vector3(0, 1, 0) if is_trotting else Vector3(1, 0, 0))
	_gait = _gait.move_toward(wish, delta * 5.0)
	var down_share := 0.38 if is_bounding else (0.52 if is_trotting else 0.66)
	var is_moving := speed > 0.06
	var rate := speed / stride if is_moving else 0.0
	_phase = fposmod(_phase + rate * delta, 1.0)
	var velocity := -place.basis.z * speed
	var swinging := 0
	for leg in legs:
		swinging += 1 if leg.swing >= 0.0 else 0
	for leg in legs:
		var home := place * _home(leg)
		if leg.swing < 0.0:
			var beat := leg.beats.dot(_gait) / maxf(_gait.x + _gait.y + _gait.z, 0.01)
			var is_down := fposmod(_phase - beat, 1.0) < down_share
			var gap := Vector2(home.x - leg.planted.x, home.z - leg.planted.z).length()
			var starts := false
			if is_moving:
				starts = leg.was_down and not is_down and gap > 0.01
				# A leg that lags behind a sudden start steps at once rather than stretch.
				starts = starts or gap > stride * 0.62 + 0.04
				leg.swing_time = clampf((1.0 - down_share) / maxf(rate, 0.01), 0.09, 0.34)
			else:
				starts = gap > 0.035 and swinging < 2
				leg.swing_time = 0.2
			leg.was_down = is_down or not is_moving
			if starts:
				leg.swing = 0.0
				leg.lifted_from = leg.planted
				swinging += 1
		if leg.swing >= 0.0:
			leg.swing += delta / leg.swing_time
			# Land ahead of the shoulder, so the body passes over the paw halfway through.
			var left := maxf(1.0 - leg.swing, 0.0) * leg.swing_time
			var held := down_share / maxf(rate, 0.5) * 0.5 if is_moving else 0.0
			var turn := Basis(Vector3.UP, turning * (left + held * 0.5))
			var ahead := place.origin + turn * (home - place.origin) + velocity * (left + held)
			if leg.swing < 0.75 or leg.landing == Vector3.ZERO:
				leg.landing = ahead
				leg.landing.y = floor_at.call(ahead)
			if leg.swing >= 1.0:
				leg.planted = leg.landing
				leg.swing = -1.0
				leg.was_down = true
				steps_taken += 1
			else:
				var t := smoothstep(0.0, 1.0, leg.swing)
				leg.planted = leg.lifted_from.lerp(leg.landing, t)
				leg.planted.y += sin(leg.swing * PI) * float(_kind["lift"]) * lerpf(0.8, 1.5, quick)


# --- The body -------------------------------------------------------------------


func _pose(delta: float, place: Transform3D) -> void:
	var inverse := place.affine_inverse()
	var feet := PackedVector3Array()
	var front := 0.0
	var hind := 0.0
	for leg in legs:
		var foot := inverse * leg.planted
		feet.append(foot)
		var ground := foot.y if leg.swing < 0.0 else (inverse * leg.landing).y
		front += ground * 0.5 if leg.is_front else 0.0
		hind += 0.0 if leg.is_front else ground * 0.5
	var reach := legs[1].joints[0].z - legs[0].joints[0].z
	_slope = lerpf(_slope, clampf(atan2(front - hind, absf(reach)), -0.5, 0.5), 1.0 - exp(-delta * 8.0))
	_height = lerpf(_height, clampf(hind, -0.2, 0.2), 1.0 - exp(-delta * 10.0))

	# Walking rocks the body a little; bounding throws it from the hind legs to the front ones.
	var wave := _phase * TAU
	var pace := clampf(_speed / 0.6, 0.0, 1.0)
	var leap := _gait.z * clampf(_speed / 1.4, 0.0, 1.0)
	var bob := (cos(wave * 2.0) * 0.006 * (1.0 - _gait.z) + cos(wave + 0.6) * -0.032 * leap) * pace
	var breath := sin(_clock * 2.4) * 0.0025
	var lean := _slope + _sit * float(_kind["sit_lean"]) + sin(wave - 0.5) * 0.17 * leap
	lean -= _nibble * 0.16
	var sway := sin(wave) * 0.035 * pace * (1.0 - _gait.z)
	var roll := sin(wave) * 0.03 * pace * (1.0 - _gait.z) - _bend * 0.25 * clampf(_speed / 2.0, 0.0, 1.0)
	var hips_rest := _rest[_hips].origin
	var hips_at := hips_rest + Vector3(
		0.0, _height + bob + breath - _sit * float(_kind["sit_drop"]) - _fear * 0.02 * (1.0 - leap),
		_sit * float(_kind["sit_shift"])
	)
	var torso := Quaternion.from_euler(Vector3(lean, sway - _bend * 0.5, roll))
	var globals: Array[Quaternion] = []
	globals.resize(_rest.size())
	var origins := PackedVector3Array()
	origins.resize(_rest.size())
	_put(_hips, torso * _turn_of(_hips), hips_at, globals, origins)
	_skeleton.set_bone_pose_position(_hips, hips_at)

	# The spine arches as a bounding animal gathers its legs, and curves into turns.
	var arch := sin(wave + 1.1) * 0.24 * leap - _sit * 0.10
	var chest := torso * Quaternion.from_euler(Vector3(arch, _bend - sway * 2.0, 0.0))
	_put(_chest, chest * _turn_of(_chest), hips_at + torso * (_rest[_chest].origin - hips_rest), globals, origins)

	# The head stays level while the body works under it.
	var gaze := Quaternion.from_euler(Vector3(
		_look.y + lean * 0.12 - _nibble * 0.75 + sin(wave * 2.0) * 0.02 * pace, _look.x + _bend * 0.8, _tilt
	))
	var head_at := origins[_chest] + chest * (_rest[_head].origin - _rest[_chest].origin)
	_put(_head, gaze * _turn_of(_head), head_at, globals, origins)
	_move_ears(delta)
	_move_tail(leap)
	for index in range(legs.size()):
		_reach_foot(legs[index], feet[index], globals, origins, torso, chest)


func _turn_of(bone: int) -> Quaternion:
	return _rest[bone].basis.get_rotation_quaternion()


## Sets a bone from its rotation in the pet's own space.
func _put(bone: int, turn: Quaternion, at: Vector3, globals: Array[Quaternion], origins: PackedVector3Array) -> void:
	globals[bone] = turn
	origins[bone] = at
	var parent := _skeleton.get_bone_parent(bone)
	_skeleton.set_bone_pose_rotation(bone, turn if parent < 0 else globals[parent].inverse() * turn)


## Turns a bone from its rest by a rotation in the pet's axes, carried along by its parent.
func _twist(bone: int, turn: Quaternion) -> void:
	var parent := _turn_of(_skeleton.get_bone_parent(bone))
	_skeleton.set_bone_pose_rotation(bone, parent.inverse() * turn * _turn_of(bone))


func _move_ears(delta: float) -> void:
	_until_flick -= delta
	if _until_flick <= 0.0:
		_until_flick = 1.2 + fposmod(_clock * 7.3, 3.5)
		_flick = 1.0
		_flick_ear = 1 - _flick_ear
	_flick = move_toward(_flick, 0.0, delta * 4.5)
	var is_rabbit := _species == &"rabbit"
	for index in range(2):
		var side := 1.0 if index == 0 else -1.0
		var flick := sin(_flick * TAU) * 0.3 * _flick if index == _flick_ear else 0.0
		var back := _fear * (1.15 if is_rabbit else 0.55) + flick
		back += (0.35 * clampf(_speed / 1.5, 0.0, 1.0) + sin(_phase * TAU * 1.0) * 0.12 * _gait.z * clampf(_speed, 0.0, 1.0)) if is_rabbit else 0.0
		_twist(_ears[index], Quaternion.from_euler(Vector3(back, side * -0.2 * _fear + flick * side * 0.6, side * -0.12 * _fear)))


func _move_tail(leap: float) -> void:
	var count := _tail.size()
	for index in range(count):
		var late := index * 0.65
		var aside := sin(_clock * 1.15 - late) * 0.13 + sin(_clock * 0.43 - late) * 0.1 - _bend * 0.4
		var up := sin(_clock * 0.9 - late) * 0.05
		match _species:
			&"dog":
				aside = aside * 0.3 + sin(_clock * 17.0 - late * 0.6) * 0.34 * _wag * (1.0 if index < 2 else 0.4)
				up += _fear * 0.3
			&"cat":
				# Sitting, the tail lies round the paws; in flight it streams out behind.
				up += _sit * [0.62, 0.10, 0.42, 0.55][index]
				up += maxf(_fear, leap) * [0.45, 0.35, 0.35, 0.2][index]
				aside = aside * (1.0 - _sit * 0.5) + _sit * [0.55, 0.85, 0.75, 0.45][index]
			&"rabbit":
				aside *= 0.3
		_twist(_tail[index], Quaternion.from_euler(Vector3(up, aside, 0.0)))


## Bends hip and knee so that the paw meets its place: two lengths and a triangle.
func _reach_foot(
	leg: Leg, foot: Vector3, globals: Array[Quaternion], origins: PackedVector3Array, torso: Quaternion, chest: Quaternion
) -> void:
	var parent := _chest if leg.is_front else _hips
	var carried := chest if leg.is_front else torso
	var hip := origins[parent] + carried * (leg.joints[0] - _rest[parent].origin)
	# The heel lifts as the leg swings and as it trails behind.
	var trail := clampf((foot.z - leg.joints[3].z) * 2.2, -0.35, 0.9)
	var peel := trail if leg.swing < 0.0 else trail * (1.0 - leg.swing) + sin(leg.swing * PI) * (0.7 if leg.is_front else 0.45)
	peel = maxf(peel, 0.0) if leg.swing < 0.0 else peel
	peel -= (0.0 if leg.is_front else _sit * 0.55)
	var tread := Quaternion(Vector3.RIGHT, -peel)
	var heel := foot + tread * (leg.joints[2] - leg.joints[3])
	var line := heel - hip
	var a := leg.lengths.x
	var b := leg.lengths.y
	var c := clampf(line.length(), absf(a - b) + 0.004, (a + b) * 0.998)
	line = line.normalized()
	# Elbows point back and knees forward, as in the rest pose, turned with the body.
	var rest_line := (leg.joints[2] - leg.joints[0]).normalized()
	var knee_out := leg.joints[1] - leg.joints[0]
	knee_out = carried * (knee_out - rest_line * knee_out.dot(rest_line))
	var pole := (knee_out - line * knee_out.dot(line)).normalized()
	var along := (a * a + c * c - b * b) / (2.0 * c)
	var out := sqrt(maxf(a * a - along * along, 0.0))
	var knee := hip + line * along + pole * out
	heel = hip + line * c
	var upper := _swing_from(carried * (leg.joints[1] - leg.joints[0]), knee - hip) * carried
	var lower := _swing_from(upper * (leg.joints[2] - leg.joints[1]), heel - knee) * upper
	_put(leg.bones[0], upper * leg.rests[0], hip, globals, origins)
	_put(leg.bones[1], lower * leg.rests[1], knee, globals, origins)
	_put(leg.bones[2], tread * leg.rests[2], heel, globals, origins)


static func _swing_from(from: Vector3, to: Vector3) -> Quaternion:
	from = from.normalized()
	to = to.normalized()
	if from.dot(to) > 0.99999:
		return Quaternion.IDENTITY
	return Quaternion(from, to)

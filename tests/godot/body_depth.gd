extends RefCounted
## How deep arms and legs lie in the body in a clip, on the same measured shape as
## tools/character_motion/body.py. Both change together.

## Centimetres from the middle line to the clothes, every 4 cm of height from 0.76 m: ahead, then
## every 30 degrees to one side until behind.
const LEVEL := 0.76
const SURFACE: Array[Array] = [
	[8.6, 8.7, 13.7, 16.5, 15.8, 13.5, 9.7], [8.6, 10.3, 14.0, 16.5, 15.6, 13.8, 9.7], [9.8, 11.2, 14.0, 15.9, 15.4, 13.6, 10.8],
	[10.5, 11.6, 14.2, 15.3, 14.9, 13.2, 10.8], [10.2, 11.1, 13.7, 13.8, 13.0, 11.6, 9.8], [11.9, 12.5, 14.0, 13.8, 12.6, 11.2, 10.3],
	[10.7, 11.4, 12.1, 11.3, 8.8, 7.1, 6.9], [11.0, 11.5, 11.1, 9.6, 6.9, 5.6, 5.4], [11.0, 15.7, 15.8, 16.0, 14.7, 12.7, 12.5],
	[11.1, 15.6, 15.3, 16.0, 14.4, 11.7, 11.4], [11.3, 15.8, 15.4, 15.6, 15.8, 11.6, 10.6], [10.4, 15.2, 15.9, 15.9, 18.0, 12.2, 10.7],
	[7.2, 11.0, 14.6, 16.0, 19.2, 12.5, 10.9],
]
const PARTS := {"C_Hips": Vector2(0.76, 0.96), "C_Spine": Vector2(0.96, 1.073), "C_Chest": Vector2(1.073, 1.181), "C_UpperChest": Vector2(1.181, 1.24)}
## Share of the bone, thickness, and how far the middle lies behind it.
const THIGH: Array[Vector3] = [Vector3(0, 0.09, 0), Vector3(0.42, 0.09, 0), Vector3(0.46, 0.062, 0), Vector3(1, 0.044, 0)]
const SHIN: Array[Vector3] = [Vector3(0, 0.044, 0.005), Vector3(0.35, 0.05, 0.026), Vector3(0.6, 0.047, 0.02), Vector3(1, 0.038, 0.002)]
const RINGS := 9

var _skeleton: Skeleton3D
var _rests := {}
var _order: Array[int] = []


func _init(skeleton: Skeleton3D) -> void:
	_skeleton = skeleton
	var wanted := PARTS.keys()
	for side: String in ["L", "R"]:
		for part: String in ["LowerArm", "Hand", "Middle1", "UpperLeg", "LowerLeg", "Foot"]:
			wanted.append("%s_%s" % [side, part])
	for part: String in wanted:
		var bone := skeleton.find_bone("J_Bip_" + part)
		while bone >= 0 and bone not in _order:
			_order.append(bone)
			bone = skeleton.get_bone_parent(bone)
	# Parents come before their children in a skeleton.
	_order.sort()
	for bone in _order:
		_rests[bone] = skeleton.get_bone_global_rest(bone)


## The deepest arm and the deepest leg of a clip in metres, each with its frame.
func measure(clip: Animation) -> Dictionary:
	var tracks := {}
	for bone in _order:
		var path := NodePath("%s:%s" % [_skeleton.name, _skeleton.get_bone_name(bone)])
		tracks[bone] = [clip.find_track(path, Animation.TYPE_ROTATION_3D), clip.find_track(path, Animation.TYPE_POSITION_3D)]
	var found := {"arm": -1.0, "arm_frame": 0, "leg": -1.0, "leg_frame": 0}
	for frame in range(roundi(clip.length * 60.0) + 1):
		var poses := _poses(clip, tracks, frame / 60.0)
		var legs := {"L": _leg(poses, "L"), "R": _leg(poses, "R")}
		var arm := maxf(_arm(poses, legs, "L"), _arm(poses, legs, "R"))
		if arm > found.arm:
			found.arm = arm
			found.arm_frame = frame
		var leg := -1.0
		for a: Vector4 in legs.L.slice(RINGS / 2 + 1):
			for b: Vector4 in legs.R.slice(RINGS / 2 + 1):
				leg = maxf(leg, a.w + b.w - Vector3(a.x, a.y, a.z).distance_to(Vector3(b.x, b.y, b.z)))
		if leg > found.leg:
			found.leg = leg
			found.leg_frame = frame
	return found


func _poses(clip: Animation, tracks: Dictionary, time: float) -> Dictionary:
	var poses := {}
	for bone in _order:
		var local := _skeleton.get_bone_rest(bone)
		if tracks[bone][0] >= 0:
			local.basis = Basis(clip.rotation_track_interpolate(tracks[bone][0], time))
		if tracks[bone][1] >= 0:
			local.origin = clip.position_track_interpolate(tracks[bone][1], time)
		var parent := _skeleton.get_bone_parent(bone)
		poses[bone] = poses[parent] * local if parent >= 0 else local
	return poses


func _at(poses: Dictionary, part: String) -> Vector3:
	return poses[_skeleton.find_bone("J_Bip_" + part)].origin


## Rings of a leg: its middle, and its thickness as w.
func _leg(poses: Dictionary, side: String) -> Array[Vector4]:
	var rings: Array[Vector4] = []
	for job: Array in [["_UpperLeg", "_LowerLeg", THIGH], ["_LowerLeg", "_Foot", SHIN]]:
		var bone := _skeleton.find_bone("J_Bip_" + side + job[0])
		var behind: Vector3 = poses[bone].basis * (_rests[bone].basis.inverse() * Vector3.FORWARD)
		var from := _at(poses, side + job[0])
		var to := _at(poses, side + job[1])
		for ring in range(RINGS):
			var share := ring / (RINGS - 1.0)
			var keys: Array[Vector3] = job[2]
			var next := 1
			while keys[next].x < share:
				next += 1
			var key := keys[next - 1].lerp(keys[next], inverse_lerp(keys[next - 1].x, keys[next].x, share))
			var middle := from.lerp(to, share) + behind * key.z
			rings.append(Vector4(middle.x, middle.y, middle.z, key.y))
	return rings


func _arm(poses: Dictionary, legs: Dictionary, side: String) -> float:
	var elbow := _at(poses, side + "_LowerArm")
	var wrist := _at(poses, side + "_Hand")
	var hand := _skeleton.find_bone("J_Bip_%s_Hand" % side)
	var fingers: Vector3 = poses[hand].basis * (_rests[hand].basis.inverse() * (Vector3.RIGHT if side == "L" else Vector3.LEFT))
	var worst := -1.0
	# Half the thickness of the arm at each of these places.
	for spot: Array in [[wrist + fingers * 0.1, 0.012], [wrist + fingers * 0.05, 0.02], [wrist, 0.026], [elbow.lerp(wrist, 0.7), 0.03], [elbow.lerp(wrist, 0.35), 0.035], [elbow, 0.035]]:
		worst = maxf(worst, _in_trunk(poses, spot[0]) + spot[1])
		for leg: Array in legs.values():
			for ring: Vector4 in leg:
				worst = maxf(worst, ring.w + spot[1] - Vector3(ring.x, ring.y, ring.z).distance_to(spot[0]))
	return worst


func _in_trunk(poses: Dictionary, point: Vector3) -> float:
	var worst := -1.0
	for part: String in PARTS:
		var bone := _skeleton.find_bone("J_Bip_" + part)
		var local: Vector3 = _rests[bone] * (poses[bone].affine_inverse() * point)
		if local.y <= PARTS[part].x or local.y > PARTS[part].y:
			continue
		var angle := rad_to_deg(atan2(absf(local.x), local.z - 0.01)) / 30.0
		var level := clampf((local.y - LEVEL) / 0.04, 0.0, SURFACE.size() - 1.0)
		var i := mini(int(level), SURFACE.size() - 2)
		var j := mini(int(angle), 5)
		var low: float = lerpf(SURFACE[i][j], SURFACE[i][j + 1], angle - j)
		var high: float = lerpf(SURFACE[i + 1][j], SURFACE[i + 1][j + 1], angle - j)
		worst = maxf(worst, lerpf(low, high, level - i) / 100.0 - Vector2(local.x, local.z - 0.01).length())
	return worst

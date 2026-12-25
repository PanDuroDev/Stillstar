extends SceneTree
## Puts the real player on a slope, on stairs, and beside a wall, and measures the drawn body: do
## both feet stand on their own ground, does the body lean the right way, does a hand find the wall.
## Every place is also measured with the system switched off, so a check that proves nothing fails.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/godot/body_motion_tests.gd

const PLAYER_SCENE := "res://scenes/player/player.tscn"
const SLOPE := 24.0
const RISE := 0.17
const RUN := 0.32

var _assertion_count := 0
var _failure_count := 0
var _player: PlayerController
var _skeleton: Skeleton3D
var _motion: BodyMotion
var _gaps: PackedFloat32Array = []
var _hips: PackedVector3Array = []
var _bodies: PackedVector3Array = []
var _spine: PackedVector3Array = []
var _hands: Array[PackedVector3Array] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_springs()
	await _build()
	await _test_flat()
	await _test_slope()
	await _test_stairs()
	await _test_lean()
	await _test_blow()
	await _test_breath()
	await _test_wall()
	print("Body motion tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame


func _block(size: Vector3, place: Transform3D) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	root.add_child(body)
	body.global_transform = place


func _build() -> void:
	_block(Vector3(400, 1, 400), Transform3D(Basis.IDENTITY, Vector3(0, -0.5, 0)))
	# It climbs towards -Z from z = 0, around x = 20.
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(SLOPE))
	_block(Vector3(12, 1, 24), Transform3D(tilt, Vector3(20, 0, 0) + tilt * Vector3(0, -0.5, -12)))
	for step in range(14):
		_block(Vector3(8, RISE * (step + 1), RUN), Transform3D(Basis.IDENTITY, Vector3(40, RISE * (step + 1) * 0.5, -RUN * (step + 0.5))))
	_block(Vector3(0.4, 4, 12), Transform3D(Basis.IDENTITY, Vector3(60 + 0.2 + 0.42, 2, 0)))
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawnPoint"
	root.add_child(spawn)
	_player = (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	root.add_child(_player)
	_skeleton = _player.get_node(^"VisualRoot/Character/Skeleton3D") as Skeleton3D
	await _wait(5)
	_motion = (_player.get_node(^"PlayerAnimator") as PlayerAnimator).body_motion
	_skeleton.skeleton_updated.connect(_record)


func _bone(name: String) -> Transform3D:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone(name))


## How far the sole of the nearer end of each foot is from the ground under it.
func _record() -> void:
	var space := _player.get_world_3d().direct_space_state
	for side: String in ["L", "R"]:
		var gap := INF
		for part: String in ["Foot", "ToeBase"]:
			var bone := "J_Bip_%s_%s" % [side, part]
			var at := _bone(bone).origin
			var high := _skeleton.get_bone_global_rest(_skeleton.find_bone(bone)).origin.y
			var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP, at + Vector3.DOWN * 2.0, 1, [_player.get_rid()])
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				var off := (at - (hit.position as Vector3)).dot(hit.normal) - high
				if absf(off) < absf(gap):
					gap = off
		_gaps.append(gap)
	_hips.append(_bone(BodyMotion.HIPS).origin)
	_bodies.append(_player.global_position)
	_spine.append(_bone("J_Bip_C_UpperChest").origin - _bone(BodyMotion.HIPS).origin)
	_hands.append(PackedVector3Array([_bone("J_Bip_L_Hand").origin, _bone("J_Bip_R_Hand").origin]))


func _clear() -> void:
	_gaps.clear()
	_hips.clear()
	_bodies.clear()
	_spine.clear()
	_hands.clear()


func _put(place: Vector3, facing: float) -> void:
	for action: String in ["move_forward", "sprint", "crouch"]:
		_press(action, false)
	_player.velocity = Vector3.ZERO
	_player.global_position = place
	_player.get_node(^"VisualRoot").rotation.y = deg_to_rad(facing)
	_motion.exertion = 0.0
	await _wait(50)
	_clear()


func _press(action: String, is_down: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = is_down
	event.strength = 1.0 if is_down else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _worst_gap() -> float:
	var worst := 0.0
	for gap in _gaps:
		worst = maxf(worst, absf(gap))
	return worst


func _test_springs() -> void:
	var small := PoseInertia.turn_between(Quaternion.IDENTITY, -Quaternion(Vector3.UP, 0.5))
	_expect(small.is_equal_approx(Vector3.UP * 0.5), "the shorter of two turns is taken")
	_expect(PoseInertia.turned_by(small).is_equal_approx(Quaternion(Vector3.UP, 0.5)), "a turn survives there and back")
	_expect(is_equal_approx(BodyMotion.lean_for(BodyMotion.GRAVITY), 45.0), "an acceleration of 1 g leans by 45 degrees")
	_expect(is_equal_approx(BodyMotion.stride_for(1.0, true), 1.0), "a gait at its own speed is left alone")
	for pace: float in [0.7, 1.3]:
		_expect(absf(BodyMotion.stride_for(pace, true) - 1.0) > absf(BodyMotion.stride_for(pace, false) - 1.0), "a runner changes the steps' length more than a walker")


func _test_flat() -> void:
	await _put(Vector3(0, 0.02, 0), 0.0)
	await _wait(30)
	_expect(_worst_gap() < 0.02, "level ground: feet stay on it, %.1f cm" % (_worst_gap() * 100.0))
	var low := _hips[-1].y
	_motion.active = false
	await _wait(5)
	# The capsule itself hovers a little.
	_expect(absf(_hips[-1].y - low) < 0.025, "level ground: the pose is the clip's own, %.1f cm" % (absf(_hips[-1].y - low) * 100.0))
	_motion.active = true


	# At the start of a run the hips must not dive: the coat would fly up.
	await _put(Vector3(0, 0.02, 0), 0.0)
	_press("move_forward", true)
	await _wait(60)
	_press("move_forward", false)
	var with := _range_of_hips()
	_motion.active = false
	await _put(Vector3(0, 0.02, 0), 0.0)
	_press("move_forward", true)
	await _wait(60)
	_press("move_forward", false)
	var without := _range_of_hips()
	_motion.active = true
	_expect(with - without < 0.05, "a start: the hips go up and down by %.1f cm, and %.1f in the clip" % [with * 100.0, without * 100.0])


func _range_of_hips() -> float:
	var low := INF
	var high := -INF
	for at in _hips:
		low = minf(low, at.y)
		high = maxf(high, at.y)
	return high - low


func _test_slope() -> void:
	var height := tan(deg_to_rad(SLOPE)) * 6.0
	for facing: float in [0.0, 90.0, 180.0, 215.0]:
		await _put(Vector3(20, height + 0.1, -6), facing)
		await _wait(30)
		var fitted := _worst_gap()
		_motion.active = false
		_clear()
		await _wait(10)
		var plain := _worst_gap()
		_motion.active = true
		_expect(fitted < 0.03, "slope, facing %d: feet are %.1f cm off the ground" % [facing, fitted * 100.0])
		_expect(plain > 0.02, "slope, facing %d: this place would show it, %.1f cm" % [facing, plain * 100.0])
	await _put(Vector3(20, tan(deg_to_rad(SLOPE)) * 2.0 + 0.1, -2), 0.0)
	_press("move_forward", true)
	await _wait(70)
	_press("move_forward", false)
	var deepest := 0.0
	for gap in _gaps:
		deepest = minf(deepest, gap)
	_expect(deepest > -0.06, "uphill run: a foot goes %.1f cm into the ground" % (-deepest * 100.0))


func _test_stairs() -> void:
	# Across the edge of a stair: one foot is a step lower than the other.
	await _put(Vector3(40, RISE * 4 + 0.05, -RUN * 3 - 0.06), 0.0)
	await _wait(30)
	var fitted := _worst_gap()
	_expect(fitted < 0.03, "stairs: feet are %.1f cm off their steps" % (fitted * 100.0))
	await _put(Vector3(40, 0.02, 1.2), 0.0)
	_press("move_forward", true)
	await _wait(75)
	_press("move_forward", false)
	var jump := 0.0
	var lift := 0.0
	for frame in range(1, _hips.size()):
		lift = maxf(lift, _hips[frame].y - _hips[frame - 1].y)
		jump = maxf(jump, _bodies[frame].y - _bodies[frame - 1].y)
	_expect(jump > 0.1, "stairs: the capsule itself jumps %.0f cm" % (jump * 100.0))
	_expect(lift < 0.065, "stairs: the hips rise %.1f cm in one frame" % (lift * 100.0))


func _test_lean() -> void:
	await _put(Vector3(0, 0.02, 0), 0.0)
	_press("move_forward", true)
	await _wait(12)
	var early := _motion._pull
	_expect(early.z < -1.0, "a start leans ahead, %.1f m/s2" % early.z)
	await _wait(80)
	_expect(_motion._pull.length() < 0.6, "a steady run does not lean, %.1f m/s2" % _motion._pull.length())
	_press("move_forward", false)
	await _wait(8)
	_expect(_motion._pull.z > 1.0, "a stop leans back, %.1f m/s2" % _motion._pull.z)


func _test_blow() -> void:
	await _put(Vector3(0, 0.02, 0), 0.0)
	var before := _spine[-1] if not _spine.is_empty() else _bone("J_Bip_C_UpperChest").origin - _bone(BodyMotion.HIPS).origin
	_motion.strike(Vector3.RIGHT, 10.0)
	_clear()
	await _wait(60)
	var most := 0.0
	for along in _spine:
		most = maxf(most, rad_to_deg(along.angle_to(before)))
	_expect(most > 3.0 and most < 14.0, "a blow bends the spine by %.1f degrees" % most)
	_expect((_spine[4] - before).x > 0.005, "a blow bends the spine the way it goes")
	_expect(rad_to_deg(_spine[-1].angle_to(before)) < 1.5, "the spine comes back")


func _test_breath() -> void:
	await _put(Vector3(0, 0.02, 0), 0.0)
	var calm := _motion.exertion
	_press("sprint", true)
	_press("move_forward", true)
	await _wait(300)
	_press("move_forward", false)
	_press("sprint", false)
	var tired := _motion.exertion
	_expect(tired > calm + 0.25, "a sprint tires: %.2f" % tired)
	await _wait(600)
	_expect(_motion.exertion < tired * 0.75, "she gets her breath back: %.2f" % _motion.exertion)


func _test_wall() -> void:
	# The wall is on her right when she looks towards -Z.
	await _put(Vector3(60, 0.02, 2), 0.0)
	var animator := _player.get_node(^"PlayerAnimator") as PlayerAnimator
	_expect(animator._stance == null, "her hands are free")
	await _wait(60)
	var gap := 60.42 - _hands[-1][1].x
	_expect(gap > 0.0 and gap < 0.07, "the right hand is %.1f cm from the wall" % (gap * 100.0))
	_expect(60.42 - _hands[-1][0].x > 0.4, "the left hand is not")
	await _put(Vector3(50, 0.02, 2), 0.0)
	await _wait(40)
	_expect(_motion._touch[1] < 0.02, "without a wall the hand hangs")

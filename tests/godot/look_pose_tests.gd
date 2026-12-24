extends SceneTree
## The head and the held gun follow the view, stop at their limits, and never snap around.
##   godot --headless --fixed-fps 60 --path . --script res://tests/godot/look_pose_tests.gd

const PLAYER_SCENE := "res://scenes/player/player.tscn"
const SETTLE := 60

var _assertion_count: int = 0
var _failure_count: int = 0
var _player: PlayerController
var _combat: PlayerCombat
var _party: Party
var _skeleton: Skeleton3D
## The final pose, which only exists while the skeleton reports it.
var _head := Vector2.ZERO
var _barrel := Vector2.ZERO
var _left_on_gun := Vector3.ZERO


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(200, 1, 200)
	ground.add_child(shape)
	root.add_child(ground)
	ground.position = Vector3(0, -0.5, 0)
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawnPoint"
	root.add_child(spawn)
	_player = (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	root.add_child(_player)
	_combat = _player.get_node(^"Combat") as PlayerCombat
	_party = _player.get_node(^"Party") as Party
	_skeleton = _player.get_node(^"VisualRoot/Character/Skeleton3D") as Skeleton3D
	for _try in range(600):
		await _wait(1)
		if not false in _party._is_ready:
			break
	await _wait(30)
	_skeleton.skeleton_updated.connect(_read_pose)
	# First the head and the gun alone, on a body that stays as it is.
	_player.turns_with_view = false
	_test_limits()
	await _test_head_follows()
	await _test_full_circle()
	await _test_gun_follows()
	_player.turns_with_view = true
	await _test_body_turns()
	await _test_body_waits()
	await _test_feet_hold()
	print("Look pose tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		print("FAIL: ", description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame
		await process_frame


func _press(action: String, is_down: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = is_down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _read_pose() -> void:
	var ahead := _player.facing_direction()
	var local := _skeleton.global_basis.inverse() * ahead
	var head := _skeleton.find_bone(LookPose.HEAD)
	var turned := (
		_skeleton.get_bone_global_pose(head).basis
		* _skeleton.get_bone_global_rest(head).basis.inverse()
	)
	_head = LookPose.angles_between(ahead, _skeleton.global_basis * turned * local)
	var gun := _skeleton.get_bone_global_pose(_skeleton.find_bone(PoseOverlay.WEAPON))
	_barrel = LookPose.angles_between(ahead, _skeleton.global_basis * gun.basis.y)
	var hand := _skeleton.get_bone_global_pose(_skeleton.find_bone(&"J_Bip_L_Hand"))
	_left_on_gun = gun.affine_inverse() * hand.origin


## Turns the view away from where the body faces, in degrees; level is the resting camera.
func _look(yaw: float, pitch: float, frames: int = SETTLE) -> void:
	var ahead := _player.facing_direction()
	var rig := _combat.camera_rig
	rig._yaw = rad_to_deg(atan2(-ahead.x, -ahead.z)) + yaw
	rig._pitch = rig.default_pitch_degrees + pitch
	await _wait(frames)


func _test_limits() -> void:
	for view: float in [-180.0, -90.0, -30.0, 0.0, 30.0, 90.0, 180.0]:
		var turn := LookPose.limited(Vector2(view, view * 0.4), 60.0, 32.0, 30.0)
		_expect(absf(turn.x) <= 60.0 and absf(turn.y) <= 32.0, "%d degrees stays inside the limits" % view)
	_expect(is_equal_approx(LookPose.soft_limit(20.0, 60.0), 20.0), "small turns are followed fully")
	_expect(LookPose.limited(Vector2(179, 0), 60.0, 32.0, 30.0).length() < 0.01, "a view from the front lets go")


func _test_head_follows() -> void:
	await _look(0.0, 0.0)
	_expect(_head.length() < 4.0, "looking ahead, the head faces ahead: %s" % _head)
	for side: float in [-1.0, 1.0]:
		await _look(30.0 * side, 0.0)
		_expect(absf(_head.x - 30.0 * side) < 4.0, "the head turns with the view: %s" % _head)
		await _look(95.0 * side, 0.0)
		_expect(_head.x * side > 45.0 and _head.x * side < 63.0, "the head stops at its limit: %s" % _head)
	await _look(0.0, 25.0)
	_expect(_head.y > 15.0 and _head.y < 35.0, "the head looks up: %s" % _head)
	await _look(0.0, -40.0)
	_expect(_head.y < -15.0 and _head.y > -33.0, "the head looks down: %s" % _head)
	await _look(180.0, 0.0)
	_expect(_head.length() < 4.0, "seen from the front, the head faces ahead: %s" % _head)


func _test_full_circle() -> void:
	await _look(0.0, 0.0)
	var largest := 0.0
	var fastest := 0.0
	var before := _head.x
	for step in range(240):
		await _look(step * 3.0, 0.0, 1)
		largest = maxf(largest, absf(_head.x))
		fastest = maxf(fastest, absf(_head.x - before))
		before = _head.x
	_expect(largest < 63.0, "circling the character never turns the head too far: %.1f" % largest)
	_expect(fastest < 8.0, "and never snaps it around: %.1f degrees in a frame" % fastest)


func _test_gun_follows() -> void:
	_combat.weapons = _party.arsenal
	for index in range(_combat.weapons.size()):
		var weapon := _combat.weapons[index]
		if not weapon.is_gun():
			continue
		_combat.equip(index)
		await _look(0.0, 0.0)
		var level := _barrel
		var grip := _left_on_gun
		for view: Vector2 in [Vector2(40, 0), Vector2(-40, 0), Vector2(0, 28), Vector2(0, -28)]:
			await _look(view.x, view.y)
			var moved := _barrel - level
			moved.x = wrapf(moved.x, -180.0, 180.0)
			var along := moved.dot(view.normalized())
			_expect(along > 12.0 and along < 60.0, "%s follows %s: %s" % [weapon.id, view, moved])
			_expect(grip.distance_to(_left_on_gun) < 0.02, "%s stays in both hands: %.3f m" % [weapon.id, grip.distance_to(_left_on_gun)])
		await _look(20.0, -10.0)
		_press("secondary_action", true)
		await _wait(SETTLE)
		if not weapon.has_scope():
			_expect(absf(_barrel.y - _head.y) < 14.0, "raised, %s and the head agree: %s %s" % [weapon.id, _barrel, _head])
		_press("secondary_action", false)
		await _wait(90)


## Degrees between the way the body faces and the view.
func _gap() -> float:
	return absf(LookPose.angles_between(_player.facing_direction(), _player.view_direction()).x)


## However she stands, she turns round to where the player looks.
func _test_body_turns() -> void:
	for index in range(-1, _combat.weapons.size()):
		_combat.equip(index)
		var held: StringName = &"nothing" if index < 0 else _combat.weapons[index].id
		await _wait(40)
		for view: float in [180.0, -120.0, 90.0]:
			await _look(view, 0.0, 90)
			_expect(_gap() < 4.0, "with %s she turns %d degrees: %.1f left" % [held, view, _gap()])
			_expect(_head.length() < 6.0, "and then her head is straight: %s" % _head)
	_combat.equip(-1)
	_press("crouch", true)
	await _wait(30)
	await _look(180.0, 0.0, 90)
	_expect(_player.is_crouching() and _gap() < 4.0, "crouching she turns too: %.1f left" % _gap())
	_press("crouch", false)
	await _wait(30)
	for index in range(_combat.weapons.size()):
		if _combat.weapons[index].id == &"rifle":
			_combat.equip(index)
			await _wait(30)
			_combat.gunplay._rounds[&"rifle"] = 3
			_combat.gunplay.reload()
			await _look(180.0, 0.0, 70)
			_expect(_gap() < 4.0, "while she reloads as well: %.1f left" % _gap())
			await _wait(120)
	_combat.equip(-1)
	await _wait(30)


func _test_body_waits() -> void:
	await _look(0.0, 0.0)
	var before := _player.facing_direction()
	await _look(60.0, 0.0)
	_expect(before.angle_to(_player.facing_direction()) < 0.01, "a look aside turns only the head")
	await _look(0.0, 0.0)
	_press("move_backward", true)
	await _wait(50)
	_press("move_backward", false)
	await _wait(60)
	_expect(_gap() > 170.0, "who runs to the camera and stops still faces it: %.1f" % _gap())
	_combat.camera_rig._yaw += 15.0
	await _wait(90)
	_expect(_gap() < 4.0, "until the player looks around: %.1f left" % _gap())
	_player.turns_with_view = false
	await _look(180.0, 0.0)
	_expect(_gap() > 170.0, "a scene can keep her as she is")
	_player.turns_with_view = true
	await _wait(90)


## In a turn one foot is always on the ground and does not slide, and both end in the stance.
func _test_feet_hold() -> void:
	await _look(0.0, 0.0, 90)
	var steps := (_player.get_node(^"PlayerAnimator") as PlayerAnimator).turn_steps
	var sides: Array[float] = []
	steps.stepped.connect(func(side: float) -> void: sides.append(side))
	var feet: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var read := func() -> void:
		for foot in range(2):
			feet[foot] = _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone(TurnSteps.LEGS[foot][2])).origin
	_skeleton.skeleton_updated.connect(read)
	await _wait(2)
	var start: Array[Vector3] = feet.duplicate()
	await _look(180.0, 0.0, 1)
	var slid := 0.0
	var highest := 0.0
	for _frame in range(100):
		var before: Array[Vector3] = feet.duplicate()
		await _wait(1)
		slid = maxf(slid, minf(before[0].distance_to(feet[0]), before[1].distance_to(feet[1])))
		highest = maxf(highest, maxf(feet[0].y - start[0].y, feet[1].y - start[1].y))
	_skeleton.skeleton_updated.disconnect(read)
	_expect(slid < 0.012, "one foot always stands: %.3f m in a frame" % slid)
	_expect(highest > 0.03, "the other is lifted: %.3f m" % highest)
	_expect(sides.size() >= 4 and -1.0 in sides and 1.0 in sides, "both feet step: %s" % [sides])
	_expect(not steps.is_turning(), "afterwards the legs are free again")
	var width := start[0].distance_to(start[1])
	_expect(absf(feet[0].distance_to(feet[1]) - width) < 0.02, "and she stands as before")

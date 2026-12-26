extends SceneTree
## Climbing over edges, sitting down, long waits, and the way into and out of the water, on plain boxes.
##   godot --headless --path . --fixed-fps 60 --script res://tests/godot/world_task_tests.gd

var _assertion_count := 0
var _failure_count := 0
var _player: PlayerController
var _combat: PlayerCombat
var _animator: PlayerAnimator
var _boxes: Array[Node] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_box(Vector3(60, 1, 60), Vector3(0, -0.5, 0), false)
	_player = (load("res://scenes/player/player.tscn") as PackedScene).instantiate() as PlayerController
	root.add_child(_player)
	_combat = _player.get_node("Combat") as PlayerCombat
	_animator = _player.get_node("PlayerAnimator") as PlayerAnimator
	await _wait(2)
	await _test_climbs()
	await _test_no_climb()
	await _test_catch()
	await _test_seat()
	await _test_ground()
	await _test_waits()
	await _test_water()
	print("World task tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame


func _box(size: Vector3, middle: Vector3, is_prop := true) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	# Before it enters the world, or it would push her away from the origin.
	body.position = middle
	root.add_child(body)
	if is_prop:
		_boxes.append(body)
	return body


## A block of this height whose near face is one metre ahead.
func _block(height: float, depth := 3.0) -> void:
	_box(Vector3(4, height, depth), Vector3(0, height * 0.5, -1.0 - depth * 0.5))


func _reset(place := Vector3.ZERO) -> void:
	for action in ["move_forward", "jump", "rest"]:
		Input.action_release(action)
	for box in _boxes:
		box.queue_free()
	_boxes.clear()
	_combat.equip(-1)
	_player.stop_task()
	await _wait(2)
	_player.global_position = place + Vector3.UP * 0.02
	_player.velocity = Vector3.ZERO
	(_player.get_node("VisualRoot") as Node3D).rotation.y = 0.0
	await _wait(20)


func _tap(action: String) -> void:
	Input.action_press(action)
	await _wait(2)
	Input.action_release(action)


func _hips() -> Vector3:
	var skeleton := _player.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("J_Bip_C_Hips")).origin


func _hand() -> Vector3:
	var skeleton := _player.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("J_Bip_R_Hand")).origin


## Walks at the wall and jumps.
func _go_over(height: float) -> Array[StringName]:
	Input.action_press("move_forward")
	await _wait(14)
	Input.action_press("jump")
	await _wait(2)
	Input.action_release("jump")
	Input.action_release("move_forward")
	var shown: Array[StringName] = []
	var last := _hips()
	var worst := 0.0
	var gap := 0.0
	for _frame in range(130):
		await physics_frame
		if _player.is_climbing():
			var clip := _player.task.clip
			if clip not in shown:
				shown.append(clip)
			if clip == &"Climb_High" and absf(_player.task._time * 60.0 - 24.0) < 8.0:
				gap = maxf(gap, absf(_hand().y - height))
			worst = maxf(worst, _hips().distance_to(last))
		last = _hips()
	if shown == [&"Climb_High"]:
		_expect(gap < 0.09, "the hands lie on an edge of %.2f m: %.2f m off" % [height, gap])
	if not shown.is_empty():
		_expect(worst < 0.14, "the hips never jump on a climb of %.1f m: %.2f m in a frame" % [height, worst])
	return shown


func _test_climbs() -> void:
	for case: Array in [[0.7, &"Climb_Low"], [1.0, &"Climb_Low"], [1.3, &"Climb_Low"], [1.55, &"Climb_High"], [1.9, &"Climb_High"], [2.15, &"Climb_High"]]:
		await _reset()
		_combat.equip(0)
		_block(case[0])
		await _wait(4)
		var shown: Array[StringName] = await _go_over(case[0])
		_expect(shown == [case[1]], "%.2f m are climbed with %s: %s" % [case[0], case[1], shown])
		_expect(absf(_player.global_position.y - case[0]) < 0.06 and _player.is_on_floor(), "she stands on top of %.2f m: %.2f" % [case[0], _player.global_position.y])
		_expect(_player.task == null and _player.collision_mask != 0, "and is her own again")
		_expect(_combat.weapon == null, "with empty hands")


func _test_no_climb() -> void:
	await _reset()
	_block(2.6)
	_expect((await _go_over(2.6)).is_empty() and _player.global_position.y < 0.1, "2.6 m are too high")
	await _reset()
	_block(1.5, 0.1)
	_expect((await _go_over(1.5)).is_empty(), "nobody stands on a board")
	await _reset()
	_block(1.5)
	_box(Vector3(4, 0.4, 3), Vector3(0, 2.9, -2.5))
	_expect((await _go_over(1.5)).is_empty(), "nor under a low roof")
	await _reset()
	_block(1.5)
	await _wait(4)
	await _tap("jump")
	await _wait(4)
	_expect(_player.task == null and _player.velocity.y > 1.0, "without a way it is a jump")


func _test_catch() -> void:
	await _reset()
	_block(2.3)
	_player.global_position = Vector3(0, 1.2, -0.45)
	_player.velocity = Vector3.ZERO
	Input.action_press("move_forward")
	await _wait(6)
	_expect(_player.is_climbing(), "an edge is caught in the air")
	Input.action_release("move_forward")
	await _wait(80)
	_expect(absf(_player.global_position.y - 2.3) < 0.06, "and climbed: %.2f" % _player.global_position.y)


func _test_seat() -> void:
	await _reset()
	_box(Vector3(2.1, 0.46, 0.55), Vector3(0, 0.23, -1.3))
	await _wait(4)
	await _tap("rest")
	await _wait(200)
	_expect(_player.is_busy() and _player.task.clip == &"Seat_Idle", "she sits on a bench")
	_expect(_player.facing_direction().dot(Vector3.BACK) > 0.99, "with her back to it")
	var hips := _hips()
	_expect(hips.z < -1.02 and hips.z > -1.4 and absf(hips.y - 0.56) < 0.08, "the hips are on the seat: %s" % hips)
	_expect(_combat.damageable != null and not _combat.is_safe(), "she is not safe there")
	Input.action_press("move_backward")
	var has_hopped := false
	for _frame in range(90):
		await physics_frame
		has_hopped = has_hopped or _animator.is_showing(&"Jump")
	_expect(not has_hopped, "and leaves it on her feet")
	Input.action_release("move_backward")
	_expect(_player.task == null and _player.is_on_floor() and _player.global_position.y < 0.1, "a step brings her up")
	await _reset()
	_box(Vector3(2.1, 0.46, 0.55), Vector3(0, 0.23, -1.3))
	await _wait(4)
	await _tap("rest")
	await _wait(200)
	_combat.equip(0)
	await _wait(100)
	_expect(_player.task == null, "a call to arms brings her up")


func _test_ground() -> void:
	await _reset()
	await _tap("rest")
	await _wait(90)
	_expect(_player.is_busy() and _player.task.clip == &"Ground_Idle" and _hips().y < 0.4, "without a seat she sits on the ground")
	var hit := CombatHit.new()
	hit.damage = 5.0
	hit.impact = 1
	hit.knockback = Vector3.BACK * 3.0
	hit.point = _player.global_position + Vector3.UP
	hit.sweep = Vector3.BACK
	_combat.damageable.take(hit)
	await _wait(3)
	_expect(_player.task == null and _combat.action == PlayerCombat.Action.HURT, "a blow ends it")
	await _wait(60)


func _test_waits() -> void:
	await _reset()
	var seen := {}
	_animator._wait_left = 0.1
	for _round in range(4):
		await _wait(20)
		var now := StringName(_animator._animation_player.current_animation)
		_expect(now in PlayerAnimator.WAITS and not seen.get(&"last", &"") == now, "a wait begins, never the same twice: %s" % now)
		seen[&"last"] = now
		await _wait(280)
		_expect(_animator._animation_player.current_animation == &"Idle", "and ends in standing")
		_animator._wait_left = 0.1
	await _wait(30)
	Input.action_press("move_forward")
	await _wait(6)
	_expect(not StringName(_animator._animation_player.current_animation) in PlayerAnimator.WAITS, "a step ends it")
	Input.action_release("move_forward")
	await _wait(60)
	_combat.equip(0)
	await _wait(700)
	_expect(not StringName(_animator._animation_player.current_animation) in PlayerAnimator.WAITS, "nobody stretches with a sword in the hand")


func _test_water() -> void:
	await _reset()
	_block(2.3)
	await _wait(2)
	# As deep as she floats, with the edge 40 cm above the water.
	_player.global_position = Vector3(0, 0.55, -0.45)
	_player.velocity = Vector3.ZERO
	_player._is_swimming = true
	Input.action_press("move_forward")
	Input.action_press("jump")
	_player.set_physics_process(false)
	await _wait(1)
	_player.set_physics_process(true)
	_expect(_player._try_climb(_player.wish_direction()) and _player.is_climbing(), "out of the water she climbs onto the edge")
	Input.action_release("move_forward")
	Input.action_release("jump")
	_player._is_swimming = false
	await _wait(80)
	await _reset()
	for case: Array in [[-5.0, true], [0.0, false]]:
		_animator._was_swimming = false
		_player.velocity.y = case[0]
		var chosen := _animator._through_water(&"Swim_Idle", true, false)
		_expect((chosen == &"Water_In") == case[1], "a fall into the water is a plunge, wading in is not")
	_player.velocity = Vector3.ZERO
	_animator._was_swimming = true
	_expect(_animator._through_water(&"Idle", false, false) == &"Water_Out", "out of the water she straightens up")
	_animator._was_swimming = true
	_expect(_animator._through_water(&"Jog_Fwd", false, true) == &"Jog_Fwd" and _animator.is_gesturing(&"Water_Out"), "or does so while she walks")

extends SceneTree
## Headless checks of the combat rules on a flat floor: every weapon against a real target.

const PLAYER_SCENE := "res://scenes/player/player.tscn"
const SENTINEL_SCENE := "res://scenes/combat/training_sentinel.tscn"

var _assertion_count := 0
var _failure_count := 0
var _player: PlayerController
var _combat: PlayerCombat
var _sentinel: TrainingSentinel


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_damage_rules()
	_test_scatter()
	await _build_arena()
	_test_weapon_resources()
	_test_blade_faces_forward()
	for index in range(2):
		await _test_combo(index)
		await _test_heavy(index)
		await _test_blade_misses_far_target(index)
		await _test_melee_ultimate(index)
	for index in range(2, 4):
		await _test_gun(index)
		await _test_gun_ultimate(index)
	await _test_semi_automatic()
	await _test_wall_stops_bullets()
	await _test_dodge()
	await _test_perfect_dodge()
	await _test_parry()
	await _test_enemy_blow_lands()
	await _test_daze_and_break()
	await _test_fall_and_return()
	await _test_sheathing()

	print("Combat tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame


func _box(size: Vector3, place: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	root.add_child(body)
	body.global_position = place
	return body


func _build_arena() -> void:
	_box(Vector3(400, 1, 400), Vector3(0, -0.5, 0))
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawnPoint"
	root.add_child(spawn)
	_player = (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	root.add_child(_player)
	_combat = _player.get_node(^"Combat") as PlayerCombat
	_sentinel = (load(SENTINEL_SCENE) as PackedScene).instantiate() as TrainingSentinel
	_sentinel.is_passive = true
	root.add_child(_sentinel)
	await _wait(5)


## Everyone fresh, the target straight ahead at a distance.
func _reset(distance: float, weapon: int, is_passive: bool = true) -> void:
	for action: String in ["primary_action", "secondary_action", "move_forward", "sprint"]:
		_press(action, false)
	CombatClock.reset()
	_combat.gunplay.interrupt()
	_combat._stop_action()
	_combat.damageable.restore()
	_combat.equip(weapon)
	_combat.energy = 0.0
	_combat._command = &""
	_combat._dodge_count = 0
	_combat._counter_left = 0.0
	_combat._combo_left = 0.0
	_player.velocity = Vector3.ZERO
	_player.global_position = Vector3(0, 0.05, 0)
	_player.get_node(^"VisualRoot").rotation.y = 0.0
	_sentinel.is_passive = is_passive
	_sentinel.velocity = Vector3.ZERO
	_sentinel._home = Vector3(0, 0.05, -distance)
	_sentinel.damageable.restore()
	_sentinel._enter(TrainingSentinel.State.RESTING)
	_sentinel._stop_left = 0.0
	_sentinel._shape.disabled = false
	_sentinel.global_position = _sentinel._home
	await _wait(20)


func _press(action: String, is_down: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = is_down
	event.strength = 1.0 if is_down else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(action: String) -> void:
	_press(action, true)
	await _wait(2)
	_press(action, false)


func _lost() -> float:
	return _sentinel.damageable.maximum_health - _sentinel.damageable.health


func _until_free(limit: int = 400) -> int:
	for frame in range(limit):
		if _combat.action == PlayerCombat.Action.FREE:
			return frame
		await physics_frame
	return limit


func _test_damage_rules() -> void:
	var life := Damageable.new()
	life.daze_limit = 20.0
	life._ready()
	var hit := CombatHit.new()
	hit.damage = 10.0
	hit.daze = 20.0
	_expect(life.take(hit) == Damageable.Result.LANDED and life.health == 90.0, "a hit takes its damage")
	_expect(life.is_dazed(), "a full bar dazes")
	life.take(hit)
	_expect(is_equal_approx(life.health, 75.0), "a dazed target takes half as much again")
	life.advance(life.daze_duration + 0.1)
	_expect(not life.is_dazed() and life.daze == 0.0, "the daze ends empty")
	life.guard = func(_hit: CombatHit) -> bool: return true
	_expect(life.take(hit) == Damageable.Result.BLOCKED and is_equal_approx(life.health, 75.0), "a guard blocks")
	life.guard = Callable()
	hit.damage = 500.0
	life.take(hit)
	_expect(not life.is_alive() and life.take(hit) == Damageable.Result.IGNORED, "the fallen take no more hits")
	life.free()


func _test_scatter() -> void:
	var straight := Vector3(0.3, 0.2, -1.0).normalized()
	for step in range(20):
		var way := Gunplay.scatter(straight, 3.0, step / 20.0, 1.0)
		_expect(absf(rad_to_deg(way.angle_to(straight)) - 3.0) < 0.05, "scatter stays inside its cone")
	_expect(Gunplay.scatter(straight, 0.0, 0.5, 1.0).is_equal_approx(straight), "no spread is straight")


func _test_weapon_resources() -> void:
	_expect(_combat.weapons.size() == 4, "four weapons")
	for weapon in _combat.weapons:
		_expect(weapon.is_valid(), "%s is complete" % weapon.id)
		var clips: Array[StringName] = [weapon.idle_clip, weapon.run_clip]
		for attack: AttackData in weapon.combo + [weapon.heavy, weapon.dash, weapon.ultimate] as Array[AttackData]:
			if attack == null:
				continue
			clips.append(attack.clip)
			var clip := _combat.animator.clip(attack.clip)
			_expect(clip != null and attack.end_frame <= clip.length * 60.0 + 1.0, "%s fits its clip" % attack.clip)
		if weapon.is_gun():
			clips.append_array([weapon.aim_clip, weapon.fire_clip, weapon.reload_clip])
		for name in clips:
			_expect(_combat.animator.clip(name) != null, "%s has the clip %s" % [weapon.id, name])


## Every cut reaches in front of the character at some moment.
func _test_blade_faces_forward() -> void:
	for weapon in _combat.weapons:
		if weapon.is_gun():
			continue
		for attack: AttackData in weapon.combo + [weapon.heavy, weapon.dash, weapon.ultimate] as Array[AttackData]:
			var blade := ClipSampler.new(_combat.animator.clip(attack.clip), _combat._skeleton, &"Weapon")
			for cut in attack.cuts:
				var reach := -INF
				for frame in range(int(cut.x), int(cut.y) + 1):
					reach = maxf(reach, (blade.at(frame / 60.0) * Vector3(0, weapon.blade_end, 0)).z)
				_expect(reach > 0.8, "%s %s cuts %.2f m ahead" % [weapon.id, attack.clip, reach])


func _test_combo(index: int) -> void:
	await _reset(2.2, index)
	var weapon := _combat.weapons[index]
	var expected := 0.0
	for step in range(weapon.combo.size()):
		await _tap("primary_action")
		for _frame in range(200):
			if _combat.strike.attack == weapon.combo[step] and _combat.strike.can_chain():
				break
			await physics_frame
		expected += weapon.combo[step].damage[0]
		_expect(is_equal_approx(_lost(), expected), "%s combo hit %d: lost %.0f of %.0f" % [weapon.id, step + 1, _lost(), expected])
	await _until_free()
	_expect(_combat.energy > 0.0, "hits charge energy")
	_expect(_player.global_position.distance_to(_sentinel.global_position) > 0.7, "the bodies stay apart")


func _test_heavy(index: int) -> void:
	var weapon := _combat.weapons[index]
	await _reset(2.2, index)
	await _tap("secondary_action")
	await _until_free()
	var quick := _lost()
	_expect(is_equal_approx(quick, weapon.heavy.damage[0]), "%s heavy lands: %.0f" % [weapon.id, quick])
	await _reset(2.2, index)
	_press("secondary_action", true)
	await _wait(130)
	_press("secondary_action", false)
	await _until_free()
	_expect(is_equal_approx(_lost(), quick * MeleeStrike.CHARGED_DAMAGE), "%s holding charges: %.0f" % [weapon.id, _lost()])


func _test_blade_misses_far_target(index: int) -> void:
	await _reset(12.0, index)
	await _tap("primary_action")
	await _until_free()
	_expect(_lost() == 0.0, "a far target is out of reach")


func _test_melee_ultimate(index: int) -> void:
	await _reset(3.5, index)
	await _tap("ultimate")
	await _wait(5)
	_expect(_combat.action == PlayerCombat.Action.FREE, "no ultimate without energy")
	await _wait(20)
	_combat.energy = 100.0
	await _tap("ultimate")
	await _until_free()
	var total := 0.0
	for amount in _combat.weapon.ultimate.damage:
		total += amount
	_expect(is_equal_approx(_lost(), total), "%s ultimate: lost %.0f of %.0f" % [_combat.weapon.id, _lost(), total])
	_expect(_combat.energy == 0.0, "the ultimate spends all energy")


func _test_gun(index: int) -> void:
	await _reset(12.0, index)
	var gun := _combat.gunplay
	var weapon := _combat.weapon
	_press("secondary_action", true)
	await _wait(30)
	_expect(gun.is_aiming and gun.is_raised(), "%s aims" % weapon.id)
	var muzzle := _combat._model.muzzle_position()
	var barrel := _combat._model.global_basis.y.normalized()
	var off := rad_to_deg(barrel.angle_to(muzzle.direction_to(gun.aim_point())))
	_expect(off < 6.0, "%s points at the target: %.1f degrees off" % [weapon.id, off])
	_press("secondary_action", false)
	var before := gun.rounds()
	for _shot in range(before):
		if weapon.is_automatic:
			_press("primary_action", true)
			await _wait(6)
		else:
			await _tap("primary_action")
			await _wait(14)
	_press("primary_action", false)
	_expect(gun.rounds() < before and _lost() > weapon.shot_damage * before * 0.6, "%s hits from the hip: %.0f" % [weapon.id, _lost()])
	for _frame in range(60):
		if gun.rounds() == 0:
			break
		await _tap("primary_action")
		await _wait(8)
	await _tap("primary_action")
	await _wait(5)
	_expect(gun.is_reloading(), "%s reloads when empty" % weapon.id)
	# Measured when the pose is final, as it is drawn.
	var skeleton := _combat._skeleton
	var gaps := PackedFloat32Array()
	var measure := func() -> void:
		if gun.is_magazine_in_hand():
			var magazine := _combat._model.magazine() as MeshInstance3D
			var middle := magazine.global_transform * magazine.get_aabb().get_center()
			var hand := skeleton.get_bone_global_pose(skeleton.find_bone(Gunplay.LEFT_HAND))
			gaps.append(middle.distance_to(skeleton.global_transform * hand.origin))
	skeleton.skeleton_updated.connect(measure)
	for _frame in range(260):
		if not gun.is_reloading():
			break
		await physics_frame
	skeleton.skeleton_updated.disconnect(measure)
	var farthest := 0.0
	for gap in gaps:
		farthest = maxf(farthest, gap)
	_expect(farthest > 0.0 and farthest < 0.2, "%s magazine stays in the hand: %.2f m" % [weapon.id, farthest])
	_expect(gun.rounds() == weapon.magazine_size, "%s is full again" % weapon.id)
	_expect(_combat._model.magazine().transform.is_equal_approx(_combat._model._seat), "the magazine is back in its seat")


func _test_gun_ultimate(index: int) -> void:
	await _reset(12.0, index)
	var rounds := _combat.gunplay.rounds()
	_combat.energy = 100.0
	await _tap("ultimate")
	await _wait(150)
	var most := _combat.weapon.ultimate_shots * _combat.weapon.shot_damage
	_expect(_lost() >= most, "%s burst: %.0f" % [_combat.weapon.id, _lost()])
	_expect(_combat.gunplay.rounds() == rounds, "a burst costs no rounds")


func _test_semi_automatic() -> void:
	await _reset(12.0, 2)
	var before := _combat.gunplay.rounds()
	_press("primary_action", true)
	await _wait(60)
	_press("primary_action", false)
	_expect(_combat.gunplay.rounds() == before - 1, "one pistol shot for each press")


func _test_wall_stops_bullets() -> void:
	await _reset(12.0, 3)
	var wall := _box(Vector3(6, 5, 0.5), Vector3(0, 2.5, -6))
	await _wait(2)
	_press("primary_action", true)
	await _wait(60)
	_press("primary_action", false)
	_expect(_lost() == 0.0, "a wall stops bullets")
	wall.free()


func _blow() -> CombatHit:
	var hit := CombatHit.new()
	hit.damage = 10.0
	hit.source = _sentinel
	hit.point = _player.global_position + Vector3.UP
	return hit


func _test_dodge() -> void:
	await _reset(12.0, 0)
	var start := _player.global_position
	await _tap("primary_action")
	await _wait(6)
	await _tap("sprint")
	_expect(_combat.action == PlayerCombat.Action.DODGING, "a dodge cancels an attack")
	await _until_free()
	var moved := _player.global_position.distance_to(start)
	_expect(moved > 2.5 and moved < 7.0, "a dodge covers ground: %.1f m" % moved)
	_expect(_combat.damageable.take(_blow()) == Damageable.Result.LANDED, "no safety after the dodge")


func _test_perfect_dodge() -> void:
	await _reset(12.0, 0)
	await _tap("sprint")
	await _wait(3)
	_expect(_combat.damageable.take(_blow()) == Damageable.Result.BLOCKED, "a dodge avoids the blow")
	_expect(CombatClock.enemy_scale() < 1.0, "a perfect dodge slows enemies")
	await _tap("primary_action")
	await _wait(25)
	_expect(_combat._is_countering and _combat.is_safe(), "an attack becomes the counter")
	await _wait(80)
	_expect(CombatClock.enemy_scale() == 1.0, "time returns to normal")


func _test_parry() -> void:
	await _reset(1.9, 0)
	_sentinel._aim = Vector3.BACK
	_sentinel._enter(TrainingSentinel.State.WARNING)
	_sentinel.state_time = TrainingSentinel.WARNING_TIME - 0.36
	await _tap("primary_action")
	await _wait(12)
	_expect(_lost() == 0.0 and _sentinel.damageable.daze >= 40.0, "a hit in the golden ring is a parry")
	_expect(_sentinel.state == TrainingSentinel.State.STAGGERED, "a parry stops the blow")


func _test_enemy_blow_lands() -> void:
	await _reset(6.0, 0, false)
	var life := _combat.damageable
	for _frame in range(400):
		if life.health < life.maximum_health:
			break
		await physics_frame
	_expect(life.health < life.maximum_health, "an armed player nearby is attacked")
	_expect(_combat.action == PlayerCombat.Action.HURT, "a blow staggers the player")


func _test_daze_and_break() -> void:
	await _reset(2.2, 1)
	_sentinel.damageable.add_daze(100.0)
	_expect(_sentinel.state == TrainingSentinel.State.OPEN, "a full bar opens the machine")
	var hit := _blow()
	hit.damage = 5000.0
	_sentinel.damageable.take(hit)
	_expect(_sentinel.state == TrainingSentinel.State.BROKEN, "it breaks")
	await _wait(roundi(TrainingSentinel.REPAIR_TIME * 60.0) + 5)
	_expect(_sentinel.damageable.is_alive(), "it repairs itself")


func _test_fall_and_return() -> void:
	await _reset(12.0, 0)
	var hit := _blow()
	hit.damage = 5000.0
	_combat.damageable.take(hit)
	_expect(_combat.action == PlayerCombat.Action.DOWN and _combat.weapon == null, "the player falls")
	await _wait(roundi(PlayerCombat.DOWN_TIME * 60.0) + 5)
	_expect(_combat.damageable.is_alive() and _combat.action == PlayerCombat.Action.FREE, "and returns")


func _test_sheathing() -> void:
	await _reset(12.0, 0)
	await _tap("weapon_1")
	_expect(_combat.weapon == null, "the same key puts the weapon away")
	await _tap("primary_action")
	await _wait(5)
	_expect(_combat.action == PlayerCombat.Action.FREE and _lost() == 0.0, "empty hands do not attack")
	await _tap("weapon_3")
	_expect(_combat.weapon != null and _combat.weapon.id == &"pistol", "number keys draw weapons")
	await _wait(5)

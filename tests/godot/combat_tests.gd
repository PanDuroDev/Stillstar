extends SceneTree
## Headless checks of the combat rules on a flat floor: every weapon against a real target.

const PLAYER_SCENE := "res://scenes/player/player.tscn"
const SENTINEL_SCENE := "res://scenes/combat/training_sentinel.tscn"

const BodyDepth := preload("res://tests/godot/body_depth.gd")
## Metres that a limb may lie in the clothes.
const DEEPEST := 0.03
## Clips that may go deeper, with the most for arms and for legs, and why.
const DEEPER := {}

var _assertion_count := 0
var _failure_count := 0
var _player: PlayerController
var _combat: PlayerCombat
var _sentinel: TrainingSentinel


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# Each part stands alone, so parts can run side by side; without a name all of them run.
	var wanted := OS.get_cmdline_user_args()
	await _build_arena()
	if wanted.is_empty() or "blades" in wanted:
		for index: int in BLADES:
			await _test_combo(index)
			await _test_heavy(index)
			await _test_blade_misses_far_target(index)
			await _test_melee_ultimate(index)
			await _test_air_combo(index)
			await _test_plunge(index)
	if wanted.is_empty() or "guns" in wanted:
		for index in range(2, 4):
			await _test_gun(index)
			await _test_gun_ultimate(index)
			await _test_aim(index)
		await _test_semi_automatic()
		await _test_wall_stops_bullets()
		await _test_gun_ultimate(SNIPER)
		await _test_scope()
		await _test_focus()
		await _test_scope_sees_over()
		await _test_scope_leaves_nothing()
		_test_breech()
	if wanted.is_empty() or "rules" in wanted:
		_test_damage_rules()
		_test_scatter()
		_test_weapon_resources()
		_test_blade_faces_forward()
		await _test_camera_motion()
		await _test_dodge()
		await _test_dodge_limits()
		await _test_dodge_ways()
		await _test_guard()
		await _test_fall_and_rise()
		await _test_perfect_dodge()
		await _test_parry()
		await _test_enemy_blow_lands()
		await _test_daze_and_break()
		await _test_fall_and_return()
		await _test_sheathing()
		await _test_fists()
		await _test_weapon_change()
		await _test_hanging()
		_test_limbs_apart()
	if wanted.is_empty() or "limbs" in wanted:
		_test_limbs_outside()
		await _test_drawn_shapes_end()
	_expect(_assertion_count > 0, "a known part was asked for")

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
	# These tests need every weapon, not only those of the first character.
	_combat.weapons = (_player.get_node(^"Party") as Party).arsenal
	_sentinel = (load(SENTINEL_SCENE) as PackedScene).instantiate() as TrainingSentinel
	_sentinel.is_passive = true
	root.add_child(_sentinel)
	await _wait(5)


## Everyone fresh, the target straight ahead at a distance.
func _reset(distance: float, weapon: int, is_passive: bool = true) -> void:
	for action: String in ["primary_action", "secondary_action", "move_forward", "sprint", "jump", "guard", "move_left", "move_right", "move_backward"]:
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
	_expect(_combat.weapons.size() == 6, "six weapons")
	for weapon: WeaponData in _combat.weapons + ([_combat.fists] as Array[WeaponData]):
		_expect(weapon.is_valid(), "%s is complete" % weapon.id)
		var clips: Array[StringName] = [weapon.idle_clip, weapon.run_clip]
		for attack: AttackData in weapon.combo + [weapon.heavy, weapon.dash, weapon.ultimate, weapon.plunge] as Array[AttackData]:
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
		for attack: AttackData in weapon.combo + [weapon.heavy, weapon.dash, weapon.ultimate, weapon.plunge] as Array[AttackData]:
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
	var total := 0.0
	for amount in weapon.heavy.damage:
		total += amount
	_expect(is_equal_approx(quick, total), "%s heavy lands: %.0f" % [weapon.id, quick])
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


func _test_air_combo(index: int) -> void:
	await _reset(2.2, index)
	await _tap("jump")
	await _wait(10)
	var weapon := _combat.weapons[index]
	var expected := 0.0
	for step in range(PlayerCombat.AIR_HITS):
		_expect(not _player.is_on_floor(), "%s air hit %d is in the air" % [weapon.id, step + 1])
		await _tap("primary_action")
		for _frame in range(120):
			if _combat.strike.attack == weapon.combo[step] and _combat.strike.can_chain():
				break
			await physics_frame
		expected += weapon.combo[step].damage[0] * PlayerCombat.AIR_DAMAGE
		_expect(absf(_lost() - expected) < 0.1, "%s air hit %d: lost %.0f of %.0f" % [weapon.id, step + 1, _lost(), expected])
	await _until_free()
	await _wait(60)
	_expect(_player.is_on_floor(), "the player comes down again")


func _test_plunge(index: int) -> void:
	var weapon := _combat.weapons[index]
	var results := PackedFloat32Array()
	for height: float in [1.0, 9.0]:
		await _reset(2.4, index)
		_player.global_position.y = height
		await _wait(2)
		await _tap("secondary_action")
		_expect(_combat.strike.attack == weapon.plunge, "%s falls on a heavy press in the air" % weapon.id)
		await _until_free()
		_expect(_player.is_on_floor(), "%s ends on the ground" % weapon.id)
		results.append(_lost())
	_expect(results[0] >= weapon.plunge.damage[0], "%s falling attack lands: %.0f" % [weapon.id, results[0]])
	_expect(results[1] > results[0] * 1.3, "a higher fall strikes harder: %.0f and %.0f" % [results[0], results[1]])


## The crosshair finds the target when the gun is raised, stays there when locked, and the
## view sinks back after the kick.
func _test_aim(index: int) -> void:
	var rig := _player.get_node(^"CameraRig") as ThirdPersonCameraRig
	for spot: Vector2 in [Vector2(3, 0), Vector2(10, 0), Vector2(25, 0), Vector2(10, 4)]:
		for is_locked: bool in [false, true]:
			await _reset(spot.x, index)
			_sentinel.set_physics_process(false)
			_sentinel.global_position = Vector3(1.5, spot.y, -spot.x)
			_combat.gunplay._rounds[_combat.weapon.id] = _combat.weapon.magazine_size
			rig._yaw = 0.0
			rig._pitch = -12.0
			await _wait(10)
			if is_locked:
				_combat.toggle_lock()
			_press("secondary_action", true)
			await _wait(40)
			var hits := 0
			for _shot in range(6):
				var before := _lost()
				await _tap("primary_action")
				await _wait(18)
				hits += int(_lost() > before)
			_expect(hits >= 5, "%s aimed at %s, locked %s: %d of 6" % [_combat.weapon.id, spot, is_locked, hits])
			_combat.lock_target = null
			_sentinel.set_physics_process(true)
	await _reset(12.0, index)
	_sentinel.global_position.x = 60.0
	_sentinel._home.x = 60.0
	_press("secondary_action", true)
	await _wait(40)
	var pitch := rig._pitch
	for _shot in range(4):
		await _tap("primary_action")
		await _wait(12)
	await _wait(60)
	_expect(absf(rig._pitch - pitch) < 0.2, "the view returns after the kick: %.2f" % (rig._pitch - pitch))
	_press("secondary_action", false)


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


const SNIPER := 4
## Places in the arsenal: sword, greatsword, and spear.
const BLADES: Array[int] = [0, 1, 5]


## The eye moves to the glass and the crosshair stays on its place; the wheel then changes the
## magnification and no longer the camera's distance.
func _test_scope() -> void:
	var rig := _combat.camera_rig
	await _reset(60.0, SNIPER)
	rig._yaw = 2.0
	rig._pitch = -3.0
	await _wait(20)
	var gun := _combat.gunplay
	_expect(not gun.is_scoped() and rig.scope_blend() == 0.0, "the scope is closed at first")
	_press("secondary_action", true)
	await _wait(12)
	var ray := rig.aim_ray()
	await _wait(60)
	_expect(gun.is_scoped(), "holding the aim opens the scope")
	var turned := rad_to_deg(rig.aim_ray()[1].angle_to(ray[1]))
	_expect(turned < 1.0, "the view stays on its place: %.2f degrees" % turned)
	var wide := ThirdPersonCameraRig.magnified_fov(rig._base_fov, 4.0)
	_expect(absf(rig._camera.fov - wide) < 0.3, "it magnifies four times: %.1f" % rig._camera.fov)
	_expect(rig._look_scale() < 0.3, "the look is slower in the scope")
	var head := rig._camera.global_position - _player.global_position
	_expect(head.y > 1.3 and Vector2(head.x, head.z).length() < 0.4, "the eye is at the head: %s" % head)
	var distance := rig._target_distance
	await _tap("camera_zoom_in")
	await _wait(40)
	_expect(rig.scope_zoom() == 8.0 and rig._camera.fov < wide * 0.6, "the wheel magnifies further")
	_expect(rig._target_distance == distance, "and leaves the camera's distance alone")
	await _tap("camera_zoom_in")
	_expect(rig.scope_zoom() == 8.0, "there is no third step")
	_press("secondary_action", false)
	await _wait(60)
	_expect(not rig.is_in_scope() and absf(rig._camera.fov - rig._base_fov) < 0.3, "letting go closes it")


## Only standing still gathers focus; a focused shot is stronger and passes through.
func _test_focus() -> void:
	await _reset(40.0, SNIPER)
	var rig := _combat.camera_rig
	var gun := _combat.gunplay
	var weapon := _combat.weapon
	var other := (load(SENTINEL_SCENE) as PackedScene).instantiate() as TrainingSentinel
	other.is_passive = true
	other.position = Vector3(0, 0.05, -46.0)
	root.add_child(other)
	await _wait(5)
	_press("secondary_action", true)
	await _wait(30)
	rig._turn_crosshair_to(_sentinel.global_position + Vector3.UP * 0.9, 1.0)
	_press("move_forward", true)
	await _wait(80)
	_expect(gun.is_scoped() and gun.focus < 0.4, "walking gathers no focus: %.2f" % gun.focus)
	_press("move_forward", false)
	await _wait(100)
	_expect(gun.focus == 1.0, "standing still does: %.2f" % gun.focus)
	rig._turn_crosshair_to(_sentinel.global_position + Vector3.UP * 0.9, 1.0)
	await _wait(10)
	_expect(gun.is_on_target and absf(gun.aim_distance - 40.0) < 8.0, "it reads the distance: %.0f" % gun.aim_distance)
	await _tap("primary_action")
	await _wait(3)
	var strong := _lost()
	_expect(strong >= weapon.shot_damage * weapon.focus_multiplier - 0.1, "a focused shot is stronger: %.0f" % strong)
	_expect(other.damageable.health < other.damageable.maximum_health, "and passes through the first target")
	_expect(gun.focus < 0.1, "the shot spends the focus")
	_sentinel.damageable.restore()
	other.damageable.restore()
	await _wait(68)
	rig._turn_crosshair_to(_sentinel.global_position + Vector3.UP * 0.9, 1.0)
	gun.focus = 0.0
	await _tap("primary_action")
	await _wait(3)
	_expect(_lost() > 0.0 and _lost() < strong, "a hasty shot is weaker: %.0f" % _lost())
	_expect(other.damageable.health == other.damageable.maximum_health, "and stops in the first target")
	other.queue_free()
	_press("secondary_action", false)
	await _wait(30)


## A rise that hides the target from the muzzle but not from the eye stops no shot.
func _test_scope_sees_over() -> void:
	await _reset(30.0, SNIPER)
	var rig := _combat.camera_rig
	_press("secondary_action", true)
	await _wait(50)
	rig._turn_crosshair_to(_sentinel.global_position + Vector3.UP * 0.9, 1.0)
	await _wait(5)
	var ray := rig.aim_ray()
	var sight := ray[0] + ray[1] * 4.0
	var muzzle := _combat.gunplay._model.muzzle_position()
	var barrel := muzzle + muzzle.direction_to(_sentinel.global_position + Vector3.UP * 0.9) * (sight.distance_to(muzzle))
	_expect(sight.y > barrel.y + 0.1, "the eye is above the muzzle")
	var top := (sight.y + barrel.y) * 0.5
	var rise := _box(Vector3(6, top, 0.2), Vector3(0, top * 0.5, sight.z))
	await _wait(3)
	await _tap("primary_action")
	await _wait(3)
	_expect(_lost() > 0.0, "a scoped shot follows the line of sight")
	rise.free()
	_press("secondary_action", false)
	await _wait(30)


## Every way out of the scope brings the player, the view, and the calm back.
func _test_scope_leaves_nothing() -> void:
	var rig := _combat.camera_rig
	var hidden := func() -> int:
		return _player.get_node(^"VisualRoot").find_children("*", "MeshInstance3D", true, false).filter(
			func(part: MeshInstance3D) -> bool:
				return part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		).size()
	for way: String in ["put away", "dodge", "reload", "hurt"]:
		await _reset(30.0, SNIPER)
		var usual: int = hidden.call()
		_press("secondary_action", true)
		await _wait(50)
		_expect(rig.is_in_scope() and hidden.call() > usual, "the scope hides the player")
		match way:
			"put away":
				_combat.equip(-1)
			"dodge":
				await _tap("sprint")
			"reload":
				_combat.gunplay._rounds[&"sniper"] = 1
				_combat.gunplay.reload()
			"hurt":
				_combat.damageable.take(_blow())
		await _wait(16)
		_expect(not rig.is_in_scope(), "%s closes the scope" % way)
		_press("secondary_action", false)
		await _wait(30)
		_expect(hidden.call() == usual, "%s shows the player again" % way)
		_expect(rig.motion.calm == 1.0, "%s gives the view its motion back" % way)


func _test_breech() -> void:
	_expect(WeaponModel.breech_open(0.0) == 0.0, "the breech is shut before a shot")
	_expect(WeaponModel.breech_open(0.2) == 1.0, "a shot throws it open")
	_expect(WeaponModel.breech_open(0.6) == 0.0, "and it closes before the next one")
	_expect(_combat.weapons[SNIPER].shot_interval > 0.6, "which waits for it")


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


## The largest turn (degrees), push (metres), and zoom the view shows over some frames.
func _watch_view(frames: int) -> Vector3:
	var rig := _player.get_node(^"CameraRig") as ThirdPersonCameraRig
	var most := Vector3.ZERO
	for _frame in range(frames):
		await process_frame
		var steady := rig.motion.steady_transform()
		var shown := rig._camera.global_transform
		most.x = maxf(most.x, _turn_between(steady.basis, shown.basis))
		most.y = maxf(most.y, steady.origin.distance_to(shown.origin))
		most.z = maxf(most.z, absf(rig.motion.fov_offset()))
	return most


## In degrees. The angle between quaternions is too coarse for turns this small.
func _turn_between(a: Basis, b: Basis) -> float:
	return rad_to_deg(maxf(a.x.distance_to(b.x), maxf(a.y.distance_to(b.y), a.z.distance_to(b.z))))


func _test_camera_motion() -> void:
	var rig := _player.get_node(^"CameraRig") as ThirdPersonCameraRig
	rig._yaw = 0.0
	rig._pitch = -12.0
	_expect(CameraMotion.felt_at(2.0) == 1.0 and CameraMotion.felt_at(30.0) == 0.0, "shakes fade with distance")
	await _reset(12.0, 0)
	await _wait(60)
	var still := await _watch_view(20)
	_expect(still.length() < 0.01, "a resting view is still: %s" % still)

	# The kick peaks where it is told to, along its own direction, and comes back.
	rig.motion.kick(Vector3.DOWN, 0.1)
	var pushed := await _watch_view(20)
	_expect(absf(pushed.y - 0.1) < 0.02 and pushed.x < 0.05, "a kick only pushes: %s" % pushed)
	await _wait(60)
	_expect((await _watch_view(5)).y < 0.002, "a kick springs back")

	# Near the ground a push stops short of it instead of going through.
	rig._pitch = 14.0
	await _wait(60)
	var room := rig.motion.steady_transform().origin.y
	rig.motion.kick(Vector3.DOWN, 0.2)
	var lowest := room
	for _frame in range(20):
		await process_frame
		lowest = minf(lowest, rig._camera.global_position.y)
	_expect(room < 0.6 and lowest > 0.05, "the ground stops a push: from %.2f to %.2f" % [room, lowest])
	rig._pitch = -12.0
	await _wait(60)

	# Shaking must not move the line of aim.
	var ray := rig.aim_ray()
	rig.motion.shake(1.0)
	var bent := 0.0
	var shaken := 0.0
	for _frame in range(20):
		await process_frame
		bent = maxf(bent, rad_to_deg(ray[1].angle_to(rig.aim_ray()[1])))
		shaken = maxf(shaken, rad_to_deg(ray[1].angle_to(-rig._camera.global_basis.z)))
	_expect(shaken > 0.3 and bent < 0.05, "aim is steady in a shake: view %.2f, aim %.3f" % [shaken, bent])
	await _wait(60)

	var light := await _view_after_blow("primary_action")
	var heavy := await _view_after_blow("secondary_action")
	_expect(light.x < 0.4 and light.y > 0.01, "a light hit is a nudge: %s" % light)
	_expect(heavy.y > light.y * 1.5 and heavy.x > light.x * 1.5, "a heavy hit is much more: %s" % heavy)

	await _reset(12.0, 2)
	_press("secondary_action", true)
	await _wait(60)
	await _tap("primary_action")
	var shot := await _watch_view(20)
	_press("secondary_action", false)
	_expect(shot.x < 0.05 and shot.y > 0.02, "a shot pushes but does not shake: %s" % shot)

	var falls := PackedVector3Array()
	for height: float in [1.2, 14.0]:
		await _reset(12.0, -1)
		_player.global_position.y = height
		await _wait(3)
		for _frame in range(240):
			if _player.is_on_floor():
				break
			await physics_frame
		falls.append(await _watch_view(20))
	_expect(falls[0].x < 0.05 and falls[0].y > 0.003, "a small drop only dips: %s" % falls[0])
	_expect(falls[1].x > 0.2 and falls[1].y > falls[0].y * 2.0, "a long fall shakes: %s" % falls[1])

	rig.motion.amount = 0.0
	rig.motion.shake(1.0)
	rig.motion.kick(Vector3.UP, 0.2)
	rig.motion.punch(10.0)
	_expect((await _watch_view(20)).length() < 0.001, "an amount of 0 keeps the view still")
	rig.motion.amount = 1.0
	await _wait(60)


func _view_after_blow(command: String) -> Vector3:
	await _reset(1.9, 0)
	await _wait(60)
	await _tap(command)
	for _frame in range(120):
		if _lost() > 0.0:
			break
		await physics_frame
	_expect(_lost() > 0.0, "%s lands for the view test" % command)
	var seen := await _watch_view(20)
	await _until_free()
	return seen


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


func _test_dodge_limits() -> void:
	await _reset(12.0, 0)
	for _press_index in range(2):
		await _tap("sprint")
		await _until_free()
	await _tap("primary_action")
	await _wait(4)
	await _tap("sprint")
	_expect(_combat.action == PlayerCombat.Action.STRIKING, "a dodge that is not ready does not cancel an attack")
	await _reset(12.0, 0)
	await _tap("jump")
	await _wait(10)
	await _tap("sprint")
	_expect(_combat.action == PlayerCombat.Action.DODGING, "one dodge in the air")
	await _until_free()
	_combat._dodge_count = 0
	await _tap("sprint")
	_expect(_combat.action != PlayerCombat.Action.DODGING or _player.is_on_floor(), "but not two")
	await _reset(12.0, -1)
	await _tap("sprint")
	_expect(_combat.action == PlayerCombat.Action.DODGING, "empty hands dodge too")
	await _until_free()


## Near an enemy she keeps her eyes on it: to the side, or back when she does not say where.
func _test_dodge_ways() -> void:
	for way: Array in [["", &"Dodge_Back"], ["move_backward", &"Dodge_Back"], ["move_left", &"Dodge_Left"], ["move_right", &"Dodge_Right"], ["move_forward", &"Dodge"]]:
		await _reset(3.0, 0)
		if way[0] != "":
			_press(way[0], true)
		await _tap("sprint")
		await _wait(6)
		_expect(_combat.animator.is_showing(way[1]), "a dodge with '%s' shows %s" % way)
		_expect(_player.facing_direction().dot(Vector3.FORWARD) > 0.8, "and keeps facing the enemy")
		if way[0] != "":
			_press(way[0], false)
		await _until_free()
		await _wait(30)


func _strong_blow() -> CombatHit:
	var hit := _blow()
	hit.source = _sentinel
	hit.damage = 20.0
	hit.impact = 2
	hit.knockback = Vector3.BACK * 14.0
	return hit


func _test_guard() -> void:
	for index: int in BLADES:
		await _reset(2.0, index)
		_press("guard", true)
		await _wait(30)
		_expect(_combat.action == PlayerCombat.Action.GUARDING and _combat.animator.is_showing(_combat.weapon.guard_clip), "%s goes up" % _combat.weapon.id)
		var life := _combat.damageable
		_expect(life.take(_strong_blow()) == Damageable.Result.LANDED, "a late guard lets a part through")
		_expect(is_equal_approx(life.maximum_health - life.health, 20.0 * PlayerCombat.GUARD_DAMAGE), "a quarter of it: %.1f" % (life.maximum_health - life.health))
		_expect(_combat.action == PlayerCombat.Action.GUARDING and _combat.animator.is_showing(_combat.weapon.guard_break_clip), "and she stands, though driven back")
		await _wait(60)
		var behind := _strong_blow()
		behind.source = Node3D.new()
		root.add_child(behind.source)
		behind.source.global_position = _player.global_position + Vector3.BACK * 2.0
		life.take(behind)
		_expect(_combat.action == PlayerCombat.Action.FALLEN, "no guard behind her back")
		behind.source.free()
		await _until_free()
		_press("guard", false)
		await _wait(30)
	await _reset(2.0, 0)
	_press("guard", true)
	await _wait(3)
	var before := _combat.energy
	_expect(_combat.damageable.take(_strong_blow()) == Damageable.Result.BLOCKED and _combat.energy > before, "a guard at the last moment is a parry")
	_expect(_combat.animator.is_showing(_combat.weapon.parry_clip), "which throws the blow aside")
	_press("guard", false)
	await _wait(40)
	_expect(_combat.action == PlayerCombat.Action.FREE, "and she comes out of it")


func _test_fall_and_rise() -> void:
	await _reset(3.0, 0)
	var start := _player.global_position
	var worst := 0.0
	_combat.damageable.take(_strong_blow())
	_expect(_combat.action == PlayerCombat.Action.FALLEN, "a mighty blow takes her off her feet")
	await _wait(80)
	var skeleton := _player.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var hips := skeleton.find_bone("J_Bip_C_Hips")
	while _combat.action == PlayerCombat.Action.FALLEN and not _combat._is_rising or _combat._is_rising and _combat._fall_time < 1.0:
		var middle := skeleton.global_transform * skeleton.get_bone_global_pose(hips).origin
		worst = maxf(worst, Vector2(middle.x - _player.global_position.x, middle.z - _player.global_position.z).length())
		await physics_frame
	_expect(worst < 0.4, "she gets up where she fell: %.2f m apart" % worst)
	_expect(_combat.damageable.take(_strong_blow()) == Damageable.Result.BLOCKED, "nothing more happens to her then")
	await _until_free()
	var thrown := _player.global_position - start
	_expect(thrown.z > 1.8 and thrown.z < 3.6, "she is thrown %.1f m" % thrown.z)
	_expect(_combat.weapon != null, "and keeps her weapon")
	await _reset(3.0, 0)
	_combat.damageable.take(_strong_blow())
	await _wait(roundi(PlayerCombat.EARLIEST_RISE * 60.0) + 4)
	await _tap("sprint")
	await _wait(2)
	_expect(_combat.action == PlayerCombat.Action.DODGING, "a dodge brings her up at once")
	await _until_free()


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
	await _tap("weapon_3")
	_expect(_combat.weapon != null and _combat.weapon.id == &"pistol", "number keys draw weapons")
	await _tap("weapon_5")
	_expect(_combat.weapon != null and _combat.weapon.id == &"sniper", "and the fifth draws the sniper")
	await _wait(5)


## A press with empty hands raises the fists; they strike in turn, and come down by themselves.
func _test_fists() -> void:
	await _reset(1.2, -1)
	var fists := _combat.fists
	var expected := 0.0
	for blow in fists.combo:
		await _tap("primary_action")
		for _frame in range(120):
			if _combat.strike.attack == blow and _combat.strike.can_chain():
				break
			await physics_frame
		expected += blow.damage[0]
		_expect(is_equal_approx(_lost(), expected), "%s with %s: lost %.0f of %.0f" % [blow.clip, blow.limb, _lost(), expected])
	_expect(_combat.weapon == fists and _combat._model == null, "nothing is drawn for them")
	await _until_free()
	_combat.energy = 100.0
	await _tap("ultimate")
	await _wait(5)
	_expect(_combat.action == PlayerCombat.Action.FREE and _combat.energy == 100.0, "they have no ultimate")
	await _tap("jump")
	await _wait(10)
	await _tap("primary_action")
	await _wait(3)
	_expect(_combat.action == PlayerCombat.Action.FREE, "and do not strike in the air")
	await _wait(roundi(PlayerCombat.FISTS_TIME * 60.0) + 60)
	_expect(_combat.weapon == null, "they come down after the fight")
	await _reset(1.2, -1)
	await _tap("secondary_action")
	await _until_free()
	_expect(is_equal_approx(_lost(), fists.heavy.damage[0]), "the heavy blow lands: %.0f" % _lost())
	_combat.equip(0)
	_expect(_combat.weapon.id == &"sword", "a weapon can be drawn at any time")


## The old weapon lets go and breaks up while the new one forms, and nothing of it stays.
func _test_weapon_change() -> void:
	await _reset(3.0, 0)
	await _wait(40)
	var old := _combat._model
	_combat.equip(1)
	var new := _combat._model
	_expect(old != null and old.is_leaving() and old != new, "the old weapon must break up, not vanish")
	_expect(old.get_parent() != new.get_parent(), "the old weapon must let go of the hand")
	_expect(new._wholeness() < 0.1, "the new weapon must start from the grip")
	await _wait(40)
	_expect(not is_instance_valid(old), "nothing of the old weapon may stay")
	_expect(is_equal_approx(new._wholeness(), 1.0), "the new weapon must be whole soon")
	_combat.equip(-1)
	await _wait(6)
	_expect(is_instance_valid(new) and not new.is_leaving(), "a weapon that is put away stays in the hand on its way back")
	await _wait(60)
	_expect(not is_instance_valid(new), "and is gone once it hangs")


## A weapon forms where it hangs, waits there for the hand, and goes back to the same place.
func _test_hanging() -> void:
	for index in range(_combat.weapons.size()):
		await _reset(12.0, -1)
		await _wait(60)
		_combat.equip(index)
		var data := _combat.weapon
		if data.draw_clip.is_empty():
			continue
		var model := _combat._model
		var hung := _combat._hung_place(data)
		_expect(model.get_parent() == _combat._hanger, "%s forms where it hangs" % data.id)
		var last := hung.origin
		var jump := 0.0
		for frame in range(data.draw_frame + 8):
			await _wait(1)
			var place := (_combat._hanger.global_transform.affine_inverse() * model.global_transform).origin
			if frame < data.draw_frame - 2:
				_expect(place.distance_to(hung.origin) < 0.005, "%s waits for the hand" % data.id)
			jump = maxf(jump, place.distance_to(last))
			last = place
		_expect(jump < 0.1, "%s does not jump into the hand: %.3f" % [data.id, jump])
		_expect(model.get_parent() == _combat._attachment and model.transform.is_equal_approx(Transform3D.IDENTITY), "%s lies in the hand" % data.id)
		await _wait(60)
		_combat.equip(-1)
		for _frame in range(60):
			await _wait(1)
			if model.is_leaving():
				break
		var left := _combat._hanger.global_transform.affine_inverse() * model.global_transform
		var turned := rad_to_deg(left.basis.get_rotation_quaternion().angle_to(hung.basis.get_rotation_quaternion()))
		_expect(left.origin.distance_to(hung.origin) < 0.02 and turned < 8.0, "%s goes back to its place: %.3f, %.0f" % [data.id, left.origin.distance_to(hung.origin), turned])
	await _reset(3.0, -1)
	await _wait(60)
	_combat.equip(0)
	await _wait(2)
	await _tap("primary_action")
	await _wait(2)
	_expect(_combat.action == PlayerCombat.Action.STRIKING and _combat._model.get_parent() == _combat._attachment, "a strike has the weapon at once")
	await _until_free()
	_combat.equip(-1)
	await _wait(60)
	_combat.equip(1)
	await _wait(2)
	var waiting := _combat._model
	_combat.equip(-1)
	await _wait(30)
	_expect(not is_instance_valid(waiting), "a weapon that was never taken breaks up where it hangs")


## The gap between two bones' lines at its smallest over a clip, in metres.
func _gap(clip_name: StringName, a: String, b: String, c: String, d: String, from: int = 0) -> float:
	var clip := _combat.animator.clip(clip_name)
	var samplers := [a, b, c, d].map(func(bone: String) -> ClipSampler: return ClipSampler.new(clip, _combat._skeleton, "J_Bip_" + bone))
	var least := INF
	for frame in range(from, roundi(clip.length * 60.0) + 1):
		var p := samplers.map(func(sampler: ClipSampler) -> Vector3: return sampler.at(frame / 60.0).origin)
		var near := Geometry3D.get_closest_points_between_segments(p[0], p[1], p[2], p[3])
		least = minf(least, near[0].distance_to(near[1]))
	return least


## The widest angle between the right forearm and its hand over a clip, in degrees.
func _wrist_fold(clip_name: StringName) -> float:
	var clip := _combat.animator.clip(clip_name)
	var samplers := ["LowerArm", "Hand", "Middle1"].map(func(bone: String) -> ClipSampler: return ClipSampler.new(clip, _combat._skeleton, "J_Bip_R_" + bone))
	var most := 0.0
	for frame in range(roundi(clip.length * 60.0) + 1):
		var p := samplers.map(func(sampler: ClipSampler) -> Vector3: return sampler.at(frame / 60.0).origin)
		most = maxf(most, rad_to_deg((p[1] - p[0]).angle_to(p[2] - p[1])))
	return most


## Bones that come nearer than their flesh is thick show as a limb inside another one.
func _test_limbs_apart() -> void:
	for turn: StringName in [&"Jog_Turn_L", &"Jog_Turn_R"]:
		var gap := _gap(turn, "L_LowerLeg", "L_Foot", "R_LowerLeg", "R_Foot")
		_expect(gap > 0.09, "the legs pass each other in %s: %.3f" % [turn, gap])
	for job: Array in [[&"Sword_Draw", "R"], [&"Sword_Stow", "R"], [&"Great_Finisher_Rest1", "L"], [&"Great_Finisher_Rest2", "L"]]:
		var gap := _gap(job[0], job[1] + "_LowerArm", job[1] + "_Hand", "C_Hips", "C_UpperChest")
		_expect(gap > 0.13, "the arm stays outside the body in %s: %.3f" % [job[0], gap])
	for data in _combat.weapons:
		for name: StringName in [data.draw_clip, data.stow_clip, data.guard_clip, data.guard_hit_clip]:
			if not name.is_empty():
				var fold := _wrist_fold(name)
				_expect(fold < 75.0, "the hand stays out of the sleeve in %s: %.0f" % [name, fold])
	# Folded hands: the fingers reach past each other, and the wrists do not.
	var clip := _combat.animator.clip(&"Wait_Stretch")
	var at := func(bone: String) -> float: return ClipSampler.new(clip, _combat._skeleton, "J_Bip_" + bone).at(75.0 / 60.0).origin.x
	_expect(at.call("L_Hand") - at.call("R_Hand") > 0.1, "the wrists stay on their own sides")
	_expect(at.call("L_Middle3") < at.call("R_Middle3") - 0.02, "the fingers lie in one another")


## No clip may put an arm or a leg deeper into the body than cloth gives way.
func _test_limbs_outside() -> void:
	var body := BodyDepth.new(_combat._skeleton)
	var player := _combat.animator._animation_player
	for name in player.get_animation_list():
		if name.begins_with("talk/") or name == "RESET":
			continue
		var found := body.measure(player.get_animation(name))
		var most: Vector2 = DEEPER.get(name, Vector2(DEEPEST, DEEPEST))
		_expect(found.arm <= most.x, "the arms stay outside the body in %s: %.1f cm at %d" % [name, found.arm * 100.0, found.arm_frame])
		_expect(found.leg <= most.y, "the legs stay outside each other in %s: %.1f cm at %d" % [name, found.leg * 100.0, found.leg_frame])


## Effects that never end would pile up in a long fight.
func _test_drawn_shapes_end() -> void:
	var effects := CombatEffects.of(_player)
	await _wait(60)
	var before := effects.stage.playing()
	for _index in range(10):
		HitEffects.blow(effects, Vector3.UP, Vector3.RIGHT, EffectPalette.tone(&"sword"), HitEffects.Weight.HEAVY)
		HitEffects.shot(effects, Vector3.UP, Vector3.UP + Vector3.FORWARD * 8.0, EffectPalette.tone(&"rifle"), 1)
	_expect(effects.stage.playing() > before, "a blow must be drawn")
	await _wait(60)
	_expect(effects.stage.playing() <= before, "every drawn shape must end")

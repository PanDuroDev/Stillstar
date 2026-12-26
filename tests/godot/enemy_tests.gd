extends SceneTree
## Headless checks of the enemy system with plain placeholders: the data and its rules, every
## change of state, senses, turns, blows against the player, movement, and spawning.
## A name after `--` runs one part: data, states, mind, blows, movement, far, spawning, masked,
## or world.

const PLAYER_SCENE := "res://scenes/player/player.tscn"
const WORLD_SCENE := "res://scenes/world/world.tscn"
const FOLDER := "res://resources/enemies"
const PLACEHOLDERS := FOLDER + "/placeholders/%s.tres"
const SLASH := CombatHit.Kind.SLASH
const CRUSH := CombatHit.Kind.CRUSH
const PIERCE := CombatHit.Kind.PIERCE

var _assertion_count := 0
var _failure_count := 0
var _player: PlayerController
var _combat: PlayerCombat
var _director: EnemyDirector
var _heard: Array[StringName] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var wanted := OS.get_cmdline_user_args()
	if wanted.is_empty() or "data" in wanted:
		_test_files()
		_test_validation()
		_test_scaling()
		_test_shapes()
		_test_homes()
	if wanted.is_empty() or Array(wanted).any(func(part: String) -> bool: return part in ["states", "mind", "blows", "movement", "far", "spawning", "masked"]):
		await _build_arena()
		if wanted.is_empty() or "states" in wanted:
			await _test_notice_and_chase()
			await _test_sight()
			await _test_hearing()
			await _test_patrol()
			await _test_losing_interest()
			await _test_leash()
			await _test_flight()
			await _test_companions()
			await _test_sleep()
		if wanted.is_empty() or "mind" in wanted:
			await _test_search()
			await _test_crowd_and_noise()
			await _test_idle_life()
			await _test_manners()
			await _test_cover()
			await _test_hop()
			await _test_pressing()
			await _test_reload()
			await _test_witness()
			await _test_bodyguards()
			await _test_gates()
		if wanted.is_empty() or "blows" in wanted:
			await _test_turns()
			await _test_spacing()
			await _test_ring()
			await _test_joining()
			await _test_keeping_away()
			await _test_parry()
			await _test_dodge()
			await _test_slow_down()
			await _test_projectiles()
			await _test_classes_in_a_fight()
			await _test_hound()
			await _test_mending()
			await _test_phases_and_weak_points()
			await _test_news()
		if wanted.is_empty() or "movement" in wanted:
			await _test_way_round()
			await _test_flyers()
			await _test_stuck()
		if wanted.is_empty() or "far" in wanted:
			await _test_far_shots()
			await _test_far_fright()
			await _test_far_camp()
			await _test_covered()
			await _test_scope_wakes()
		if wanted.is_empty() or "spawning" in wanted:
			await _test_camp()
			await _test_camp_from_data()
			await _test_budget()
			await _test_reuse()
			await _test_overlay()
			await _test_nothing_leaks()
		if wanted.is_empty() or "masked" in wanted:
			await _test_clips()
			await _test_each_fights()
			await _test_leader()
			await _test_shield()
			await _test_vanishing()
			await _test_hop_and_patch()
			await _test_weapon_parts()
			await _test_masked_reuse()
		await _tear_down()
	if wanted.is_empty() or "world" in wanted:
		await _test_world()
	_expect(_assertion_count > 0, "a known part was asked for")
	print("Enemy tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame


## Waits until a check holds; false when it never does.
func _until(check: Callable, limit: int = 600) -> bool:
	for _frame in range(limit):
		if check.call():
			return true
		await physics_frame
	return check.call()


func _box(size: Vector3, place: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	body.add_child(shape)
	root.add_child(body)
	body.global_position = place
	return body


func _kind(name: String) -> EnemyData:
	return load(PLACEHOLDERS % name) as EnemyData


## The same enemy with some numbers changed.
func _changed(name: String, changes: Dictionary) -> EnemyData:
	var data := _kind(name).duplicate() as EnemyData
	for field: StringName in changes:
		data.set(field, changes[field])
	return data


func _hit(kind: CombatHit.Kind, damage: float, impact: int = 0) -> CombatHit:
	var hit := CombatHit.new()
	hit.kind = kind
	hit.damage = damage
	hit.impact = impact
	hit.source = _player
	hit.point = _player.global_position + Vector3.UP
	return hit


func _build_arena() -> void:
	_box(Vector3(600, 1, 600), Vector3(0, -0.5, 0))
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawnPoint"
	root.add_child(spawn)
	_player = (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	root.add_child(_player)
	_combat = _player.get_node(^"Combat") as PlayerCombat
	# Each playable character has weapons of her own; the tests want them all.
	_combat.weapons = (_player.get_node(^"Party") as Party).arsenal
	_director = EnemyDirector.of(_player)
	_director.random.seed = 5
	await _wait(5)


func _tear_down() -> void:
	_clear()
	_director.free()
	_player.free()
	for child in root.get_children():
		if child is StaticBody3D or child is Marker3D or child is CombatEffects:
			child.free()
	await _wait(2)


func _clear() -> void:
	for enemy: Enemy in _director.enemies.duplicate():
		_director.give_back(enemy)


## The player rested and armed at the middle, with nobody else there.
func _reset(weapon: int = 0) -> void:
	_clear()
	_director._advance_shots(100.0)
	CombatClock.reset()
	_combat._stop_action()
	_combat._command = &""
	_combat._dodge_count = 0
	_combat._counter_left = 0.0
	_combat.damageable.restore()
	_combat.equip(weapon)
	_player.velocity = Vector3.ZERO
	_player.global_position = Vector3(0, 0.05, 0)
	_player.get_node(^"VisualRoot").rotation.y = 0.0
	_director.step_noise = 0.0
	await _wait(10)


## An enemy that already looks at the player, unless told to look elsewhere.
func _add(data: EnemyData, place: Vector3, facing := Vector3.ZERO, level: int = 1) -> Enemy:
	var way := facing if facing != Vector3.ZERO else (_player.global_position - place)
	way.y = 0.0
	return _director.fetch(data, level, place, way.normalized(), root)


func _tap_dodge() -> void:
	_combat.request(&"dodge")
	await _wait(3)


# --- Data -------------------------------------------------------------------------


func _files_in(folder: String) -> PackedStringArray:
	var found := PackedStringArray()
	for name in ResourceLoader.list_directory(folder):
		if name.ends_with("/"):
			found.append_array(_files_in(folder.path_join(name.trim_suffix("/"))))
		elif name.ends_with(".tres"):
			found.append(folder.path_join(name))
	return found


## Every file in the folder is sound, so a mistake in a new enemy fails here by name.
func _test_files() -> void:
	var enemies := 0
	for path in _files_in(FOLDER):
		var file := load(path)
		_expect(file != null, "%s loads" % path)
		if file == null:
			continue
		var found: PackedStringArray = file.call(&"problems")
		_expect(found.is_empty(), "%s: %s" % [path, "; ".join(found)])
		enemies += 1 if file is EnemyData else 0
	_expect(enemies >= 7, "the sentinel and a placeholder of each role: %d" % enemies)
	var sentinel := load(FOLDER + "/training_sentinel.tres") as EnemyData
	_expect(sentinel.attacks[0].warning == TrainingSentinel.WARNING_TIME, "the sentinel's constant follows its data")


func _test_validation() -> void:
	_expect(_kind("grunt").problems().is_empty(), "a sound file has no problems")
	var blow := _kind("grunt").attacks[0].duplicate() as EnemyAttack
	blow.warning = 0.1
	blow.aim_fixed = 0.0
	blow.parry_time = 0.5
	blow.reach = 0.5
	blow.lunge = 0.0
	var broken: Dictionary[String, Dictionary] = {
		"no id": {&"id": &""},
		"no rank": {&"rank": null},
		"names no scene": {&"scene_path": "res://nothing.tscn"},
		"no habitat": {&"habitats": 0},
		"no weather named frogs": {&"weathers": [&"frogs"] as Array[StringName]},
		"runs slower": {&"run_speed": 1.0},
		"lose_range": {&"lose_range": 5.0},
		"leash": {&"leash": 5.0},
		"no attacks": {&"attacks": [] as Array[EnemyAttack]},
		"two attacks are named swing": {&"attacks": [_kind("grunt").attacks[0], _kind("grunt").attacks[0]] as Array[EnemyAttack]},
		"longer than its warning": {&"attacks": [blow] as Array[EnemyAttack]},
		"a player needs 0.34 s": {&"attacks": [blow] as Array[EnemyAttack]},
		"reaches only 0.5 m": {&"attacks": [blow] as Array[EnemyAttack]},
		"keeps 6.0 m away": {&"role": load(FOLDER + "/roles/ranged.tres"), &"attacks": [_kind("grunt").attacks[0]] as Array[EnemyAttack]},
	}
	for words in broken:
		var said := "; ".join(_changed("grunt", broken[words]).problems())
		_expect(said.contains(words), "a broken file is told by '%s': %s" % [words, said])


func _test_scaling() -> void:
	var grunt := _kind("grunt")
	var warden := _kind("warden")
	_expect(is_equal_approx(EnemyScaling.health(grunt, 1), grunt.health), "level 1 is the number in the file")
	_expect(is_equal_approx(EnemyScaling.health(grunt, 11), grunt.health * 2.2), "health grows by 12% of the first level")
	_expect(is_equal_approx(EnemyScaling.damage(grunt, grunt.attacks[0].damage, 11), grunt.attacks[0].damage * 1.5), "damage grows by 5%")
	_expect(is_equal_approx(EnemyScaling.health(warden, 1), warden.health * warden.rank.health_scale), "a rank scales health")
	_expect(EnemyScaling.daze_limit(warden) == warden.daze_limit * warden.rank.daze_scale, "a rank scales the daze bar")
	_expect(EnemyScaling.health(grunt, 999) == EnemyScaling.health(grunt, EnemyScaling.HIGHEST_LEVEL), "levels end")


func _test_shapes() -> void:
	var blow := EnemyAttack.new()
	blow.reach = 3.0
	blow.angle = 90.0
	blow.width = 1.0
	var ahead := Vector3.FORWARD
	var asked := func(point: Vector3) -> bool: return blow.covers(Vector3.ZERO, ahead, Vector3(5, 0, 0), point)
	_expect(asked.call(Vector3(0, 0, -2.9)) and not asked.call(Vector3(0, 0, -3.1)), "a fan ends at its reach")
	_expect(asked.call(Vector3(1, 0, -1.1)) and not asked.call(Vector3(1.1, 0, -1)), "a fan has an angle")
	_expect(not asked.call(Vector3(0, 2, -1)), "a blow has a height")
	blow.angle = 360.0
	_expect(asked.call(Vector3(0, 0, 2)), "a full fan strikes behind")
	blow.shape = EnemyAttack.Shape.LINE
	_expect(asked.call(Vector3(0.4, 0, -2)) and not asked.call(Vector3(0.6, 0, -2)) and not asked.call(Vector3(0, 0, 1)), "a line is a lane ahead")
	blow.shape = EnemyAttack.Shape.SPOT
	_expect(asked.call(Vector3(7, 0, 0)) and not asked.call(Vector3(0, 0, -1)), "a spot lies where it was aimed")


func _test_homes() -> void:
	var data := _changed("grunt", {
		&"habitats": EnemyData.SNOW | EnemyData.CITY, &"hours": EnemyData.Hours.NIGHT, &"weathers": [&"blizzard"] as Array[StringName],
	})
	_expect(data.lives_at(EnemyData.SNOW, true, &"blizzard"), "at home in its climate, hour, and weather")
	_expect(data.lives_at(EnemyData.CITY, true, &""), "unknown weather keeps nobody away")
	_expect(not data.lives_at(EnemyData.DESERT, true, &"blizzard"), "not in another climate")
	_expect(not data.lives_at(EnemyData.SNOW, false, &"blizzard"), "not by day")
	_expect(not data.lives_at(EnemyData.SNOW, true, &"clear"), "not in other weather")
	_expect(_kind("grunt").lives_at(EnemyData.COAST, false, &"rain"), "no wishes means anywhere")


# --- States -----------------------------------------------------------------------


func _test_notice_and_chase() -> void:
	await _reset()
	var enemy := _add(_kind("grunt"), Vector3(0, 0.05, -12))
	_expect(enemy.state == Enemy.State.RESTING, "it begins at rest")
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.NOTICING, 30), "it notices a player in sight")
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.CHASING, 60), "and is sure after a moment")
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.WARNING, 400), "it comes near and warns")
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.STRIKING, 80), "it strikes")
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.RECOVERING, 40), "it recovers")
	_expect(_combat.damageable.health < 100.0, "the blow lands on a player who stands still")
	_expect(await _until(func() -> bool: return enemy.state in [Enemy.State.CHASING, Enemy.State.CIRCLING, Enemy.State.WARNING], 120), "and fights on")
	enemy.damageable.add_daze(1000.0)
	_expect(enemy.state == Enemy.State.OPEN, "a full bar opens it")
	await _wait(roundi(enemy.data.rank.daze_seconds * 60.0) + 5)
	_expect(enemy.state != Enemy.State.OPEN and enemy.is_engaged(), "it gets up again")
	enemy.damageable.take(_hit(SLASH, 9999.0))
	_expect(enemy.state == Enemy.State.DEAD, "and falls in the end")
	var is_gone := [false]
	enemy.gone.connect(func(_enemy: Enemy) -> void: is_gone[0] = true)
	await _wait(roundi(enemy.data.remains_time * 60.0) + 5)
	_expect(is_gone[0] and not enemy.visible, "its body goes")


func _test_sight() -> void:
	await _reset()
	var data := _changed("grunt", {&"patrol_radius": 0.0, &"hearing": 0.0})
	var away := _add(data, Vector3(0, 0.05, -10), Vector3.FORWARD)
	await _wait(60)
	_expect(away.state == Enemy.State.RESTING, "nothing is seen behind its back")
	await _reset()
	var wall := _box(Vector3(8, 4, 0.5), Vector3(0, 2, -5))
	await _wait(2)
	var hidden := _add(data, Vector3(0, 0.05, -10))
	await _wait(60)
	_expect(hidden.state == Enemy.State.RESTING, "nothing is seen through a wall")
	var ghost := _add(_changed("grunt", {&"sees_through_cover": true}), Vector3(1, 0.05, -10))
	await _wait(30)
	_expect(ghost.state != Enemy.State.RESTING, "unless its senses pass through cover")
	wall.free()
	_expect(await _until(func() -> bool: return hidden.state != Enemy.State.RESTING, 30), "it sees once the wall is gone")
	await _reset(-1)
	var calm := _add(_changed("grunt", {&"only_if_armed": true, &"patrol_radius": 0.0}), Vector3(0, 0.05, -8))
	await _wait(60)
	_expect(calm.state == Enemy.State.RESTING, "some leave empty hands alone")
	_combat.equip(0)
	_expect(await _until(func() -> bool: return calm.state != Enemy.State.RESTING, 60), "until a weapon is drawn")


func _test_hearing() -> void:
	await _reset()
	var data := _changed("grunt", {&"patrol_radius": 0.0})
	var near := _add(data, Vector3(0, 0.05, -20), Vector3.FORWARD)
	var far := _add(data, Vector3(0, 0.05, 40), Vector3.BACK)
	await _wait(5)
	_director.make_noise(_player.global_position, 22.0)
	await _wait(2)
	_expect(near.state == Enemy.State.NOTICING and far.state == Enemy.State.RESTING, "a sound reaches as far as it carries")
	await _wait(5)
	_expect(near.aim().dot(Vector3.BACK) > 0.9, "it turns to the sound")
	_expect(await _until(func() -> bool: return near.is_engaged(), 200), "it looks, sees the player, and fights")
	await _reset()
	var wall := _box(Vector3(30, 4, 0.5), Vector3(0, 2, -5))
	var fooled := _add(data, Vector3(0, 0.05, -20), Vector3.FORWARD)
	_player.global_position = Vector3(0, 0.05, 35)
	await _wait(3)
	fooled.senses.hear(Vector3(0, 0, -8), 30.0)
	await _wait(120)
	_expect(fooled.global_position.z > -19.0, "it goes to look")
	_expect(await _until(func() -> bool: return fooled.state == Enemy.State.SEARCHING, 200), "and searches")
	_expect(await _until(func() -> bool: return fooled.state == Enemy.State.RESTING, 3600), "and goes home when nobody is there")
	wall.free()


func _test_patrol() -> void:
	await _reset()
	_player.global_position = Vector3(0, 0.05, 45)
	var enemy := _add(_changed("grunt", {&"patrol_radius": 8.0}), Vector3(0, 0.05, -10), Vector3.FORWARD)
	var farthest := 0.0
	var has_strolled := false
	for _frame in range(2700):
		await physics_frame
		farthest = maxf(farthest, enemy.global_position.distance_to(enemy.home()))
		has_strolled = has_strolled or enemy.state == Enemy.State.PATROLLING
	_expect(has_strolled and farthest > 1.5 and farthest < 9.0, "a stroll stays near home: %.1f m" % farthest)


func _test_losing_interest() -> void:
	await _reset()
	var enemy := _add(_changed("grunt", {&"memory": 1.5, &"notice_time": 0.0, &"hearing": 0.0}), Vector3(0, 0.05, -14))
	await _until(func() -> bool: return enemy.is_engaged(), 60)
	_box(Vector3(60, 4, 0.5), Vector3(0, 2, 3)).name = "Hide"
	_player.global_position = Vector3(20, 0.05, 25)
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.SEARCHING, 600), "it searches for a player it cannot see")
	_expect(not enemy.is_engaged(), "which is no fight any more")
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.RETURNING, 1800), "and forgets")
	root.get_node(^"Hide").free()
	_player.global_position = Vector3(0, 0.05, 150)
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.RESTING, 2400), "and is home again")


func _test_leash() -> void:
	await _reset()
	var enemy := _add(_changed("grunt", {&"leash": 22.0, &"notice_time": 0.0, &"attacks": [_kind("grunt").attacks[0]] as Array[EnemyAttack]}), Vector3(0, 0.05, -10))
	await _until(func() -> bool: return enemy.is_engaged(), 60)
	enemy.damageable.take(_hit(SLASH, 50.0))
	_expect(enemy.damageable.health < enemy.damageable.maximum_health, "it is hurt")
	var farthest := 0.0
	for frame in range(700):
		# Always four steps ahead of it.
		_player.global_position = enemy.global_position + Vector3(0, 0, 5)
		await physics_frame
		farthest = maxf(farthest, enemy.global_position.distance_to(enemy.home()))
		if enemy.state == Enemy.State.RETURNING:
			break
	_expect(enemy.state == Enemy.State.RETURNING and farthest < 23.0, "the leash holds: %.1f m" % farthest)
	_expect(enemy.damageable.health == enemy.damageable.maximum_health, "one that turns back is whole again")
	_player.global_position = Vector3(0, 0.05, 80)
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.RESTING, 1200), "it walks home")
	_expect(enemy.global_position.distance_to(enemy.home()) < 1.0, "all the way")


func _test_flight() -> void:
	await _reset()
	var beast := _changed("grunt", {&"family": load(FOLDER + "/families/beast.tres"), &"notice_time": 0.0})
	var enemy := _add(beast, Vector3(0, 0.05, -6))
	await _until(func() -> bool: return enemy.is_engaged(), 60)
	enemy.damageable.health = enemy.damageable.maximum_health * 0.15
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.FLEEING, 200), "a beast runs when it is nearly dead")
	var before := enemy.global_position.distance_to(_player.global_position)
	await _wait(60)
	_expect(enemy.global_position.distance_to(_player.global_position) > before + 2.0, "away from the player")
	await _reset()
	var machine := _changed("grunt", {&"family": load(FOLDER + "/families/machine.tres"), &"notice_time": 0.0})
	var brave := _add(machine, Vector3(0, 0.05, -6))
	await _until(func() -> bool: return brave.is_engaged(), 60)
	brave.damageable.health = 5.0
	await _wait(200)
	_expect(not brave._has_fled, "a machine never runs")


func _test_companions() -> void:
	await _reset()
	var first := _add(_kind("grunt"), Vector3(0, 0.05, -12))
	var friend := _add(_changed("shooter", {&"hearing": 0.0}), Vector3(4, 0.05, -20), Vector3.FORWARD)
	var stranger := _add(_changed("brute", {&"hearing": 0.0}), Vector3(-4, 0.05, -20), Vector3.FORWARD)
	await _until(func() -> bool: return first.is_engaged(), 120)
	await _wait(2)
	_expect(friend.is_engaged(), "companions of its family answer its call")
	_expect(not stranger.is_engaged(), "others do not")


func _test_sleep() -> void:
	await _reset()
	var enemy := _add(_kind("grunt"), Vector3(0, 0.05, -100), Vector3.FORWARD)
	await _wait(10)
	_expect(enemy.is_asleep and not enemy.is_physics_processing(), "far away it sleeps")
	_player.global_position = Vector3(0, 0.05, -45)
	await _wait(10)
	_expect(not enemy.is_asleep and enemy.is_physics_processing(), "and wakes when the player is near")


# --- The mind -----------------------------------------------------------------------


## Out of sight, it goes to the last place, looks about in more than one spot, and gives up.
func _test_search() -> void:
	await _reset()
	var enemy := _add(_changed("grunt", {&"patrol_radius": 0.0, &"hearing": 0.0}), Vector3(0, 0.05, -14), Vector3.FORWARD)
	await _wait(3)
	enemy.senses.last_place = Vector3(12, 0.05, -14)
	enemy.senses.has_trace = true
	enemy._facing = Vector3.FORWARD
	_player.global_position = Vector3(0, 0.05, 45)
	var looks: Array[Vector3] = []
	enemy.gestured.connect(func(gesture: StringName, _seconds: float) -> void:
		if gesture == &"look_about" and enemy.state == Enemy.State.SEARCHING:
			looks.append(enemy.global_position))
	_expect(await _until(func() -> bool: return looks.size() == 3, 1800), "it looks about in three places: %d" % looks.size())
	_expect(looks.size() > 1 and looks[0].distance_to(Vector3(12, 0.05, -14)) < 2.0, "first where somebody was")
	_expect(looks.size() > 1 and looks[0].distance_to(looks[1]) > 1.0, "then beside it")
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.RESTING, 1500), "and goes back to its post")
	_expect(enemy.aim().dot(Vector3.FORWARD) > 0.99, "where it watches the same way as before")


## One stone does not empty a camp.
func _test_crowd_and_noise() -> void:
	await _reset()
	_player.global_position = Vector3(0, 0.05, 30)
	var data := _changed("grunt", {&"patrol_radius": 0.0, &"sight_range": 5.0})
	var crowd: Array[Enemy] = []
	for index in range(6):
		crowd.append(_add(data, Vector3(index * 2.0, 0.05, -20), Vector3.FORWARD))
	await _wait(3)
	for one in crowd:
		one.senses.hear(Vector3(5, 0, -6), 40.0)
	await _wait(3)
	_expect(crowd.all(func(one: Enemy) -> bool: return one.state == Enemy.State.NOTICING), "all look towards a sound")
	await _wait(90)
	var gone := crowd.filter(func(one: Enemy) -> bool: return one.state == Enemy.State.SEARCHING).size()
	_expect(gone == EnemyDirector.SEARCHERS, "and %d go to see" % gone)


func _test_idle_life() -> void:
	await _reset()
	_player.global_position = Vector3(0, 0.05, 50)
	var data := _changed("grunt", {&"patrol_radius": 3.0, &"sight_range": 5.0, &"hearing": 0.0})
	var seen := {}
	for index in range(4):
		var one := _add(data, Vector3(index * 2.0, 0.05, -10), Vector3.FORWARD)
		one.gestured.connect(func(gesture: StringName, _seconds: float) -> void: seen[gesture] = true)
	await _wait(2400)
	_expect(seen.has(&"chat"), "companions talk: %s" % [seen.keys()])
	_expect(seen.size() >= 4, "and none stands like a post: %s" % [seen.keys()])


## The numbers of a manner reach the tree of the one who has it, and of nobody else.
func _test_manners() -> void:
	await _reset()
	var counts: Array[Dictionary] = []
	for ways: Dictionary in [{&"circles": 1.0, &"holds": 0.0, &"flanks": 0.0, &"taunts": 0.0, &"feints": 5.0}, {&"circles": 5.0, &"holds": 0.0, &"flanks": 5.0, &"taunts": 0.0, &"feints": 0.0}]:
		await _reset()
		var manner := (load(FOLDER + "/manners/plain.tres") as EnemyManner).duplicate() as EnemyManner
		for way: StringName in ways:
			manner.set(way, ways[way])
		var count := {}
		# Two with a turn, and three who have to wait.
		for index in range(5):
			var one := _add(_changed("grunt", {&"notice_time": 0.0, &"manner": manner}), Vector3(index * 2.0 - 4.0, 0.05, -5))
			one.state_changed.connect(func(state: Enemy.State) -> void: count[state] = count.get(state, 0) + 1)
		await _watch_turns(900)
		counts.append(count)
	_expect(not counts[0].has(Enemy.State.FLANKING), "one that only feints never flanks")
	_expect(counts[1].has(Enemy.State.FLANKING), "one that likes to flank does")
	_expect(not counts[0].has(Enemy.State.TAUNTING) and not counts[1].has(Enemy.State.TAUNTING), "and nobody mocks who does not want to")


func _test_cover() -> void:
	await _reset()
	var manner := (load(FOLDER + "/manners/plain.tres") as EnemyManner).duplicate() as EnemyManner
	manner.covers = 0.0
	manner.falls_back_below = 0.5
	var enemy := _add(_changed("shooter", {&"notice_time": 0.0, &"manner": manner}), Vector3(0, 0.05, -14))
	var block := _box(Vector3(2.5, 2.5, 0.6), Vector3(4, 1.25, -15))
	await _until(func() -> bool: return enemy.is_engaged(), 60)
	enemy.damageable.health = enemy.damageable.maximum_health * 0.4
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.TAKING_COVER, 300), "badly hurt it runs for cover")
	_expect(await _until(func() -> bool: return enemy.gesture == &"duck", 200), "and ducks there")
	_expect(absf(enemy.global_position.x - 4.0) < 1.8 and enemy.global_position.z < -15.0, "behind the only wall: %s" % enemy.global_position)
	await _until(func() -> bool: return enemy.state != Enemy.State.TAKING_COVER, 400)
	enemy.damageable.health = enemy.damageable.maximum_health * 0.3
	await _wait(300)
	_expect(enemy._has_fallen_back and enemy._clock > enemy._cover_until, "once in its life")
	block.free()


func _test_hop() -> void:
	await _reset()
	var manner := (load(FOLDER + "/manners/plain.tres") as EnemyManner).duplicate() as EnemyManner
	manner.dodges = 1.0
	var enemy := _add(_changed("grunt", {&"notice_time": 0.0, &"manner": manner}), Vector3(0, 0.05, -3))
	await _until(func() -> bool: return enemy.is_engaged(), 60)
	enemy._enter(Enemy.State.CIRCLING)
	var from := enemy.distance()
	enemy.see_blow()
	await _wait(2)
	_expect(enemy.state == Enemy.State.DODGING, "it hops from a heavy blow")
	await _wait(32)
	_expect(enemy.state != Enemy.State.DODGING and enemy.global_position.length() > from + 1.0, "out of its way: %.1f m" % (enemy.global_position.length() - from))
	enemy._enter(Enemy.State.CIRCLING)
	enemy.see_blow()
	await _wait(2)
	_expect(enemy.state != Enemy.State.DODGING, "but not from the next one")
	_at_warning(enemy, 0.5)
	enemy._blow_again = 0.0
	enemy.see_blow()
	_expect(enemy.state == Enemy.State.WARNING and enemy._clock >= enemy._blow_until, "nor out of a blow of its own")


func _test_pressing() -> void:
	await _reset(3)
	var enemy := _add(_kind("grunt"), Vector3(0, 0.05, -9))
	var usual := enemy.waiting_room()
	_combat.gunplay._rounds[_combat.weapon.id] = 0
	_combat.gunplay.reload()
	_expect(_director.is_player_busy() and enemy.waiting_room() < usual - 1.0, "it comes closer to one who reloads")
	enemy.data = _changed("grunt", {&"manner": load(FOLDER + "/manners/rifle.tres")})
	_expect(enemy.waiting_room() == usual, "if that is its manner")
	enemy.data = _kind("grunt")


## The pause after a volley is told, and only by those who shoot.
func _test_reload() -> void:
	for id: String in ["trooper_rifle", "trooper_blade"]:
		await _reset(3)
		var data := _masked(id, {&"notice_time": 0.0})
		var enemy := _add(data, Vector3(0, 0.05, -12 if id == "trooper_rifle" else -3), Vector3.BACK)
		var told := {}
		enemy.gestured.connect(func(gesture: StringName, seconds: float) -> void:
			if gesture == &"reload":
				told[enemy.state] = seconds)
		await _until(func() -> bool: return enemy.state == Enemy.State.RECOVERING and enemy.state_time > 0.3, 900)
		_expect(enemy.state == Enemy.State.RECOVERING, "%s ends a blow" % id)
		_expect((told.keys() == [Enemy.State.RECOVERING] and told[Enemy.State.RECOVERING] > 0.8) == (id == "trooper_rifle"), "%s tells of a reload: %s" % [id, told])


func _test_witness() -> void:
	await _reset()
	_player.global_position = Vector3(0, 0.05, -50)
	var data := _changed("grunt", {&"patrol_radius": 0.0, &"sight_range": 3.0, &"hearing": 0.0})
	var victim := _add(data, Vector3(0, 0.05, -40), Vector3.BACK)
	var friend := _add(data, Vector3(6, 0.05, -40), Vector3.RIGHT)
	await _wait(3)
	victim.damageable.take(_hit(SLASH, 1e6))
	await _wait(3)
	_expect(friend.state == Enemy.State.NOTICING, "a companion's fall is noticed")
	await _wait(8)
	_expect(friend.aim().dot(Vector3.LEFT) > 0.9, "and looked at")


func _test_bodyguards() -> void:
	await _reset()
	var leader := _add(_masked("sovra", {&"notice_time": 0.0}), Vector3(0, 0.05, -13))
	var squad: Array[Enemy] = []
	for index in range(5):
		squad.append(_add(_masked("trooper_blade", {&"notice_time": 0.0}), Vector3(index * 2.0 - 4.0, 0.05, -10)))
	await _until(func() -> bool: return _director.fighting().size() == 6, 200)
	var guards := squad.filter(func(one: Enemy) -> bool: return _director.guarded_by(one) == leader)
	_expect(guards.size() == EnemyDirector.BODYGUARDS, "%d stay with their leader" % guards.size())
	leader.damageable.take(_hit(SLASH, 1e6))
	_expect(squad.all(func(one: Enemy) -> bool: return _director.guarded_by(one) == null), "until she falls")


## A walled camp with one gate on the far side, and a shut door that opens for whoever comes.
func _test_gates() -> void:
	await _reset()
	_player.global_position = Vector3(0, 0.05, 15)
	var middle := Vector3(0, 0, -40)
	var ground := CampGround.of_place({
		"point": middle, "radius": 8.0, "gates": [{"point": middle + Vector3.FORWARD * 8.0, "out": Vector3.FORWARD, "width": 3.0}],
	})
	var things: Array[Node] = [
		_box(Vector3(16, 3, 0.5), middle + Vector3(0, 1.5, 8)), _box(Vector3(0.5, 3, 16), middle + Vector3(8, 1.5, 0)),
		_box(Vector3(0.5, 3, 16), middle + Vector3(-8, 1.5, 0)), _box(Vector3(6.4, 3, 0.5), middle + Vector3(4.8, 1.5, -8)),
		_box(Vector3(6.4, 3, 0.5), middle + Vector3(-4.8, 1.5, -8)),
	]
	var door := _box(Vector3(3.2, 3, 0.2), middle + Vector3(0, 1.5, -8))
	door.add_to_group(EnemyDirector.DOOR_GROUP)
	await _wait(70)
	var enemy := _add(_changed("grunt", {&"patrol_radius": 0.0, &"hearing": 0.0, &"leash": 60.0}), middle, Vector3.FORWARD)
	enemy.camp = ground
	enemy._stray = Vector3(0, 0, 14)
	var is_open := [false]
	var is_out := await _until(func() -> bool:
		if not is_open[0] and enemy.global_position.distance_to(door.global_position) < 3.0:
			is_open[0] = true
			door.process_mode = Node.PROCESS_MODE_DISABLED
			door.collision_layer = 0
		return enemy.global_position.distance_to(enemy.post()) < 1.5, 3000)
	_expect(is_out, "it leaves through the gate and the door: %s" % enemy.global_position.snapped(Vector3.ONE * 0.1))
	for thing in things + [door] as Array[Node]:
		thing.free()


# --- Far away -----------------------------------------------------------------------

const FAR: Array[float] = [80.0, 150.0, 250.0, 400.0]
const SNIPER := 4


func _press(action: StringName, is_down: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = is_down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## The player at one end of the arena with the rifle up; returns the place some metres ahead.
func _look_through_scope(away: float) -> Vector3:
	await _reset(SNIPER)
	_combat.gunplay._rounds[_combat.weapon.id] = _combat.weapon.magazine_size
	_player.global_position = Vector3(0, 0.05, 210)
	var rig := _combat.camera_rig
	_press(&"secondary_action", true)
	await _wait(60)
	rig._turn_crosshair_to(Vector3(0, 0.9, 210.0 - away), 1.0)
	await _wait(5)
	return Vector3(0, 0.05, 210.0 - away)


func _lower() -> void:
	_press(&"secondary_action", false)
	await _wait(40)


## Shot from afar through the scope, an enemy reels or falls at that moment, not when the
## player comes near.
func _test_far_shots() -> void:
	var data := _masked("trooper_blade", {&"patrol_radius": 0.0})
	for away in FAR:
		for is_deadly: bool in [true, false]:
			var place := await _look_through_scope(away)
			_expect(_combat.gunplay.is_scoped(), "the scope is up at %.0f m" % away)
			var enemy := _director.fetch(data, 1, place, Vector3.BACK, root) as CharacterEnemy
			await _wait(15)
			enemy.fall_asleep(true)
			var most := enemy.damageable.maximum_health
			if not is_deadly:
				enemy.damageable.maximum_health = most * 100.0
				enemy.damageable.health = most * 100.0
			_combat.camera_rig._turn_crosshair_to(place + Vector3.UP * 0.9, 1.0)
			await _wait(2)
			_press(&"primary_action", true)
			await _wait(2)
			_press(&"primary_action", false)
			var is_struck := await _until(func() -> bool: return enemy.damageable.health < enemy.damageable.maximum_health, 40)
			_expect(is_struck, "the shot arrives %.0f m away" % away)
			await _wait(20)
			_expect(not enemy.is_asleep, "it is awake at once, %.0f m away" % away)
			if is_deadly:
				_expect(enemy.state == Enemy.State.DEAD and enemy.state_time > 0.2, "it dies %.0f m away: %.2f s" % [away, enemy.state_time])
				# Without a screen nothing is on it, so the clip itself does not run here.
				_expect(StringName(enemy._clips.current_animation) in [CharacterEnemy.DEATH_CLIP, CharacterEnemy.DEATH_THROWN_CLIP] and enemy.is_processing(), "and falls there: %s" % enemy._clips.current_animation)
				var is_gone := [false]
				enemy.gone.connect(func(_enemy: Enemy) -> void: is_gone[0] = true)
				await _wait(roundi(data.remains_time * 60.0) + 5)
				_expect(is_gone[0], "and its body goes")
			else:
				await _until(func() -> bool: return enemy.state == Enemy.State.ALARMED, 60)
				_expect(enemy.state == Enemy.State.ALARMED, "hurt, it hides %.0f m away: %s" % [away, Enemy.State.find_key(enemy.state)])
				await _wait(40)
				_expect(enemy.global_position.distance_to(place) > 1.0, "and moves there: %.1f m" % enemy.global_position.distance_to(place))
			await _lower()


## Companions of one who is shot, and those beside whom a bullet ends, do not go on standing.
func _test_far_fright() -> void:
	await _reset()
	_player.global_position = Vector3(0, 0.05, 210)
	var data := _masked("trooper_blade", {&"patrol_radius": 0.0})
	var place := Vector3(0, 0.05, -40)
	var victim := _add(data, place, Vector3.BACK)
	var friend := _add(data, place + Vector3(10, 0, 0), Vector3.BACK)
	var neighbour := _add(data, place + Vector3(-30, 0, 0), Vector3.BACK)
	var stranger := _add(data, place + Vector3(60, 0, 0), Vector3.BACK)
	var block := _box(Vector3(3, 3, 0.6), place + Vector3(14, 1.5, 0))
	await _wait(20)
	_expect(friend.is_asleep, "far away they sleep")
	victim.damageable.take(_hit(PIERCE, 1e6))
	await _wait(2)
	_expect(friend.state == Enemy.State.ALARMED and neighbour.state == Enemy.State.ALARMED and stranger.is_asleep, "one who falls to a shot from afar alarms those near by, and nobody else")
	_expect(not friend.is_engaged(), "which is no fight")
	_expect(await _until(func() -> bool: return friend.gesture == &"duck", 300), "they go behind cover")
	_expect(friend.global_position.z < block.global_position.z, "on the side away from the shooter")
	_expect(await _until(func() -> bool: return friend.state == Enemy.State.SEARCHING, 800), "later they look for the shooter")
	_expect(await _until(func() -> bool: return friend.is_asleep, 3000), "and find their rest again")
	_combat.gunplay.fired.emit(_player.global_position, stranger.global_position + Vector3(4, 0, 0))
	await _wait(2)
	_expect(stranger.state == Enemy.State.ALARMED, "a bullet that ends beside one alarms as well")
	block.free()


## A camp stands there as far as the rifle shoots, and nobody appears in the scope's view.
func _test_far_camp() -> void:
	var place := await _look_through_scope(400.0)
	place.y = 0.0
	var data := _changed("grunt", {&"patrol_radius": 0.0, &"hearing": 0.0})
	var spawner := EnemySpawner.make(_camp([[data, 3]]), place, Vector3.BACK, PackedVector3Array([place, place + Vector3(3, 0, 0), place + Vector3(-3, 0, 0)]))
	root.add_child(spawner)
	await _wait(120)
	_expect(spawner.living() == 0, "nobody appears before the scope: %d" % spawner.living())
	await _lower()
	await _wait(120)
	_expect(spawner.living() == 3, "a camp 400 m away is full: %d" % spawner.living())
	spawner.clear()
	spawner.free()


## Under a covered screen a camp in plain view fills as well.
func _test_covered() -> void:
	await _reset()
	var data := _changed("grunt", {&"patrol_radius": 0.0, &"hearing": 0.0, &"sight_range": 1.0})
	var place := _player.global_position - _combat.camera_rig.global_basis.z * 40.0
	_combat.camera_rig._turn_crosshair_to(place + Vector3.UP, 1.0)
	await _wait(5)
	var spawner := EnemySpawner.make(_camp([[data, 3]]), place, Vector3.BACK, PackedVector3Array([place, place + Vector3(3, 0, 0), place + Vector3(-3, 0, 0)]))
	root.add_child(spawner)
	await _wait(60)
	_expect(spawner.living() == 0, "nobody appears in plain view: %d" % spawner.living())
	await EnemySpawner.fill_covered(self)
	_expect(spawner.living() == 3, "but all do behind a covered screen: %d" % spawner.living())
	spawner.clear()
	spawner.free()


## Whoever is watched through a scope lives; the same person beside its view sleeps.
func _test_scope_wakes() -> void:
	var place := await _look_through_scope(250.0)
	var data := _changed("grunt", {&"patrol_radius": 0.0, &"hearing": 0.0})
	var watched := _add(data, place, Vector3.FORWARD)
	var other := _add(data, place + Vector3(150, 0, 0), Vector3.FORWARD)
	await _wait(20)
	_expect(not watched.is_asleep, "the scope wakes whom it shows")
	_expect(other.is_asleep, "and nobody else")
	await _lower()
	_expect(watched.is_asleep, "without it they sleep")


# --- Blows ------------------------------------------------------------------------


## Watches a crowd fight and returns the most turns taken at once in each pool.
func _watch_turns(frames: int) -> Vector3i:
	var most := Vector3i.ZERO
	for _frame in range(frames):
		await physics_frame
		# Blows would throw the player about, and the crowd would only run after.
		_player.global_position = Vector3(0, 0.05, 0)
		_combat.damageable.restore()
		var attackers := Vector3i.ZERO
		for enemy in _director.enemies:
			if enemy.is_attacking():
				attackers[enemy.data.role.pool] += 1
				attackers.z += 1 if enemy.data.role.slots > 1 else 0
		most = Vector3i(maxi(most.x, attackers.x), maxi(most.y, attackers.y), maxi(most.z, attackers.x if attackers.z > 0 else 0))
	return most


func _test_turns() -> void:
	await _reset()
	for index in range(5):
		_add(_kind("grunt"), Vector3.FORWARD.rotated(Vector3.UP, index * 0.5) * 7.0)
	for index in range(3):
		_add(_kind("shooter"), Vector3.FORWARD.rotated(Vector3.UP, 0.2 + index * 0.5) * 11.0)
	var most := await _watch_turns(900)
	_expect(most.x == 2, "at most two blades at once, and two are used: %d" % most.x)
	_expect(most.y == 1, "and one shooter: %d" % most.y)
	await _reset()
	_add(_kind("brute"), Vector3(0, 0.05, -5))
	for index in range(3):
		_add(_kind("grunt"), Vector3(-3.0 + index * 3.0, 0.05, 6))
	most = await _watch_turns(900)
	_expect(most.z == 1, "a heavy one attacks alone: %d with it" % most.z)
	_clear()
	_expect(_director.turns_taken(EnemyRole.Pool.MELEE) == 0, "those who leave give their turn back")


func _test_spacing() -> void:
	await _reset()
	var crowd: Array[Enemy] = []
	for index in range(5):
		crowd.append(_add(_changed("grunt", {&"attacks": [_kind("grunt").attacks[0]] as Array[EnemyAttack]}), Vector3(index * 1.0 - 2.0, 0.05, -7)))
	await _watch_turns(700)
	var open := 0.0
	var nearest := INF
	const SAMPLES := 20
	for _sample in range(SAMPLES):
		await _watch_turns(15)
		open += _widest_gap(crowd) / SAMPLES
		for one in crowd:
			for other in crowd:
				if other != one:
					nearest = minf(nearest, one.global_position.distance_to(other.global_position))
	_expect(open < deg_to_rad(230.0), "they spread round the player: %.0f degrees are open" % rad_to_deg(open))
	_expect(nearest > 0.8, "and do not stand in each other: %.2f m" % nearest)


## The people of a camp against a player who only stands there, unarmed. Those without a turn
## stand apart in a ring, on more than one side, and no more than half of them in view.
func _test_ring() -> void:
	for is_idle: bool in [true, false]:
		await _reset()
		if is_idle:
			_combat.equip(-1)
		var crowd: Array[Enemy] = []
		for index in range(8):
			crowd.append(_add(_masked("trooper_glaive" if index % 4 == 3 else "trooper_blade", {&"notice_time": 0.0, &"sight_angle": 360.0}), Vector3(index * 1.2 - 4.0, 0.05, -9), Vector3.BACK))
		await _watch_turns(480)
		var near := 0.0
		var together := 0.0
		var seen := 0.0
		var waiting := 0.0
		var open := 0.0
		var in_ring := 0.0
		const SAMPLES := 40
		for _sample in range(SAMPLES):
			await _watch_turns(15)
			var idle := crowd.filter(func(one: Enemy) -> bool: return one.is_waiting() and one.state_time > 0.3 and not _director._claims.has(one))
			waiting += idle.size()
			open += _widest_gap(crowd) / SAMPLES
			for one: Enemy in idle:
				var away := Vector2(one.global_position.x, one.global_position.z).length()
				in_ring += 1.0 if away > 2.8 and away < 8.5 else 0.0
				seen += 1.0 if _director._is_way_seen(one.away_from_player()) else 0.0
				together += 1.0 if idle.any(func(other: Enemy) -> bool: return other != one and other.global_position.distance_to(one.global_position) < 1.5) else 0.0
			near += crowd.filter(func(one: Enemy) -> bool: return Vector2(one.global_position.x, one.global_position.z).length() < 2.2).size()
		print("  ring: %.1f wait, %.0f%% in the ring, %.0f%% within 1.5 m of another, %.0f%% in view, %.1f within 2.2 m, %.0f degrees open" % [waiting / SAMPLES, in_ring / waiting * 100.0, together / waiting * 100.0, seen / waiting * 100.0, near / SAMPLES, rad_to_deg(open)])
		_expect(in_ring / waiting > 0.8, "those who wait keep the ring: %.0f%%" % (in_ring / waiting * 100.0))
		_expect(together / waiting < 0.15, "each in a place of its own: %.0f%% are too near" % (together / waiting * 100.0))
		_expect(seen / waiting < 0.6, "about half of them out of view: %.0f%% in it" % (seen / waiting * 100.0))
		_expect(near / SAMPLES < 3.5, "and no clump at the player: %.1f" % (near / SAMPLES))
		_expect(open < deg_to_rad(170.0), "nor on one side only: %.0f degrees are open" % rad_to_deg(open))


## Whoever stands idle in earshot of a blow comes too, but not from the other end of the world.
func _test_joining() -> void:
	await _reset()
	_add(_masked("trooper_blade", {&"notice_time": 0.0}), Vector3(0, 0.05, -4), Vector3.BACK)
	var quiet := {&"sight_range": 1.0, &"hearing": 0.0, &"patrol_radius": 0.0}
	var friend := _add(_masked("trooper_glaive", quiet), Vector3(0, 0.05, -23), Vector3.FORWARD)
	var far := _add(_masked("trooper_glaive", quiet), Vector3(0, 0.05, -45), Vector3.FORWARD)
	await _wait(10)
	_expect(not friend.is_engaged(), "too far for the first call")
	for _frame in range(600):
		_combat.damageable.restore()
		await physics_frame
		if friend.is_engaged():
			break
	_expect(friend.is_engaged() and not far.is_engaged(), "the noise of the fight brings the one near by, and nobody from afar")


## The widest angle round the player with nobody in it.
func _widest_gap(crowd: Array[Enemy]) -> float:
	var angles: Array[float] = []
	for one in crowd:
		angles.append(fposmod(atan2(one.global_position.x, one.global_position.z), TAU))
	angles.sort()
	var widest := angles[0] + TAU - angles[-1]
	for index in range(1, angles.size()):
		widest = maxf(widest, angles[index] - angles[index - 1])
	return widest


func _test_keeping_away() -> void:
	await _reset()
	var enemy := _add(_changed("shooter", {&"notice_time": 0.0}), Vector3(0, 0.05, -3))
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.KEEPING_AWAY, 60), "a shooter backs away")
	_expect(await _until(func() -> bool: return enemy.global_position.length() >= enemy.data.role.keeps_away - 0.5, 500), "to its distance")


## Puts an enemy into the warning of its first attack, some seconds before the blow.
func _at_warning(enemy: Enemy, left: float) -> void:
	enemy.attack = enemy.data.attacks[0]
	enemy._turn_to(_player.global_position)
	enemy._enter(Enemy.State.WARNING)
	enemy.state_time = enemy.attack.warning - left


func _test_parry() -> void:
	await _reset()
	var enemy := _add(_kind("grunt"), Vector3(0, 0.05, -1.7))
	var parries := [0]
	var count := func() -> void: parries[0] += 1
	_combat.parried.connect(count)
	var hit := _hit(SLASH, 20.0, 1)
	hit.is_melee = true
	_at_warning(enemy, 0.6)
	_expect(not enemy.can_be_parried(), "too early for a parry")
	_at_warning(enemy, 0.2)
	_expect(enemy.can_be_parried(), "the end of the warning can be parried")
	_expect(enemy.damageable.take(hit) == Damageable.Result.BLOCKED, "a melee hit then is a parry")
	_expect(enemy.state == Enemy.State.STAGGERED and parries[0] == 1, "it staggers, and the player hears of it")
	_expect(enemy.damageable.daze >= enemy.data.attacks[0].parry_daze - 0.01, "and it is dazed by what the data says")
	var spot := _changed("grunt", {&"attacks": [_kind("brute").attacks[1]] as Array[EnemyAttack]})
	var red := _add(spot, Vector3(0, 0.05, 1.7))
	_at_warning(red, 0.1)
	_expect(not red.can_be_parried() and red.damageable.take(hit) == Damageable.Result.LANDED, "a red warning cannot be parried")
	_expect(red.state == Enemy.State.WARNING, "and an unstoppable attack goes on")
	_combat.parried.disconnect(count)


func _test_dodge() -> void:
	await _reset()
	var enemy := _add(_kind("grunt"), Vector3(0, 0.05, -1.5))
	_at_warning(enemy, 0.12)
	await _tap_dodge()
	_expect(await _until(func() -> bool: return CombatClock.enemy_scale() < 1.0, 20), "a perfect dodge works against an attack made of data")
	_expect(_combat.damageable.health == 100.0, "and it costs no health")


func _test_slow_down() -> void:
	await _reset()
	var enemy := _add(_changed("grunt", {&"notice_time": 0.0}), Vector3(0, 0.05, -14))
	await _until(func() -> bool: return enemy.is_engaged(), 60)
	await _wait(40)
	var from := enemy.global_position
	await _wait(30)
	var usual := enemy.global_position.distance_to(from)
	CombatClock.slow_enemies(0.15, 0.5)
	from = enemy.global_position
	await _wait(28)
	var slowed := enemy.global_position.distance_to(from)
	_expect(slowed < usual * 0.25 and slowed > 0.0, "time slows its steps: %.2f of %.2f m" % [slowed, usual])
	CombatClock.reset()
	_at_warning(enemy, 0.3)
	var before := enemy.state_time
	CombatClock.slow_enemies(0.15, 0.5)
	await _wait(20)
	_expect(enemy.state == Enemy.State.WARNING and enemy.state_time - before < 0.08, "and its attacks")
	CombatClock.reset()


func _shoot(from: Vector3) -> Enemy:
	var enemy := _add(_kind("shooter"), from)
	enemy._turn_to(_player.global_position)
	enemy.set_physics_process(false)
	_director.shoot(enemy, enemy.data.attacks[0])
	return enemy


func _test_projectiles() -> void:
	await _reset()
	_shoot(Vector3(0, 0.05, -10))
	_expect(_director.shots_in_air() == 1, "a shot flies")
	await _wait(50)
	_expect(_director.shots_in_air() == 0 and _combat.damageable.health < 100.0, "and strikes the player")
	await _reset()
	var wall := _box(Vector3(6, 4, 0.5), Vector3(0, 2, -5))
	await _wait(2)
	_shoot(Vector3(0, 0.05, -10))
	await _wait(60)
	_expect(_director.shots_in_air() == 0 and _combat.damageable.health == 100.0, "cover stops it")
	wall.free()
	await _reset()
	_shoot(Vector3(0, 0.05, -10))
	CombatClock.slow_enemies(0.1, 0.8)
	await _wait(40)
	_expect(_director.shots_in_air() == 1 and _combat.damageable.health == 100.0, "slowed time slows it")
	CombatClock.reset()
	await _reset()
	_director._advance_shots(100.0)
	_shoot(Vector3(0, 0.05, -4))
	await _wait(4)
	await _tap_dodge()
	await _wait(16)
	_expect(_combat.damageable.health == 100.0, "a dodge avoids it")
	await _reset()
	_player.global_position = Vector3(0, 0.05, 0)
	var gone := _shoot(Vector3(0, 0.05, -10))
	_director.give_back(gone)
	await _wait(60)
	_expect(_combat.damageable.health == 100.0 and _director.shots_in_air() <= 1, "a shot without its shooter is harmless")


func _test_classes_in_a_fight() -> void:
	await _reset()
	# Families: the same blow counts for more or less, in health and in daze.
	var human := _add(_kind("grunt"), Vector3(0, 0.05, -30), Vector3.FORWARD)
	var hit := _hit(PIERCE, 10.0)
	hit.daze = 10.0
	human.damageable.take(hit)
	var lost := human.damageable.maximum_health - human.damageable.health
	_expect(is_equal_approx(lost, 13.0) and is_equal_approx(human.damageable.daze, 13.0), "a weakness counts in health and daze: %.1f" % lost)
	human.damageable.restore()
	human.damageable.take(_hit(CRUSH, 10.0))
	_expect(is_equal_approx(human.damageable.maximum_health - human.damageable.health, 8.0), "a resistance takes some away")
	var own := _add(_changed("grunt", {&"own_scales": {CRUSH: 2.0} as Dictionary[CombatHit.Kind, float]}), Vector3(4, 0.05, -30), Vector3.FORWARD)
	own.damageable.take(_hit(CRUSH, 10.0))
	_expect(is_equal_approx(own.damageable.maximum_health - own.damageable.health, 20.0), "one enemy may differ from its family")
	_expect(_combat.weapons[0].damage_kind == SLASH and _combat.weapons[1].damage_kind == CRUSH and _combat.weapons[2].damage_kind == PIERCE, "the weapons bring all three kinds")
	# Sizes: what staggers whom, at rest and in an attack.
	var expected := {"flyer": [1, 1], "grunt": [1, 2], "brute": [2, 3]}
	for name: String in expected:
		for impact in [1, 2]:
			for is_attacking: bool in [false, true]:
				await _reset()
				var enemy := _add(_kind(name), Vector3(0, 0.05, -1.7))
				await _wait(1)
				if is_attacking:
					_at_warning(enemy, 0.6)
				else:
					enemy._enter(Enemy.State.RECOVERING)
				enemy.damageable.take(_hit(SLASH, 1.0, impact))
				var needed: int = expected[name][1 if is_attacking else 0]
				var is_staggered := enemy.state == Enemy.State.STAGGERED
				_expect(is_staggered == (impact >= needed), "%s, impact %d, attacking %s: staggered %s" % [name, impact, is_attacking, is_staggered])
	# Ranks: an elite cannot be staggered again at once.
	await _reset()
	var brute := _add(_kind("brute"), Vector3(0, 0.05, -4))
	await _wait(1)
	brute.damageable.take(_hit(SLASH, 1.0, 2))
	_expect(brute.state == Enemy.State.STAGGERED, "a strong blow staggers a brute")
	await _until(func() -> bool: return brute.state != Enemy.State.STAGGERED, 60)
	brute._enter(Enemy.State.RECOVERING)
	brute.damageable.take(_hit(SLASH, 1.0, 2))
	_expect(brute.state == Enemy.State.RECOVERING, "but not twice in a row")
	brute.damageable.add_daze(1000.0)
	_expect(brute.state == Enemy.State.OPEN, "a full daze bar always works")


## The enemy that was added by the ten steps of docs/enemies.md, with no code of its own.
func _test_hound() -> void:
	await _reset()
	var hound := _add(_changed("hound", {&"notice_time": 0.0}), Vector3(0, 0.05, -7))
	var began: Array[StringName] = []
	hound.attack_began.connect(func(blow: EnemyAttack) -> void: began.append(blow.id))
	await _until(func() -> bool:
		_combat.damageable.restore()
		return &"bite" in began and &"leap" in began, 1800)
	_expect(&"bite" in began and &"leap" in began, "a new enemy uses all its attacks: %s" % [began])


func _test_mending() -> void:
	await _reset()
	var mender := _add(_changed("mender", {&"notice_time": 0.0}), Vector3(0, 0.05, -13))
	var friend := _add(_changed("grunt", {&"notice_time": 0.0}), Vector3(2, 0.05, -12))
	await _until(func() -> bool: return mender.is_engaged() and friend.is_engaged(), 60)
	friend.damageable.take(_hit(SLASH, 80.0))
	var hurt := friend.damageable.health
	_expect(await _until(func() -> bool: return friend.damageable.health > hurt + 1.0, 600), "a mender mends its companion")


func _test_phases_and_weak_points() -> void:
	await _reset()
	var warden := _add(_kind("warden"), Vector3(0, 0.05, -4))
	await _wait(1)
	var picks := func() -> Array:
		var seen := {}
		for _index in range(60):
			seen[warden._choose(2.5).id] = true
		return seen.keys()
	_expect(not picks.call().has(&"quake"), "the second phase waits")
	warden.damageable.health = warden.damageable.maximum_health * 0.4
	_expect(picks.call().has(&"quake"), "and comes when it is half beaten")
	warden._ready_at[warden.data.attacks[2]] = 1e9
	_expect(not picks.call().has(&"quake"), "a cooldown keeps an attack back")
	var brute := _add(_kind("brute"), Vector3(6, 0.05, 0), Vector3.FORWARD)
	_expect(brute.is_weak_point(brute.global_position + Vector3(0, 1.6, 0.9)), "a weak point on its back")
	_expect(not brute.is_weak_point(brute.global_position + Vector3(0, 1.6, -0.9)), "is not on its front")
	brute._aim = Vector3.BACK
	_expect(brute.is_weak_point(brute.global_position + Vector3(0, 1.6, -0.9)), "and turns with it")


func _test_news() -> void:
	await _reset()
	_heard.clear()
	var tell := func(_enemy: Enemy, name: StringName) -> void: _heard.append(name)
	_director.engaged.connect(tell.bind(&"engaged"))
	_director.disengaged.connect(tell.bind(&"disengaged"))
	_director.boss_engaged.connect(tell.bind(&"boss_engaged"))
	_director.boss_left.connect(tell.bind(&"boss_left"))
	_director.enemy_fell.connect(tell.bind(&"fell"))
	var answers: Array[Enemy.Answer] = []
	_director.enemy_struck.connect(func(_enemy: Enemy, _hit_: CombatHit, _amount: float, answer: Enemy.Answer) -> void: answers.append(answer))
	var warden := _add(_changed("warden", {&"notice_time": 0.0}), Vector3(0, 0.05, -10))
	warden.cued.connect(func(moment: StringName, _place: Vector3) -> void: _heard.append(moment))
	await _until(func() -> bool: return warden.is_engaged(), 60)
	_expect(_heard.has(&"engaged") and _heard.has(&"boss_engaged") and _heard.has(&"notice"), "a boss fight is announced: %s" % [_heard])
	for kind: CombatHit.Kind in [CRUSH, SLASH, PIERCE]:
		warden.damageable.take(_hit(kind, 1.0))
	_expect(answers == [Enemy.Answer.WEAK, Enemy.Answer.RESISTED, Enemy.Answer.NORMAL], "weak and resisted hits are told: %s" % [answers])
	_expect(await _until(func() -> bool: return _heard.has(&"warning"), 600), "an attack cues its warning")
	warden.damageable.take(_hit(CRUSH, 1e6))
	_expect(_heard.has(&"fell") and _heard.has(&"fall") and _heard.has(&"boss_left") and _heard.count(&"disengaged") == 1, "and so is its end: %s" % [_heard])


# --- Movement ---------------------------------------------------------------------


func _test_way_round() -> void:
	await _reset()
	# A long wall, a post, and a pocket that opens towards the enemy.
	var things: Array[Node] = [
		_box(Vector3(9, 3, 0.6), Vector3(0, 1.5, -8)), _box(Vector3(0.8, 3, 0.8), Vector3(5.6, 1.5, -5)),
	]
	var data := _changed("grunt", {&"notice_time": 0.0, &"sees_through_cover": true, &"lose_range": 60.0})
	var enemy := _add(data, Vector3(0.4, 0.05, -14))
	_expect(await _until(func() -> bool: return enemy.is_attacking(), 900), "it finds its way round a wall: %.1f m left" % enemy.global_position.length())
	_clear()
	things.append(_box(Vector3(0.6, 3, 5), Vector3(-4.5, 1.5, -10.5)))
	things.append(_box(Vector3(0.6, 3, 5), Vector3(4.5, 1.5, -10.5)))
	await _wait(2)
	var caught := _add(data, Vector3(0, 0.05, -14.5))
	_expect(await _until(func() -> bool: return caught.is_attacking(), 1500), "and out of a pocket: %.1f m left" % caught.global_position.length())
	for thing in things:
		thing.free()


func _test_flyers() -> void:
	await _reset()
	var flyer := _add(_kind("flyer"), Vector3(0, 0.05, -12), Vector3.FORWARD)
	await _wait(60)
	_expect(absf(flyer.global_position.y - flyer.data.role.hover_height) < 0.3, "a flyer hovers: %.2f m" % flyer.global_position.y)
	flyer.damageable.add_daze(1000.0)
	await _wait(60)
	_expect(flyer.global_position.y < 0.3, "and falls when it is dazed: %.2f m" % flyer.global_position.y)


## Walled in on all sides, it gives up and is put home, out of sight.
func _test_stuck() -> void:
	await _reset()
	var data := _changed("grunt", {&"notice_time": 0.0, &"sees_through_cover": true, &"lose_range": 60.0, &"leash": 60.0})
	var enemy := _add(data, Vector3(0, 0.05, -30))
	var walls: Array[Node] = []
	enemy.global_position = Vector3(30, 0.05, -30)
	for side in range(4):
		var way := Vector3.FORWARD.rotated(Vector3.UP, side * PI * 0.5)
		walls.append(_box(Vector3(3, 6, 0.5) if absf(way.z) > 0.5 else Vector3(0.5, 6, 3), enemy.global_position + way * 1.2 + Vector3.UP * 3.0))
	enemy.answer_call(_player.global_position)
	_expect(await _until(func() -> bool: return enemy.state == Enemy.State.RETURNING, 900), "it gives up when it is walled in")
	_expect(await _until(func() -> bool: return enemy.global_position.distance_to(enemy.home()) < 3.0, 1200), "and is put home again")
	for wall in walls:
		wall.free()


# --- Spawning ---------------------------------------------------------------------


func _camp(groups: Array) -> EnemyCamp:
	var camp := EnemyCamp.new()
	camp.id = &"test"
	camp.radius = 6.0
	for given: Array in groups:
		var group := EnemyGroup.new()
		group.data = given[0]
		group.count = given[1]
		camp.groups.append(group)
	return camp


func _spawner(camp: EnemyCamp, place: Vector3) -> EnemySpawner:
	var spawner := EnemySpawner.new()
	spawner.camp = camp
	spawner.is_enabled = true
	spawner.position = place
	root.add_child(spawner)
	return spawner


func _test_camp() -> void:
	await _reset()
	var plain := EnemySpawner.new()
	_expect(not plain.is_enabled, "a spawner is off by default")
	plain.free()
	var data := _changed("grunt", {&"patrol_radius": 0.0, &"hearing": 0.0, &"sight_range": 4.0})
	# The camera looks along -z, away from the first camp and straight at the second.
	var behind := _spawner(_camp([[data, 3]]), Vector3(0, 0, 60))
	var seen := _spawner(_camp([[data, 1]]), Vector3(0, 0, -60))
	await _wait(150)
	_expect(behind.living() == 3, "a camp fills out of view: %d" % behind.living())
	_expect(seen.living() == 0, "nothing appears in view")
	for post in behind.sites[0].posts:
		_expect(post.enemy.global_position.distance_to(behind.global_position) < 6.5, "they stand in their camp")
	# Respawning waits for its time.
	var post := behind.sites[0].posts[0]
	post.enemy.damageable.take(_hit(SLASH, 1e6))
	_expect(await _until(func() -> bool: return post.enemy == null, 200), "the fallen are taken away")
	await _wait(120)
	_expect(behind.living() == 2, "and do not come back at once")
	behind._clock += data.rank.respawn_minutes * 60.0
	await _wait(60)
	_expect(behind.living() == 3, "but later")
	# The far go back to the pool.
	seen.free()
	var rest := _director.pooled(data)
	_player.global_position = Vector3(0, 0.05, 60.0 + EnemySpawner.LEAVE_RANGE + 40.0)
	await _wait(60)
	_expect(behind.living() == 0 and _director.pooled(data) >= rest + 3, "a far camp goes back to the pool")
	behind.free()
	# Homes: this place has one climate, and only its people come.
	await _reset()
	var here := EnemySpawner.habitat_at(self, Vector3(0, 0, 60))
	var strangers := _spawner(_camp([[_changed("grunt", {&"habitats": EnemyData.EVERYWHERE & ~here}), 2]]), Vector3(0, 0, 60))
	await _wait(60)
	_expect(strangers.living() == 0, "nobody appears outside its climate")
	strangers.free()
	var clock := DayClock.new()
	clock.is_running = false
	clock.hour = 12.0
	root.add_child(clock)
	var owls := _spawner(_camp([[_changed("grunt", {&"hours": EnemyData.Hours.NIGHT, &"sight_range": 4.0, &"hearing": 0.0}), 2]]), Vector3(0, 0, 60))
	await _wait(60)
	_expect(owls.living() == 0, "nobody of the night by day")
	clock.hour = 0.0
	await _wait(80)
	_expect(owls.living() == 2, "at night they come: %d" % owls.living())
	clock.hour = 12.0
	await _wait(60)
	_expect(owls.living() == 0, "and leave in the morning")
	owls.free()
	clock.free()


## A list of places can fill a camp without a scene: a place, a facing, and points.
func _test_camp_from_data() -> void:
	await _reset()
	var calm := {&"patrol_radius": 0.0, &"hearing": 0.0, &"sight_range": 2.0}
	var lives := _camp([[_changed("brute", calm), 1], [_changed("grunt", calm), 2]])
	var points := PackedVector3Array([Vector3(4, 0, 62), Vector3(-3, 2, 66)])
	# The second point is on a floor above the ground, as in a building.
	var storey := _box(Vector3(4, 0.4, 4), Vector3(-3, 1.8, 66))
	var spawner := EnemySpawner.make(lives, Vector3(0, 0, 64), Vector3.RIGHT, points)
	root.add_child(spawner)
	_expect((-spawner.global_basis.z).dot(Vector3.RIGHT) > 0.99, "a camp faces the way it is given")
	await _wait(150)
	_expect(spawner.living() == 3, "a camp from data fills: %d" % spawner.living())
	var posts := spawner.sites[0].posts
	for index in range(2):
		var enemy := posts[index].enemy
		_expect(enemy != null and enemy.global_position.distance_to(points[index]) < 0.4, "member %d stands at its point" % index)
	_expect(posts[0].enemy != null and posts[0].enemy.data == lives.groups[0].data, "the first group takes the first point")
	_expect(posts[2].enemy != null and posts[2].enemy.global_position.distance_to(spawner.global_position) < lives.radius + 0.5, "the rest stand in the camp")
	spawner.clear()
	spawner.free()
	storey.free()


func _test_budget() -> void:
	await _reset()
	var data := _changed("brute", {&"sight_range": 3.0, &"hearing": 0.0})
	var camps: Array[EnemySpawner] = []
	for index in range(2):
		camps.append(_spawner(_camp([[data, 10]]), Vector3(-25 + index * 50, 0, 60)))
		camps[index].camp.radius = 14.0
	await _wait(1000)
	_expect(_director.budget_used() <= EnemyDirector.BUDGET, "the budget holds: %d" % _director.budget_used())
	_expect(camps[0].living() + camps[1].living() == EnemyDirector.BUDGET / data.rank.budget_cost, "and is used: %d elites" % (camps[0].living() + camps[1].living()))
	for camp in camps:
		camp.clear()
		camp.free()
	var roaming := _spawner(_camp([[_changed("grunt", {&"sight_range": 3.0, &"hearing": 0.0, &"lose_range": 30.0}), 2]]), Vector3.ZERO)
	roaming.mode = EnemySpawner.Mode.AREA
	roaming.sites.clear()
	await _wait(400)
	_expect(roaming.living() > 0 and roaming.sites.size() <= roaming.most_camps, "an area fills round the player: %d in %d camps" % [roaming.living(), roaming.sites.size()])
	roaming.clear()
	roaming.free()


## One body lives twice; the second life must look like that of a new one.
func _test_reuse() -> void:
	await _reset()
	var data := _changed("grunt", {&"notice_time": 0.0})
	var enemy := _add(data, Vector3(0, 0.05, -5), Vector3.ZERO, 7)
	var fresh := _state_of(enemy)
	await _until(func() -> bool: return enemy.state == Enemy.State.RECOVERING, 600)
	enemy.damageable.take(_hit(SLASH, 30.0, 2))
	enemy.damageable.add_daze(1000.0)
	enemy._has_fled = true
	enemy.damageable.take(_hit(SLASH, 1e6, 2))
	await _wait(100)
	_director.give_back(enemy)
	_expect(_director.pooled(data) == 1 and enemy.get_parent() == null, "it waits in the pool")
	_expect(_director.fighting().is_empty() and not _director.enemies.has(enemy), "and nobody counts it")
	var again := _add(data, Vector3(0, 0.05, -5), Vector3.ZERO, 7)
	_expect(again == enemy, "the pool gives the same body")
	var second := _state_of(again)
	for key: String in fresh:
		_expect(fresh[key] == second[key], "%s is new again: %s and %s" % [key, fresh[key], second[key]])
	await _wait(3)
	_expect(not again._shape.disabled and again.visible, "it can be struck and seen")
	_expect(again.struck.get_connections().size() == 1, "and tells the director once")


func _state_of(enemy: Enemy) -> Dictionary:
	var life := enemy.damageable
	return {
		"state": enemy.state, "health": life.health, "daze": life.daze, "open time": life.dazed_left,
		"velocity": enemy.velocity, "home": enemy.home(), "attack": enemy.attack, "next attack": enemy.next_attack,
		"cooldowns": enemy._ready_at.size(), "flight": enemy._has_fled, "hit stop": enemy._stop_left,
		"glow": enemy.hurt_glow, "sight": enemy.senses.sees, "sounds": enemy.senses.has_heard,
		"stuck": enemy.mover.stuck_for, "steadiness": enemy._steady_until, "hover": enemy.mover.hover,
	}


func _test_overlay() -> void:
	await _reset()
	var overlay := _director.get_node(^"EnemyOverlay") as EnemyOverlay
	_expect(overlay != null and not overlay.visible, "the overlay is hidden at first")
	_add(_kind("grunt"), Vector3(0, 0.05, -8))
	var event := InputEventAction.new()
	event.action = &"show_enemies"
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await _wait(3)
	_expect(overlay.visible, "its key shows it")
	_expect(overlay.describe(0).contains("melee"), "it tells the turns")
	overlay.toggle()


func _test_nothing_leaks() -> void:
	await _reset()
	await _wait(200)
	# The first round fills the pools.
	for _round in range(2):
		await _fill_and_empty()
	var nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
	for _round in range(4):
		await _fill_and_empty()
	var more := Performance.get_monitor(Performance.OBJECT_NODE_COUNT) - nodes
	var more_objects := Performance.get_monitor(Performance.OBJECT_COUNT) - objects
	_expect(more <= 0, "no node stays behind: %d" % more)
	_expect(more_objects <= 8, "nor other objects: %d" % more_objects)
	var orphan := _add(_kind("grunt"), Vector3(0, 0.05, -8))
	orphan.free()
	await _wait(3)
	_expect(_director.enemies.is_empty() and _director.fighting().is_empty(), "one that is freed is forgotten")


func _fill_and_empty() -> void:
	for index in range(16):
		_add(_kind(["grunt", "shooter", "brute", "flyer"][index % 4]), Vector3(index - 8.0, 0.05, -10))
	await _wait(90)
	_clear()
	_director._advance_shots(100.0)
	await _wait(120)


# --- The real world ---------------------------------------------------------------


## Runs from place to place over slopes, among trees, in streets, and along water, and stays
## on the ground.
func _test_world() -> void:
	var world := (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(world)
	await _wait(5)
	_player = world.get_node(^"Actors/Player") as PlayerController
	_combat = _player.get_node(^"Combat") as PlayerCombat
	_director = EnemyDirector.of(_player)
	_director.random.seed = 3
	(world.get_node(^"Actors/Wildlife") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	(world.get_node(^"Actors/WorldCamps") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var nearest := INF
	for enemy in _director.enemies:
		nearest = minf(nearest, enemy.global_position.distance_to(_player.global_position))
	_expect(nearest > 200.0, "no enemy stands near the house: %.0f m" % nearest)
	for enemy: Enemy in _director.enemies.duplicate():
		_director.give_back(enemy)
	_expect(EnemySpawner.habitat_at(self, Vector3(90, 0, 1042)) == EnemyData.CITY, "a city is a home of its own")
	_expect(EnemySpawner.habitat_at(self, Vector3(100, 0, 140)) == EnemyData.TEMPERATE, "the meadow is temperate")
	_player.set_physics_process(false)
	_combat.set_physics_process(false)
	var runner := _changed("grunt", {
		&"sees_through_cover": true, &"notice_time": 0.0, &"lose_range": 200.0, &"sight_range": 200.0,
		&"sight_angle": 360.0, &"leash": 200.0, &"run_speed": 6.0,
	})
	var spots := {
		"meadow": Vector3(100, 0, 140), "wood": Vector3(212, 0, 276), "street": Vector3(90, 0, 1042),
		"hills": Vector3(60, 0, 334), "lake shore": Vector3(451, 0, 865), "river": Vector3(994, 0, -44),
	}
	for spot: String in spots:
		# Only the ground near the camera is solid.
		var above: Vector3 = spots[spot]
		above.y = Habitat.terrain_height(GroundKind.find_terrain(self), above) + 0.1
		FastTravel._place(_player, above, above + Vector3.FORWARD * 10.0)
		await _wait(20)
		var goal := _ground_near(spots[spot])
		_player.global_position = goal
		await _wait(3)
		var runners: Array[Enemy] = []
		for index in range(16):
			var start := _ground_near(goal + Vector3.FORWARD.rotated(Vector3.UP, index * TAU / 8.0) * (24.0 if index < 8 else 14.0))
			if start.is_finite():
				runners.append(_director.fetch(runner, 1, start, Vector3.FORWARD, world))
		var arrived: Array[Enemy] = []
		var deepest := 0.0
		var wettest := 0.0
		for _frame in range(1200):
			await physics_frame
			_combat.damageable.restore()
			for one in runners:
				if not arrived.has(one) and one.global_position.distance_to(goal) < 7.0:
					arrived.append(one)
				deepest = maxf(deepest, _director.terrain_height(one.global_position) - one.global_position.y)
				wettest = maxf(wettest, _director.water_level(one.global_position) - one.global_position.y)
			if arrived.size() == runners.size():
				break
		print("  %s: %d of %d arrive; %.2f m below the ground, %.2f m of water" % [spot, arrived.size(), runners.size(), deepest, wettest])
		for one in runners:
			if not arrived.has(one):
				print("    left: %s, %.1f m away, %.1f m higher, stuck %.1f s, from %s" % [Enemy.State.find_key(one.state), one.global_position.distance_to(goal), one.global_position.y - goal.y, one.mover.stuck_for, (one.home() - goal).snapped(Vector3.ONE)])
		_expect(runners.size() >= 4 and arrived.size() >= ceili(runners.size() * 0.75), "%s: %d of %d arrive" % [spot, arrived.size(), runners.size()])
		_expect(deepest < 1.0, "%s: nobody sinks into the ground: %.2f m" % [spot, deepest])
		_expect(wettest < 1.6, "%s: nobody walks into deep water: %.2f m" % [spot, wettest])
		for one in runners:
			_director.give_back(one)
	await _test_far_hill()
	world.free()
	await _wait(2)


## A shot over land without a body ends where the drawn hill stands, and one in the open flies on.
func _test_far_hill() -> void:
	var from := Vector3(100, 0, 140)
	from.y = _director.terrain_height(from) + 1.6
	FastTravel._place(_player, from, from + Vector3.FORWARD)
	await _wait(30)
	var stopped := 0
	var missed := 0
	var wrong := 0
	for index in range(72):
		var to := from + Vector3.FORWARD.rotated(Vector3.UP, index * TAU / 72.0) * 440.0
		to.y = _director.terrain_height(to) + 1.0
		if not is_finite(to.y):
			continue
		# Where the drawn land really begins, metre by metre.
		var truth := INF
		for step in range(1, 440):
			var point := from.lerp(to, step / 440.0)
			if _director.terrain_height(point) - point.y > 1.0:
				truth = from.distance_to(point)
				break
		if truth < 205.0:
			continue
		var found := _combat.gunplay._trace(from, to)
		if is_finite(truth):
			stopped += 1
			missed += 1 if found.is_empty() or from.distance_to(found["position"]) > truth + 6.0 else 0
		elif not found.is_empty() and found["collider"] == GroundKind.find_terrain(self):
			var place: Vector3 = found["position"]
			wrong += 1 if absf(_director.terrain_height(place) - place.y) > 1.0 else 0
	print("  hills: %d of 72 lines end at one" % stopped)
	_expect(stopped > 2 and missed == 0 and wrong == 0, "far hills stop shots: %d stopped, %d missed, %d wrong" % [stopped, missed, wrong])
	var clear := from + Vector3.UP * 300.0
	_expect(not _director.far_ground(clear, clear + Vector3.FORWARD * 440.0).is_finite(), "the open air does not")
	var began := Time.get_ticks_usec()
	for _index in range(200):
		_director.far_ground(clear, clear + Vector3.FORWARD * 440.0)
	print("  one look at the far land: %.0f us" % ((Time.get_ticks_usec() - began) / 200.0))


func _ground_near(place: Vector3) -> Vector3:
	for attempt in range(24):
		var tried := place + Vector3.FORWARD.rotated(Vector3.UP, attempt * 2.4) * attempt * 0.35
		var ground := Habitat.drop_to_ground(_director.player if _director.player != null else _player, tried, 0.45)
		if ground.is_finite():
			return ground
	return Vector3.INF


# --- The Masked -------------------------------------------------------------------

const MASKED: Array[String] = [
	"sovra", "vesk", "noct", "rook", "thorn", "cinder", "mirage", "wisp", "trooper_blade", "trooper_glaive", "trooper_rifle",
]


func _masked(name: String, changes: Dictionary = {}) -> EnemyData:
	var data := (load(FOLDER + "/masked/%s.tres" % name) as EnemyData).duplicate() as EnemyData
	for field: StringName in changes:
		data.set(field, changes[field])
	return data


## The same enemy with one of its attacks only, ready at once.
func _with_only(name: String, id: StringName) -> EnemyData:
	var data := _masked(name, {&"notice_time": 0.0, &"sight_angle": 360.0})
	for one in data.attacks:
		if one.id == id:
			var ready := one.duplicate() as EnemyAttack
			ready.health_below = 1.0
			data.attacks = [ready] as Array[EnemyAttack]
			if not ready.is_help() and ready.to_range <= data.role.keeps_away:
				data.role = load(FOLDER + "/roles/melee.tres")
	return data


func _test_clips() -> void:
	await _reset()
	for name in MASKED:
		var data := _masked(name)
		var model := (load(data.model_path) as PackedScene).instantiate()
		var clips := model.get_node(^"AnimationPlayer") as AnimationPlayer
		EnemyWeapon.teach(clips)
		for clip: StringName in [data.weapon.idle_clip, data.weapon.run_clip, &"Hit", &"Hit_Back", &"Hit_Left", &"Hit_Right", &"Hit_Heavy", &"Hit_Heavy_Back", &"Hit_Heavy_Left", &"Hit_Heavy_Right", CharacterEnemy.DEATH_CLIP, CharacterEnemy.OPEN_CLIP, CharacterEnemy.HOP_CLIP]:
			_expect(clips.has_animation(clip), "%s has the clip %s" % [name, clip])
		for attack in data.attacks:
			var swing := data.swing_of(attack)
			_expect(swing != null and clips.has_animation(swing.clip), "%s shows %s" % [name, attack.id])
			var last := swing.start_frame
			for step in range(61):
				var frame := CharacterEnemy.frame_at(swing, attack.warning * step / 60.0, attack.warning, attack.is_help())
				if frame < last - 0.01:
					_expect(false, "%s, %s never runs back in its warning" % [name, attack.id])
					break
				last = frame
			var blow := swing.hold_frame if attack.is_help() else swing.cuts[0].x
			_expect(absf(last - blow) < 0.1, "%s, %s ends its warning at the blow: frame %.1f of %.1f" % [name, attack.id, last, blow])
			if not attack.cuts.is_empty():
				_expect(attack.cuts.size() == swing.cuts.size(), "%s, %s cuts as often as its clip" % [name, attack.id])
		model.free()


## Every one of them finds the player, strikes with each attack, and falls.
func _test_each_fights() -> void:
	for name in MASKED:
		for attack in _masked(name).attacks:
			if attack.is_help():
				continue
			await _reset()
			var data := _with_only(name, attack.id)
			var away := clampf(attack.to_range * 0.7, maxf(attack.from_range, data.role.keeps_away) + 0.8, 12.0)
			var enemy := _add(data, Vector3(0, 0.05, -away)) as CharacterEnemy
			var began := await _until(func() -> bool: return enemy.state == Enemy.State.WARNING, 400)
			var warned := 0
			while enemy.state == Enemy.State.WARNING and warned < 200:
				warned += 1
				await physics_frame
			_expect(began and enemy.state == Enemy.State.STRIKING, "%s warns of %s and strikes" % [name, attack.id])
			_expect(absf(warned / 60.0 - attack.warning) < 0.1, "%s, %s warns for %.2f s: %.2f" % [name, attack.id, attack.warning, warned / 60.0])
			_expect(await _until(func() -> bool: return _combat.damageable.health < _combat.damageable.maximum_health, 90), "%s hits with %s" % [name, attack.id])
			enemy.damageable.take(_hit(SLASH, 1e5))
			_expect(enemy.state == Enemy.State.DEAD, "%s falls" % name)


func _test_leader() -> void:
	await _reset()
	var squad: Array[Enemy] = []
	for index in range(5):
		squad.append(_add(_masked("trooper_blade", {&"notice_time": 0.0}), Vector3(-6.0 + index * 3.0, 0.05, -6)))
	await _until(func() -> bool: return _director.fighting().size() == 5, 200)
	_expect(_director.fighting().size() == 5, "a squad fights")
	var most := await _most_attackers(squad, 400)
	_expect(most <= EnemyDirector.POOL_SLOTS[0], "without a leader %d strike at once" % most)
	var leader := _add(_with_only("sovra", &"command"), Vector3(0, 0.05, -10))
	most = await _most_attackers(squad, 900)
	_expect(most > EnemyDirector.POOL_SLOTS[0], "with their leader %d do" % most)
	await _until(func() -> bool: return leader.is_engaged(), 100)
	for one in squad:
		one._enter(Enemy.State.CHASING)
	_director._sent.assign(squad)
	leader.damageable.take(_hit(SLASH, 1e5))
	await _wait(2)
	_expect(squad.all(func(one: Enemy) -> bool: return one.state == Enemy.State.STAGGERED), "and falter when she falls")
	_expect(_director._sent.is_empty(), "and her orders end")


func _most_attackers(squad: Array[Enemy], frames: int) -> int:
	var most := 0
	for _frame in range(frames):
		await physics_frame
		_player.global_position = Vector3(0, 0.05, 0)
		_combat.damageable.restore()
		most = maxi(most, squad.filter(func(one: Enemy) -> bool: return one.is_attacking()).size())
	return most


func _test_shield() -> void:
	await _reset()
	var rook := _add(_masked("rook", {&"notice_time": 0.0}), Vector3(0, 0.05, -9))
	await _until(func() -> bool: return rook.state == Enemy.State.CHASING, 200)
	var answers: Array[Enemy.Answer] = []
	rook.struck.connect(func(_hit: CombatHit, _amount: float, answer: Enemy.Answer) -> void: answers.append(answer))
	var before := rook.damageable.health
	rook.damageable.take(_hit(CRUSH, 20.0))
	var ahead := before - rook.damageable.health
	_expect(answers.back() == Enemy.Answer.RESISTED, "a blow from ahead meets the shield")
	rook._enter(Enemy.State.CHASING)
	rook._aim = Vector3.FORWARD
	before = rook.damageable.health
	rook.damageable.take(_hit(CRUSH, 20.0))
	_expect(is_equal_approx(before - rook.damageable.health, ahead / rook.data.front_scale), "one from behind does not")
	rook._aim = Vector3.BACK
	_expect(rook.is_weak_point(rook.global_position + Vector3(0, 1.2, -0.45)), "her back is a weak point")
	_expect(not rook.is_weak_point(rook.global_position + Vector3(0, 1.2, 0.45)), "her chest is not")


func _test_vanishing() -> void:
	await _reset()
	var mirage := _add(_with_only("mirage", &"behind_you"), Vector3(0, 0.05, -8))
	await _until(func() -> bool: return mirage.state == Enemy.State.WARNING, 400)
	var gap := mirage.global_position - _player.global_position
	_expect(gap.z > 1.0 and gap.length() < 3.0, "she stands behind the player: %s" % gap)
	_expect(mirage.aim().dot(Vector3.FORWARD) > 0.9, "and looks at them")
	await _reset()
	var wall := _box(Vector3(6, 4, 0.5), Vector3(0, 2, 1.2))
	await _wait(2)
	mirage = _add(_with_only("mirage", &"behind_you"), Vector3(0, 0.05, -8))
	await _until(func() -> bool: return mirage.state == Enemy.State.WARNING, 400)
	_expect(mirage.global_position.z < 1.0, "never inside or beyond a wall: %s" % mirage.global_position)
	wall.free()


func _test_hop_and_patch() -> void:
	await _reset()
	var wisp := _add(_with_only("wisp", &"petals"), Vector3(0, 0.05, -1.6))
	await _until(func() -> bool: return wisp.state == Enemy.State.RECOVERING, 400)
	var place := wisp.global_position
	await _wait(18)
	_expect(wisp.global_position.z < place.z - 1.0, "she springs back: %.1f m" % (place.z - wisp.global_position.z))
	await _reset()
	var cinder := _add(_with_only("cinder", &"charge"), Vector3(0, 0.05, -10))
	await _until(func() -> bool: return _director.patches() > 0, 400)
	_expect(_director.patches() == 1, "fire stays on the ground")
	cinder.damageable.take(_hit(SLASH, 1e5))
	await _wait(20)
	_player.global_position = _director._patches[0].global_position
	_player.velocity = Vector3.ZERO
	_combat.damageable.restore()
	await _wait(70)
	var lost := _combat.damageable.maximum_health - _combat.damageable.health
	var bite := EnemyScaling.damage(cinder.data, cinder.data.attacks[0].linger_damage, 1)
	_expect(is_equal_approx(lost, bite * 2.0) or is_equal_approx(lost, bite * 3.0), "and bites twice a second: %.1f" % lost)
	_player.global_position = Vector3(20, 0.05, 20)
	_combat.damageable.restore()
	await _wait(60)
	_expect(_combat.damageable.health == _combat.damageable.maximum_health, "but not beside it")
	await _until(func() -> bool: return _director.patches() == 0, 400)
	_expect(_director.patches() == 0, "it burns out")


## Parts of a weapon that a blow moves, and a clip that cuts twice.
func _test_weapon_parts() -> void:
	await _reset()
	var mirage := _add(_with_only("mirage", &"orbit"), Vector3(0, 0.05, -9)) as CharacterEnemy
	await _until(func() -> bool: return mirage.state == Enemy.State.WARNING, 400)
	_expect(mirage._hands[0].visible, "the ring is in her hand")
	await _until(func() -> bool: return mirage.state == Enemy.State.STRIKING, 400)
	await _wait(3)
	_expect(not mirage._hands[0].visible, "and leaves it when it flies")
	await _until(func() -> bool: return mirage.state != Enemy.State.STRIKING and mirage.state != Enemy.State.RECOVERING, 400)
	_expect(mirage._hands[0].visible, "and is there again after it")
	await _reset()
	var thorn := _add(_with_only("thorn", &"quill"), Vector3(0, 0.05, -14)) as CharacterEnemy
	await _until(func() -> bool: return thorn.state == Enemy.State.WARNING, 400)
	_expect(thorn._bolt != null and thorn._bolt.visible, "the bolt lies on the bow")
	await _until(func() -> bool: return thorn.state == Enemy.State.RECOVERING, 400)
	_expect(not thorn._bolt.visible, "and is gone after the shot")
	await _reset()
	var cinder := _add(_with_only("cinder", &"charge"), Vector3(0, 0.05, -10)) as CharacterEnemy
	var before := cinder._drum_turn
	await _until(func() -> bool: return cinder.state == Enemy.State.RECOVERING, 400)
	_expect(cinder._drum != null and is_equal_approx(cinder._drum_turn - before, CharacterEnemy.DRUM_STEP), "the drum turns by one chamber")
	await _reset()
	var cuts: Array[int] = []
	var noct := _add(_with_only("noct", &"flurry"), Vector3(0, 0.05, -1.2))
	noct.cut_began.connect(func(_blow: EnemyAttack, count: int) -> void: cuts.append(count))
	await _until(func() -> bool: return noct.state == Enemy.State.RECOVERING, 400)
	_expect(cuts.size() == 2, "two blades cut twice: %d" % cuts.size())
	var long := _with_only("noct", &"turn")
	_expect(long.problems().is_empty(), "a blow as long as its blade is sound")
	long.attacks[0].reach += 1.0
	_expect(not long.problems().is_empty(), "a blow longer than its blade is refused")


func _test_masked_reuse() -> void:
	await _reset()
	var data := _masked("vesk", {&"notice_time": 0.0})
	var enemy := _director.fetch(data, 1, Vector3(0, 0.05, -3), Vector3.BACK, root) as CharacterEnemy
	await _until(func() -> bool: return enemy.state == Enemy.State.STRIKING, 400)
	enemy.damageable.take(_hit(SLASH, 1e5))
	await _wait(30)
	_director.give_back(enemy)
	var again := _director.fetch(data, 1, Vector3(0, 0.05, -30), Vector3.BACK, root) as CharacterEnemy
	_expect(again == enemy, "the pool gives the same body")
	_expect(again._clips.current_animation == "Idle" and again.state == Enemy.State.RESTING, "which stands again")
	_expect(again._trails.is_empty() and again.damageable.health == again.damageable.maximum_health, "whole, and without the light of its last cut")
	_director.give_back(again)

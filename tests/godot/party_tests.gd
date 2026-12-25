extends SceneTree
## The heroine and Maren as they are in the game: looks, weapons, coats, and the scope.
##   godot --headless --fixed-fps 60 --path . --script res://tests/godot/party_tests.gd

const PLAYER_SCENE := "res://scenes/player/player.tscn"
const REST := 50
const PARTS: Array[NodePath] = [^"Body", ^"Face", ^"Hair"]

var _assertion_count: int = 0
var _failure_count: int = 0
var _player: PlayerController
var _combat: PlayerCombat
var _party: Party
var _skeleton: Skeleton3D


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
	_expect(_party.members.size() == 2 and not false in _party._is_ready, "both characters are there")
	await _test_looks_and_weapons()
	await _test_coats_hang()
	await _test_switch_from_the_scope()
	print("Party tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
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


func _tap(action: String) -> void:
	_press(action, true)
	await _wait(2)
	_press(action, false)


func _worn() -> Array[Mesh]:
	var found: Array[Mesh] = []
	for path in PARTS:
		found.append((_skeleton.get_node(path) as MeshInstance3D).mesh)
	return found


func _ids() -> Array:
	return _combat.weapons.map(func(weapon: WeaponData) -> StringName: return weapon.id)


func _test_looks_and_weapons() -> void:
	var first := _worn()
	_expect(_ids() == [&"sword", &"greatsword", &"spear"], "the heroine has the blades")
	await _tap("weapon_1")
	await _wait(REST)
	await _tap("next_character")
	await _wait(REST)
	_expect(_party.members[_party.active].id == &"maren", "the button brings Maren")
	_expect(_ids() == [&"pistol", &"rifle", &"sniper"], "Maren has the guns")
	_expect(_combat.weapon != null and _combat.weapon.id == &"pistol", "she comes in armed")
	var second := _worn()
	for index in range(PARTS.size()):
		_expect(first[index] != second[index], "%s changes" % PARTS[index])
	await _tap("weapon_3")
	await _wait(REST)
	_expect(_combat.weapon.id == &"sniper", "her third key is the sniper")
	await _tap("next_character")
	await _wait(REST)
	_expect(_worn() == first, "the heroine comes back whole")
	_expect(_combat.weapon.id == &"sword", "with the sword that she held")
	await _tap("next_character")
	await _wait(REST)
	_expect(_combat.weapon.id == &"sniper", "and Maren with the sniper")


func _test_coats_hang() -> void:
	for _turn in range(4):
		await _tap("next_character")
		var farthest := 0.0
		for _frame in range(REST):
			await _wait(1)
			var cloth := _skeleton.get_node(^"CoatCloth") as CoatCloth
			for point in cloth._points:
				farthest = maxf(farthest, point.distance_to(_skeleton.get_bone_global_pose(cloth._hips).origin))
		_expect(farthest > 0.2 and farthest < 1.0, "the coat stays at the body: %.2f m" % farthest)
		_expect(_skeleton.find_children("*", "CoatCloth", false, false).size() == 1, "only one coat is worn")


## Whoever comes in must be seen, and nobody may stay hidden from the scope that closed.
func _test_switch_from_the_scope() -> void:
	_expect(_party.members[_party.active].id == &"maren", "Maren is in play")
	_press("secondary_action", true)
	await _wait(REST)
	_expect(_combat.gunplay.is_scoped(), "the scope is open")
	await _tap("next_character")
	_press("secondary_action", false)
	await _wait(REST)
	_expect(_party.members[_party.active].id == &"heroine", "she can leave from the scope")
	_expect(not _combat.camera_rig.is_in_scope(), "which closes it")
	_expect_seen()
	await _tap("next_character")
	await _wait(REST)
	_expect_seen()


func _expect_seen() -> void:
	for path in PARTS:
		var part := _skeleton.get_node(path) as MeshInstance3D
		_expect(part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "%s is seen" % path)

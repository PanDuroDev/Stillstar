extends SceneTree
## Plays the real player with real keys and measures the body that is drawn: after blends, arms laid
## over other clips, the turned head, and the weapon in the hand. A clip that is right by itself can
## still break in any of these, and this says where in seconds.
##
##   godot --headless --fixed-fps 60 --path . --script res://tests/godot/motion_tests.gd [-- part ...] [-- report]
##
## Parts: walking, jumping, blows, strong, hits, states, enemies. "report" also prints the worst of every scene.

const PLAYER_SCENE := "res://scenes/player/player.tscn"
const SENTINEL_SCENE := "res://scenes/combat/training_sentinel.tscn"
const BONES: Array[StringName] = [
	&"Hips", &"Spine", &"UpperChest", &"Head", &"L_UpperArm", &"R_UpperArm", &"L_LowerArm", &"R_LowerArm", &"L_Hand", &"R_Hand",
	&"L_UpperLeg", &"R_UpperLeg", &"L_LowerLeg", &"R_LowerLeg", &"L_Foot", &"R_Foot",
]
const CENTRE: Array[StringName] = [&"Hips", &"Spine", &"UpperChest", &"Head"]
## A limb that turns this much further in one frame than in the frames around it has jumped. The
## quickest kick that an animator made for these clips turns the knee by 48.
const JUMP_DEGREES := 50.0
const JUMP_TIMES := 3.0
## Toes may sink this deep into the ground.
const SINK := 0.035
## A foot that carries the body may slip this fast, in metres per second, for half of the time.
const SLIP := 0.35

var _assertion_count := 0
var _failure_count := 0
var _is_reporting := false
var _player: PlayerController
var _combat: PlayerCombat
var _sentinel: TrainingSentinel
var _skeleton: Skeleton3D
var _clips: AnimationPlayer
var _bones: Array[int] = []
var _toes: Array[int] = []
var _toe_rest := 0.0
var _poses: Array[Array] = []
var _spots: Array[PackedVector3Array] = []
var _shown: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var wanted := OS.get_cmdline_user_args()
	_is_reporting = "report" in wanted
	if "frames" in wanted:
		wanted.remove_at(wanted.find("frames"))
	wanted = wanted.duplicate()
	if _is_reporting:
		wanted.remove_at(wanted.find("report"))
	await _build_arena()
	if wanted.is_empty() or "walking" in wanted:
		await _test_walking()
	if wanted.is_empty() or "jumping" in wanted:
		await _test_jumping()
	if wanted.is_empty() or "passages" in wanted:
		await _test_passages()
	if wanted.is_empty() or "blows" in wanted:
		await _test_blows()
	if wanted.is_empty() or "strong" in wanted:
		await _test_strong_blows()
	if wanted.is_empty() or "hits" in wanted:
		await _test_hits()
	if wanted.is_empty() or "states" in wanted:
		await _test_states()
	if wanted.is_empty() or "enemies" in wanted:
		await _test_enemies()
	_expect(_assertion_count > 0, "a known part was asked for")
	print("Motion tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame


func _build_arena() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(400, 1, 400)
	floor_body.add_child(shape)
	root.add_child(floor_body)
	floor_body.global_position = Vector3(0, -0.5, 0)
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawnPoint"
	root.add_child(spawn)
	_player = (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	root.add_child(_player)
	_combat = _player.get_node(^"Combat") as PlayerCombat
	_combat.weapons = (_player.get_node(^"Party") as Party).arsenal
	_skeleton = _player.get_node(^"VisualRoot/Character/Skeleton3D") as Skeleton3D
	_clips = _player.get_node(^"VisualRoot/Character/AnimationPlayer") as AnimationPlayer
	for bone in BONES:
		_bones.append(_skeleton.find_bone("J_Bip_" + ("C_" + bone if bone in CENTRE else String(bone))))
	for side: String in ["L", "R"]:
		_toes.append(_skeleton.find_bone("J_Bip_%s_ToeBase" % side))
	_toe_rest = _skeleton.get_bone_global_rest(_toes[0]).origin.y
	_sentinel = (load(SENTINEL_SCENE) as PackedScene).instantiate() as TrainingSentinel
	_sentinel.is_passive = true
	root.add_child(_sentinel)
	_skeleton.skeleton_updated.connect(_record)
	await _wait(5)


func _reset(distance: float, weapon: int) -> void:
	for action: String in ["primary_action", "secondary_action", "move_forward", "sprint", "jump", "crouch", "move_left", "move_right", "move_backward"]:
		_press(action, false)
	CombatClock.reset()
	_combat._stop_action()
	_combat.damageable.restore()
	_combat.equip(weapon)
	_combat.energy = 0.0
	_combat._command = &""
	_combat._combo_left = 0.0
	_player.velocity = Vector3.ZERO
	_player.global_position = Vector3(0, 0.02, 0)
	_player.get_node(^"VisualRoot").rotation.y = 0.0
	_sentinel._home = Vector3(0, 0.05, -distance)
	_sentinel.damageable.restore()
	_sentinel._enter(TrainingSentinel.State.RESTING)
	_sentinel.global_position = _sentinel._home
	await _wait(40)
	_poses.clear()
	_spots.clear()
	_shown.clear()


func _press(action: String, is_down: bool, strength := 1.0) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = is_down
	event.strength = strength if is_down else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(action: String) -> void:
	_press(action, true)
	await _wait(2)
	_press(action, false)


func _until_free(limit: int = 500) -> void:
	for _frame in range(limit):
		if _combat.action == PlayerCombat.Action.FREE:
			return
		await physics_frame


## The skeleton as it is drawn.
func _record() -> void:
	var turns: Array[Quaternion] = []
	for bone in _bones:
		var above := _skeleton.get_bone_parent(bone)
		var pose := _skeleton.get_bone_global_pose(bone)
		turns.append((_skeleton.get_bone_global_pose(above).affine_inverse() * pose).basis.get_rotation_quaternion() if above >= 0 else pose.basis.get_rotation_quaternion())
	_poses.append(turns)
	var spots := PackedVector3Array()
	for toe in _toes:
		spots.append(_skeleton.global_transform * _skeleton.get_bone_global_pose(toe).origin)
	_spots.append(spots)
	_shown.append("%s@%d" % [_clips.current_animation, roundi(_clips.current_animation_position * 60.0) if _clips.is_playing() else 0])


## slip_from, slip_to: the frames in which the feet carry a steady gait.
func _judge(scene: String, is_on_ground: bool, slip_from: int = -1, slip_to: int = -1) -> void:
	_expect(_poses.size() > 20, "%s was drawn" % scene)
	var worst := 0.0
	var worst_at := ""
	for bone in range(_bones.size()):
		var steps := PackedFloat32Array()
		for frame in range(1, _poses.size()):
			steps.append(rad_to_deg((_poses[frame - 1][bone] as Quaternion).angle_to(_poses[frame][bone])))
		for frame in range(3, steps.size() - 3):
			var around := maxf(maxf(steps[frame - 1], steps[frame + 1]), maxf(steps[frame - 2], steps[frame + 2]))
			if steps[frame] > JUMP_DEGREES and steps[frame] > around * JUMP_TIMES or steps[frame] > 100.0:
				_expect(false, "%s: %s jumps %.0f degrees in %s, from %s" % [scene, BONES[bone], steps[frame], _shown[frame + 1], _shown[frame]])
			var share := steps[frame] - around
			if share > worst:
				worst = share
				worst_at = "%s %.0f deg over its neighbours in %s" % [BONES[bone], share, _shown[frame + 1]]
	var lowest := 0.0
	var lowest_at := ""
	for frame in range(_spots.size()):
		for spot in _spots[frame]:
			var height := spot.y - _toe_rest
			if height < lowest:
				lowest = height
				lowest_at = _shown[frame]
	if is_on_ground:
		_expect(lowest > -SINK, "%s: toes sink %.1f cm in %s" % [scene, -lowest * 100.0, lowest_at])
	var slip := -1.0
	if slip_from >= 0:
		var slips := PackedFloat32Array()
		for frame in range(maxi(slip_from, 1), mini(slip_to, _spots.size())):
			for foot in range(2):
				var now := _spots[frame][foot]
				var before := _spots[frame - 1][foot]
				if maxf(now.y, before.y) < _toe_rest + 0.03:
					slips.append(Vector2(now.x - before.x, now.z - before.z).length() * 60.0)
		slips.sort()
		slip = slips[slips.size() / 2] if not slips.is_empty() else 0.0
		_expect(not slips.is_empty() and slip < SLIP, "%s: a planted foot slips %.2f m/s" % [scene, slip])
	if "frames" in OS.get_cmdline_user_args():
		var line := ""
		for frame in range(_shown.size()):
			line += " %s:%.0f" % [_shown[frame], (minf(_spots[frame][0].y, _spots[frame][1].y) - _toe_rest) * 100.0]
		print("FRAMES ", scene, line)
	if _is_reporting:
		print("%-28s %s | toes %.1f cm %s | slip %.2f m/s" % [scene, worst_at, lowest * 100.0, lowest_at, slip])


func _test_walking() -> void:
	for weapon: int in [-1, 0, 1, 2]:
		var who: String = "empty hands" if weapon < 0 else String(_combat.weapons[weapon].id)
		await _reset(30.0, weapon)
		_press("move_forward", true)
		await _wait(90)
		_judge("run with " + who, true, 40, 90)
		await _reset(30.0, weapon)
		_press("move_forward", true)
		await _wait(40)
		_press("sprint", true)
		await _wait(80)
		_press("sprint", false)
		await _wait(40)
		_press("move_forward", false)
		await _wait(40)
		_judge("run, sprint, run, stand with " + who, true)
	await _reset(30.0, -1)
	_press("crouch", true)
	await _wait(20)
	_press("move_forward", true)
	await _wait(90)
	_judge("crouched walk", true, 60, 110)


func _test_jumping() -> void:
	for weapon: int in [-1, 0]:
		await _reset(30.0, weapon)
		await _tap("jump")
		await _wait(100)
		_judge("jump on the spot %d" % weapon, true)
		_expect(_shown.any(func(clip: String) -> bool: return clip.begins_with("Jump_Land_Soft")), "a small jump lands softly")
		await _reset(30.0, weapon)
		_press("move_forward", true)
		await _wait(40)
		await _tap("jump")
		await _wait(100)
		_judge("jump in a run %d" % weapon, true)
	await _reset(30.0, -1)
	_player.global_position.y = 3.0
	await _wait(120)
	_judge("a fall", true)
	_expect(_has_shown("Jump_Land@"), "a fall bends the knees")
	await _reset(30.0, -1)
	_player.global_position.y = 9.0
	await _wait(200)
	_judge("a long fall", true)
	_expect(_has_shown("Land_Hard"), "a long fall brings her down")
	await _reset(30.0, -1)
	_player.global_position.y = 9.0
	_press("move_forward", true)
	await _wait(170)
	_judge("a long fall on the run", true)
	_expect(_has_shown("Land_Roll"), "on the run she rolls")


## Starts, stops, and turns on either foot.
func _test_passages() -> void:
	for weapon: int in [-1, 0]:
		for extra: int in [0, 9, 18]:
			await _reset(30.0, weapon)
			_press("move_forward", true)
			await _wait(50 + extra)
			_press("move_forward", false)
			await _wait(60)
			_judge("start and stop %d after %d" % [weapon, extra], true, 2, 60 + extra)
			_expect(_has_shown("Jog_Start") and _has_shown("Jog_Stop"), "a start and a stop are shown")
			await _reset(30.0, weapon)
			_press("move_forward", true)
			await _wait(50 + extra)
			_press("move_forward", false)
			_press("move_backward", true)
			await _wait(60)
			_press("move_backward", false)
			await _wait(50)
			_judge("turn on the run %d after %d" % [weapon, extra], true, 50 + extra, 78 + extra)
			_expect(_has_shown("Jog_Turn"), "a turn is shown")
	await _reset(30.0, 2)
	for way: String in ["move_left", "move_backward", "move_right", "move_forward"]:
		_press("secondary_action", true)
		_press(way, true)
		await _wait(60)
		_press(way, false)
	_press("secondary_action", false)
	await _wait(30)
	_judge("walks around a raised gun", true)


func _has_shown(clip_name: String) -> bool:
	return _shown.any(func(clip: String) -> bool: return clip.begins_with(clip_name))


func _test_blows() -> void:
	for weapon in range(2):
		var who := String(_combat.weapons[weapon].id)
		for count in range(1, 4):
			await _reset(2.2, weapon)
			for _blow in range(count):
				await _tap("primary_action")
				await _wait(26)
			await _until_free()
			await _wait(60)
			_judge("%s, %d in a row" % [who, count], true)
			if count < 3:
				var rest: Array = _shown.filter(func(clip: String) -> bool: return "_Rest" in clip)
				_expect(rest.size() > 25, "%s, %d in a row: goes back to the guard for %d frames" % [who, count, rest.size()])
		await _reset(6.0, weapon)
		_press("move_forward", true)
		await _wait(30)
		await _tap("primary_action")
		_press("move_forward", false)
		await _until_free()
		await _wait(60)
		_judge(who + " out of a run", true)


func _test_strong_blows() -> void:
	for weapon in range(2):
		var data := _combat.weapons[weapon]
		for distance: float in [1.3, 3.5]:
			await _reset(distance, weapon)
			await _tap("secondary_action")
			await _until_free()
			_expect(_sentinel.damageable.health < _sentinel.damageable.maximum_health, "%s heavy lands from %.1f m" % [data.id, distance])
			await _wait(40)
			_judge("%s heavy from %.1f m" % [data.id, distance], true)
		await _reset(3.0, weapon)
		_combat.energy = 100.0
		await _tap("ultimate")
		await _until_free()
		await _wait(40)
		_judge("%s ultimate" % data.id, true)
		var gap := _player.global_position - _sentinel.global_position
		_expect(gap.z > 0.3, "%s ultimate stays in front of its target: %.2f m" % [data.id, gap.z])


func _test_hits() -> void:
	var push := {"": Vector3.BACK, "_Back": Vector3.FORWARD, "_Left": Vector3.RIGHT, "_Right": Vector3.LEFT}
	for impact: int in [1, 2]:
		for side: String in push:
			await _reset(30.0, 0)
			var hit := CombatHit.new()
			hit.damage = 1.0
			hit.impact = impact
			hit.knockback = push[side] * 1.5
			hit.sweep = push[side]
			_combat.damageable.take(hit)
			await _wait(80)
			var clip := ("Hit_Heavy" if impact > 1 else "Hit") + side
			_expect(_shown.any(func(shown: String) -> bool: return shown.begins_with(clip + "@")), "a push to %s plays %s" % [push[side], clip])
			_judge("struck " + clip, true)


func _blow_from(way: Vector3, impact: int) -> CombatHit:
	var hit := CombatHit.new()
	hit.damage = 1.0
	hit.impact = impact
	hit.knockback = way * 1.5
	hit.sweep = way
	hit.source = _sentinel
	return hit


## A parry, a broken guard, a blow in the air, an armed walk, little life left, and a door.
func _test_states() -> void:
	for weapon in range(_combat.weapons.size()):
		var data := _combat.weapons[weapon]
		if data.guard_clip.is_empty():
			continue
		for is_parry: bool in [true, false]:
			await _reset(2.2, weapon)
			_press("guard", true)
			await _wait(2 if is_parry else 40)
			_combat.damageable.take(_blow_from(Vector3.BACK, 2))
			await _wait(70)
			_press("guard", false)
			await _wait(30)
			var wanted := data.parry_clip if is_parry else data.guard_break_clip
			_expect(_has_shown(String(wanted) + "@"), "%s shows %s" % [data.id, wanted])
			_judge("%s %s" % [data.id, wanted], true)
	for weapon: int in [-1, 0]:
		await _reset(30.0, weapon)
		await _tap("jump")
		await _wait(10)
		_combat.damageable.take(_blow_from(Vector3.BACK, 1))
		await _wait(90)
		_expect(_has_shown("Hit_Air@") and _has_shown("Jump_Land"), "a blow in the air has a clip of its own, and she lands")
		_judge("struck in the air %d" % weapon, true)
	for weapon in range(_combat.weapons.size()):
		var data := _combat.weapons[weapon]
		if data.walk_clip.is_empty():
			continue
		await _reset(30.0, weapon)
		_press("move_forward", true, 0.35)
		await _wait(100)
		_press("move_forward", false)
		_expect(_has_shown(String(data.walk_clip) + "@"), "%s walks with its own clip" % data.id)
		_judge("walk with %s" % data.id, true, 50, 95)
	await _reset(30.0, -1)
	_combat.damageable.health = _combat.damageable.maximum_health * 0.2
	_combat._since_hurt = -1000.0
	await _wait(60)
	_expect(_clips.current_animation == "Idle_Hurt", "with little life left she stands bent")
	_combat.damageable.restore()
	await _wait(40)
	_expect(_clips.current_animation == "Idle", "and upright again once she is well")
	_judge("little life left", true)
	await _test_door()


func _test_door() -> void:
	for weapon: int in [-1, 0]:
		await _reset(30.0, weapon)
		var door := Node3D.new()
		door.add_user_signal("used")
		door.add_to_group(PlayerAnimator.DOORS)
		root.add_child(door)
		await _wait(70)
		var ahead := _player.facing_direction()
		var handle := _player.global_position + ahead * 0.5 + Vector3.UP * 1.0
		# The fingers are 8 cm long, and this measures to the knuckle. Only while it is drawn does the skeleton hold what the modifiers did.
		var gaps := PackedFloat32Array()
		var measure := func() -> void:
			for side: String in ["L"] if weapon >= 0 else ["L", "R"]:
				gaps.append((_skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone("J_Bip_%s_Middle1" % side)).origin).distance_to(handle))
		_skeleton.skeleton_updated.connect(measure)
		door.emit_signal("used", _player, true, handle)
		await _wait(26)
		_skeleton.skeleton_updated.disconnect(measure)
		gaps.sort()
		var nearest := gaps[0]
		_expect(nearest < 0.09, "a hand goes round the handle with weapon %d: %.2f m" % [weapon, nearest])
		door.emit_signal("used", null, true, handle)
		await _wait(60)
		_expect(not _combat.animator.body_motion.is_reaching(), "somebody else's door leaves her alone")
		_judge("a door with weapon %d" % weapon, true)
		door.free()


## What the Masked show for a mind's gestures and states, and how they fall.
func _test_enemies() -> void:
	await _reset(60.0, -1)
	var director := EnemyDirector.of(_player)
	for name: String in ["trooper_blade", "trooper_rifle", "trooper_glaive", "sovra", "noct", "rook"]:
		var data := (load("res://resources/enemies/masked/%s.tres" % name) as EnemyData).duplicate() as EnemyData
		data.remains_time = 60.0
		var enemy := director.fetch(data, 1, Vector3(0, 0.05, -5), Vector3.BACK, root) as CharacterEnemy
		enemy.is_passive = true
		await _wait(20)
		for gesture: StringName in CharacterEnemy.GESTURES:
			enemy._on_gestured(gesture, 0.0)
			_expect(enemy._clips.has_animation(enemy._gesture_clip) and enemy._clips.current_animation == enemy._gesture_clip, "%s shows %s" % [name, gesture])
			enemy._on_gestured(&"", 0.0)
			_expect(enemy._gesture_clip.is_empty(), "%s stops %s" % [name, gesture])
		enemy._on_gestured(&"guard", 1.0)
		_expect(enemy._gesture_clip.is_empty(), "%s keeps its stance on guard" % name)
		enemy._on_gestured(&"call", 0.8)
		enemy.velocity = Vector3.RIGHT * 4.0
		_expect(not enemy._is_gesturing() and (enemy._arms._animation == enemy._clips.get_animation(&"arms/Call")) != enemy._has_full_hands(), "%s calls on while it runs, with a free hand" % name)
		enemy._on_gestured(&"duck", 5.0)
		_expect(not enemy._is_gesturing(), "%s does not duck in a run" % name)
		enemy.velocity = Vector3.ZERO
		_expect(enemy._is_gesturing() and enemy._clips.current_animation == &"Crouch_Idle", "%s ducks as soon as it stands" % name)
		enemy.velocity = Vector3.RIGHT * 4.0
		_expect(not enemy._is_gesturing() and enemy._gesture_clip.is_empty(), "%s gets up to run on" % name)
		enemy.velocity = Vector3.ZERO
		enemy._on_gestured(&"", 0.0)
		if not data.weapon.reload_clip.is_empty():
			enemy.gesticulate(&"reload", 1.4)
			_expect(enemy._is_gesturing() and enemy._clips.current_animation == data.weapon.reload_clip, "%s reloads" % name)
			enemy.gesticulate(&"", 0.0)
		enemy._on_gestured(&"no such gesture", 1.0)
		_expect(enemy._gesture_clip.is_empty(), "an unknown gesture is not shown")
		var side := Vector3(enemy._aim.z, 0.0, -enemy._aim.x)
		_expect(enemy._hop_clip(-enemy._aim) == &"Dodge_Back" and enemy._hop_clip(side) == &"Dodge_Left" and enemy._hop_clip(-side) == &"Dodge_Right", "%s hops the way it goes" % name)
		director.give_back(enemy)
		for case: Array in [[Vector3.BACK, 1, &"Death_Front"], [Vector3.FORWARD, 1, &"Death"], [Vector3.RIGHT, 1, &"Death"], [Vector3.FORWARD, 2, &"Knockdown"]]:
			var falling := director.fetch(data, 1, Vector3(0, 0.05, -5), Vector3.BACK, root) as CharacterEnemy
			falling.is_passive = true
			await _wait(5)
			var hit := _blow_from(case[0], case[1])
			hit.damage = 100000.0
			hit.source = _player
			falling.damageable.take(hit)
			await _wait(5)
			# Nobody looks here, so the clip waits.
			falling._clips.advance(3.0)
			falling._look.rotation.y = falling._heading()
			(falling._model.get_node(^"Skeleton3D") as Skeleton3D).force_update_all_bone_transforms()
			_expect(falling._clips.assigned_animation == case[2], "%s, pushed to %s by %d, falls with %s and not %s" % [name, case[0], case[1], case[2], falling._clips.assigned_animation])
			var body := falling._model.get_node(^"Skeleton3D") as Skeleton3D
			var from_hips := body.get_bone_global_pose(body.find_bone(&"J_Bip_C_Head")).origin - body.get_bone_global_pose(body.find_bone(&"J_Bip_C_Hips")).origin
			var lies := body.global_basis * from_hips
			_expect(absf(lies.y) < 0.35 and lies.dot(case[0]) > 0.0, "%s lies the way it was pushed: %s" % [name, lies.snapped(Vector3.ONE * 0.01)])
			director.give_back(falling)

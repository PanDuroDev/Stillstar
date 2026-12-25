extends SceneTree
## Headless checks of the enemies' weapons: the files agree with the models, the clips exist, the
## hands close on real handles, and a blow reaches as far as its file says.

const FOLDER := "res://resources/enemies/weapons/"
const CHARACTER := "res://assets/characters/anime_girl/anime_girl.scn"
const EXPECTED := 11
const TROOPER := &"trooper"
const MOST_TRIANGLES := 6000
## Twenty troopers may be on screen at once.
const MOST_TROOPER_TRIANGLES := 1500
const MATERIALS: Array[String] = ["Design_matte", "Design_metal", "Design_glow"]
## Half the thickness of the handle that each hold closes on, and the part of it in the hand.
const HANDLES := {
	&"Great_Idle": [0.0152, Vector2(-0.2, 0.04)], &"Sword_Idle": [0.0142, Vector2(-0.045, 0.03)],
	&"arms/Twin_Idle": [0.0142, Vector2(-0.045, 0.03)], &"arms/Shield_Idle": [0.0142, Vector2(-0.045, 0.03)],
	&"arms/Pole_Idle": [0.0135, Vector2(-0.1, 0.45)],
}
const RIFLE_GRIP := Vector2(0.054, 0.03)
const MOVING := {
	&"thorn_crossbow": ["magazine", "bolt"], &"cinder_launcher": ["magazine", "drum"], &"trooper_rifle": ["magazine"],
}

var _assertion_count := 0
var _failure_count := 0
var _skeleton: Skeleton3D
var _player: AnimationPlayer


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var character := (load(CHARACTER) as PackedScene).instantiate() as Node3D
	root.add_child(character)
	_skeleton = character.get_node("Skeleton3D") as Skeleton3D
	_player = character.get_node("AnimationPlayer") as AnimationPlayer
	EnemyWeapon.teach(_player)
	EnemyWeapon.teach(_player)
	var weapons: Array[EnemyWeapon] = []
	for file in ResourceLoader.list_directory(FOLDER):
		if file.ends_with(".tres"):
			weapons.append(load(FOLDER + file) as EnemyWeapon)
			_expect(weapons[-1] != null and String(weapons[-1].id) == file.get_basename(), "%s is a weapon with the id of its file" % file)
	_expect(weapons.size() == EXPECTED, "there are %d weapons" % EXPECTED)
	var owners: Array[StringName] = []
	for weapon in weapons:
		_expect(weapon.problems().is_empty(), "%s is sound: %s" % [weapon.id, ", ".join(weapon.problems())])
		_expect(weapon.owner == TROOPER or not owners.has(weapon.owner), "%s has an owner of its own" % weapon.id)
		owners.append(weapon.owner)
		_test_model(weapon, weapon.model)
		if weapon.left_model != null:
			_test_model(weapon, weapon.left_model)
		_test_measures(weapon)
		_test_clips(weapon)
		_test_sounds(weapon)
		await _test_blows(weapon)
	_test_problems_are_found()
	await _test_waiting_blade()
	await _test_hold(weapons)
	print("Enemy weapon tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _parts(made: Node3D) -> Array[Node]:
	var parts := made.find_children("*", "MeshInstance3D", true, false)
	if made is MeshInstance3D:
		parts.append(made)
	return parts


## The corners of every triangle of every part, from the grip.
func _points(scene: PackedScene) -> PackedVector3Array:
	var made := scene.instantiate() as Node3D
	var found := PackedVector3Array()
	for part: MeshInstance3D in _parts(made):
		var place := Transform3D.IDENTITY
		var at: Node = part
		while at is Node3D:
			place = (at as Node3D).transform * place
			at = at.get_parent()
		for point in part.mesh.get_faces():
			found.append(place * point)
	made.free()
	return found


func _test_model(weapon: EnemyWeapon, scene: PackedScene) -> void:
	var made := scene.instantiate() as Node3D
	var triangles := 0
	var names: Array[String] = []
	for part: MeshInstance3D in _parts(made):
		names.append(String(part.name))
		triangles += part.mesh.get_faces().size() / 3
		for surface in range(part.mesh.get_surface_count()):
			_expect(part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_COLOR] != null, "%s has colors on its corners" % weapon.id)
			var material := part.mesh.surface_get_material(surface)
			_expect(material != null and material.resource_name in MATERIALS, "%s uses the three design materials" % weapon.id)
	made.free()
	var most := MOST_TROOPER_TRIANGLES if weapon.owner == TROOPER else MOST_TRIANGLES
	_expect(triangles > 500 and triangles <= most, "%s has %d triangles, at most %d" % [scene.resource_path, triangles, most])
	for prefix: String in MOVING.get(weapon.id, []):
		_expect(names.any(func(part: String) -> bool: return part.begins_with(prefix)), "%s has a part named %s" % [weapon.id, prefix])


func _nearest(points: PackedVector3Array, place: Vector3) -> float:
	var best := INF
	for point in points:
		best = minf(best, point.distance_to(place))
	return best


func _test_measures(weapon: EnemyWeapon) -> void:
	var points := _points(weapon.model)
	var farthest := 0.0
	for point in points:
		farthest = maxf(farthest, point.length())
	_expect(absf(farthest - weapon.reach) < 0.03, "%s reaches %.2f m and its model %.2f m" % [weapon.id, weapon.reach, farthest])
	if weapon.is_gun():
		_expect(_nearest(points, weapon.muzzle) < 0.06, "%s fires from its muzzle, %.3f m off" % [weapon.id, _nearest(points, weapon.muzzle)])
		var depth := _slice(points, -0.04)
		_expect(absf(depth.x - RIFLE_GRIP.x) < 0.008 and absf(depth.y - RIFLE_GRIP.y) < 0.004, "%s has the rifle's grip, %.3f by %.3f m" % [weapon.id, depth.x, depth.y])
		return
	for place: Vector3 in [weapon.edge_from, weapon.edge_to]:
		_expect(_nearest(points, place) < 0.06, "%s cuts where its blade is, %.3f m off" % [weapon.id, _nearest(points, place)])
	for scene: PackedScene in [weapon.model, weapon.left_model]:
		if scene != null:
			_test_handle(weapon, _points(scene))


## Where the triangles cross a height below the barrel: how deep and how wide the grip is.
func _slice(points: PackedVector3Array, height: float) -> Vector2:
	var low := Vector2(INF, INF)
	var high := -low
	for first in range(0, points.size(), 3):
		for side in range(3):
			var a := points[first + side]
			var b := points[first + (side + 1) % 3]
			if (a.z > height) == (b.z > height):
				continue
			var cut := a.lerp(b, (height - a.z) / (b.z - a.z))
			# The magazine is in front of the hand and the stock behind it.
			if cut.y > -0.09 and cut.y < 0.045:
				low = low.min(Vector2(cut.y, cut.x))
				high = high.max(Vector2(cut.y, cut.x))
	return high - low


## Cuts across the handle: its triangles must come as far out as the fingers expect.
func _test_handle(weapon: EnemyWeapon, points: PackedVector3Array) -> void:
	var radius: float = HANDLES[weapon.idle_clip][0]
	var held: Vector2 = HANDLES[weapon.idle_clip][1]
	for step in range(5):
		var height := lerpf(held.x, held.y, step / 4.0) + 0.0007
		var thick := 0.0
		for first in range(0, points.size(), 3):
			for side in range(3):
				var a := points[first + side]
				var b := points[first + (side + 1) % 3]
				if (a.y > height) != (b.y > height):
					var cut := a.lerp(b, (height - a.y) / (b.y - a.y))
					var far := Vector2(cut.x, cut.z).length()
					# A shield's plate and a ring's far side cross this height too.
					if far < 0.04:
						thick = maxf(thick, far)
		_expect(absf(thick - radius) < 0.0015, "%s is %.4f m thick in the hand at %.3f, not %.4f" % [weapon.id, thick, height, radius])


func _test_clips(weapon: EnemyWeapon) -> void:
	for clip in [weapon.idle_clip, weapon.run_clip, weapon.walk_clip]:
		_expect(_player.has_animation(clip) and _player.get_animation(clip).loop_mode == Animation.LOOP_LINEAR, "%s has the loop %s" % [weapon.id, clip])
	_expect(not weapon.is_gun() or _player.has_animation(weapon.reload_clip), "%s can reload" % weapon.id)
	for attack in weapon.attacks:
		_expect(_player.has_animation(attack.clip), "%s has the clip %s" % [weapon.id, attack.clip])
		var last := _player.get_animation(attack.clip).length * EnemyWeaponAttack.FRAME_RATE
		_expect(attack.end_frame <= last + 0.5, "%s ends inside %s, %.0f frames long" % [attack.id, attack.clip, last])
		_expect(is_equal_approx(attack.frame_at(0.0), attack.start_frame), "%s begins at its start" % attack.id)
		_expect(is_equal_approx(attack.frame_at(attack.warning), attack.cuts[0].x), "%s cuts when the warning ends" % attack.id)
		_expect(is_equal_approx(attack.frame_at(60.0), attack.end_frame), "%s stops at its end" % attack.id)
		var is_forwards := true
		for step in range(200):
			is_forwards = is_forwards and attack.frame_at((step + 1) * 0.02) >= attack.frame_at(step * 0.02)
		_expect(is_forwards, "%s never runs backwards" % attack.id)


func _test_sounds(weapon: EnemyWeapon) -> void:
	var names: Array[StringName] = [weapon.ready_sound, weapon.swing_sound]
	for attack in weapon.attacks:
		names.append_array([attack.strike_sound, attack.blast_sound])
	for sound in names:
		_expect(sound.is_empty() or ResourceLoader.exists(SoundBank.FOLDER % [sound, 1]), "%s has the sound %s" % [weapon.id, sound])


## Plays each blow and measures how far from the hips the weapon really comes.
func _test_blows(weapon: EnemyWeapon) -> void:
	var points := _points(weapon.model)
	var left := _points(weapon.left_model) if weapon.left_model != null else points
	var hips := _skeleton.find_bone("J_Bip_C_Hips")
	for attack in weapon.attacks:
		var clip := _player.get_animation(attack.clip)
		var carried := 0.0
		if clip.has_meta("travel"):
			var path: PackedVector2Array = clip.get_meta("travel")
			carried = path[mini(int(attack.cuts[-1].y), path.size() - 1)].distance_to(path[int(attack.start_frame)])
		_expect(absf(carried - attack.travel) < 0.2, "%s of %s travels %.2f m, not %.2f" % [attack.id, weapon.id, carried, attack.travel])
		if not attack.is_contact:
			continue
		var farthest := 0.0
		_player.play(attack.clip)
		for frame in range(int(attack.cuts[0].x), int(attack.cuts[0].y) + 1):
			_player.seek(frame / EnemyWeaponAttack.FRAME_RATE, true)
			var middle := _skeleton.get_bone_global_pose(hips).origin
			var grip := _skeleton.get_bone_global_pose(_skeleton.find_bone(EnemyWeapon.RIGHT_BONE))
			if attack.is_left:
				grip = _skeleton.get_bone_global_pose(_skeleton.find_bone(EnemyWeapon.LEFT_BONE)) * EnemyWeapon.left_hold(_skeleton)
			for point in (left if attack.is_left else points):
				var gap := grip * point - middle
				# Only what is ahead of the body can strike.
				if gap.z > 0.0:
					farthest = maxf(farthest, Vector2(gap.x, gap.z).length())
		_expect(absf(farthest - attack.reach) < 0.2, "%s of %s reaches %.2f m, not %.2f" % [attack.id, weapon.id, farthest, attack.reach])
	_player.stop()
	await process_frame


func _test_problems_are_found() -> void:
	_expect(EnemyWeapon.new().problems().size() > 5, "an empty weapon is refused")
	var attack := EnemyWeaponAttack.new()
	attack.id = &"test"
	attack.clip = &"Sword_Combo"
	attack.hold_frame = 10.0
	attack.cuts = PackedVector2Array([Vector2(20, 30)])
	attack.to_range = 1.0
	_expect(attack.problems().is_empty(), "a sound attack passes")
	attack.warning = 0.2
	_expect(not attack.problems().is_empty(), "a blow that is faster than its wind-up is refused")
	attack.warning = 0.8
	attack.to_range = 4.0
	_expect(not attack.problems().is_empty(), "a blow that cannot reach is refused")


## Between the cuts of a pair, the right blade comes back across the front. It once dropped and went
## round behind her, although it lay still in the hand.
func _test_waiting_blade() -> void:
	_player.play(&"arms/Twin_Combo")
	var weapon := _skeleton.find_bone("Weapon")
	var chest := _skeleton.find_bone("J_Bip_C_UpperChest")
	var last := Vector3.ZERO
	var quickest := 0.0
	var is_behind := false
	for frame in range(27, 64):
		_player.seek(frame / EnemyWeaponAttack.FRAME_RATE, true)
		await process_frame
		var facing := _skeleton.get_bone_global_pose(chest).basis.z
		var blade := Basis(Vector3.UP, -atan2(facing.x, facing.z)) * _skeleton.get_bone_global_pose(weapon).basis.y.normalized()
		is_behind = is_behind or (blade.y < 0.0 and blade.z < -0.1)
		if frame > 27:
			quickest = maxf(quickest, rad_to_deg(last.angle_to(blade)))
		last = blade
	_expect(not is_behind, "the waiting blade stays in front of her")
	_expect(quickest < 32.0, "the waiting blade turns by %.0f degrees in a frame" % quickest)


func _test_hold(weapons: Array[EnemyWeapon]) -> void:
	for weapon in weapons:
		var holders := weapon.hold(_skeleton)
		var count := 2 if weapon.hands in [EnemyWeapon.Hands.PAIR, EnemyWeapon.Hands.SHIELD] else 1
		_expect(holders.size() == count, "%s fills %d hands" % [weapon.id, count])
		_player.play(weapon.idle_clip)
		_player.seek(0.2, true)
		await process_frame
		await process_frame
		for index in range(count):
			var made := holders[index].get_child(0) as Node3D
			var hand := _skeleton.get_bone_global_pose(_skeleton.find_bone("J_Bip_R_Hand" if index == 0 else "J_Bip_L_Hand")).origin
			_expect((_skeleton.global_transform.affine_inverse() * made.global_position).distance_to(hand) < 0.08, "%s lies in the hand" % weapon.id)
			for part: MeshInstance3D in _parts(made):
				for surface in range(part.mesh.get_surface_count()):
					var material := part.get_surface_override_material(surface) as ShaderMaterial
					_expect(material != null and material.shader == WeaponModel.TOON, "%s wears the drawn look" % weapon.id)
		for holder in holders:
			holder.free()

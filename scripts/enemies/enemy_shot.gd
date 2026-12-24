class_name EnemyShot
extends Node3D
## One projectile of an enemy. EnemyDirector moves it, slows it with the enemies, and uses it
## again. It ends on cover, on the player, or at the end of its reach.

const WORLD_MASK := 1
const COLOR := Color(1.0, 0.24, 0.2)

## Null once its shooter is gone; then it flies on without harm.
var enemy: Enemy
var attack: EnemyAttack

var _blast: StringName
var _along := Vector3.FORWARD
var _left: float = 0.0
var _has_passed: bool = false
var _look: Node3D
var _look_scene: String = "none"
var _paint := StandardMaterial3D.new()


func begin(from_enemy: Enemy, by_attack: EnemyAttack, from: Vector3, along: Vector3) -> void:
	enemy = from_enemy
	attack = by_attack
	global_position = from
	_along = along
	_left = attack.reach
	_has_passed = false
	var swing := enemy.data.swing_of(attack)
	_blast = swing.blast_sound if swing != null else &""
	_dress()
	visible = true
	reset_physics_interpolation()


func end() -> void:
	visible = false
	enemy = null


## Moves it one tick; false when it has ended.
func advance(delta: float, director: EnemyDirector) -> bool:
	var step := minf(attack.shot_speed * delta, _left)
	var from := global_position
	var to := from + _along * step
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK, director.player_rids)
	var cover := get_world_3d().direct_space_state.intersect_ray(query)
	if not cover.is_empty():
		to = cover["position"]
	if not _has_passed and is_instance_valid(enemy) and director.player != null and _meets(from, to, director.player):
		# A dodged projectile flies on, and cannot come back to the same player.
		_has_passed = true
		if enemy.land(attack, to, _along) == Damageable.Result.LANDED:
			_hear_end(to)
			return false
	if not cover.is_empty():
		CombatEffects.of(self).flash(CombatEffects.Shape.STAR, to, COLOR, 0.2, 0.9, 0.12)
		_hear_end(to)
		return false
	global_position = to
	_look.rotate_object_local(Vector3.RIGHT, attack.shot_spin * TAU * delta)
	_left -= step
	return _left > 0.0


func _hear_end(place: Vector3) -> void:
	if not _blast.is_empty():
		CombatEffects.of(self).play_sound(_blast, place, 0.0, SoundBank.Rank.ENEMY)


func _meets(from: Vector3, to: Vector3, player: PlayerController) -> bool:
	var feet := player.global_position + Vector3.UP * 0.3
	var ends := Geometry3D.get_closest_points_between_segments(from, to, feet, feet + Vector3.UP * 1.1)
	return ends[0].distance_to(ends[1]) <= 0.35 + attack.width * 0.5


func _dress() -> void:
	if _look_scene != attack.shot_scene:
		if _look != null:
			_look.free()
		_look_scene = attack.shot_scene
		_look = (load(_look_scene) as PackedScene).instantiate() as Node3D if not _look_scene.is_empty() else _ball()
		add_child(_look)
		if _look_scene.ends_with(".glb"):
			EnemyWeapon.dress(_look)
			_centre()
	if _look_scene.is_empty():
		# A quick shot is drawn out, a slow one round.
		_look.scale = Vector3(1.0, 1.0, maxf(attack.shot_speed / 5.0, 1.0)) * attack.width * 0.6
		_paint.albedo_color = enemy.data.color()
	elif attack.shot_spin > 0.0:
		# A thrown ring lies flat and turns about its own middle.
		_look.rotation = Vector3(0.0, 0.0, PI * 0.5)
	if absf(_along.y) < 0.99:
		look_at(global_position + _along)


## A weapon's origin is its grip; in the air it turns about its middle.
func _centre() -> void:
	var weapon := _look
	_look = Node3D.new()
	add_child(_look)
	weapon.reparent(_look, false)
	var box := AABB()
	for part: MeshInstance3D in weapon.find_children("*", "MeshInstance3D", true, false):
		box = box.merge(part.mesh.get_aabb())
	weapon.position = -box.get_center()


func _ball() -> MeshInstance3D:
	var ball := MeshInstance3D.new()
	ball.mesh = SphereMesh.new()
	_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ball.material_override = _paint
	return ball

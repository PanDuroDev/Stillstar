class_name EnemyShot
extends Node3D
## One projectile of an enemy. EnemyDirector moves it, slows it with the enemies, and uses it
## again. It ends on cover, on the player, or at the end of its reach. Its picture takes the
## motif and the colours of its shooter's tone; a weapon that is thrown flies within it.

const WORLD_MASK := 1
## The head is as wide as the place where it strikes, but never too small to be seen.
const LEAST_RADIUS := 0.4
## Seconds of flight that the tail covers, within these lengths.
const TAIL_TIME := 0.12
const TAIL_LENGTHS := Vector2(1.8, 3.6)
## A piece falls off after this many metres.
const SHED_GAP := 2.2

## Null once its shooter is gone; then it flies on without harm.
var enemy: Enemy
var attack: EnemyAttack

var _blast: StringName
var _along := Vector3.FORWARD
var _left: float = 0.0
var _has_passed: bool = false
var _bolt := EffectStage.bolt()
var _look: Node3D
var _look_scene: String
var _tone: EffectTone
var _play := Vector4.ZERO
var _shed_left: float = 0.0


func _init() -> void:
	add_child(_bolt)


func begin(from_enemy: Enemy, by_attack: EnemyAttack, from: Vector3, along: Vector3) -> void:
	enemy = from_enemy
	attack = by_attack
	global_position = from
	_along = along
	_left = attack.reach
	_has_passed = false
	_tone = enemy.data.tone()
	var swing := enemy.data.swing_of(attack)
	_blast = swing.blast_sound if swing != null else &""
	_dress()
	visible = true
	reset_physics_interpolation()
	EnemyEffects.shot_began(CombatEffects.of(self), from, along, _tone, radius_of(attack))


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
		EnemyEffects.shot_ended(CombatEffects.of(self), to, _along, _tone)
		_hear_end(to)
		return false
	global_position = to
	_fly(delta, step)
	_left -= step
	if _left <= 0.0:
		EnemyEffects.shot_faded(CombatEffects.of(self), to, _along, _tone)
	return _left > 0.0


## Metres from the middle of its drawn head to the rim.
static func radius_of(by_attack: EnemyAttack) -> float:
	return maxf(by_attack.width * 0.75, LEAST_RADIUS)


func _fly(delta: float, step: float) -> void:
	if _look != null:
		_look.rotate_object_local(Vector3.RIGHT, attack.shot_spin * TAU * delta)
	_play.x += delta
	_bolt.set_instance_shader_parameter(&"play", _play)
	_shed_left -= step
	if _shed_left <= 0.0:
		_shed_left = SHED_GAP
		EnemyEffects.shot_shed(CombatEffects.of(self), global_position, _along, _tone)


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
			_look = null
		_look_scene = attack.shot_scene
		if not _look_scene.is_empty():
			_look = (load(_look_scene) as PackedScene).instantiate() as Node3D
			add_child(_look)
			if _look_scene.ends_with(".glb"):
				EnemyWeapon.dress(_look)
				_centre()
	if _look != null and attack.shot_spin > 0.0:
		# A thrown ring lies flat and turns about its own middle.
		_look.rotation = Vector3(0.0, 0.0, PI * 0.5)
	if absf(_along.y) < 0.99:
		look_at(global_position + _along)
	_tone.give(_bolt)
	_play = Vector4(0.0, randf() * 20.0, 0.0, _tone.motif)
	_shed_left = SHED_GAP
	var tail := clampf(attack.shot_speed * TAIL_TIME, TAIL_LENGTHS.x, TAIL_LENGTHS.y)
	_bolt.set_instance_shader_parameter(&"play", _play)
	_bolt.set_instance_shader_parameter(&"form", Vector4(radius_of(attack), minf(tail, attack.reach * 0.5), 0.0, 0.0))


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

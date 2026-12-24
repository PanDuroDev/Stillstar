class_name EnemySenses
extends RefCounted
## What one enemy knows about the player: in sight or not, last seen or heard where, and how
## long ago. It looks a few times a second, each enemy at its own moment, because every look
## through cover costs a ray.

const LOOK_INTERVAL := 0.2
const WORLD_MASK := 1
const EYE_HEIGHT := 0.88
## A player that crouches is seen only from this share of the distance.
const CROUCHED := 0.6

var sees: bool = false
## A sound that nobody has looked into yet.
var has_heard: bool = false
var last_place := Vector3.ZERO
## Seconds without sight, and seconds in sight without a break.
var unseen_for: float = 0.0
var seen_for: float = 0.0

var _until_look: float = 0.0
var _enemy: Enemy


func _init(enemy: Enemy) -> void:
	_enemy = enemy


func reset() -> void:
	sees = false
	has_heard = false
	last_place = _enemy.global_position
	unseen_for = 0.0
	seen_for = 0.0
	# Enemies that appear together must not all look in the same tick.
	_until_look = randf() * LOOK_INTERVAL


func advance(delta: float, player: PlayerController) -> void:
	if player == null:
		sees = false
		return
	_until_look -= delta
	if _until_look <= 0.0:
		_until_look += LOOK_INTERVAL
		sees = can_see(player)
		if not sees:
			_listen_for_steps(player)
	if sees:
		seen_for += delta
		unseen_for = 0.0
		last_place = player.global_position
	else:
		seen_for = 0.0
		unseen_for += delta


## Sight has a range and a cone, and ends at cover. An enemy that already fights looks all
## round and as far as it follows.
func can_see(player: PlayerController) -> bool:
	var data := _enemy.data
	var gap := player.global_position - _enemy.global_position
	var reach := data.lose_range
	if not _enemy.is_engaged():
		reach = data.sight_range * (CROUCHED if player.is_crouching() else 1.0)
		if data.only_if_armed and not _is_armed(player):
			return false
	if gap.length_squared() > reach * reach:
		return false
	if not _enemy.is_engaged() and data.sight_angle < 360.0:
		var level := Vector3(gap.x, 0.0, gap.z)
		if _enemy.aim().angle_to(level) > deg_to_rad(data.sight_angle * 0.5):
			return false
	if data.sees_through_cover:
		return true
	var eye := _enemy.global_position + Vector3.UP * data.size.height * EYE_HEIGHT
	var query := PhysicsRayQueryParameters3D.create(
		eye, Damageable.middle_of(player), WORLD_MASK, [player.get_rid()]
	)
	return _enemy.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## A sound at a place that carries this far.
func hear(place: Vector3, carries: float) -> void:
	if sees or _enemy.global_position.distance_to(place) > carries * _enemy.data.hearing:
		return
	has_heard = true
	last_place = place
	unseen_for = 0.0


func learn(place: Vector3) -> void:
	last_place = place
	unseen_for = 0.0


func _listen_for_steps(player: PlayerController) -> void:
	if _enemy.data.only_if_armed and not _is_armed(player):
		return
	hear(player.global_position, _enemy.director.step_noise)


static func _is_armed(player: PlayerController) -> bool:
	var fighter := player.get_node_or_null(^"Combat") as PlayerCombat
	return fighter != null and fighter.weapon != null

class_name EnemyMover
extends RefCounted
## Carries one enemy over the real ground. It looks a few steps ahead several times a second
## and bends its way round trunks, rocks, walls, water, and drops. There is no baked
## navigation: docs/enemies.md has the measurements behind that choice.

const WORLD_MASK := 1
const LOOK_INTERVAL := 0.14
## Ways to try when something is met, in degrees from the wanted one.
const BENDS: Array[float] = [30.0, 60.0, 95.0, 130.0, 165.0]
## Ways to try while it goes round that thing, from its present one: first back towards the
## thing, to stay close to it, then away from it.
const FOLLOWS: Array[float] = [-50.0, -25.0, 0.0, 30.0, 60.0, 90.0, 120.0, 150.0]
## So many metres along a thing it tries the other way round.
const LONGEST_ROUND := 60.0
## A goal that jumps farther than this between two looks is another one.
const GOAL_JUMP := 1.0
const STEEPEST := 1.0
## Lower things are stepped over.
const STEP := 0.35
const DEEPEST_WADE := 0.7
const GRAVITY := 18.0
const FLIGHT_SPEED := 5.0
## Below this share of the intended speed, the enemy counts as stuck.
const SLOWEST := 0.25
const STUCK_WINDOW := 1.5
const CHECK_GROUND := 1.0
## Where cover is tried: ways round the body, and metres from it.
const COVER_WAYS := 10
const COVER_STEPS: Array[float] = [3.5, 7.0, 10.5]
## The part of a body that cover must hide, and how far along the shot it may stand.
const COVER_HEIGHT := 1.0
const COVER_DEPTH := 6.0
## A resting body moves only every so many ticks, which keeps it on ground that changes.
const REST_TICKS := 20

## Seconds without getting anywhere.
var stuck_for: float = 0.0
var hover: float = 0.0

var _enemy: Enemy
var _bend: float = 0.0
var _side: float = 1.0
## How far the goal was when it met the thing it goes round, and how many metres it has since.
var _met_at: float = 0.0
var _round: float = 0.0
var _last_goal := Vector3.INF
var _aside := Vector3.ZERO
var _until_look: float = 0.0
var _window: float = 0.0
var _window_wish: float = 0.0
var _window_place := Vector3.ZERO
var _until_ground: float = 0.0
var _floor_height: float = 0.0
var _rest_ticks: int = 0
var _ball := SphereShape3D.new()
var _cast := PhysicsShapeQueryParameters3D.new()
var _ray := PhysicsRayQueryParameters3D.new()


func _init(enemy: Enemy) -> void:
	_enemy = enemy
	_cast.shape = _ball
	_cast.collision_mask = WORLD_MASK
	_ray.collision_mask = WORLD_MASK


func reset() -> void:
	_ball.radius = _enemy.data.size.radius * 0.8
	hover = _enemy.data.role.hover_height
	stuck_for = 0.0
	_bend = 0.0
	_side = 1.0 if randf() < 0.5 else -1.0
	_aside = Vector3.ZERO
	_until_look = randf() * LOOK_INTERVAL
	_window = 0.0
	_window_wish = 0.0
	_window_place = _enemy.global_position
	_until_ground = randf() * CHECK_GROUND
	_floor_height = _enemy.global_position.y - hover
	_rest_ticks = 0


## One tick. `is_steered` is false for the lunge of an attack, which goes where it was aimed.
func move(push: Vector3, delta: float, is_steered: bool, scale: float) -> void:
	var speed := push.length()
	_until_look -= delta
	if _until_look <= 0.0:
		_until_look += LOOK_INTERVAL
		if is_steered and speed > 0.1:
			_look_ahead(push / speed, speed)
		if is_flying():
			_measure_floor()
	if is_steered and speed > 0.1:
		push = (push.rotated(Vector3.UP, _bend) + _aside).limit_length(speed)
		_watch_progress(speed, delta)
	else:
		stuck_for = maxf(stuck_for - delta, 0.0)
		_window = 0.0
		_window_wish = 0.0
		_window_place = _enemy.global_position
	_carry(push, delta, scale)
	_until_ground -= delta
	if _until_ground <= 0.0:
		_until_ground = CHECK_GROUND
		_stay_above_ground()


func is_flying() -> bool:
	return _enemy.data.role.hover_height > 0.0


func _carry(push: Vector3, delta: float, scale: float) -> void:
	var velocity := _enemy.velocity
	var level := Vector3(velocity.x, 0.0, velocity.z).move_toward(push, _enemy.data.acceleration * delta)
	# The step of a clip has its own speed from its first frame.
	if _enemy.is_attacking() and _enemy.attack.step_time > 0.0 and push != Vector3.ZERO:
		level = push
	if hover > 0.0:
		var climb := clampf((_floor_height + hover - _enemy.global_position.y) * 4.0, -FLIGHT_SPEED, FLIGHT_SPEED)
		velocity = Vector3(level.x, move_toward(velocity.y, climb, 30.0 * delta), level.z)
	else:
		velocity = Vector3(level.x, velocity.y - GRAVITY * delta, level.z)
		if _enemy.is_on_floor():
			velocity.y = maxf(velocity.y, -1.0)
			if push == Vector3.ZERO and level == Vector3.ZERO and _rest_ticks < REST_TICKS:
				_rest_ticks += 1
				_enemy.velocity = velocity
				return
	_rest_ticks = 0
	if not _enemy.director.is_ground_solid(_enemy.global_position):
		_enemy.velocity = level
		_carry_far(level, delta)
		return
	# move_and_slide always uses the full tick, so a slowed enemy moves with less speed.
	_enemy.velocity = velocity * scale
	_enemy.move_and_slide()
	_enemy.velocity /= scale


## Far from the camera the terrain has no body to stand on, and nobody sees a step that slides.
func _carry_far(level: Vector3, delta: float) -> void:
	var place := _enemy.global_position + level * delta
	var floor_place := _ground_at(place, STEP + 0.6)
	if floor_place.is_finite():
		place.y = floor_place.y + hover
	_enemy.global_position = place


# --- The way ahead --------------------------------------------------------------


func _look_ahead(way: Vector3, speed: float) -> void:
	_aside = _enemy.director.room_around(_enemy) * speed
	var reach := _enemy.data.size.radius + 1.0 + speed * 0.3
	# Nothing beyond the goal is in the way.
	var goal := _enemy.goal()
	var left := INF
	if goal.is_finite():
		left = Vector2(goal.x - _enemy.global_position.x, goal.z - _enemy.global_position.z).length()
		reach = clampf(left, 0.6, reach)
	# Whatever stood between it and the last goal need not stand before this one.
	if goal.is_finite() and goal.distance_to(_last_goal) > GOAL_JUMP:
		_bend = 0.0
	_last_goal = goal
	if _bend != 0.0 and is_finite(left):
		_follow(way, reach, left, speed)
		return
	_bend = 0.0
	if is_clear(way, reach):
		return
	_met_at = left
	_round = 0.0
	for bend in BENDS:
		for side: float in [_side, -_side]:
			if is_clear(way.rotated(Vector3.UP, deg_to_rad(bend * side)), reach):
				_side = side
				_bend = deg_to_rad(bend * side)
				return


## Goes round a thing with one hand on it, until the way is clear from a place nearer to the
## goal than where it met the thing. Without that last rule it would never leave a pocket.
func _follow(way: Vector3, reach: float, left: float, speed: float) -> void:
	_round += LOOK_INTERVAL * speed
	if _round > LONGEST_ROUND:
		_side = -_side
		_bend = 0.0
		return
	if left < _met_at - 0.2 and is_clear(way, reach * 1.5):
		_bend = 0.0
		return
	var now := absf(rad_to_deg(_bend))
	for step in FOLLOWS:
		var bend := maxf(now + step, 5.0)
		if is_clear(way.rotated(Vector3.UP, deg_to_rad(bend * _side)), reach):
			_bend = deg_to_rad(bend * _side) if bend < 360.0 else 0.0
			return
	_bend = 0.0


## Whether a body can go this way: ground it can climb, no deep water, nothing solid.
func is_clear(way: Vector3, reach: float) -> bool:
	var space := _enemy.get_world_3d().direct_space_state
	var here := _enemy.global_position
	var ahead := here + way * reach
	if not is_flying():
		ahead = _ground_at(ahead, reach * STEEPEST + STEP * 2.0)
		if not ahead.is_finite():
			return false
		if absf(ahead.y - here.y) > reach * STEEPEST:
			return false
		var water := _enemy.director.water_level(ahead)
		# One that is already in deep water may still climb out.
		if water - ahead.y > DEEPEST_WADE and ahead.y <= here.y + 0.05:
			return false
	var lift := Vector3.UP * (_ball.radius + STEP)
	_cast.exclude = _enemy.director.passable
	_cast.transform = Transform3D(Basis.IDENTITY, here + lift)
	_cast.motion = ahead - here
	return space.cast_motion(_cast)[0] >= 1.0


## The floor within a height above and below a point, or INF. Where the terrain has no body
## its height counts.
func _ground_at(point: Vector3, height: float) -> Vector3:
	_ray.exclude = _enemy.director.passable
	_ray.from = point + Vector3.UP * height
	_ray.to = point + Vector3.DOWN * height
	var found := _enemy.get_world_3d().direct_space_state.intersect_ray(_ray)
	if not found.is_empty():
		return found["position"]
	if not _enemy.director.is_ground_solid(point):
		var level := _enemy.director.terrain_height(point)
		if absf(level - point.y) < height:
			return Vector3(point.x, level, point.z)
	return Vector3.INF


## The nearest place that something hides from a threat, or INF.
func cover_from(threat: Vector3, reach: float) -> Vector3:
	var here := _enemy.global_position
	if _enemy.camp != null:
		var known := _enemy.camp.cover_from(here, threat, reach)
		if known.is_finite():
			return known
	var turn := randf() * TAU
	for step in COVER_STEPS:
		if step > reach:
			break
		for index in range(COVER_WAYS):
			var place := _ground_at(here + Vector3.FORWARD.rotated(Vector3.UP, turn + index * TAU / COVER_WAYS) * step, step * 0.5 + STEP)
			if place.is_finite() and _is_hidden(place, threat) and _enemy.is_within_leash(place):
				return place
	return Vector3.INF


func _is_hidden(place: Vector3, threat: Vector3) -> bool:
	var chest := place + Vector3.UP * COVER_HEIGHT
	_ray.exclude = _enemy.director.passable
	_ray.from = chest
	_ray.to = chest + (threat + Vector3.UP * COVER_HEIGHT - chest).limit_length(COVER_DEPTH)
	return not _enemy.get_world_3d().direct_space_state.intersect_ray(_ray).is_empty()


## The ground at a place where the body fits, level with `beside` and with nothing between
## the two; INF when there is none.
func free_place(place: Vector3, beside: Vector3) -> Vector3:
	var space := _enemy.get_world_3d().direct_space_state
	_ray.exclude = _enemy.director.player_rids
	_ray.from = place + Vector3.UP * 1.2
	_ray.to = place + Vector3.DOWN * 1.2
	var found := space.intersect_ray(_ray)
	if found.is_empty():
		return Vector3.INF
	var ground: Vector3 = found["position"]
	if _enemy.director.water_level(ground) - ground.y > DEEPEST_WADE:
		return Vector3.INF
	var lift := Vector3.UP * (_ball.radius + STEP)
	_cast.exclude = _enemy.director.player_rids
	_cast.transform = Transform3D(Basis.IDENTITY, beside + lift)
	_cast.motion = ground - beside
	return ground + Vector3.UP * 0.05 if space.cast_motion(_cast)[0] >= 1.0 else Vector3.INF


func _measure_floor() -> void:
	var here := _enemy.global_position
	_ray.exclude = _enemy.director.player_rids
	_ray.from = here + Vector3.UP * 0.5
	_ray.to = here + Vector3.DOWN * 40.0
	var found := _enemy.get_world_3d().direct_space_state.intersect_ray(_ray)
	if not found.is_empty():
		_floor_height = maxf((found["position"] as Vector3).y, _enemy.director.water_level(here))


# --- Trouble --------------------------------------------------------------------


func _watch_progress(speed: float, delta: float) -> void:
	_window += delta
	_window_wish += speed * delta
	if _window < STUCK_WINDOW:
		return
	var gone := _enemy.global_position.distance_to(_window_place)
	if gone < _window_wish * SLOWEST:
		stuck_for += _window
		_side = -_side
		_bend = 0.0
		# A hop frees a foot from rubble that the look ahead passed over.
		if hover <= 0.0 and _enemy.is_on_floor():
			_enemy.velocity.y = 5.0
	else:
		stuck_for = maxf(stuck_for - _window, 0.0)
	_window = 0.0
	_window_wish = 0.0
	_window_place = _enemy.global_position


## A body that was pushed through the ground comes up again; one that fell out of the world
## goes home.
func _stay_above_ground() -> void:
	var height := _enemy.director.terrain_height(_enemy.global_position)
	if is_finite(height):
		if _enemy.global_position.y < height - 1.0:
			_enemy.global_position.y = height + 0.1
			_enemy.velocity = Vector3.ZERO
	elif _enemy.global_position.y < _enemy.home().y - 80.0:
		_enemy.go_home_at_once()

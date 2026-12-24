class_name BirdFlock
extends WildlifeSwarm
## Birds that feed on the ground, take off together when somebody comes near or a fight
## starts, fly round, and land somewhere quieter.

## Species -> number, cruising speed, flaps per second, how much of the flight is gliding,
## how long they stay up, and how near a walker may come.
const KINDS := {
	&"sparrow": {"count": Vector2i(6, 10), "speed": 7.5, "beat": 8.0, "glide": 0.35, "aloft": Vector2(3.0, 6.0), "shy": 5.5, "spread": 2.2},
	&"bluebird": {"count": Vector2i(3, 5), "speed": 7.0, "beat": 7.0, "glide": 0.35, "aloft": Vector2(3.0, 7.0), "shy": 6.5, "spread": 2.4},
	&"dove": {"count": Vector2i(5, 8), "speed": 8.5, "beat": 5.0, "glide": 0.4, "aloft": Vector2(5.0, 10.0), "shy": 5.0, "spread": 2.8},
	&"gull": {"count": Vector2i(4, 7), "speed": 7.5, "beat": 2.6, "glide": 0.78, "aloft": Vector2(14.0, 30.0), "shy": 7.0, "spread": 4.0},
}
enum State { GROUNDED, WAITING, FLYING, LANDING }
const TRIP := Vector2(26.0, 46.0)
const CRUISE_HEIGHT := 11.0
const HOP_TIME := 0.24
const GRAVITY_LIKE := 9.0

var landing: PackedVector3Array

var _kind: Dictionary
var _states := PackedInt32Array()
var _spots := PackedVector3Array()
var _speeds := PackedVector3Array()
var _yaws := PackedFloat32Array()
var _yaw_goals := PackedFloat32Array()
var _rolls := PackedFloat32Array()
var _folds := PackedFloat32Array()
var _beats := PackedFloat32Array()
var _timers := PackedFloat32Array()
var _hops := PackedFloat32Array()
var _hop_from := PackedVector3Array()
var _hop_to := PackedVector3Array()
var _pecks := PackedFloat32Array()
var _looks := PackedFloat32Array()
var _look_goals := PackedFloat32Array()
var _coats := PackedInt32Array()
var _circle_center: Vector3
var _circle_turn: float = 1.0
var _aloft: float = 0.0
var _is_up: bool = false
var _middle: Vector3
var _until_search: float = 0.0
var _leg: float
var _hip: Vector3
var _lean: float
var _until_call: float = 2.0


## Places the flock on the ground around a spot. Returns false where too few find room.
func start(kind: StringName, home: Vector3, owner_node: Wildlife) -> bool:
	_kind = KINDS[kind]
	var range_of: Vector2i = _kind["count"]
	var wanted := owner_node.random.randi_range(range_of.x, range_of.y)
	random.seed = owner_node.random.randi()
	var found := _landing_spots(owner_node, home, wanted)
	if found.size() < maxi(wanted / 2, 2):
		return false
	setup(kind, found.size(), home, owner_node)
	custom_aabb = AABB(Vector3(-70, -30, -70), Vector3(140, 70, 140))
	var mesh := multimesh.mesh
	_leg = mesh.get_meta(&"leg_length")
	_hip = mesh.get_meta(&"hip")
	_lean = mesh.get_meta(&"stand_lean")
	_middle = home
	for index in range(found.size()):
		_states.append(State.GROUNDED)
		_spots.append(found[index])
		_speeds.append(Vector3.ZERO)
		_yaws.append(random.randf() * TAU)
		_yaw_goals.append(_yaws[index])
		_rolls.append(0.0)
		_folds.append(1.0)
		_beats.append(random.randf() * TAU)
		_timers.append(random.randf() * 2.0)
		_hops.append(0.0)
		_hop_from.append(found[index])
		_hop_to.append(found[index])
		_pecks.append(0.0)
		_looks.append(0.0)
		_look_goals.append(0.0)
		# Drakes and hens, old and young: a flock mixes its coats.
		_coats.append(random.randi() % int(mesh.get_meta(&"coats")))
	advance(0.001)
	return true


func center() -> Vector3:
	return _middle


func is_flying() -> bool:
	return _is_up


func state_of(index: int) -> State:
	return _states[index] as State


func _process(delta: float) -> void:
	var time := due_time(delta)
	if time > 0.0:
		advance(time)


func advance(delta: float) -> void:
	_watch(delta)
	var total := Vector3.ZERO
	for index in range(_spots.size()):
		match _states[index]:
			State.GROUNDED:
				_feed(index, delta)
			State.WAITING:
				_timers[index] -= delta
				_feed(index, 0.0)
				if _timers[index] <= 0.0:
					_leap(index)
			_:
				_fly(index, delta)
		total += _spots[index]
	_middle = total / _spots.size()
	show_all()


# --- The flock ------------------------------------------------------------------


func _watch(delta: float) -> void:
	if not _is_up:
		_until_call -= delta
		if _until_call <= 0.0:
			_until_call = random.randf_range(2.5, 8.0)
			wildlife.sounded.emit(species, &"call", _spots[random.randi() % _spots.size()])
		var shy: float = _kind["shy"] * wildlife.threat_loudness
		if _middle.distance_to(wildlife.threat) < shy + float(_kind["spread"]) and _nearest_gap() < shy:
			take_off()
		elif wildlife.is_alarmed_at(_middle):
			take_off()
		return
	_aloft -= delta
	_until_search -= delta
	if _aloft <= 0.0 and landing.is_empty() and _until_search <= 0.0:
		_until_search = 0.4
		_search_landing()
	var is_down := true
	for state in _states:
		is_down = is_down and state == State.GROUNDED
	if is_down:
		_is_up = false
		landing.clear()


func _nearest_gap() -> float:
	var nearest := INF
	for spot in _spots:
		nearest = minf(nearest, spot.distance_squared_to(wildlife.threat))
	return sqrt(nearest)


## The nearest birds jump first, and the start runs through the flock like a wave.
func take_off() -> void:
	if _is_up:
		return
	_is_up = true
	landing.clear()
	var range_of: Vector2 = _kind["aloft"]
	_aloft = random.randf_range(range_of.x, range_of.y)
	var away := _middle - wildlife.threat
	away.y = 0.0
	away = away.normalized() if away.length() > 0.1 else Vector3.RIGHT.rotated(Vector3.UP, random.randf() * TAU)
	_circle_center = _middle + away * random.randf_range(TRIP.x, TRIP.y) * 0.5
	_circle_turn = 1.0 if random.randf() < 0.5 else -1.0
	for index in range(_spots.size()):
		if _states[index] == State.GROUNDED:
			_states[index] = State.WAITING
			_timers[index] = _spots[index].distance_to(wildlife.threat) * 0.035 + random.randf() * 0.12
	wildlife.sounded.emit(species, &"take_off", _middle)


func _search_landing() -> void:
	for _attempt in range(2):
		var turn := random.randf() * TAU
		var reach := random.randf_range(8.0, TRIP.y)
		var place := _circle_center + Vector3(cos(turn), 0.0, sin(turn)) * reach
		if place.distance_to(wildlife.threat) < float(_kind["shy"]) * 2.5 + 6.0 or wildlife.is_alarmed_at(place):
			continue
		if not wildlife.suits(species, place):
			continue
		var found := _landing_spots(wildlife, place, _spots.size())
		if found.size() == _spots.size():
			landing = found
			for index in range(_spots.size()):
				_timers[index] = random.randf() * 1.6
			return


func _landing_spots(from: Node3D, home: Vector3, wanted: int) -> PackedVector3Array:
	var found := PackedVector3Array()
	for attempt in range(wanted * 2):
		if found.size() == wanted or (attempt >= 4 and found.is_empty()):
			break
		var angle := attempt * 2.4 + random.randf()
		var away := sqrt((attempt + 0.5) / wanted) * float(_kind["spread"])
		var ground := Habitat.drop_to_ground(from, home + Vector3(cos(angle) * away, 0.0, sin(angle) * away), 0.22)
		if ground.is_finite():
			found.append(ground)
	return found


# --- On the ground --------------------------------------------------------------


func _feed(index: int, delta: float) -> void:
	_timers[index] -= delta if _states[index] == State.GROUNDED else 0.0
	_folds[index] = move_toward(_folds[index], 1.0, delta * 4.0)
	var lift := 0.0
	if _hops[index] > 0.0:
		_hops[index] = maxf(_hops[index] - delta, 0.0)
		var done := 1.0 - _hops[index] / HOP_TIME
		_spots[index] = _hop_from[index].lerp(_hop_to[index], done)
		lift = sin(done * PI) * 0.055
	elif _pecks[index] > 0.0:
		_pecks[index] = maxf(_pecks[index] - delta, 0.0)
	elif _timers[index] <= 0.0 and _states[index] == State.GROUNDED:
		_choose(index)
	_yaws[index] = lerp_angle(_yaws[index], _yaw_goals[index], 1.0 - exp(-delta * 14.0))
	# Birds look in quick jerks and hold still between them.
	_looks[index] = lerpf(_looks[index], _look_goals[index], 1.0 - exp(-delta * 22.0))
	var bow := 0.0
	if _pecks[index] > 0.0:
		# Two or three quick strikes at a seed.
		bow = smoothstep(0.0, 0.5, sin(_pecks[index] * 9.0) * 0.5 + 0.5) * minf(_pecks[index] * 8.0, 1.0)
	_stand(index, _spots[index] + Vector3.UP * lift, bow)


func _choose(index: int) -> void:
	var roll := random.randf()
	_look_goals[index] = 0.0
	if roll < 0.36:
		_pecks[index] = random.randf_range(0.7, 1.6)
		_timers[index] = _pecks[index] + random.randf_range(0.05, 0.4)
	elif roll < 0.68:
		_look_goals[index] = random.randf_range(-1.1, 1.1)
		_timers[index] = random.randf_range(0.3, 1.1)
	else:
		_hop(index)


func _hop(index: int) -> void:
	var yaw := _yaws[index] + random.randf_range(-1.0, 1.0)
	var home := _middle - _spots[index]
	if home.length() > float(_kind["spread"]) * 1.3:
		yaw = atan2(-home.x, -home.z)
	var reach := random.randf_range(0.10, 0.24)
	var goal := _spots[index] + Vector3(-sin(yaw), 0.0, -cos(yaw)) * reach
	# The ground was found open around each landing spot; the terrain alone gives the height.
	var terrain := GroundKind.find_terrain(get_tree())
	if terrain != null:
		var height := Habitat.terrain_height(terrain, goal)
		if absf(height - goal.y) < 0.2:
			goal.y = height
	_hop_from[index] = _spots[index]
	_hop_to[index] = goal
	_hops[index] = HOP_TIME
	_yaw_goals[index] = yaw
	_timers[index] = HOP_TIME + (0.04 if random.randf() < 0.55 else random.randf_range(0.2, 0.9))


## Draws a bird on its feet: the feet stay put while the body bows over them.
func _stand(index: int, feet: Vector3, bow: float) -> void:
	var fold := _folds[index]
	var tip := bow * (_lean + 0.75)
	var facing := Basis.from_euler(Vector3(_lean * fold - tip, _yaws[index], 0.0))
	var middle := feet + Vector3.UP * _leg - facing * Vector3(0.0, _hip.y, _hip.z)
	place(index, facing, middle, _coats[index], Color(0.0, fold + tip, bow * 0.35, _looks[index]))


# --- In the air -----------------------------------------------------------------


func _leap(index: int) -> void:
	_states[index] = State.FLYING
	_pecks[index] = 0.0
	_hops[index] = 0.0
	_look_goals[index] = 0.0
	var away := _spots[index] - wildlife.threat
	away.y = 0.0
	away = away.normalized().rotated(Vector3.UP, random.randf_range(-0.6, 0.6)) if away.length() > 0.1 else Vector3.FORWARD
	_speeds[index] = away * 2.4 + Vector3.UP * 3.4
	_yaws[index] = lerp_angle(_yaws[index], atan2(-away.x, -away.z), 0.5)


func _fly(index: int, delta: float) -> void:
	var spot := _spots[index]
	var speed: float = _kind["speed"]
	var velocity := _speeds[index]
	var wish: Vector3
	var is_landing := false
	var to_ground := INF
	if not landing.is_empty() and _timers[index] <= 0.0:
		_states[index] = State.LANDING
		var goal := landing[index]
		to_ground = spot.distance_to(goal)
		is_landing = true
		var flat := Vector2(goal.x - spot.x, goal.z - spot.z).length()
		# A shallow glide in, then a steeper last stretch.
		var above := goal + Vector3.UP * clampf(flat * 0.42 - 0.25, 0.0, CRUISE_HEIGHT)
		wish = (above - spot).normalized() * clampf(to_ground * 1.5, 1.1, speed)
	else:
		_timers[index] -= delta if not landing.is_empty() else 0.0
		# Each bird rounds its own slightly different circle.
		var from := spot - _circle_center
		from.y = 0.0
		var radius := 13.0 + (index % 4) * 1.6
		var tangent := Vector3(-from.z, 0.0, from.x).normalized() * _circle_turn
		var inwards := -from.normalized() * clampf((from.length() - radius) * 0.16, -0.8, 1.0)
		var height := _circle_center.y + CRUISE_HEIGHT + sin(_beats[index] * 0.05 + index) * 1.4 + index % 3 * 0.7
		wish = (tangent + inwards).normalized() * speed
		wish.y = clampf((height - spot.y) * 0.8, -2.0, 4.2)
	var nimble := 3.2 if is_landing or spot.y < _circle_center.y + 4.0 else 1.7
	velocity = velocity.lerp(wish, 1.0 - exp(-delta * nimble * (1.6 if to_ground < 3.0 else 1.0)))
	spot += velocity * delta
	_speeds[index] = velocity
	if is_landing and to_ground < 0.09 + velocity.length() * delta:
		_touch_down(index)
		return
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	var turn := 0.0
	if flat_speed > 0.4:
		turn = wrapf(atan2(-velocity.x, -velocity.z) - _yaws[index], -PI, PI)
		_yaws[index] += turn * (1.0 - exp(-delta * 9.0))
	_rolls[index] = lerpf(_rolls[index], clampf(turn * 5.0, -0.8, 0.8), 1.0 - exp(-delta * 5.0))
	var flare := clampf(1.0 - to_ground / 1.8, 0.0, 1.0)
	_folds[index] = move_toward(_folds[index], 0.0, delta * 7.0)
	# Hard beats while climbing and braking, and glides between bursts otherwise.
	var effort := clampf(velocity.y * 0.45 + flare * 1.6, 0.0, 1.0)
	var burst := sin(_beats[index] * 0.11 + index * 1.7) * 0.5 + 0.5
	var gliding := smoothstep(0.0, 0.18, float(_kind["glide"]) - burst) * (1.0 - effort)
	var beat: float = _kind["beat"]
	_beats[index] += delta * beat * TAU * lerpf(0.75, 1.15, effort)
	# The stroke down is quicker than the stroke up.
	var stroke := sin(_beats[index] + sin(_beats[index]) * 0.35)
	var wing := lerpf(0.12 + stroke * lerpf(0.75, 1.0, effort), 0.16 + absf(_rolls[index]) * 0.1, gliding)
	var pitch := clampf(velocity.y * 0.09, -0.45, 0.5) + flare * (_lean + 0.35)
	var facing := Basis.from_euler(Vector3(pitch, _yaws[index], _rolls[index]))
	var bob := Vector3.DOWN * stroke * 0.02 * (1.0 - gliding)
	_spots[index] = spot
	# In the air a bird's place is that of its feet too, so landing needs no jump.
	var legs := flare
	var middle := spot + bob + (Vector3.UP * _leg - facing * Vector3(0.0, _hip.y, _hip.z)) * maxf(legs, 1.0 - _aloft_share(index))
	place(index, facing, middle, _coats[index], Color(wing, maxf(_folds[index], legs * 0.12), 0.0, 0.0))


func _aloft_share(index: int) -> float:
	return clampf(1.0 - _folds[index], 0.0, 1.0)


func _touch_down(index: int) -> void:
	_spots[index] = landing[index]
	_states[index] = State.GROUNDED
	_yaw_goals[index] = _yaws[index]
	_folds[index] = 0.25
	_rolls[index] = 0.0
	_timers[index] = random.randf_range(0.4, 1.4)
	_stand(index, _spots[index], 0.0)

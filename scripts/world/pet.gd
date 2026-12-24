class_name Pet
extends Node3D
## A cat, dog, or rabbit that lives its own life: it wanders, rests, and looks about. Cats and
## dogs come to a calm player and keep them company for a while; rabbits run away.
## It has no collider and no place among the targets, so nothing can strike it.

enum Mood { REST, SIT, WANDER, FOLLOW, FLEE }

## Species -> walking and running speed, how near a threat may come (0 for the bold), how far off
## a friend is noticed, and how close it stays to one.
const KINDS := {
	&"cat": {"walk": 0.62, "run": 3.3, "shy": 0.0, "notice": 9.0, "beside": 1.35, "patience": Vector2(16.0, 34.0)},
	&"dog": {"walk": 0.85, "run": 4.2, "shy": 0.0, "notice": 14.0, "beside": 1.5, "patience": Vector2(25.0, 50.0)},
	&"rabbit": {"walk": 0.75, "run": 4.6, "shy": 5.5, "notice": 0.0, "beside": 0.0, "patience": Vector2.ZERO},
}
const COATS := {
	&"cat": ["orange", "calico", "tuxedo", "grey", "cream"],
	&"dog": ["red", "black", "cream"],
	&"rabbit": ["brown", "white", "dutch"],
}
const ROAM := 13.0
## The most speed left in the tightest turn. Faster, the turning circle would be wider than a
## point of the way, and the pet would circle that point for ever.
const TURNING_SPEED := 0.6
const NEAR := 24.0

var species: StringName
var coat: String
var mood := Mood.REST
var speed: float = 0.0
var rig := PetRig.new()
var wildlife: Wildlife

var _kind: Dictionary
var _home: Vector3
var _yaw: float = 0.0
var _turning: float = 0.0
var _way := PackedVector3Array()
var _way_at: int = 1
var _is_on_terrain: bool = true
var _terrain_data: Object
var _wanted_speed: float = 0.0
var _mood_left: float = 1.0
var _until_thought: float = 0.0
var _friend_left: float = 0.0
var _friend_rest: float = 0.0
var _planned_for := Vector3.INF
var _until_plan: float = 0.0
var _look_left: float = 0.0
var _look_goal := Vector2.ZERO
var _until_blink: float = 2.0
var _blink_left: float = 0.0
var _smile_left: float = 0.0
var _until_call: float = 6.0
var _saved_time: float = 0.0
var _expression: float = 0.0
var _face: MeshInstance3D
var _random := RandomNumberGenerator.new()


func start(kind: StringName, coat_name: String, ground: Vector3, owner_node: Wildlife) -> void:
	species = kind
	coat = coat_name
	wildlife = owner_node
	_kind = KINDS[kind]
	_random.seed = owner_node.random.randi()
	name = "%s%d" % [String(kind).to_pascal_case(), get_instance_id()]
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var model := Wildlife.pet_model(kind).instantiate() as Node3D
	add_child(model)
	var skeleton := model.get_node(^"Skeleton3D") as Skeleton3D
	var body := skeleton.get_node(^"Coat") as MeshInstance3D
	_face = skeleton.get_node(^"Face") as MeshInstance3D
	body.material_override = load("res://assets/animals/%s_%s.tres" % [kind, coat])
	_face.material_override = load("res://assets/animals/%s_%s_face.tres" % [kind, coat])
	body.visibility_range_end = 90.0
	_face.visibility_range_end = 45.0
	var terrain := GroundKind.find_terrain(owner_node.get_tree())
	_terrain_data = terrain.get("data") if terrain != null else null
	_home = ground
	_way = PackedVector3Array([ground])
	_is_on_terrain = _touches_terrain(_way)
	_yaw = _random.randf() * TAU
	scale = Vector3.ONE * _random.randf_range(0.92, 1.08)
	rig.setup(kind, skeleton, _random.randf() * 50.0)
	_place(ground)
	rig.stand_at(global_transform, floor_height)
	_mood_left = _random.randf_range(0.5, 4.0)


## The height of the ground under a point near the pet.
func floor_height(point: Vector3) -> float:
	if _is_on_terrain and _terrain_data != null:
		var height := Habitat.height_in(_terrain_data, point)
		if not is_nan(height):
			return height
	if _way.size() < 2:
		return _way[0].y
	# On pavement, the way that was measured gives the height.
	var from := _way[clampi(_way_at - 1, 0, _way.size() - 2)]
	var to := _way[clampi(_way_at, 1, _way.size() - 1)]
	var flat := Vector2(to.x - from.x, to.z - from.z)
	var share := Vector2(point.x - from.x, point.z - from.z).dot(flat) / maxf(flat.length_squared(), 0.001)
	return lerpf(from.y, to.y, clampf(share, 0.0, 1.0))


func _process(delta: float) -> void:
	_saved_time += delta
	var away := global_position.distance_to(wildlife.eye)
	if _saved_time < (0.0 if away < NEAR else (0.03 if away < NEAR * 2.0 else 0.07)):
		return
	var time := minf(_saved_time, 0.1)
	_saved_time = 0.0
	advance(time)


func advance(delta: float) -> void:
	_until_thought -= delta
	if _until_thought <= 0.0:
		_until_thought = 0.2
		_think()
	_mood_left -= delta
	_friend_rest = maxf(_friend_rest - delta, 0.0)
	_until_plan -= delta
	_travel(delta)
	_express(delta)
	rig.advance(delta, global_transform, speed / scale.x, _turning, floor_height)


# --- Mind -----------------------------------------------------------------------


func _think() -> void:
	var here := global_position
	var threat := wildlife.threat
	var gap := here.distance_to(threat)
	var is_scared := wildlife.is_alarmed_at(here)
	var shy: float = _kind["shy"] * wildlife.threat_loudness
	if is_scared or gap < shy:
		if mood != Mood.FLEE or _is_done():
			_flee(wildlife.alarm_place if is_scared else threat)
		_mood_left = maxf(_mood_left, 1.2)
		return
	match mood:
		Mood.FLEE:
			if _is_done() or _mood_left <= 0.0:
				_rest(_random.randf_range(1.5, 3.0))
				_friend_rest = maxf(_friend_rest, 8.0)
		Mood.FOLLOW:
			_accompany(gap)
		_:
			var notice: float = _kind["notice"]
			if gap < notice and _friend_rest <= 0.0 and wildlife.threat_speed < 6.0 and _random.randf() < 0.16:
				var patience: Vector2 = _kind["patience"]
				_friend_left = _random.randf_range(patience.x, patience.y)
				mood = Mood.FOLLOW
				_planned_for = Vector3.INF
				wildlife.speak(self, species, &"greet", get_global_position)
			elif gap < 0.6 and speed < 0.1:
				_step_aside(threat)
			elif mood == Mood.WANDER and _is_done():
				_rest(_random.randf_range(1.0, 3.5))
			elif mood != Mood.WANDER and _mood_left <= 0.0:
				_choose()


func _choose() -> void:
	var roll := _random.randf()
	if roll < 0.55:
		if _wander():
			return
	if roll < 0.82 and mood != Mood.SIT:
		mood = Mood.SIT
		_mood_left = _random.randf_range(4.0, 11.0)
	else:
		_rest(_random.randf_range(1.5, 4.0))


func _rest(seconds: float) -> void:
	mood = Mood.REST
	_wanted_speed = 0.0
	_mood_left = seconds


func _wander() -> bool:
	for _attempt in range(3):
		var turn := _random.randf() * TAU
		var goal := _home + Vector3(cos(turn), 0.0, sin(turn)) * ROAM * sqrt(_random.randf())
		if _go(goal, _kind["walk"], 1.5):
			mood = Mood.WANDER
			return true
	return false


## Runs to the clearest place away from the danger.
func _flee(from: Vector3) -> void:
	var away := global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.05 else Vector3.FORWARD
	if mood != Mood.FLEE:
		wildlife.speak(self, species, &"alarm", get_global_position)
	mood = Mood.FLEE
	_mood_left = 4.0
	for turn: float in [0.0, 0.7, -0.7, 1.3, -1.3]:
		var goal := global_position + away.rotated(Vector3.UP, turn + _random.randf_range(-0.25, 0.25)) * 11.0
		if _go(goal, _kind["run"], 5.0):
			_home = _home.lerp(_way[-1], 0.5)
			return
	_go(global_position + away * 4.0, _kind["run"], 0.5)


func _accompany(gap: float) -> void:
	var friend := wildlife.threat
	var beside: float = _kind["beside"]
	_friend_left -= 0.2
	if _friend_left <= 0.0 or gap > float(_kind["notice"]) * 2.2:
		_friend_rest = _random.randf_range(18.0, 40.0)
		_home = global_position
		_rest(1.0)
		return
	if gap < 0.65:
		_step_aside(friend)
	elif gap > beside + 0.7 and _until_plan <= 0.0 and (_is_done() or _planned_for.distance_to(friend) > 0.8):
		_until_plan = 0.5
		_planned_for = friend
		var back := global_position - friend
		back.y = 0.0
		var pace: float = _kind["walk"] if gap < 3.2 and wildlife.threat_speed < 1.0 else lerpf(_kind["walk"], _kind["run"], clampf((gap - 1.5) / 5.0, 0.35, 1.0))
		if not _go(friend + back.normalized() * beside, pace, 0.4):
			# Something stands between the two; a pet gives up sooner than it would squeeze through.
			_friend_left -= 2.0
	elif _is_done() and gap <= beside + 1.2 and _smile_left <= 0.0 and _random.randf() < 0.04:
		_smile_left = _random.randf_range(1.2, 2.6)
		wildlife.speak(self, species, &"happy", get_global_position)


func _step_aside(from: Vector3) -> void:
	var away := global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.02 else Vector3.RIGHT
	for turn: float in [0.4, -0.6, 1.4]:
		if _go(global_position + away.rotated(Vector3.UP, turn) * 1.3, float(_kind["walk"]) * 1.5, 0.5):
			return


# --- Travel ---------------------------------------------------------------------


func _go(goal: Vector3, pace: float, least: float) -> bool:
	var way := Habitat.way(wildlife, global_position, goal)
	if way.size() < 2 or way[0].distance_to(way[-1]) < least:
		return false
	# In the city a pet keeps to the open street.
	if AreaTracker.city_at(get_tree(), way[-1]) != null and not Habitat.is_outdoors(wildlife, way[-1]):
		return false
	_way = way
	_way_at = 1
	_is_on_terrain = _touches_terrain(way)
	_wanted_speed = pace * _random.randf_range(0.92, 1.08)
	return true


func _touches_terrain(way: PackedVector3Array) -> bool:
	if _terrain_data == null:
		return false
	for point in way:
		var height := Habitat.height_in(_terrain_data, point)
		if is_nan(height) or absf(height - point.y) > 0.05:
			return false
	return true


func _is_done() -> bool:
	return _way_at >= _way.size()


func _travel(delta: float) -> void:
	var here := global_position
	var wish := 0.0
	var turn := 0.0
	if not _is_done():
		var goal := _way[_way_at]
		var flat := Vector3(goal.x - here.x, 0.0, goal.z - here.z)
		while flat.length() < 0.22 + speed * 0.06:
			_way_at += 1
			if _is_done():
				break
			goal = _way[_way_at]
			flat = Vector3(goal.x - here.x, 0.0, goal.z - here.z)
		if not _is_done():
			turn = wrapf(atan2(-flat.x, -flat.z) - _yaw, -PI, PI)
			# Slower round a bend, and gently to a stop at the end.
			wish = maxf(_wanted_speed * minf(cos(turn) * 1.2, 1.0), minf(_wanted_speed * 0.22, TURNING_SPEED))
			var left := Vector2(_way[-1].x - here.x, _way[-1].z - here.z).length()
			wish = minf(wish, maxf(left * 2.4, 0.3))
	elif mood == Mood.FOLLOW or (mood == Mood.SIT and _look_goal.x != 0.0 and absf(_look_goal.x) > 1.0):
		# Sitting with a friend, it turns the rest of itself after its head.
		var to := wildlife.threat - here
		var off := wrapf(atan2(-to.x, -to.z) - _yaw, -PI, PI)
		turn = off * 0.6 if absf(off) > 0.6 and mood == Mood.FOLLOW else 0.0
	speed = move_toward(speed, wish, delta * (9.0 if mood == Mood.FLEE else 2.6))
	if speed < 0.02 and wish <= 0.0:
		speed = 0.0
	var limit := 7.5 if speed > 2.0 or mood == Mood.FLEE else 3.2
	_turning = lerpf(_turning, clampf(turn * 6.0, -limit, limit), 1.0 - exp(-delta * 12.0))
	_yaw = wrapf(_yaw + _turning * delta, -PI, PI)
	_place(here + Vector3(-sin(_yaw), 0.0, -cos(_yaw)) * speed * delta)


func _place(at: Vector3) -> void:
	var size := scale.x
	var height := floor_height(at)
	at.y = height if not is_inside_tree() or speed <= 0.0 else lerpf(global_position.y, height, 0.4)
	var facing := Basis(Vector3.UP, _yaw).scaled(Vector3.ONE * size)
	if is_inside_tree():
		global_transform = Transform3D(facing, at)
	else:
		transform = Transform3D(facing, at)


# --- Face and gestures ----------------------------------------------------------


func _express(delta: float) -> void:
	var here := global_position
	var is_still := speed < 0.08 and _is_done()
	var is_friendly := mood == Mood.FOLLOW
	var gap := here.distance_to(wildlife.threat)
	rig.sit = 1.0 if is_still and (mood == Mood.SIT or (is_friendly and gap < 3.0)) else 0.0
	rig.fear = 1.0 if mood == Mood.FLEE else 0.0
	rig.wag = (1.0 if is_friendly else 0.12) * (0.0 if mood == Mood.FLEE else 1.0)
	rig.nibble = 1.0 if species == &"rabbit" and mood == Mood.REST and is_still else 0.0
	_look_left -= delta
	if is_friendly or (gap < 7.0 and mood != Mood.FLEE and mood != Mood.WANDER):
		# Eyes meet: the player's face is about a metre and a half up.
		var to := wildlife.threat + Vector3.UP * 1.45 - (here + Vector3.UP * 0.45)
		var aside := wrapf(atan2(-to.x, -to.z) - _yaw, -PI, PI)
		_look_goal = Vector2(clampf(aside, -1.15, 1.15), clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.3, 0.55))
		if absf(aside) > 2.2:
			_look_goal = Vector2.ZERO
	elif _look_left <= 0.0:
		_look_left = _random.randf_range(0.8, 3.0)
		_look_goal = Vector2(_random.randf_range(-0.9, 0.9), _random.randf_range(-0.2, 0.25)) if is_still else Vector2.ZERO
	rig.look = _look_goal
	rig.tilt = sin(_until_blink * 0.7) * 0.16 if is_friendly and is_still else 0.0
	_until_blink -= delta
	_blink_left -= delta
	_smile_left -= delta
	if _until_blink <= 0.0:
		_until_blink = _random.randf_range(1.6, 5.0)
		_blink_left = 0.13
	var expression := 2.0 if _smile_left > 0.0 else (1.0 if _blink_left > 0.0 else 0.0)
	if expression != _expression:
		_expression = expression
		_face.set_instance_shader_parameter(&"expression", expression)
	_until_call -= delta
	if _until_call <= 0.0:
		_until_call = _random.randf_range(9.0, 24.0)
		if species != &"rabbit" and mood != Mood.FLEE:
			wildlife.speak(self, species, &"call", get_global_position)

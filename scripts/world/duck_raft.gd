class_name DuckRaft
extends WildlifeSwarm
## Ducks on a lake: they paddle about, dip for food, and splash away from swimmers.

const ROOM_RADIUS := 15.0
const LEAST_DEPTH := 0.45
const SPEED := 0.42
const ALARM_DISTANCE := 5.5
const ALARM_SPEED := 3.6
## How deep the middle of a floating duck sits, in metres above the surface.
const FLOATS := 0.004

const RING := preload("res://assets/animals/water_ring.res")

var is_ready: bool = false
var room: WaterRoom

var _spots := PackedVector3Array()
var _goals := PackedVector3Array()
var _yaws := PackedFloat32Array()
var _speeds := PackedFloat32Array()
var _timers := PackedFloat32Array()
var _dips := PackedFloat32Array()
var _looks := PackedFloat32Array()
var _alarms := PackedFloat32Array()
var _coats := PackedInt32Array()
var _clock: float = 0.0
var _middle: Vector3
var _until_call: float = 3.0
## Rings on the water, one round each duck: size, turn, and strength per instance.
var _rings := MultiMesh.new()


func start(home: Vector3, owner_node: Wildlife) -> void:
	setup(&"duck", owner_node.random.randi_range(3, 6), home, owner_node)
	custom_aabb = AABB(Vector3(-18, -3, -18), Vector3(36, 8, 36))
	room = WaterRoom.new(home, ROOM_RADIUS, LEAST_DEPTH)
	_middle = home
	_rings.transform_format = MultiMesh.TRANSFORM_3D
	_rings.use_custom_data = true
	_rings.mesh = RING
	_rings.instance_count = count()
	var drawn := MultiMeshInstance3D.new()
	drawn.multimesh = _rings
	drawn.custom_aabb = custom_aabb
	drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(drawn)
	visible = false


func center() -> Vector3:
	return _middle


func _process(delta: float) -> void:
	if not is_ready:
		if room.measure(self):
			_fill()
		return
	var time := due_time(delta)
	if time > 0.0:
		advance(time)


func _fill() -> void:
	if room.wet.size() < 20:
		wildlife.give_up(self)
		return
	var lead := room.random_place(random)
	for index in range(count()):
		var spot := lead + Vector3(cos(index * 2.4), 0.0, sin(index * 2.4)) * (0.9 + index * 0.3)
		_spots.append(spot if room.depth_at(spot.x, spot.z) > LEAST_DEPTH else lead)
		_goals.append(_spots[index])
		_yaws.append(random.randf() * TAU)
		_speeds.append(0.0)
		_timers.append(random.randf_range(0.5, 4.0))
		_dips.append(0.0)
		_looks.append(0.0)
		_alarms.append(0.0)
		# Pairs of a drake and a hen, and now and then a white one.
		_coats.append(2 if random.randf() < 0.15 else index % 2)
	is_ready = true
	visible = true
	advance(0.001)


func advance(delta: float) -> void:
	_clock += delta
	_until_call -= delta
	if _until_call <= 0.0:
		_until_call = random.randf_range(4.0, 11.0)
		_speak(&"call", random.randi() % _spots.size())
	var total := Vector3.ZERO
	var alarmed := wildlife.is_alarmed_at(_middle)
	for index in range(_spots.size()):
		_paddle(index, delta, alarmed)
		total += _spots[index]
	_middle = total / _spots.size()
	show_all()


func _paddle(index: int, delta: float, alarmed: bool) -> void:
	var spot := _spots[index]
	var from_threat := spot - wildlife.threat
	from_threat.y = 0.0
	if from_threat.length() < ALARM_DISTANCE or alarmed:
		if _alarms[index] <= 0.0:
			_speak(&"take_off", index)
		_alarms[index] = 1.4
		_dips[index] = 0.0
	_alarms[index] = maxf(_alarms[index] - delta, 0.0)
	var is_scared := _alarms[index] > 0.0
	_timers[index] -= delta
	_dips[index] = maxf(_dips[index] - delta, 0.0)
	var wish := _goals[index] - spot
	wish.y = 0.0
	if is_scared:
		wish = from_threat.normalized() * 4.0
	elif _timers[index] <= 0.0:
		_choose(index)
	# Ducks keep a body's length between them.
	for other in range(_spots.size()):
		var gap := spot - _spots[other]
		gap.y = 0.0
		if other != index and gap.length_squared() < 0.7:
			wish += gap.normalized() * 1.2 if gap.length_squared() > 0.0001 else Vector3(0.4, 0.0, index * 0.3)
	var speed := ALARM_SPEED if is_scared else (0.0 if _dips[index] > 0.0 else SPEED * clampf(wish.length(), 0.0, 1.0))
	var agility := 6.0 if is_scared else 1.4
	var look := spot + Vector3(-sin(_yaws[index]), 0.0, -cos(_yaws[index])) * (0.7 + _speeds[index] * 0.4)
	if room.depth_at(look.x, look.z) < LEAST_DEPTH * 0.6:
		wish = room.way_out(spot, _yaws[index], wildlife.threat, LEAST_DEPTH * 0.6) if is_scared else room.center - spot
		agility = 6.0
	var turn := 0.0
	if wish.length_squared() > 0.02 and _dips[index] <= 0.0:
		turn = clampf(wrapf(atan2(-wish.x, -wish.z) - _yaws[index], -PI, PI) * 2.0, -agility, agility)
	_yaws[index] += turn * delta
	_speeds[index] = lerpf(_speeds[index], speed, 1.0 - exp(-delta * (5.0 if is_scared else 1.5)))
	var next := spot + Vector3(-sin(_yaws[index]), 0.0, -cos(_yaws[index])) * _speeds[index] * delta
	next = room.slide(spot, next, LEAST_DEPTH * 0.5)
	if room.depth_at(next.x, next.z) < LEAST_DEPTH * 0.5:
		next = spot
		_yaws[index] += 2.5 * delta
	var rush := clampf((_speeds[index] - 1.0) / 1.5, 0.0, 1.0)
	var swell := sin(_clock * 1.7 + index * 1.9) * 0.008 + sin(_clock * 2.9 + spot.x) * 0.005
	next.y = room.at(next.x, next.z).x + FLOATS + swell + rush * 0.05
	_spots[index] = next
	# Tail up and head under: the whole duck tips over its breast.
	var dip := smoothstep(0.0, 0.5, _dips[index]) * smoothstep(0.0, 0.5, 4.0 - _dips[index]) if _dips[index] > 0.0 else 0.0
	var pitch := -dip * 1.35 + rush * 0.22 + sin(_clock * 2.1 + index) * 0.02
	var roll := sin(_clock * 1.3 + index * 2.3) * 0.03 - turn * 0.03
	var look_goal := sin(_clock * 0.31 + index * 2.7) * 0.8 * (1.0 - rush)
	_looks[index] = lerpf(_looks[index], signf(look_goal) * smoothstep(0.35, 0.5, absf(look_goal)) * 0.7, 1.0 - exp(-delta * 8.0))
	var facing := Basis.from_euler(Vector3(pitch, _yaws[index], roll))
	var wing := sin(_clock * 34.0 + index) * 0.9 * rush
	var nod := sin(_clock * 5.0 + index) * 0.05 * clampf(_speeds[index] * 3.0, 0.0, 1.0)
	var ring_at := Vector3(next.x, room.at(next.x, next.z).x + 0.012, next.z) - position
	_rings.set_instance_transform(index, Transform3D(Basis(Vector3.UP, _yaws[index]), ring_at))
	_rings.set_instance_custom_data(index, Color(index * 0.37, rush, clampf(_speeds[index] / SPEED, 0.0, 1.0), 1.0))
	place(index, facing, next, _coats[index], Color(wing, 1.0 - rush * 0.95, nod, _looks[index]))


func _speak(sound: StringName, index: int) -> void:
	wildlife.speak(self, species, sound, func() -> Vector3: return _spots[index])


func _choose(index: int) -> void:
	_timers[index] = random.randf_range(2.5, 7.0)
	if random.randf() < 0.3:
		_dips[index] = 4.0
		_timers[index] = 4.6
		_speak(&"splash", index)
		return
	# They drift together towards a new place, each a little apart.
	var found := room.random_place(random)
	if index > 0 and random.randf() < 0.7:
		found = _goals[0] + Vector3(random.randf_range(-1.8, 1.8), 0.0, random.randf_range(-1.8, 1.8))
	if room.depth_at(found.x, found.z) > LEAST_DEPTH and room.is_open(_spots[index], found):
		_goals[index] = found

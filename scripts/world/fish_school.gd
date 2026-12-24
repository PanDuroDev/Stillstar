class_name FishSchool
extends WildlifeSwarm
## Fish that follow a lead through their water, each in its own place, and scatter from
## whoever comes close. They never leave the water that WaterRoom measured.

## Species -> number, cruising speed, spread of the school, least depth, scale from and to.
const KINDS := {
	&"koi": {"count": Vector2i(4, 7), "speed": 0.55, "spread": 1.7, "depth": 0.75, "scale": Vector2(0.75, 1.15)},
	&"darter": {"count": Vector2i(12, 18), "speed": 1.1, "spread": 1.15, "depth": 0.5, "scale": Vector2(0.85, 1.25)},
	&"discus": {"count": Vector2i(5, 9), "speed": 0.7, "spread": 1.4, "depth": 0.9, "scale": Vector2(0.8, 1.2)},
}
const ROOM_RADIUS := 13.0
const ALARM_DISTANCE := 3.4
const ALARM_SPEED := 4.2

## Fish are drawn once their water is known.
var is_ready: bool = false
var room: WaterRoom

var _kind: Dictionary
var _lead: Vector3
var _goal: Vector3
var _lead_speed: float = 1.0
var _spots := PackedVector3Array()
var _yaws := PackedFloat32Array()
var _speeds := PackedFloat32Array()
var _phases := PackedFloat32Array()
var _bends := PackedFloat32Array()
var _slots := PackedVector3Array()
var _scales := PackedFloat32Array()
var _coats := PackedInt32Array()
var _alarm: float = 0.0
var _clock: float = 0.0


func start(kind: StringName, home: Vector3, owner_node: Wildlife) -> void:
	_kind = KINDS[kind]
	var range_of: Vector2i = _kind["count"]
	setup(kind, owner_node.random.randi_range(range_of.x, range_of.y), home, owner_node)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-16, -14, -16), Vector3(32, 16, 32))
	room = WaterRoom.new(home, ROOM_RADIUS, _kind["depth"])
	visible = false


func center() -> Vector3:
	return _lead if is_ready else global_position


func _process(delta: float) -> void:
	if not is_ready:
		if room.measure(self):
			_fill()
		return
	var time := due_time(delta)
	if time > 0.0:
		advance(time)


func _fill() -> void:
	if room.wet.size() < 27:
		wildlife.give_up(self)
		return
	_lead = room.random_place(random)
	_goal = _lead
	var coats: int = multimesh.mesh.get_meta(&"coats")
	# A darter school is of one colour; pond fish are a mixed lot.
	var shared := random.randi() % coats
	for index in range(count()):
		var angle := random.randf() * TAU
		var away := sqrt(random.randf()) * float(_kind["spread"])
		_slots.append(Vector3(cos(angle) * away, random.randf_range(0.0, 1.0), sin(angle) * away * 1.4))
		var spot := _lead + Vector3(_slots[index].x, 0.0, _slots[index].z)
		if room.depth_at(spot.x, spot.z) < float(_kind["depth"]):
			spot = _lead
		_spots.append(spot + Vector3.DOWN * 0.35)
		_yaws.append(random.randf() * TAU)
		_speeds.append(_kind["speed"])
		_phases.append(random.randf() * TAU)
		_bends.append(0.0)
		var scales: Vector2 = _kind["scale"]
		_scales.append(random.randf_range(scales.x, scales.y))
		_coats.append(shared if species == &"darter" else random.randi() % coats)
	is_ready = true
	visible = true
	advance(0.001)


func advance(delta: float) -> void:
	_clock += delta
	_move_lead(delta)
	var threat := wildlife.threat
	var cruise: float = _kind["speed"]
	var least: float = _kind["depth"]
	var ahead := Basis(Vector3.UP, atan2(_lead.x - _goal.x, _lead.z - _goal.z)) if _lead.distance_squared_to(_goal) > 0.01 else Basis.IDENTITY
	var body: float = multimesh.mesh.get_meta(&"body_length")
	var is_close := threat.distance_squared_to(_lead) < 200.0
	_alarm = maxf(_alarm - delta, 0.0)
	for index in range(_spots.size()):
		var spot := _spots[index]
		var slot := _slots[index]
		var drift := sin(_clock * 0.37 + index * 2.1) * 0.35
		var wish := _lead + ahead * Vector3(slot.x + drift, 0.0, slot.z) - spot
		wish.y = 0.0
		var gap := wish.length()
		var speed := cruise * clampf(0.45 + gap * 0.8, 0.45, 2.2)
		var agility := 2.2
		if is_close:
			var from_threat := spot - threat
			var distance := from_threat.length()
			if distance < ALARM_DISTANCE:
				if _alarm <= 0.0:
					# The first that starts is the one that is heard.
					wildlife.speak(self, species, &"splash", func() -> Vector3: return _spots[index])
				_alarm = 1.6
				from_threat.y = 0.0
				wish = from_threat.normalized() * 3.0
				speed = ALARM_SPEED * (1.2 - distance / ALARM_DISTANCE * 0.5) * _scales[index]
				agility = 9.0
		# Shallow water turns a fish back towards the middle of its room.
		var look := spot + Vector3(-sin(_yaws[index]), 0.0, -cos(_yaws[index])) * (0.6 + _speeds[index] * 0.35)
		if room.depth_at(look.x, look.z) < least:
			if _alarm > 0.0:
				wish = room.way_out(spot, _yaws[index], threat, least)
			else:
				var middle := _lead - spot
				middle.y = 0.0
				wish = wish.normalized() * 0.4 + middle.normalized()
			agility = maxf(agility, 5.0)
		var turn := 0.0
		if wish.length_squared() > 0.0025:
			turn = clampf(wrapf(atan2(-wish.x, -wish.z) - _yaws[index], -PI, PI) * 2.0, -agility, agility)
		_yaws[index] += turn * delta
		_speeds[index] = lerpf(_speeds[index], speed, 1.0 - exp(-delta * (7.0 if speed > _speeds[index] else 1.6)))
		var heading := Vector3(-sin(_yaws[index]), 0.0, -cos(_yaws[index]))
		var next := spot + heading * _speeds[index] * delta
		next = room.slide(spot, next, least * 0.8)
		var water := room.at(next.x, next.z)
		if water.x - water.y < least * 0.8:
			next = spot
			water = room.at(spot.x, spot.z)
			# Its turn towards open water goes on; it only needs a push when it saw none.
			if room.depth_at(look.x, look.z) >= least:
				_yaws[index] += 3.0 * delta
		# Near enough to the surface to be seen from the bank, and never through it.
		var top := water.x - 0.2 * _scales[index] - body * 0.12
		var bottom := minf(water.y + 0.24, top)
		var wanted := clampf(top - slot.y * 0.55 - (0.5 if _alarm > 0.0 else 0.0), bottom, top)
		next.y = clampf(lerpf(spot.y, wanted, 1.0 - exp(-delta * 1.2)), bottom, top)
		var climb := (next.y - spot.y) / maxf(delta * maxf(_speeds[index], 0.3), 0.0001)
		_spots[index] = next
		_bends[index] = lerpf(_bends[index], clampf(-turn * 0.32, -0.9, 0.9), 1.0 - exp(-delta * 6.0))
		_phases[index] = fmod(_phases[index] + delta * (3.0 + _speeds[index] / (body * _scales[index]) * 3.4), TAU * 2.0)
		var strength := clampf(0.35 + _speeds[index] / cruise * 0.4, 0.4, 1.5)
		var facing := Basis.from_euler(Vector3(clampf(climb, -0.5, 0.5), _yaws[index], 0.0)).scaled_local(Vector3.ONE * _scales[index])
		var pose := Color(_phases[index], strength, _bends[index], 0.45 if _speeds[index] < cruise else 0.0)
		place(index, facing, next, _coats[index], pose)
	show_all()


func _move_lead(delta: float) -> void:
	if _lead.distance_to(_goal) < 0.8:
		# A few tries for an open swim; otherwise the school idles where it is.
		for _attempt in range(4):
			var found := room.random_place(random)
			if found.distance_to(_lead) > 3.0 and room.is_open(_lead, found):
				_goal = found
				_lead_speed = random.randf_range(0.6, 1.1)
				break
	if _alarm > 0.0:
		return
	_lead = _lead.move_toward(_goal, float(_kind["speed"]) * _lead_speed * delta)

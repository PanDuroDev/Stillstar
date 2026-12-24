extends RefCounted
## Lays out one camp of the Masked: what stands where, and where enemies may appear. Places are
## from the middle of the camp, with the gate towards +Z. tools/build_places.gd builds it.

## Metres kept free around the way from the gate to the middle.
const LANE := 3.2
const FORT_HALF := 44.0
const WALL := 8.0

## Model -> transforms.
var things: Dictionary[String, Array] = {}
## Where enemies stand: the leader's own place first, then guards, then the others.
var points := PackedVector3Array()

var _rng := RandomNumberGenerator.new()
var _radius: float
var _setting: String
## Circles that are taken, as x, z, and radius.
var _taken: Array[Vector3] = []


func _init(size: String, setting: String, radius: float, number: int) -> void:
	_rng.seed = number * 77 + 5
	_radius = radius
	_setting = setting
	match size:
		"stronghold": _stronghold()
		"fort": _fort()
		"camp": _camp()
		_: _outpost()


func _put(model: String, x: float, z: float, turn := 0.0, size := 1.0, y := 0.0) -> void:
	if not things.has(model):
		things[model] = []
	things[model].append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), Vector3(x, y, z)))


func _stand(x: float, z: float, y := 0.0) -> void:
	points.append(Vector3(x, y + 0.05, z))


## A free spot for something of a size, between two distances from the middle.
func _find(room: float, near: float, far: float) -> Vector2:
	for _attempt in range(300):
		var spot := Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(near, far)
		if absf(spot.x) < LANE + room and spot.y > 0.0:
			continue
		if _taken.all(func(other: Vector3) -> bool: return spot.distance_to(Vector2(other.x, other.y)) > other.z + room + 1.2):
			_taken.append(Vector3(spot.x, spot.y, room))
			return spot
	return Vector2.INF


## Puts a thing on a free spot with its front to the middle.
func _settle(model: String, room: float, near: float, far: float) -> Vector2:
	var spot := _find(room, near, far)
	if spot.is_finite():
		_put(model, spot.x, spot.y, atan2(-spot.x, -spot.y) + _rng.randf_range(-0.2, 0.2))
	return spot


func _home_of(kind: int) -> String:
	match _setting:
		"snow", "forest": return ["camp_hut_a", "camp_hut_b"][kind % 2]
		"desert": return ["tent_a", "camp_hut_b", "tent_c"][kind % 3]
	return ["camp_hut_b", "tent_b", "camp_hut_a"][kind % 3]


func _hearth() -> void:
	_put("camp_fire", 0.0, 0.0, _rng.randf() * TAU)
	_taken.append(Vector3(0.0, 0.0, 3.4))
	for angle: float in [0.6, 2.7, 4.6]:
		_stand(cos(angle) * 4.4, sin(angle) * 4.4)


func _homes(count: int, near: float, far: float) -> void:
	for index in range(count):
		var model := _home_of(index)
		var spot := _settle(model, 4.6 if model.begins_with("camp_hut") else 3.2, near, far)
		if spot.is_finite():
			var front := spot - spot.normalized() * 5.8
			_stand(front.x, front.y)


func _clutter(count: int, near: float, far: float) -> void:
	var small := ["crates_a", "crates_b", "weapon_rack", "crates_b", "dummy", "camp_table", "barricade"]
	for index in range(count):
		_settle(small[index % small.size()], 1.7, near, far)


func _tower(angle: float, out: float) -> void:
	var spot := Vector2(cos(angle), sin(angle)) * out
	_put("watchtower", spot.x, spot.y, atan2(-spot.x, -spot.y))
	_taken.append(Vector3(spot.x, spot.y, 3.0))
	# The stairs reach 7 m towards the middle.
	var foot := spot - spot.normalized() * 6.0
	_taken.append(Vector3(foot.x, foot.y, 3.0))
	_stand(spot.x, spot.y, 5.0)


## Logs around the camp from one angle to another; 90 degrees is the gate.
func _palisade(reach: float, from: float, to: float) -> void:
	var pieces := int(reach * (to - from) / 3.95)
	for index in range(pieces):
		var angle := from + (index + 0.5) * (to - from) / pieces
		_put(["palisade_a", "palisade_b"][_rng.randi() % 2], cos(angle) * reach, sin(angle) * reach, PI * 0.5 - angle)


func _gate(out: float) -> void:
	_put("camp_gate", 0.0, out)
	for side: float in [-1.0, 1.0]:
		_put("camp_banner", side * 5.4, out + 1.6)
		_stand(side * 2.2, out + 2.6)


func _outpost() -> void:
	_hearth()
	_tower(_rng.randf_range(3.6, 5.8), _radius * 0.62)
	_homes(2, 9.0, _radius * 0.72)
	for angle: float in [0.95, 1.35, 1.8, 2.2, 3.4, 5.9]:
		_put("barricade", cos(angle) * _radius * 0.86, sin(angle) * _radius * 0.86, PI * 0.5 - angle)
	_put("camp_banner", 4.4, _radius * 0.55)
	_clutter(4, 6.0, _radius * 0.75)


func _camp() -> void:
	var reach := _radius * 0.88
	_gate(reach)
	var opening := 4.1 / reach
	_palisade(reach, PI * 0.5 + opening, PI * 1.22)
	_palisade(reach, -PI * 0.22, PI * 0.5 - opening)
	for angle: float in [3.95, 4.35, 5.1, 5.45]:
		_put("barricade", cos(angle) * reach, sin(angle) * reach, PI * 0.5 - angle)
	_hearth()
	_tower(PI * 1.5 + _rng.randf_range(-0.4, 0.4), _radius * 0.62)
	_homes(4, 11.0, _radius * 0.7)
	_clutter(8, 7.0, _radius * 0.76)
	for side: float in [-1.0, 1.0]:
		_put("brazier", side * 4.0, reach - 6.0)


func _fort() -> void:
	var reach := _radius * 0.9
	_gate(reach)
	var opening := 4.1 / reach
	# A gap at the back, behind barricades, lets those who sneak come in too.
	_palisade(reach, PI * 0.5 + opening, PI * 1.5 - 0.09)
	_palisade(reach, -PI * 0.5 + 0.09, PI * 0.5 - opening)
	_put("barricade", 0.0, -reach + 4.0)
	_put("barracks", 0.0, -_radius * 0.42)
	_taken.append(Vector3(0.0, -_radius * 0.42, 8.4))
	_stand(0.0, -_radius * 0.42 + 6.4)
	_stand(3.0, -_radius * 0.42 + 0.6, 0.12)
	_hearth()
	_tower(0.62, _radius * 0.68)
	_tower(PI - 0.62, _radius * 0.68)
	_homes(5, 13.0, _radius * 0.76)
	_clutter(14, 7.0, _radius * 0.8)
	for side: float in [-1.0, 1.0]:
		_put("brazier", side * 4.0, reach - 6.0)
		_put("brazier", side * 4.0, 9.0)
		_put("camp_banner", side * 6.6, -_radius * 0.42 + 5.6)


func _stronghold() -> void:
	var half := FORT_HALF
	var pieces := int(half * 2.0 / WALL)
	for side in range(4):
		for index in range(pieces):
			var along := -half + (index + 0.5) * WALL
			# The front leaves room for the gate and its two towers.
			if side == 0 and absf(along) < 11.5:
				continue
			var turn := side * PI * 0.5
			var at := Vector3(along, 0.0, half).rotated(Vector3.UP, turn)
			_put("fort_wall", at.x, at.z, turn)
	for x: float in [-half, half]:
		for z: float in [-half, half]:
			_put("fort_tower", x, z)
	_put("fort_gate", 0.0, half)
	for side: float in [-1.0, 1.0]:
		# Short pieces close the wall beside the gate.
		_put("fort_wall", side * 8.4, half - 0.05, 0.0)
		_put("fort_stairs", side * (half - 1.6), 6.0, side * PI * 0.5 + PI)
		for z: float in [half + 7.0, half + 13.0, 27.0, 17.0, 7.0]:
			_put("leader_banner", side * 5.0, z)
		for z: float in [half + 4.0, 22.0, 12.0]:
			_put("brazier", side * 4.4, z)
		_taken.append(Vector3(side * 34.0, 6.0, 7.0))
	_put("fort_hall", 0.0, -19.0)
	_taken.append(Vector3(0.0, -10.0, 17.0))
	_taken.append(Vector3(0.0, -27.0, 17.0))
	# Sovra before her throne, her guards at the columns, and the troopers in the yard.
	_stand(0.0, -28.2, 1.3)
	for side: float in [-1.0, 1.0]:
		_stand(side * 2.8, -23.0, 0.3)
	for side: float in [-1.0, 1.0]:
		_stand(side * 2.4, half + 4.0)
		_put("barracks", side * 27.0, 24.0, side * -PI * 0.5)
		_taken.append(Vector3(side * 27.0, 24.0, 8.4))
		_stand(side * 21.0, 24.0)
		_put("camp_hut_a", side * 32.0, -30.0, side * -PI * 0.5)
		_taken.append(Vector3(side * 32.0, -30.0, 5.0))
		_stand(side * 26.0, -30.0)
	_clutter(20, 16.0, 38.0)
	for spot: Vector2 in [Vector2(-8, 16), Vector2(8, 16), Vector2(-10, 4), Vector2(10, 4), Vector2(0, 26), Vector2(-24, 0), Vector2(24, 0)]:
		_stand(spot.x, spot.y)

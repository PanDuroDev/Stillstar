extends RefCounted
## Lays out one camp of the Masked: what stands where, and what enemies need to know about it.
## Places are from the middle of the camp, with the main gate towards +Z. tools/build_places.gd
## builds it. docs/world_places.md explains the data.

## Metres kept free to each side of the way from a gate inwards.
const LANE := 3.2
const FORT_HALF := 44.0
const WALL := 8.0
## From the middle of a gate to where the wall goes on.
const GATE_SIDE := 3.45
## The walk inside the wall keeps clear of a leaf that swings inwards.
const WALK_INSIDE := 3.5
const WALK_OUTSIDE := 5.6
const WALK_HALF := 0.9
const WALK_POINTS := 12
## Setting -> pieces of wall, the gate, and the low cover that its people would build.
const STYLES := {
	"desert": [["camp_wall_clay_a", "camp_wall_clay_b"], "camp_gate_clay", "cover_bags"],
	"snow": [["camp_wall_ice_a", "camp_wall_ice_b"], "camp_gate_ice", "cover_snow"],
	"coast": [["camp_wall_drift_a", "camp_wall_drift_b"], "camp_gate_drift", "cover_bags"],
	"forest": [["palisade_a", "palisade_b"], "camp_gate", "log_pile"],
	"green": [["palisade_a", "palisade_b"], "camp_gate", "log_pile"],
}
## Model -> height, width, and half its depth, for what one can hide behind.
const COVERS := {
	"cover_wall": [1.3, 2.7, 0.25], "cover_bags": [1.1, 3.0, 0.35], "cover_snow": [1.1, 3.0, 0.35], "log_pile": [1.25, 3.0, 0.75],
	"supply_cart": [1.8, 2.9, 1.1],
}

## Model -> transforms.
var things: Dictionary[String, Array] = {}
## Where enemies stand: the leader's own place first, then guards, then the others.
var points := PackedVector3Array()
## For each point its duty and where one looks from it.
var posts: Array[Dictionary] = []
var gates: Array[Dictionary] = []
var cover: Array[Dictionary] = []
var patrol := PackedVector3Array()
var rounds := PackedVector3Array()

var _rng := RandomNumberGenerator.new()
var _radius: float
var _setting: String
var _number: int
## Circles that are taken, as x, z, and radius.
var _taken: Array[Vector3] = []
## Ways that stay free: from, to, and half the width.
var _ways: Array[Array] = []


func _init(size: String, setting: String, radius: float, number: int) -> void:
	_rng.seed = number * 77 + 5
	_radius = radius
	_setting = setting
	_number = number
	match size:
		"stronghold": _stronghold()
		"fort": _fort()
		"camp": _camp()
		_: _outpost()
	posts[0]["duty"] = &"leader"


func _put(model: String, x: float, z: float, turn := 0.0, size := 1.0, y := 0.0) -> void:
	if not things.has(model):
		things[model] = []
	things[model].append(Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), Vector3(x, y, z)))


## Without a direction one looks away from the middle.
func _stand(x: float, z: float, y := 0.0, duty := &"yard", look := Vector3.ZERO) -> void:
	points.append(Vector3(x, y + 0.05, z))
	if look.is_zero_approx():
		look = Vector3(x, 0.0, z)
	posts.append({"point": points[-1], "look": look.normalized(), "duty": duty})
	_taken.append(Vector3(x, z, 0.6))


## A free spot for something of a size, between two distances from the middle.
func _find(room: float, near: float, far: float) -> Vector2:
	for _attempt in range(600):
		var spot := Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(near, far)
		if _is_free(spot, room):
			_taken.append(Vector3(spot.x, spot.y, room))
			return spot
	return Vector2.INF


func _is_free(spot: Vector2, room: float) -> bool:
	for way in _ways:
		if Geometry2D.get_closest_point_to_segment(spot, way[0], way[1]).distance_to(spot) < room + way[2]:
			return false
	return _taken.all(func(other: Vector3) -> bool: return spot.distance_to(Vector2(other.x, other.y)) > other.z + room + 1.2)


## Puts a thing on a free spot with its front to the middle.
func _settle(model: String, room: float, near: float, far: float) -> Vector2:
	var spot := _find(room, near, far)
	if spot.is_finite():
		_put(model, spot.x, spot.y, atan2(-spot.x, -spot.y) + _rng.randf_range(-0.2, 0.2))
	return spot


## A gate in the wall at an angle, with what its state needs, and free ground before and behind it.
func _gate(angle: float, reach: float, state: StringName, model := "", door := "door_camp", width := 5.0) -> void:
	var out := Vector2.from_angle(angle)
	var at := out * reach
	var turn := PI * 0.5 - angle
	if not model.is_empty():
		_put(model, at.x, at.y, turn)
	if state == &"door":
		_put(door, at.x, at.y, turn)
	elif state == &"broken":
		_put("gate_wreck", at.x, at.y, turn)
	gates.append({"point": Vector3(at.x, 0.0, at.y), "out": Vector3(out.x, 0.0, out.y), "width": width, "state": state})
	# The main way leads up to the logs around the fire, the others into the yard.
	_ways.append([at, out * (4.0 if gates.size() == 1 else reach * 0.35), LANE])


## Two guards before the main gate, with their banners and a roofed stand.
func _guards(reach: float) -> void:
	for side: float in [-1.0, 1.0]:
		_put("camp_banner", side * 5.2, reach + 1.6)
		_stand(side * 2.9, reach + 2.6, 0.0, &"gate", Vector3.BACK)
	_put("guard_post", 7.6 * (1.0 if _number % 2 == 0 else -1.0), reach + 1.5)


## The wall from gate to gate all the way around.
func _wall(reach: float) -> void:
	var angles: Array[float] = []
	for gate in gates:
		angles.append(fposmod(atan2(gate["point"].z, gate["point"].x), TAU))
	angles.sort()
	var pieces: Array = STYLES[_setting][0]
	var opening := GATE_SIDE / reach
	for index in range(angles.size()):
		var from := angles[index] + opening
		var to := (angles[index + 1] if index + 1 < angles.size() else angles[0] + TAU) - opening
		# Rather a little overlap than a crack that somebody gets stuck in.
		var count := ceili(reach * (to - from) / 4.0)
		for piece in range(count):
			var angle := from + (piece + 0.5) * (to - from) / count
			_put(pieces[_rng.randi() % 2], cos(angle) * reach, sin(angle) * reach, PI * 0.5 - angle)


## The walks of the patrols, along the inside of the wall and around the outside.
func _walks(reach: float) -> void:
	for index in range(WALK_POINTS):
		var angle := TAU * (index + 0.5) / WALK_POINTS
		var out := Vector3(cos(angle), 0.0, sin(angle))
		patrol.append(out * (reach - WALK_INSIDE))
		rounds.append(out * (reach + WALK_OUTSIDE))
	_keep_walk_free()


func _keep_walk_free() -> void:
	for index in range(patrol.size()):
		var from := patrol[index]
		var to := patrol[(index + 1) % patrol.size()]
		_ways.append([Vector2(from.x, from.z), Vector2(to.x, to.z), WALK_HALF])


## Something to fight behind. `out` is where the shots come from.
func _cover(model: String, spot: Vector2, out: Vector2) -> void:
	var facts: Array = COVERS[model]
	# A cart gives cover with its side.
	_put(model, spot.x, spot.y, atan2(out.x, out.y) + (PI * 0.5 if model == "supply_cart" else 0.0))
	var behind := spot - out * (float(facts[2]) + 0.6)
	cover.append({"point": Vector3(behind.x, 0.05, behind.y), "to": Vector3(out.x, 0.0, out.y), "high": facts[0], "wide": facts[1]})
	_taken.append(Vector3(spot.x, spot.y, 2.0))


## Cover to both sides of the way in behind every gate, then more in the yard.
func _covers(more: int, near: float, far: float) -> void:
	var low: String = STYLES[_setting][2]
	for gate in gates:
		var out := Vector2(gate["out"].x, gate["out"].z)
		var middle := Vector2(gate["point"].x, gate["point"].z) - out * 8.0
		for side: float in [-1.0, 1.0]:
			var spot := middle + out.orthogonal() * side * 5.6
			if _is_free(spot, 1.6):
				_cover("cover_wall" if side > 0.0 else low, spot, out)
	for index in range(more):
		var spot := _find(1.9, near, far)
		if spot.is_finite():
			_cover([low, "cover_wall", "supply_cart"][index % 3], spot, spot.normalized())


func _home_of(kind: int) -> String:
	match _setting:
		"snow", "forest": return ["camp_hut_a", "camp_hut_b"][kind % 2]
		"desert": return ["tent_a", "camp_hut_b", "tent_c"][kind % 3]
	return ["camp_hut_b", "tent_b", "camp_hut_a"][kind % 3]


func _hearth() -> void:
	_put("camp_fire", 0.0, 0.0, _rng.randf() * TAU)
	_taken.append(Vector3(0.0, 0.0, 3.4))
	for angle: float in [0.6, 2.7, 4.6]:
		_stand(cos(angle) * 4.4, sin(angle) * 4.4, 0.0, &"leader" if points.is_empty() else &"hearth")


func _homes(count: int, near: float, far: float) -> void:
	for index in range(count):
		var model := _home_of(index)
		var room := 4.6 if model.begins_with("camp_hut") else 3.2
		for _attempt in range(40):
			var spot := _find(room, near, far)
			if not spot.is_finite():
				break
			var front := spot - spot.normalized() * 5.8
			if _taken.all(func(other: Vector3) -> bool: return front.distance_to(Vector2(other.x, other.y)) > other.z + 1.0):
				_put(model, spot.x, spot.y, atan2(-spot.x, -spot.y))
				_stand(front.x, front.y, 0.0, &"home")
				break
			_taken.pop_back()


func _clutter(count: int, near: float, far: float) -> void:
	var small := ["crates_a", "crates_b", "weapon_rack", "crates_b", "dummy", "camp_table", "crates_a"]
	for index in range(count):
		_settle(small[index % small.size()], 1.7, near, far)


func _tower(angle: float, out: float) -> void:
	var spot := Vector2(cos(angle), sin(angle)) * out
	_put("watchtower", spot.x, spot.y, atan2(-spot.x, -spot.y))
	_taken.append(Vector3(spot.x, spot.y, 3.0))
	# The stairs reach 7 m towards the middle.
	var foot := spot - spot.normalized() * 6.0
	_taken.append(Vector3(foot.x, foot.y, 3.0))
	_stand(spot.x, spot.y, 5.0, &"tower")


func _outpost() -> void:
	var reach := _radius * 0.92
	_gate(PI * 0.5, reach, &"open", STYLES[_setting][1])
	_gate(PI * [1.12, 1.88, 1.0][_number % 3], reach, &"broken")
	_walks(reach)
	_hearth()
	_tower(PI * 1.5 + _rng.randf_range(-0.25, 0.25), _radius * 0.6)
	_wall(reach)
	_put("camp_banner", 5.2, reach + 1.6)
	_covers(1, 6.5, _radius * 0.7)
	_homes(2, 9.0, _radius * 0.66)
	_clutter(3, 6.0, _radius * 0.72)


func _camp() -> void:
	var reach := _radius * 0.88
	_gate(PI * 0.5, reach, &"door" if _number % 2 == 0 else &"open", STYLES[_setting][1])
	_gate(PI * [1.08, 1.92][_number % 2], reach, &"broken", STYLES[_setting][1])
	_guards(reach)
	_walks(reach)
	_hearth()
	_tower(PI * 1.5 + _rng.randf_range(-0.3, 0.3), _radius * 0.62)
	_wall(reach)
	for side: float in [-1.0, 1.0]:
		_put("brazier", side * 4.0, reach - 6.0)
	_covers(2, 8.0, _radius * 0.7)
	_homes(4, 11.0, _radius * 0.7)
	_clutter(7, 7.0, _radius * 0.76)


func _fort() -> void:
	var reach := _radius * 0.9
	_gate(PI * 0.5, reach, &"door", STYLES[_setting][1])
	_gate(PI * 1.5, reach, &"broken", STYLES[_setting][1])
	_gate(PI * [1.06, 1.94][_number % 2], reach, &"door", STYLES[_setting][1])
	_guards(reach)
	_walks(reach)
	_wall(reach)
	_put("barracks", 0.0, -_radius * 0.42)
	_taken.append(Vector3(0.0, -_radius * 0.42, 8.4))
	_stand(0.0, -_radius * 0.42 + 6.4, 0.0, &"home", Vector3.BACK)
	_stand(3.0, -_radius * 0.42 + 0.6, 0.12, &"home", Vector3.BACK)
	_hearth()
	_tower(0.62, _radius * 0.68)
	_tower(PI - 0.62, _radius * 0.68)
	for side: float in [-1.0, 1.0]:
		_put("brazier", side * 4.0, reach - 6.0)
		_put("brazier", side * 4.0, 9.0)
		_put("camp_banner", side * 6.6, -_radius * 0.42 + 5.6)
	_covers(4, 9.0, _radius * 0.74)
	_homes(5, 13.0, _radius * 0.76)
	_clutter(12, 7.0, _radius * 0.8)


func _stronghold() -> void:
	var half := FORT_HALF
	var pieces := int(half * 2.0 / WALL)
	for side in range(4):
		for index in range(pieces):
			var along := -half + (index + 0.5) * WALL
			# The front leaves room for the gate and its two towers.
			if side == 0 and absf(along) < 11.5:
				continue
			# Behind the hall a smaller gate takes the place of one piece.
			if side == 2 and absf(along) < 1.0:
				continue
			var turn := side * PI * 0.5
			var at := Vector3(along, 0.0, half).rotated(Vector3.UP, turn)
			_put("fort_wall", at.x, at.z, turn)
	for x: float in [-half, half]:
		for z: float in [-half, half]:
			_put("fort_tower", x, z)
	_gate(PI * 0.5, half, &"door", "fort_gate", "door_fort", 6.0)
	_gate(PI * 1.5, half, &"door", "camp_gate")
	for side: float in [-1.0, 1.0]:
		_put("fort_wall", side * 7.45, -half + 0.05, PI)
	for corner: Vector2 in [Vector2(-17, 34), Vector2(17, 34), Vector2(17, -38), Vector2(-17, -38)]:
		patrol.append(Vector3(corner.x, 0.0, corner.y))
	for corner: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		rounds.append(Vector3(corner.x, 0.0, corner.y) * (half + 10.0))
	_keep_walk_free()
	for side: float in [-1.0, 1.0]:
		# Short pieces close the wall beside the gate.
		_put("fort_wall", side * 8.4, half - 0.05, 0.0)
		_put("fort_stairs", side * (half - 9.4), 6.0, side * PI * 0.5 + PI)
		for z: float in [half + 7.0, half + 13.0, 27.0, 17.0, 7.0]:
			_put("leader_banner", side * 5.0, z)
		for z: float in [half + 4.0, 22.0, 12.0]:
			_put("brazier", side * 4.4, z)
		_taken.append(Vector3(side * 34.0, 6.0, 7.0))
	_put("fort_hall", 0.0, -19.0)
	_taken.append(Vector3(0.0, -10.0, 17.0))
	_taken.append(Vector3(0.0, -27.0, 17.0))
	# Sovra before her throne, her guards at the columns, and the troopers in the yard.
	_stand(0.0, -28.2, 1.3, &"leader", Vector3.BACK)
	for side: float in [-1.0, 1.0]:
		_stand(side * 2.8, -23.0, 0.3, &"hearth", Vector3.BACK)
	for side: float in [-1.0, 1.0]:
		_stand(side * 2.4, half + 4.0, 0.0, &"gate", Vector3.BACK)
		_put("barracks", side * 27.0, 24.0, side * -PI * 0.5)
		_taken.append(Vector3(side * 27.0, 24.0, 8.4))
		_stand(side * 21.0, 24.0, 0.0, &"home")
		_put("camp_hut_a", side * 32.0, -30.0, side * -PI * 0.5)
		_taken.append(Vector3(side * 32.0, -30.0, 5.0))
		_stand(side * 26.0, -30.0, 0.0, &"home")
	for spot: Vector2 in [Vector2(-8, 16), Vector2(8, 16), Vector2(-10, 4), Vector2(10, 4), Vector2(0, 26), Vector2(-24, 0), Vector2(24, 0)]:
		_stand(spot.x, spot.y)
	_covers(8, 14.0, 36.0)
	_clutter(18, 16.0, 38.0)

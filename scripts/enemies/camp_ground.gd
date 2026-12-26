class_name CampGround
extends RefCounted
## What the people of a camp know about it: its gates, the round they walk, what gives cover,
## and what each post watches. Made from a place of WorldPlaces; any of these may be missing.

## Points this far before and behind a gate are free.
const GATE_STEP := 3.0
const NEAR := 1.0
## Duties that are not left for a stroll.
const SENTRIES: Array[StringName] = [&"leader", &"gate", &"tower"]

var middle: Vector3
var radius: float
var gates: Array = []
var posts: Array = []
var patrol := PackedVector3Array()
var cover: Array = []


## Null for a place that tells nothing more than its points.
static func of_place(place: Dictionary) -> CampGround:
	if place.is_empty():
		return null
	var ground := CampGround.new()
	ground.middle = place["point"]
	ground.radius = place["radius"]
	ground.gates = place.get("gates", [])
	ground.posts = place.get("posts", [])
	ground.patrol = place.get("patrol", PackedVector3Array())
	ground.cover = place.get("cover", [])
	return ground


func is_sentry(post: int) -> bool:
	return post < posts.size() and posts[post].get("duty", &"") in SENTRIES


## The way a post looks, or zero.
func look_of(post: int) -> Vector3:
	return posts[post].get("look", Vector3.ZERO) if post < posts.size() else Vector3.ZERO


## The corner of the round after the nearest one, or INF.
func next_corner(from: Vector3) -> Vector3:
	var nearest := -1
	for index in range(patrol.size()):
		if nearest < 0 or patrol[index].distance_squared_to(from) < patrol[nearest].distance_squared_to(from):
			nearest = index
	return patrol[(nearest + 1) % patrol.size()] if nearest >= 0 else Vector3.INF


## Where to walk now to get to a place: through a gate when the walls lie between the two.
func way_to(from: Vector3, to: Vector3) -> Vector3:
	if gates.is_empty() or _is_inside(from) == _is_inside(to):
		return to
	var best: Dictionary = {}
	var shortest := INF
	for gate: Dictionary in gates:
		var length := from.distance_to(gate["point"]) + to.distance_to(gate["point"])
		if length < shortest:
			shortest = length
			best = gate
	var out: Vector3 = best["out"]
	var side := -1.0 if _is_inside(from) else 1.0
	var before: Vector3 = best["point"] + out * GATE_STEP * side
	var gap := from - (best["point"] as Vector3)
	gap.y = 0.0
	var is_in_passage := absf(gap.dot(out)) < GATE_STEP + NEAR and absf(gap.dot(out.cross(Vector3.UP))) < float(best.get("width", GATE_STEP)) * 0.5
	return best["point"] - out * GATE_STEP * side if is_in_passage else before


func _is_inside(point: Vector3) -> bool:
	return Vector2(point.x - middle.x, point.z - middle.z).length() < radius


## The nearest known cover within reach that shelters from a threat, or INF.
func cover_from(from: Vector3, threat: Vector3, reach: float) -> Vector3:
	var best := Vector3.INF
	for one: Dictionary in cover:
		var place: Vector3 = one["point"]
		if place.distance_to(from) < minf(reach, best.distance_to(from)) and place.direction_to(threat).dot(one["to"]) > 0.6:
			best = place
	return best

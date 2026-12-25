class_name Ledge
extends RefCounted
## An edge in front of a body, with a flat place on top of it.

const WORLD_MASK := 1
## A wall leans less than this, and a top slopes less, as the vertical part of the normal.
const WALL_LEAN := 0.35
const FLAT := 0.87
const PROBE_GAP := 0.3

## On the wall, level with the top.
var edge: Vector3
## Out of the wall, level.
var out: Vector3
## Metres above the feet of the body.
var height: float


## The nearest edge along `way` whose top is between `low` and `high` metres above the feet, or null.
static func find(body: PhysicsBody3D, way: Vector3, low: float, high: float, reach: float) -> Ledge:
	var space := body.get_world_3d().direct_space_state
	var feet := body.global_position
	way = Vector3(way.x, 0.0, way.z).normalized()
	var tested := low - 0.1
	while tested < high:
		var start := feet + Vector3.UP * tested
		tested += PROBE_GAP
		var wall := _ray(space, body, start, start + way * reach)
		if not _is_wall(wall):
			continue
		var out := Vector3(wall.normal.x, 0.0, wall.normal.z).normalized()
		if out.dot(way) > -0.6:
			continue
		var inside: Vector3 = wall.position - out * 0.12
		var top := _ray(space, body, Vector3(inside.x, feet.y + high + 0.15, inside.z), Vector3(inside.x, feet.y + low, inside.z))
		if top.is_empty() or top.normal.y < FLAT:
			continue
		var found := Ledge.new()
		found.out = out
		found.height = top.position.y - feet.y
		found.edge = Vector3(wall.position.x, top.position.y, wall.position.z)
		# A higher wall behind the first one would leave no way over it.
		var above := feet + Vector3.UP * (found.height + 0.2)
		if _ray(space, body, above, above + way * (reach + 0.2)).is_empty():
			return found
	return null


## The way from above this edge to `place` ends on a flat floor level with it.
func has_floor(body: PhysicsBody3D, place: Vector3) -> bool:
	var floor_hit := _ray(body.get_world_3d().direct_space_state, body, place + Vector3.UP * 0.4, place + Vector3.DOWN * 0.2)
	return not floor_hit.is_empty() and floor_hit.normal.y > FLAT


## Whether a body of this height fits at a place.
static func has_room(body: PhysicsBody3D, place: Vector3, tall: float, radius: float) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = tall
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = Transform3D(Basis.IDENTITY, place + Vector3.UP * (tall * 0.5 + 0.06))
	query.collision_mask = body.collision_mask
	query.exclude = [body.get_rid()]
	return body.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


static func _is_wall(hit: Dictionary) -> bool:
	return not hit.is_empty() and hit.collider is StaticBody3D and absf(hit.normal.y) < WALL_LEAN and hit.normal != Vector3.ZERO


static func _ray(space: PhysicsDirectSpaceState3D, body: PhysicsBody3D, from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK, [body.get_rid()])
	query.hit_from_inside = true
	return space.intersect_ray(query)

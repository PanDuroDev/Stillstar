class_name Habitat
## Answers where an animal may be: open ground, water with room to swim, and a clear way.
## Everything here asks the physics world, so callers do it when they plan, not every frame.

const WORLD_MASK := 1
const STEEPEST := 0.8
## A way over the ground is sampled this often; a higher step than this blocks it.
const PACE := 0.6
const STEP := 0.32
## No roof may hang closer than this over an animal, which keeps them out of buildings.
const OPEN_SKY := 14.0


## The ground at a place, or an infinite point where an animal could not stand: slopes, water,
## rocks and rubble, roofs, and the inside of things.
static func ground_at(from: Node3D, place: Vector3, room: float = 0.35, above: float = 1.4, below: float = 3.0) -> Vector3:
	var hit := _cast(from, place + Vector3.UP * above, place + Vector3.DOWN * below)
	if hit.is_empty() or (hit["normal"] as Vector3).y < STEEPEST:
		return Vector3.INF
	var ground: Vector3 = hit["position"]
	var body := hit["collider"] as Node
	if not body.is_class("Terrain3D") and not body.is_in_group(GroundKind.CONCRETE_GROUP):
		return Vector3.INF
	if StoneBreaker.is_stone(body) or WaterSurface.highest_level_at(from.get_tree(), ground) > ground.y - 0.05:
		return Vector3.INF
	if not has_room(from, ground + Vector3.UP * (room + 0.12), room):
		return Vector3.INF
	return ground


## Whether open sky lies over a point. The ray comes down, because one that starts inside a
## hollow rock or house would pass out through its walls unseen.
static func is_outdoors(from: Node3D, point: Vector3) -> bool:
	return _cast(from, point + Vector3.UP * OPEN_SKY, point + Vector3.UP * 0.3).is_empty()


## Finds ground from far above, for a place whose height nobody knows yet.
static func drop_to_ground(from: Node3D, place: Vector3, room: float = 0.35) -> Vector3:
	var terrain := GroundKind.find_terrain(from.get_tree())
	if terrain == null:
		return Vector3.INF
	place.y = terrain_height(terrain, place)
	if is_nan(place.y):
		return Vector3.INF
	var ground := ground_at(from, place, room)
	return ground if ground.is_finite() and is_outdoors(from, ground) else Vector3.INF


static func terrain_height(terrain: Node, place: Vector3) -> float:
	return height_in(terrain.get("data"), place)


## The terrain answers with the height of the vertex before a point, a step every metre; paws
## need the slope in between, so this blends the four around it.
static func height_in(data: Object, place: Vector3) -> float:
	var corner := Vector3(floorf(place.x), place.y, floorf(place.z))
	var u := place.x - corner.x
	var v := place.z - corner.z
	var near := lerpf(data.call("get_height", corner), data.call("get_height", corner + Vector3.RIGHT), u)
	var far := lerpf(data.call("get_height", corner + Vector3.BACK), data.call("get_height", corner + Vector3(1, 0, 1)), u)
	return lerpf(near, far, v)


static func has_room(from: Node3D, center: Vector3, radius: float) -> bool:
	var ball := SphereShape3D.new()
	ball.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = ball
	query.transform = Transform3D(Basis.IDENTITY, center)
	query.collision_mask = WORLD_MASK
	query.exclude = _players(from)
	return from.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## Walks from one place towards another and returns the ground on the way, as far as it is clear.
static func way(from: Node3D, start: Vector3, goal: Vector3, room: float = 0.2) -> PackedVector3Array:
	var found := PackedVector3Array([start])
	var along := goal - start
	along.y = 0.0
	var steps := ceili(along.length() / PACE)
	for index in range(1, steps + 1):
		var last := found[-1]
		var place := start + along * (float(index) / steps)
		place.y = last.y
		var ground := ground_at(from, place, room, 0.9, 1.6)
		if not ground.is_finite() or absf(ground.y - last.y) > STEP:
			break
		found.append(ground)
	return found


## Whether nothing solid stands between two points.
static func is_clear(from: Node3D, start: Vector3, end: Vector3) -> bool:
	return _cast(from, start, end).is_empty()


static func _cast(from: Node3D, start: Vector3, end: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(start, end, WORLD_MASK)
	query.exclude = _players(from)
	return from.get_world_3d().direct_space_state.intersect_ray(query)


static func _players(from: Node3D) -> Array[RID]:
	var found: Array[RID] = []
	for body: Node in from.get_tree().get_nodes_in_group(&"player"):
		if body is CollisionObject3D:
			found.append((body as CollisionObject3D).get_rid())
	return found

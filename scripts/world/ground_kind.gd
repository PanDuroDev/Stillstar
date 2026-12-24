class_name GroundKind
## Answers one question for every effect: what ground is here?

enum Kind { GRASS, SOIL, ROCK, SNOW, SAND, RED_ROCK, CONCRETE }

## City floors, streets, buildings, and rubble put their colliders in this group.
const CONCRETE_GROUP := &"concrete"
const WORLD_MASK := 1

## Looked up once; the search is by name through the whole world.
static var _terrain: WeakRef


## The kind painted most strongly in a Terrain3D texture sample: the base layer in x, the
## overlay layer in y, and the overlay's share in z. The layers are stored in Kind's order.
static func of_texture(sample: Vector3) -> Kind:
	if is_nan(sample.x):
		return Kind.SOIL
	var layer := int(sample.y) if sample.z > 0.5 else int(sample.x)
	return layer as Kind if layer >= 0 and layer < Kind.CONCRETE else Kind.SOIL


## The kind under a point, from the terrain alone.
static func of_terrain(tree: SceneTree, point: Vector3) -> Kind:
	var terrain := _find_terrain(tree)
	if terrain == null:
		return Kind.SOIL
	var data := terrain.get("data") as Object
	return of_texture(data.call("get_texture_id", point)) if data != null else Kind.SOIL


## The kind of a surface that a ray or a body touched. Loose stones take the dust of the
## rock they are made of, and that follows the land they lie on.
static func of_surface(tree: SceneTree, collider: Object, point: Vector3) -> Kind:
	var node := collider as Node
	if node != null and node.is_in_group(CONCRETE_GROUP):
		return Kind.CONCRETE
	var kind := of_terrain(tree, point)
	if node == null or not StoneBreaker.is_stone(node):
		return kind
	if kind == Kind.SAND or kind == Kind.RED_ROCK:
		return Kind.RED_ROCK
	return Kind.SNOW if kind == Kind.SNOW else Kind.ROCK


## The first solid thing below a point: the ray's result, or empty.
static func below(from: Node3D, point: Vector3, depth: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(point, point + Vector3.DOWN * depth, WORLD_MASK)
	for body: Node in from.get_tree().get_nodes_in_group(&"player"):
		query.exclude = [(body as CollisionObject3D).get_rid()]
	return from.get_world_3d().direct_space_state.intersect_ray(query)


static func is_under_water(tree: SceneTree, point: Vector3) -> bool:
	return WaterSurface.highest_level_at(tree, point) > point.y + 0.02


static func _find_terrain(tree: SceneTree) -> Node:
	var known := _terrain.get_ref() as Node if _terrain != null else null
	if known == null or not known.is_inside_tree():
		known = tree.root.find_child("Terrain3D", true, false)
		_terrain = weakref(known) if known != null else null
	return known

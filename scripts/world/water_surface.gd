class_name WaterSurface
extends MeshInstance3D
## A water surface to wade or swim in. The player and the underwater view find it by group.

const GROUP := &"water"

## Still water reaches this far from its centre. INF covers every position, like the sea.
@export var radius: float = 50.0
## A river's centre line instead: surface position, and half width in w.
@export var course: PackedVector4Array

var _bounds: Rect2


func _enter_tree() -> void:
	add_to_group(GROUP)
	if course.is_empty():
		return
	_bounds = Rect2(course[0].x, course[0].z, 0.0, 0.0)
	for point in course:
		_bounds = _bounds.expand(Vector2(point.x, point.z))
	_bounds = _bounds.grow(20.0)


## Surface height above or below a point, or -INF where this water does not reach.
func level_at(point: Vector3) -> float:
	var here := Vector2(point.x, point.z)
	if course.is_empty():
		var center := Vector2(global_position.x, global_position.z)
		return global_position.y if here.distance_to(center) < radius else -INF
	if not _bounds.has_point(here):
		return -INF
	var nearest := INF
	var level := -INF
	for index in range(1, course.size()):
		var from := course[index - 1]
		var to := course[index]
		var start := Vector2(from.x, from.z)
		var end := Vector2(to.x, to.z)
		var closest := Geometry2D.get_closest_point_to_segment(here, start, end)
		var distance := closest.distance_to(here)
		if distance >= nearest:
			continue
		nearest = distance
		var weight := start.distance_to(closest) / maxf(start.distance_to(end), 0.001)
		var is_falling := from.y - to.y > start.distance_to(end) * 0.5
		var covers := distance < lerpf(from.w, to.w, weight) and not is_falling
		level = lerpf(from.y, to.y, weight) if covers else -INF
	return level


## The point of a river's centre line nearest to a place, or INF for still water.
func nearest_on_course(point: Vector3) -> Vector3:
	var nearest := Vector3.INF
	for index in range(1, course.size()):
		var from := course[index - 1]
		var to := course[index]
		var closest := Geometry3D.get_closest_point_to_segment(
			point, Vector3(from.x, from.y, from.z), Vector3(to.x, to.y, to.z)
		)
		if closest.distance_squared_to(point) < nearest.distance_squared_to(point):
			nearest = closest
	return nearest


## The highest water surface at a point, or -INF where there is no water.
static func highest_level_at(tree: SceneTree, point: Vector3) -> float:
	var highest := -INF
	for surface: WaterSurface in tree.get_nodes_in_group(GROUP):
		highest = maxf(highest, surface.level_at(point))
	return highest

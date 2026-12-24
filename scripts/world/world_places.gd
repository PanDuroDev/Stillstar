class_name WorldPlaces
extends Resource
## Every place of the world that others may need: cities, camps, the house, landmarks,
## viewpoints, and islands. tools/build_places.gd makes resources/world/places.tres from the
## plan of the world. docs/world_places.md lists the keys.

const PATH := "res://resources/world/places.tres"

@export var places: Array[Dictionary] = []
## The end of the walkable world, as x and z. Land beyond it is only seen.
@export var border: PackedVector2Array


static func read() -> WorldPlaces:
	return load(PATH) as WorldPlaces


func of_kind(kind: StringName) -> Array[Dictionary]:
	return places.filter(func(place: Dictionary) -> bool: return place["kind"] == kind)


func find(id: String) -> Dictionary:
	for place in places:
		if place["id"] == id:
			return place
	return {}


## Whether a point lies inside the walkable world.
func has_point(point: Vector3) -> bool:
	return Geometry2D.is_point_in_polygon(Vector2(point.x, point.z), border)


## Metres to the border, negative beyond it, and in x and z the way inwards.
func inwards(point: Vector3) -> Vector3:
	var here := Vector2(point.x, point.z)
	var nearest := border[0]
	for index in range(border.size()):
		var closest := Geometry2D.get_closest_point_to_segment(here, border[index], border[(index + 1) % border.size()])
		if closest.distance_squared_to(here) < nearest.distance_squared_to(here):
			nearest = closest
	var is_inside := has_point(point)
	var way := (here - nearest).normalized() * (1.0 if is_inside else -1.0)
	return Vector3(way.x, here.distance_to(nearest) * (1.0 if is_inside else -1.0), way.y)

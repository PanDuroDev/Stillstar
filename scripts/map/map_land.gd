class_name MapLand
extends Resource
## The land as the map draws it: heights, kinds of ground, and distances to every shore,
## crown, street, and house, all read from the finished world by tools/build_map_land.gd.
## Distances keep edges sharp however far the map is enlarged.

const PATH := "res://resources/map/land.res"
const SHADER := preload("res://resources/shaders/map_land.gdshader")
## Distances are kept up to this many metres; more than half is inside.
const REACH := 16.0

## The square of land in the pictures below, in metres.
@export var world: Rect2
## The part of it that the walls of the world let anyone reach.
@export var limit: Rect2
## Metres above zero, one value for every two metres.
@export var height: Texture2D
## Shares of soil, rock, snow, and sand. What is missing is grass.
@export var ground: Texture2D
## Shares of red rock, woods, and ice.
@export var ground_more: Texture2D
## Distances to the edges of tree crowns and of houses.
@export var crowns_and_houses: Texture2D
## Distances to shores, and to the edges of streets and bridges.
@export var shores_and_streets: Texture2D
## Tops of hills that can be climbed.
@export var summits: PackedVector3Array
## Names of areas, and where on the land their words stand.
@export var area_names: PackedStringArray
@export var area_places: PackedVector2Array


static func place_of(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


func new_material() -> ShaderMaterial:
	var made := ShaderMaterial.new()
	made.shader = SHADER
	for key: StringName in [&"height", &"ground", &"ground_more", &"crowns_and_houses", &"shores_and_streets"]:
		made.set_shader_parameter(key, get(key))
	made.set_shader_parameter(&"origin", world.position)
	made.set_shader_parameter(&"side", world.size.x)
	made.set_shader_parameter(&"limit", Vector4(limit.position.x, limit.position.y, limit.end.x, limit.end.y))
	return made

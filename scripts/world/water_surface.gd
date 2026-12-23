class_name WaterSurface
extends MeshInstance3D
## A flat water surface deep enough to swim in. The player finds it by group.

const GROUP := &"water"

## INF covers every position, like the sea.
@export var radius: float = 50.0


func _enter_tree() -> void:
	add_to_group(GROUP)


func covers(point: Vector3) -> bool:
	return Vector2(point.x - global_position.x, point.z - global_position.z).length() < radius

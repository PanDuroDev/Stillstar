class_name WorldEdge
extends Node
## The sea ends the world with a current: near the border it carries swimmers back, faster the
## farther out they are, until nobody swims against it. On land cliffs do the same.

## The current begins this far inside the border and is strongest this far beyond.
const BEGINS := 130.0
const FULL := 30.0
const STRONGEST := 9.0

@export var player_path: NodePath

var places: WorldPlaces

@onready var _player: PlayerController = get_node_or_null(player_path) as PlayerController


func _ready() -> void:
	places = WorldPlaces.read()
	set_physics_process(_player != null and places != null)


## The current at a point of the sea, in metres each second.
func current_at(point: Vector3) -> Vector3:
	var edge := places.inwards(point)
	return Vector3(edge.x, 0.0, edge.z) * smoothstep(BEGINS, FULL, edge.y) * STRONGEST


func _physics_process(delta: float) -> void:
	if _player.is_swimming():
		var push := current_at(_player.global_position)
		if push.length_squared() > 0.01:
			_player.move_and_collide(push * delta)

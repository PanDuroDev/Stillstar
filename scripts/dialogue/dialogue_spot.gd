class_name DialogueSpot
extends Marker3D
## A place where a talk can begin: beside a fire, at a door, or before somebody who waits. Put
## one into any scene; DialogueDirector finds it by its group.

const GROUP := &"dialogue_spot"

## The talks to begin here, in this order of liking. Without any, whichever fits the moment.
@export var talks: Array[StringName] = []
## Tells conditions where this is, for example `home`.
@export var place: StringName
@export_range(0.5, 20.0, 0.1) var radius: float = 2.2
## Begins by itself when the player comes near, instead of waiting for a press.
@export var is_sudden: bool = false
## Works once in a session.
@export var is_single: bool = false
## Whoever stands here already and takes part, such as an enemy. Empty brings the other
## character of the party.
@export var guest_path: NodePath

var is_spent: bool = false


func _enter_tree() -> void:
	add_to_group(GROUP)


func guest() -> Node3D:
	return get_node_or_null(guest_path) as Node3D if not guest_path.is_empty() else null


func is_open_to(player: Node3D) -> bool:
	return not is_spent and is_visible_in_tree() and global_position.distance_to(player.global_position) <= radius

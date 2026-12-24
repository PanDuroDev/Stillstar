class_name DialogueTestGround
extends Node3D
## A bare place to try a talk with an enemy: Sovra waits, and speaks to whoever comes near.
## Her talk ends with the event `fight`, and then she fights.

@export var enemy: EnemyData
@export var talks: Array[StringName]
@export var place := Vector3(0.0, 0.05, -9.0)
@export_range(1.5, 7.0, 0.1) var reach: float = 3.2

var guest: Enemy


func _ready() -> void:
	# After the player, who is a child too.
	_bring.call_deferred()


func _bring() -> void:
	guest = EnemyDirector.of(self).fetch(enemy, 1, place, Vector3.BACK, self)
	if guest == null:
		return
	guest.is_passive = true
	var spot := DialogueSpot.new()
	spot.talks = talks
	spot.radius = reach
	spot.is_sudden = true
	spot.is_single = true
	add_child(spot)
	spot.global_position = place
	spot.guest_path = spot.get_path_to(guest)

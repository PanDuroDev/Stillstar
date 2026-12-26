class_name EnemyAction
extends BTAction
## Something an enemy does for a while. A task only chooses: walking, blows, and senses belong
## to the Enemy, and the numbers to its EnemyData and EnemyManner.

var enemy: Enemy


func _setup() -> void:
	enemy = agent as Enemy

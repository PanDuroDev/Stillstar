class_name EnemyGroup
extends Resource
## Some enemies of one kind in a camp.

@export var data: EnemyData
@export_range(1, 20) var count: int = 1
@export_range(1, 30) var level: int = 1

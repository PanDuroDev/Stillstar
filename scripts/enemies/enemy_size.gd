class_name EnemySize
extends Resource
## Size and weight in one: the room a body needs, and what it takes to move it.

@export var id: StringName
@export var display_name: String
@export_range(0.1, 5.0, 0.05) var radius: float = 0.45
@export_range(0.3, 12.0, 0.05) var height: float = 1.75
@export_range(0.0, 3.0, 0.05) var knockback_scale: float = 1.0
## The CombatHit.impact that staggers it, at rest and during its own attack. 3 is out of reach.
@export_range(1, 3) var flinch_impact: int = 1
@export_range(1, 3) var break_impact: int = 2


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	if id.is_empty():
		found.append("the size has no id")
	if height < radius * 2.0:
		found.append("size %s is wider than it is tall, which a capsule cannot be" % id)
	if break_impact < flinch_impact:
		found.append("size %s is easier to stagger during an attack than at rest" % id)
	return found

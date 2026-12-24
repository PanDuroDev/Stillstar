class_name EnemyCamp
extends Resource
## Who lives together at one place. EnemySpawner puts them into the world.

@export var id: StringName
@export var groups: Array[EnemyGroup]
## They stand within this distance of the middle.
@export_range(0.0, 60.0, 0.5) var radius: float = 6.0


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	if id.is_empty():
		found.append("the camp has no id")
	if groups.is_empty():
		found.append("camp %s has no groups" % id)
	for group in groups:
		if group == null or group.data == null:
			found.append("camp %s has a group without enemy data" % id)
			continue
		for problem in group.data.problems():
			found.append("camp %s, %s: %s" % [id, group.data.id, problem])
	return found

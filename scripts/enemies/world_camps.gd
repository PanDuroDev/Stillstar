class_name WorldCamps
extends Node3D
## Fills the camps of the open world. resources/world/camp_enemies.json says who lives in
## which camp and at what level; WorldPlaces says where the camp is and where one may stand.

const TABLE := "res://resources/world/camp_enemies.json"
const DATA := "res://resources/enemies/masked/%s.tres"


func _ready() -> void:
	var places := WorldPlaces.read()
	var camps := table()
	for id: String in camps:
		var place := places.find(id)
		if place.is_empty():
			push_error("%s: the world has no place %s." % [TABLE, id])
			continue
		var spawner := spawner_for(place, camps[id])
		spawner.name = id
		add_child(spawner)


## The story keeps these away from their camps, because they were beaten there.
func leave_out(ids: Array[StringName]) -> void:
	for spawner: EnemySpawner in get_children():
		spawner.absent = ids


func call_back(ids: Array[StringName]) -> void:
	for spawner: EnemySpawner in get_children():
		spawner.call_back(ids)


## Id of the place -> {title, level, members}. Members stand in the order of the place's
## points, the leader first; an empty name leaves a point free. The title is for the reader.
static func table() -> Dictionary:
	return (load(TABLE) as JSON).data


static func spawner_for(place: Dictionary, row: Dictionary) -> EnemySpawner:
	var camp := EnemyCamp.new()
	camp.id = place["id"]
	camp.radius = place["radius"]
	var points := PackedVector3Array()
	var members: Array = row["members"]
	for index in range(members.size()):
		if members[index] == "":
			continue
		var group := EnemyGroup.new()
		group.data = load(DATA % members[index])
		group.level = row["level"]
		camp.groups.append(group)
		points.append(place["points"][index])
	return EnemySpawner.make(camp, place["point"], place["gate"], points)

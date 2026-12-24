class_name StoryLog
extends RefCounted
## How far the story has come: open tasks with their steps, finished ones, who was beaten, and
## the task that is followed. It has a small file of its own. Data that makes no sense is left
## out, so a damaged file or a changed story never stops the game.

const FILE := "user://story.json"
const VERSION := 1
## The step of a task that waits for the talk that opens it.
const WAITING := -1
const LARGEST_FILE := 262144

var steps: Dictionary[StringName, int] = {}
var done: Array[StringName] = []
## Places seen for the step that a task is at.
var seen: Dictionary[StringName, PackedStringArray] = {}
## Those with a name who were beaten; they do not come back to their camps.
var fallen: Array[StringName] = []
## Beaten soldiers by the id of their camp.
var falls: Dictionary[String, int] = {}
var followed: StringName


func save(path: String = FILE) -> Error:
	var file := FileAccess.open(path + ".new", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({
		"version": VERSION, "steps": steps, "done": done, "seen": seen, "fallen": fallen, "falls": falls, "followed": followed,
	}, "\t"))
	var error := file.get_error()
	file.close()
	return DirAccess.rename_absolute(path + ".new", path) if error == OK else error


## A file that cannot be read at all is put aside, not written over.
func restore(quests: Dictionary[StringName, StoryQuest], path: String = FILE) -> void:
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	var is_read := file.get_length() <= LARGEST_FILE and json.parse(file.get_as_text()) == OK and json.data is Dictionary
	file.close()
	if not is_read:
		DirAccess.rename_absolute(path, path + ".broken")
		push_warning("The story's file could not be read and was put aside as %s.broken." % path)
		return
	_take(json.data, quests)


func _take(data: Dictionary, quests: Dictionary[StringName, StoryQuest]) -> void:
	for id in _names(data.get("done")):
		if quests.has(id) and not id in done:
			done.append(id)
	var places: Dictionary = data["seen"] if data.get("seen") is Dictionary else {}
	var open: Dictionary = data["steps"] if data.get("steps") is Dictionary else {}
	for id: String in open:
		var quest: StoryQuest = quests.get(StringName(id))
		if quest == null or quest.id in done or not open[id] is float:
			continue
		var step := int(open[id])
		if step < (WAITING if quest.begin != null else 0) or step >= quest.steps.size():
			continue
		steps[quest.id] = step
		var known: PackedStringArray = []
		for place in _names(places.get(id)):
			if step >= 0 and String(place) in quest.steps[step].at and not String(place) in known:
				known.append(place)
		if not known.is_empty():
			seen[quest.id] = known
	for person in _names(data.get("fallen")):
		if not person in fallen:
			fallen.append(person)
	var counts: Dictionary = data["falls"] if data.get("falls") is Dictionary else {}
	for camp: String in counts:
		if counts[camp] is float:
			falls[camp] = clampi(int(counts[camp]), 0, 9999)
	if data.get("followed") is String and steps.has(StringName(data["followed"])):
		followed = data["followed"]


static func _names(value: Variant) -> Array[StringName]:
	var found: Array[StringName] = []
	for name: Variant in value if value is Array else []:
		if name is String and (name as String).length() < 64:
			found.append(StringName(name))
	return found

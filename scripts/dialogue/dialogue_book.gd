class_name DialogueBook
extends RefCounted
## Everything that can be said: the speakers, the talks, the remarks, and the texts, read from
## the files in resources/dialogue. DialogueCheck tells what is wrong with them.
##
## The files hold no words. Every line has an id, and text/<language>.json holds the words for
## it, so a translation is one more file and touches nothing else.

const FOLDER := "res://resources/dialogue"
const FIRST_LANGUAGE := "en"
## Languages that are read from right to left; the boxes turn round for them.
const RIGHT_TO_LEFT: PackedStringArray = ["ar", "he", "fa", "ur"]
const STEP_KEYS: PackedStringArray = ["who", "line", "face", "clip", "stand", "shot", "look", "pause", "when", "choose", "go", "to", "event", "end"]
const TALK_KEYS: PackedStringArray = ["about", "cast", "when", "called", "parts"]
const REMARK_KEYS: PackedStringArray = ["on", "when", "say"]

static var _shared: DialogueBook

var language: String = FIRST_LANGUAGE
var speakers: Dictionary[StringName, Dictionary] = {}
var talks: Dictionary[StringName, DialogueTalk] = {}
var remarks: Array[DialogueRemark] = []
## Words by language and line id.
var texts: Dictionary[String, Dictionary] = {}
## What could not be read at all.
var problems: PackedStringArray = []


## The book of the game, read once.
static func shared() -> DialogueBook:
	if _shared == null:
		_shared = DialogueBook.new()
		_shared.read(FOLDER)
	return _shared


static func forget() -> void:
	_shared = null


func read(folder: String) -> void:
	var people := _open(folder.path_join("speakers.json"))
	for id: String in people:
		if people[id] is Dictionary:
			speakers[StringName(id)] = people[id]
		else:
			problems.append("speakers.json: %s is not a table" % id)
	for file in _files(folder.path_join("text")):
		_read_texts(file)
	for file in _files(folder.path_join("talks")):
		read_talk(StringName(file.get_file().get_basename()), _open(file))
	for file in _files(folder.path_join("remarks")):
		read_remarks(StringName(file.get_file().get_basename()), _open(file))


func text(id: StringName) -> String:
	var words: Dictionary = texts.get(language, {})
	return words.get(id, texts.get(FIRST_LANGUAGE, {}).get(id, String(id)))


func name_of(speaker: StringName) -> String:
	return text(StringName("name." + speaker))


func is_right_to_left() -> bool:
	return language.get_slice("_", 0) in RIGHT_TO_LEFT


## An exported game keeps the files under their own names, but lists them through the loader.
func _files(folder: String) -> PackedStringArray:
	var found: PackedStringArray = []
	for file in ResourceLoader.list_directory(folder):
		if file.ends_with(".json"):
			found.append(folder.path_join(file))
	found.sort()
	return found


func _open(path: String) -> Dictionary:
	var json := load(path) as JSON if ResourceLoader.exists(path) else null
	if json == null or not json.data is Dictionary:
		problems.append("%s is missing or is not a JSON table" % path.get_file())
		return {}
	return json.data


func _read_texts(path: String) -> void:
	var words := {}
	var groups := _open(path)
	for group: String in groups:
		if not groups[group] is Dictionary:
			problems.append("%s: %s is not a table" % [path.get_file(), group])
			continue
		for key: String in groups[group]:
			words[StringName("%s.%s" % [group, key])] = str(groups[group][key])
	texts[path.get_file().get_basename()] = words


# --- Talks ----------------------------------------------------------------------


func read_talk(id: StringName, source: Dictionary) -> DialogueTalk:
	var talk := DialogueTalk.new()
	talk.id = id
	_mind_keys(source, TALK_KEYS, id)
	talk.cast.assign(DialogueFacts.names_in(source.get("cast", [])))
	talk.when = _table(source, "when", id)
	talk.is_called = source.get("called", false) == true
	var parts := _table(source, "parts", id)
	for part: String in parts:
		var steps: Array[DialogueStep] = []
		if not parts[part] is Array:
			problems.append("%s: part %s is not a list" % [id, part])
			continue
		for entry: Variant in parts[part]:
			if entry is Dictionary:
				steps.append(_read_step(entry, id))
			else:
				problems.append("%s: part %s holds something that is not a table" % [id, part])
		talk.parts[StringName(part)] = steps
	talks[id] = talk
	return talk


func _read_step(source: Dictionary, talk: StringName) -> DialogueStep:
	var step := DialogueStep.new()
	_mind_keys(source, STEP_KEYS, talk)
	step.who = StringName(_word(source, "who", "", talk))
	step.line = _line_id(source, talk)
	step.face = StringName(_word(source, "face", "Calm", talk))
	step.clip = StringName(_word(source, "clip", "", talk))
	step.stand = StringName(_word(source, "stand", "", talk))
	step.shot = StringName(_word(source, "shot", "auto", talk))
	step.look = StringName(_word(source, "look", "partner", talk))
	step.to = StringName(_word(source, "to", _word(source, "go", "", talk), talk))
	step.event = StringName(_word(source, "event", "", talk))
	step.when = _table(source, "when", talk)
	var pause: Variant = source.get("pause", 0.0)
	if pause is float or pause is int:
		step.pause = float(pause)
	else:
		problems.append("%s: a pause is not a number" % talk)
	if source.has("choose"):
		step.kind = DialogueStep.Kind.CHOICE
		if not source["choose"] is Array:
			problems.append("%s: choose is not a list" % talk)
			return step
		for entry: Variant in source["choose"]:
			if entry is Dictionary:
				var option := _read_step(entry, talk)
				option.who = option.who if not option.who.is_empty() else step.who
				step.options.append(option)
			else:
				problems.append("%s: an answer is not a table" % talk)
	elif source.has("go"):
		step.kind = DialogueStep.Kind.GO
	elif source.has("event"):
		step.kind = DialogueStep.Kind.EVENT
	elif source.has("end"):
		step.kind = DialogueStep.Kind.END
	return step


## Lines are written short, without the name of their talk.
func _line_id(source: Dictionary, talk: StringName) -> StringName:
	return StringName("%s.%s" % [talk, _word(source, "line", "", talk)]) if source.has("line") else &""


func read_remarks(group: StringName, source: Dictionary) -> void:
	for key: String in source:
		var where := StringName("%s.%s" % [group, key])
		if not source[key] is Dictionary:
			problems.append("%s is not a table" % where)
			continue
		var entry: Dictionary = source[key]
		_mind_keys(entry, REMARK_KEYS, where)
		var remark := DialogueRemark.new()
		remark.id = where
		remark.event = StringName(_word(entry, "on", "", where))
		remark.when = _table(entry, "when", where)
		var said: Variant = entry.get("say", [])
		var number := 0
		for pair: Variant in said if said is Array else []:
			number += 1
			var step := DialogueStep.new()
			step.who = StringName(str(pair))
			# The first line of a remark has its own id; an answer to it adds a number.
			step.line = where if number == 1 else StringName("%s_%d" % [where, number])
			remark.lines.append(step)
		remarks.append(remark)


# --- Reading with care ------------------------------------------------------------


func _mind_keys(source: Dictionary, known: PackedStringArray, where: StringName) -> void:
	for key: Variant in source:
		if not str(key) in known:
			problems.append("%s: there is no key named %s" % [where, key])


func _word(source: Dictionary, key: String, otherwise: String, where: StringName) -> String:
	var found: Variant = source.get(key, otherwise)
	if not found is String:
		problems.append("%s: %s is not a word" % [where, key])
		return otherwise
	return found


func _table(source: Dictionary, key: String, where: StringName) -> Dictionary:
	var found: Variant = source.get(key, {})
	if not found is Dictionary:
		problems.append("%s: %s is not a table" % [where, key])
		return {}
	return found

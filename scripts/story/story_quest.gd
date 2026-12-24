class_name StoryQuest
extends RefCounted
## One task of the story, read from resources/story/quests/<id>.json: when it may begin, and
## its steps. Its words stand in the texts of the conversations, in a group named quest_<id>.
## docs/quests.md lists the keys.

enum Kind { MAIN, SIDE }

const FOLDER := "res://resources/story/quests"
const KEYS: PackedStringArray = ["about", "kind", "act", "lead", "after", "closes_with", "begin", "steps"]
const STEP_KEYS: PackedStringArray = ["kind", "at", "spot", "reach", "count", "who", "talk", "guest", "hours", "sudden", "film", "goal"]
const STEP_KINDS: Dictionary[String, int] = {"go": Step.Kind.GO, "beat": Step.Kind.BEAT, "talk": Step.Kind.TALK, "film": Step.Kind.FILM}


## One thing to do. What a kind does not need stays empty.
class Step:
	enum Kind { GO, BEAT, TALK, FILM }

	var kind: Kind
	## Ids of places. Without one, a talk is offered wherever she is.
	var at: PackedStringArray = []
	## Moves a talk away from the place's own landing, in metres from its middle; else INF.
	var spot := Vector3.INF
	## Metres; 0 leaves it to the place or to the kind of the step.
	var reach: float = 0.0
	## How many of `at`, of `who`, or of the enemies of a camp are enough.
	var count: int = 1
	var who: Array[StringName] = []
	var talk: StringName
	## Somebody who stands there and waits.
	var guest: StringName
	## From and to, or empty for any hour.
	var hours: Array = []
	## Begins by itself.
	var is_sudden: bool = false
	var film: StringName
	## Id of the words that say what to do.
	var goal: StringName

	func fits_hour(hour: float) -> bool:
		return hours.is_empty() or DialogueFacts.fits({"hours": hours}, {&"hours": hour})


var id: StringName
var kind: Kind = Kind.MAIN
var act: int = 0
## The task over several others; it comes before them and is followed first.
var is_lead: bool = false
var after: Array[StringName] = []
## When this one is over, the task makes no sense any more and goes.
var closes_with: StringName
## The talk that opens it, or null when it opens by itself.
var begin: Step
var steps: Array[Step] = []
var problems: PackedStringArray = []


## Every task: the main ones by act, and then the others.
static func all() -> Dictionary[StringName, StoryQuest]:
	var found: Array[StoryQuest] = []
	for file in ResourceLoader.list_directory(FOLDER):
		if file.ends_with(".json"):
			var data: Variant = (load(FOLDER.path_join(file)) as JSON).data
			found.append(from_data(StringName(file.get_basename()), data if data is Dictionary else {}))
	found.sort_custom(func(first: StoryQuest, second: StoryQuest) -> bool: return first._rank() < second._rank())
	var sorted: Dictionary[StringName, StoryQuest] = {}
	for quest in found:
		sorted[quest.id] = quest
	return sorted


func _rank() -> String:
	return "%d %02d %d %s" % [kind, act, 0 if is_lead else 1, id]


static func from_data(name: StringName, source: Dictionary) -> StoryQuest:
	var quest := StoryQuest.new()
	quest.id = name
	quest._mind_keys(source, KEYS)
	if not str(source.get("kind")) in ["main", "side"]:
		quest._report("its kind is main or side")
	quest.kind = Kind.SIDE if source.get("kind") == "side" else Kind.MAIN
	quest.act = int(source.get("act", 0))
	quest.is_lead = source.get("lead", false)
	quest.closes_with = str(source.get("closes_with", ""))
	for other: String in source.get("after", []):
		quest.after.append(StringName(other))
	if source.has("begin"):
		var opening: Dictionary = source["begin"].duplicate()
		opening["kind"] = "talk"
		quest.begin = quest._read_step(opening)
	for entry: Dictionary in source.get("steps", []):
		quest.steps.append(quest._read_step(entry))
	if quest.steps.is_empty():
		quest._report("it has no steps")
	return quest


func title() -> StringName:
	return StringName("quest_%s.title" % id)


func about() -> StringName:
	return StringName("quest_%s.about" % id)


func _read_step(source: Dictionary) -> Step:
	_mind_keys(source, STEP_KEYS)
	var step := Step.new()
	if not STEP_KINDS.has(source.get("kind", "")):
		_report("there is no step named %s" % source.get("kind", ""))
	step.kind = STEP_KINDS.get(source.get("kind", ""), Step.Kind.GO) as Step.Kind
	var at: Variant = source.get("at", [])
	step.at = PackedStringArray(at if at is Array else [at])
	var spot: Array = source.get("spot", [])
	if spot.size() == 3:
		step.spot = Vector3(spot[0], spot[1], spot[2])
	step.reach = float(source.get("reach", 0.0))
	step.count = int(source.get("count", 1))
	for person: String in source.get("who", []):
		step.who.append(StringName(person))
	step.talk = str(source.get("talk", ""))
	step.guest = str(source.get("guest", ""))
	step.hours = source.get("hours", [])
	step.is_sudden = source.get("sudden", false)
	step.film = str(source.get("film", ""))
	if source.has("goal"):
		step.goal = StringName("quest_%s.%s" % [id, source["goal"]])
	_check(step)
	return step


## What a step lacks to work at all. DialogueCheck looks whether the things it names exist.
func _check(step: Step) -> void:
	match step.kind:
		Step.Kind.GO:
			if step.at.size() < step.count or step.count < 1:
				_report("a way needs enough places")
		Step.Kind.BEAT:
			if step.who.is_empty() == step.at.is_empty():
				_report("a fight needs either names or a camp")
			if step.count < 1 or not step.who.is_empty() and step.who.size() < step.count:
				_report("a fight asks for more than there are")
		Step.Kind.TALK:
			if step.talk.is_empty():
				_report("a talk needs its name")
			if not step.guest.is_empty() and step.at.is_empty():
				_report("whoever waits needs a place")
		Step.Kind.FILM:
			if step.film.is_empty():
				_report("a film needs its name")


func _mind_keys(source: Dictionary, known: PackedStringArray) -> void:
	for key: String in source:
		if not key in known:
			_report("there is no key named %s" % key)


func _report(text: String) -> void:
	problems.append("quest %s: %s" % [id, text])

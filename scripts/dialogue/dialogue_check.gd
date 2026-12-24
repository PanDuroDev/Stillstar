class_name DialogueCheck
## Finds every mistake in a DialogueBook before a player can: unknown speakers, faces, clips,
## shots, and conditions, missing or overlong or unused texts, parts that nothing leads to, and
## parts that lead nowhere. tests/godot/dialogue_tests.gd runs it, and so can a writer:
##   godot --headless --path . --script res://tools/read_dialogue.gd

## A line fills at most three rows of about 40 letters; an answer and a remark fit in less.
const LONGEST_LINE := 120
const LONGEST_ANSWER := 56
const LONGEST_REMARK := 76
const LONGEST_NAME := 16
const LONGEST_TITLE := 26
const LONGEST_GOAL := 56
const LONGEST_ABOUT := 220
const MOST_ANSWERS := 4
const LONGEST_PAUSE := 4.0
const FACES: Array[StringName] = [&"Calm", &"Smile", &"Angry", &"Surprise", &"Sad", &"Joy"]
const TONES: Array[String] = ["lime", "white", "gold", "violet", "red"]
const LOOKS: Array[StringName] = [&"partner", &"away", &"up", &"down", &"viewer"]
const PLAYERS: Array[StringName] = [&"heroine", &"maren"]
const SPEAKER_KEYS: Array[String] = ["about", "tone", "voice", "enemy", "common"]
## What an event step may ask for; DialogueDirector.event_reached passes each one on.
const EVENTS: Array[StringName] = [&"fight", &"leave"]


## The films and the tasks take their words from the same book.
static func problems(book: DialogueBook, films: Array[StringName] = [], quests: Array = []) -> PackedStringArray:
	var found := book.problems.duplicate()
	var words: Dictionary = book.texts.get(DialogueBook.FIRST_LANGUAGE, {})
	if words.is_empty():
		found.append("there are no texts for the language %s" % DialogueBook.FIRST_LANGUAGE)
	var used: Dictionary[StringName, bool] = {}
	for speaker in book.speakers:
		_check_speaker(book, speaker, words, found, used)
	var clips := (load(DialogueActor.CLIPS) as AnimationLibrary).get_animation_list()
	for talk: DialogueTalk in book.talks.values():
		_check_talk(book, talk, clips, words, found, used)
	for remark in book.remarks:
		_check_remark(book, remark, words, found, used)
	for film in films:
		_check_film(book, FilmReel.read(film), words, found, used)
	for quest: StoryQuest in quests:
		_check_quest(book, quest, quests, films, words, found, used)
	for id: StringName in words:
		if not used.has(id) and not id.begins_with("ui."):
			found.append("%s: the text is never used" % id)
	for language in book.texts:
		for id: StringName in book.texts[language]:
			if not words.has(id):
				found.append("%s in %s belongs to no line" % [id, language])
	return found


static func _check_speaker(book: DialogueBook, id: StringName, words: Dictionary, found: PackedStringArray, used: Dictionary) -> void:
	var name_id := StringName("name." + id)
	_check_text(name_id, LONGEST_NAME, words, found, used)
	var speaker := book.speakers[id]
	for key: String in speaker:
		if not key in SPEAKER_KEYS:
			found.append("speakers.json: %s has an unknown key %s" % [id, key])
	if not speaker.get("tone", "white") in TONES:
		found.append("speakers.json: %s has an unknown tone" % id)
	if speaker.has("enemy") and not ResourceLoader.exists(str(speaker["enemy"])):
		found.append("speakers.json: %s names no enemy file" % id)


static func _check_text(id: StringName, longest: int, words: Dictionary, found: PackedStringArray, used: Dictionary) -> void:
	used[id] = true
	var text := str(words.get(id, ""))
	if text.strip_edges().is_empty():
		found.append("%s has no text" % id)
	elif text.length() > longest:
		found.append("%s is %d letters long; %d fit" % [id, text.length(), longest])


# --- Talks ----------------------------------------------------------------------


static func _check_talk(
	book: DialogueBook, talk: DialogueTalk, clips: Array[StringName], words: Dictionary,
	found: PackedStringArray, used: Dictionary
) -> void:
	if talk.cast.size() != 2:
		found.append("%s: a talk needs two people" % talk.id)
	for person in talk.cast:
		if not book.speakers.has(person):
			found.append("%s: there is no speaker named %s" % [talk.id, person])
	if not talk.cast.any(func(person: StringName) -> bool: return person in PLAYERS):
		found.append("%s: nobody in it can be the player" % talk.id)
	_check_when(book, talk.when, talk.id, found)
	if not talk.parts.has(DialogueTalk.START):
		found.append("%s: there is no part named start" % talk.id)
		return
	var seen: Dictionary[StringName, bool] = {}
	for part in talk.parts:
		for step: DialogueStep in talk.parts[part]:
			_check_step(book, talk, step, clips, words, found, used)
			for told: DialogueStep in step.options + ([step] as Array[DialogueStep]):
				if not told.line.is_empty() and seen.has(told.line):
					found.append("%s is said twice" % told.line)
				seen[told.line] = true
	_check_ways(talk, found)


static func _check_step(
	book: DialogueBook, talk: DialogueTalk, step: DialogueStep, clips: Array[StringName],
	words: Dictionary, found: PackedStringArray, used: Dictionary
) -> void:
	_check_when(book, step.when, talk.id, found)
	match step.kind:
		DialogueStep.Kind.LINE:
			_check_speech(talk, step, clips, found)
			_check_text(step.line, LONGEST_LINE, words, found, used)
		DialogueStep.Kind.CHOICE:
			if step.options.is_empty() or step.options.size() > MOST_ANSWERS:
				found.append("%s: a choice needs one to %d answers" % [talk.id, MOST_ANSWERS])
			if not step.options.any(func(option: DialogueStep) -> bool: return option.when.is_empty()):
				found.append("%s: a choice needs one answer without conditions" % talk.id)
			for option in step.options:
				_check_when(book, option.when, talk.id, found)
				_check_text(option.line, LONGEST_ANSWER, words, found, used)
				if not option.who in talk.cast:
					found.append("%s: nobody gives the answer %s" % [talk.id, option.line])
				if not talk.parts.has(option.to):
					found.append("%s: the answer %s leads to no part" % [talk.id, option.line])
		DialogueStep.Kind.GO:
			if not talk.parts.has(step.to):
				found.append("%s: there is no part named %s" % [talk.id, step.to])
		DialogueStep.Kind.EVENT:
			if not step.event in EVENTS:
				found.append("%s: there is no event named %s" % [talk.id, step.event])


static func _check_speech(talk: DialogueTalk, step: DialogueStep, clips: Array[StringName], found: PackedStringArray) -> void:
	var where := "%s: %s" % [talk.id, step.line]
	if not step.who in talk.cast:
		found.append("%s is said by %s, who is not in the talk" % [where, step.who if not step.who.is_empty() else &"nobody"])
	if not step.face in FACES:
		found.append("%s has an unknown face %s" % [where, step.face])
	if not step.clip.is_empty() and (not step.clip in clips or step.clip.begins_with(DialogueActor.STANCE)):
		found.append("%s has an unknown clip %s" % [where, step.clip])
	if not step.stand.is_empty() and step.stand != DialogueActor.PLAIN and not (step.stand in clips and step.stand.begins_with(DialogueActor.STANCE)):
		found.append("%s has an unknown stance %s" % [where, step.stand])
	if not step.shot in DialogueCamera.SHOTS:
		found.append("%s has an unknown shot %s" % [where, step.shot])
	if not step.look in LOOKS:
		found.append("%s looks at an unknown thing %s" % [where, step.look])
	if step.pause < 0.0 or step.pause > LONGEST_PAUSE:
		found.append("%s waits too long" % where)


## Follows every way through a talk: each part must be reached, and each must reach the end.
static func _check_ways(talk: DialogueTalk, found: PackedStringArray) -> void:
	var ways: Dictionary[StringName, Array] = {}
	var ends: Dictionary[StringName, bool] = {}
	for part in talk.parts:
		var leads: Array[StringName] = []
		var is_closed := false
		for step: DialogueStep in talk.parts[part]:
			if is_closed:
				found.append("%s: the end of part %s is never reached" % [talk.id, part])
				break
			match step.kind:
				DialogueStep.Kind.GO:
					leads.append(step.to)
					is_closed = step.when.is_empty()
				DialogueStep.Kind.CHOICE:
					for option in step.options:
						leads.append(option.to)
					is_closed = step.when.is_empty()
				DialogueStep.Kind.END:
					ends[part] = true
					is_closed = step.when.is_empty()
		if not is_closed:
			found.append("%s: part %s stops without an end" % [talk.id, part])
		ways[part] = leads
	var reached: Array[StringName] = [DialogueTalk.START]
	for part in reached:
		for next: StringName in ways.get(part, []):
			if not next in reached:
				reached.append(next)
	for part in talk.parts:
		if not part in reached:
			found.append("%s: nothing leads to part %s" % [talk.id, part])
	# Backwards from the ends, until nothing new is found.
	var is_growing := true
	while is_growing:
		is_growing = false
		for part in ways:
			if not ends.has(part) and ways[part].any(func(next: StringName) -> bool: return ends.has(next)):
				ends[part] = true
				is_growing = true
	for part in reached:
		if talk.parts.has(part) and not ends.has(part):
			found.append("%s: part %s never comes to an end" % [talk.id, part])


# --- Remarks and conditions -------------------------------------------------------


static func _check_remark(book: DialogueBook, remark: DialogueRemark, words: Dictionary, found: PackedStringArray, used: Dictionary) -> void:
	if not DialogueRemarks.EVENTS.has(remark.event):
		found.append("%s answers an unknown event %s" % [remark.id, remark.event])
	if remark.lines.is_empty() or remark.lines.size() > 2:
		found.append("%s needs one or two lines" % remark.id)
	for line in remark.lines:
		if not book.speakers.has(line.who):
			found.append("%s: there is no speaker named %s" % [remark.id, line.who])
		_check_text(line.line, LONGEST_REMARK, words, found, used)
	_check_when(book, remark.when, remark.id, found)


static func _check_when(book: DialogueBook, when: Dictionary, where: StringName, found: PackedStringArray) -> void:
	for key: String in when:
		var value: Variant = when[key]
		if not StringName(key) in DialogueFacts.KEYS:
			found.append("%s: there is no condition named %s" % [where, key])
		elif key == "hours":
			if not value is Array or value.size() != 2 or not value.all(func(hour: Variant) -> bool: return (hour is float or hour is int) and hour >= 0 and hour <= 24):
				found.append("%s: hours needs two hours from 0 to 24" % where)
		elif key == "health_below":
			if not (value is float or value is int) or value <= 0.0 or value > 1.0:
				found.append("%s: health_below needs a share up to 1" % where)
		elif key == "armed":
			if not value is bool:
				found.append("%s: armed is true or false" % where)
		else:
			for name in DialogueFacts.names_in(value):
				if not _is_known(book, StringName(key), name):
					found.append("%s: %s knows no %s" % [where, key, name])


static func _is_known(book: DialogueBook, key: StringName, name: StringName) -> bool:
	match key:
		&"player":
			return name in PLAYERS
		&"area":
			return name == DialogueFacts.CITY or name in DialogueFacts.AREAS.values()
		&"weather":
			return BiomeWeather.KINDS.has(name)
		&"season":
			return name in DialogueFacts.SEASONS
		&"times":
			return name in DialogueFacts.TIMES
		&"heard":
			return book.talks.has(name)
		&"fallen", &"enemy":
			# Named soldiers are speakers, and the rest are kinds that their files name.
			return book.speakers.has(name) or ResourceLoader.exists("res://resources/enemies/masked/%s.tres" % name)
	return not name.is_empty()


# --- Films ------------------------------------------------------------------------


## The words and the people of a film; FilmReel itself knows about its places and pictures.
static func _check_film(book: DialogueBook, film: FilmReel, words: Dictionary, found: PackedStringArray, used: Dictionary) -> void:
	found.append_array(film.problems)
	for id in film.texts():
		_check_text(id, LONGEST_LINE, words, found, used)
	for person in film.cast():
		if not book.speakers.has(person):
			found.append("film %s: there is nobody named %s" % [film.id, person])
	var places := WorldPlaces.read()
	for shot in film.shots:
		if shot.card.is_empty() and places.find(shot.place).is_empty():
			found.append("film %s: there is no place named %s" % [film.id, shot.place])
		for line in shot.lines:
			if not book.speakers.has(line.step.who):
				found.append("%s: there is no speaker named %s" % [line.step.line, line.step.who])
			if not line.step.face in FACES:
				found.append("%s has an unknown face %s" % [line.step.line, line.step.face])


# --- Tasks ------------------------------------------------------------------------


static func _check_quest(
	book: DialogueBook, quest: StoryQuest, quests: Array, films: Array[StringName],
	words: Dictionary, found: PackedStringArray, used: Dictionary
) -> void:
	found.append_array(quest.problems)
	_check_text(quest.title(), LONGEST_TITLE, words, found, used)
	_check_text(quest.about(), LONGEST_ABOUT, words, found, used)
	for other: StringName in quest.after + ([quest.closes_with] if not quest.closes_with.is_empty() else []):
		if not quests.any(func(known: StoryQuest) -> bool: return known.id == other):
			found.append("quest %s: there is no task named %s" % [quest.id, other])
	var places := WorldPlaces.read()
	for step: StoryQuest.Step in quest.steps + ([quest.begin] if quest.begin != null else []):
		if step.kind != StoryQuest.Step.Kind.FILM and step != quest.begin:
			_check_text(step.goal, LONGEST_GOAL, words, found, used)
		for place in step.at:
			if places.find(place).is_empty():
				found.append("quest %s: there is no place named %s" % [quest.id, place])
		for person: StringName in step.who + ([step.guest] if not step.guest.is_empty() else []):
			if not book.speakers.get(person, {}).has("enemy"):
				found.append("quest %s: there is nobody named %s" % [quest.id, person])
		if step.kind == StoryQuest.Step.Kind.FILM and not step.film in films:
			found.append("quest %s: there is no film named %s" % [quest.id, step.film])
		if step.kind == StoryQuest.Step.Kind.TALK:
			var talk: DialogueTalk = book.talks.get(step.talk)
			if talk == null:
				found.append("quest %s: there is no talk named %s" % [quest.id, step.talk])
			elif not talk.is_called or not talk.when.is_empty():
				found.append("quest %s: the talk %s must be called and have no conditions" % [quest.id, step.talk])
			elif not step.guest.is_empty() and not step.guest in talk.cast:
				found.append("quest %s: %s has no part in %s" % [quest.id, step.guest, step.talk])

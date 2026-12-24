class_name FilmReel
extends RefCounted
## A film: its music and its shots, read from resources/story/films/<id>.json. Words are not in
## the file but in the texts of the conversations, in a group named film_<id>. DialogueCheck
## also reads films, so a missing word or an unknown person is found by the same tests.

const FOLDER := "res://resources/story/films"
const FILM_KEYS: PackedStringArray = ["about", "music", "shots"]
const SHOT_KEYS: PackedStringArray = [
	"about", "place", "subject", "from", "to", "look", "look_to", "fov", "fov_to", "hour", "weather", "seconds",
	"enter", "fade_in", "fade_out", "cast", "lights", "lines", "sounds", "card",
]
const PART_KEYS: PackedStringArray = ["who", "at", "to", "facing", "clip", "face", "gaze", "watches", "armed", "flies"]
const GLOW_KEYS: PackedStringArray = ["from", "to", "size", "tone", "start", "seconds", "count", "spread", "tail"]
const LINE_KEYS: PackedStringArray = ["who", "line", "at", "face", "clip"]

var id: StringName
var music: String
var shots: Array[FilmShot] = []
var problems: PackedStringArray = []


static func names() -> Array[StringName]:
	var found: Array[StringName] = []
	for file in ResourceLoader.list_directory(FOLDER):
		if file.ends_with(".json"):
			found.append(StringName(file.get_basename()))
	found.sort()
	return found


static func read(film: StringName) -> FilmReel:
	var path := FOLDER.path_join("%s.json" % film)
	var file := load(path) as JSON if ResourceLoader.exists(path) else null
	return from_data(film, file.data if file != null and file.data is Dictionary else {})


static func from_data(film: StringName, source: Dictionary) -> FilmReel:
	var reel := FilmReel.new()
	reel.id = film
	reel._mind_keys(source, FILM_KEYS)
	reel.music = str(source.get("music", ""))
	for entry: Dictionary in source.get("shots", []):
		reel.shots.append(reel._read_shot(entry))
	for shot in reel.shots:
		if not shot.subject.is_empty() and not shot.parts.any(func(part: FilmShot.Part) -> bool: return part.who == shot.subject):
			reel.problems.append("film %s: %s is the subject of a shot without her" % [film, shot.subject])
	if reel.shots.is_empty():
		reel.problems.append("film %s has no shots" % film)
	return reel


## Everybody who is seen.
func cast() -> Array[StringName]:
	var found: Array[StringName] = []
	for shot in shots:
		for part in shot.parts:
			if not part.who in found:
				found.append(part.who)
	return found


func texts() -> Array[StringName]:
	var found: Array[StringName] = []
	for shot in shots:
		found.append_array(shot.card)
		for line in shot.lines:
			found.append(line.step.line)
	return found


func _read_shot(source: Dictionary) -> FilmShot:
	_mind_keys(source, SHOT_KEYS)
	var shot := FilmShot.new()
	shot.place = str(source.get("place", ""))
	shot.subject = StringName(source.get("subject", ""))
	shot.from = _point(source, "from", Vector3.ZERO)
	shot.to = _point(source, "to", shot.from)
	shot.look = _point(source, "look", Vector3.FORWARD)
	shot.look_to = _point(source, "look_to", shot.look)
	shot.fov = source.get("fov", 50.0)
	shot.fov_to = source.get("fov_to", shot.fov)
	shot.hour = source.get("hour", 12.0)
	shot.weather = StringName(source.get("weather", "clear"))
	shot.seconds = source.get("seconds", 5.0)
	shot.enter = {"black": FilmShot.Enter.BLACK, "white": FilmShot.Enter.WHITE}.get(source.get("enter", "cut"), FilmShot.Enter.CUT)
	shot.fade_in = source.get("fade_in", 0.0 if shot.enter == FilmShot.Enter.CUT else 0.8)
	shot.fade_out = source.get("fade_out", 0.0)
	for key: Variant in source.get("card", []):
		shot.card.append(_text_id(str(key)))
	for entry: Dictionary in source.get("cast", []):
		shot.parts.append(_read_part(entry))
	for entry: Dictionary in source.get("lights", []):
		shot.glows.append(_read_glow(entry))
	for entry: Dictionary in source.get("lines", []):
		shot.lines.append(_read_line(entry))
	var heard: Dictionary = source.get("sounds", {})
	for sound: String in heard:
		shot.sounds[StringName(sound)] = heard[sound]
	return shot


func _read_part(source: Dictionary) -> FilmShot.Part:
	_mind_keys(source, PART_KEYS)
	var part := FilmShot.Part.new()
	part.who = StringName(source.get("who", ""))
	part.from = _point(source, "at", Vector3.ZERO)
	part.to = _point(source, "to", part.from)
	part.facing = source.get("facing", 0.0)
	part.clip = StringName(source.get("clip", ""))
	part.face = StringName(source.get("face", "Calm"))
	part.gaze = _point(source, "gaze", Vector3.INF)
	part.watches = StringName(source.get("watches", ""))
	part.is_armed = source.get("armed", false)
	part.is_lifted = source.get("flies", false)
	return part


func _read_glow(source: Dictionary) -> FilmShot.Glow:
	_mind_keys(source, GLOW_KEYS)
	var glow := FilmShot.Glow.new()
	glow.from = _point(source, "from", Vector3.ZERO)
	glow.to = _point(source, "to", glow.from)
	glow.size = source.get("size", 1.0)
	glow.tone = Color.from_string(str(source.get("tone", "")), Color("ffd27a"))
	glow.start = source.get("start", 0.0)
	glow.time = maxf(source.get("seconds", 1.0), 0.01)
	glow.count = int(source.get("count", 1))
	glow.spread = _point(source, "spread", Vector3.ZERO)
	glow.has_tail = source.get("tail", false)
	return glow


func _read_line(source: Dictionary) -> FilmShot.Line:
	_mind_keys(source, LINE_KEYS)
	var line := FilmShot.Line.new()
	line.at = source.get("at", 0.0)
	line.step = DialogueStep.new()
	line.step.who = StringName(source.get("who", ""))
	line.step.line = _text_id(str(source.get("line", "")))
	line.step.face = StringName(source.get("face", "Calm"))
	line.step.clip = StringName(source.get("clip", ""))
	return line


func _text_id(key: String) -> StringName:
	return StringName("film_%s.%s" % [id, key])


func _point(source: Dictionary, key: String, otherwise: Vector3) -> Vector3:
	if not source.has(key):
		return otherwise
	var parts: Array = source[key] if source[key] is Array else []
	if parts.size() != 3:
		problems.append("film %s: %s needs three numbers" % [id, key])
		return otherwise
	return Vector3(parts[0], parts[1], parts[2])


func _mind_keys(source: Dictionary, known: PackedStringArray) -> void:
	for key: Variant in source:
		if not str(key) in known:
			problems.append("film %s: there is no key named %s" % [id, key])

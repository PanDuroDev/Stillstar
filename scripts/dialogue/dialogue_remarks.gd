class_name DialogueRemarks
extends Node
## Short words while the game goes on. It listens to the world, asks the book for a remark that
## fits, and keeps them rare: each kind of moment has a rest, all of them share one, and nothing
## is said twice in a while. A more urgent remark may cut off a lesser one.

## A remark appeared, for tests and for a later recorded voice.
signal said(remark: DialogueRemark)

## Moment: how urgent it is, seconds until this kind may speak again, and how often it does.
const EVENTS: Dictionary[StringName, Array] = {
	&"explore": [0, 100.0, 1.0],
	&"weather": [1, 60.0, 1.0],
	&"night": [1, 120.0, 1.0],
	&"morning": [1, 120.0, 1.0],
	&"switched": [1, 30.0, 0.5],
	&"area": [2, 45.0, 1.0],
	&"found": [2, 45.0, 0.8],
	&"fight_begun": [3, 60.0, 0.5],
	&"fight_won": [3, 60.0, 0.7],
	&"health_low": [4, 60.0, 1.0],
	&"boss_met": [5, 20.0, 1.0],
	&"boss_fell": [5, 8.0, 1.0],
}
## Between any two remarks, and before one that is urgent.
const REST := 16.0
const URGENT_REST := 2.5
const URGENT := 3
## The same words wait at least this long.
const MEMORY := 420.0
const LONELY_TIME := 75.0
const LEAST_TIME := 2.2
## Letters that are read in a second.
const READING_PACE := 15.0
const LOW_HEALTH := 0.3
const WATCH_INTERVAL := 0.5
## A fight ends when no enemy has been near for this long.
const FIGHT_CALM := 3.0
const NIGHT := 0.6
const PARTY := [&"heroine", &"maren"]

## The player's setting, kept by GameSettings.
static var is_on: bool = true

var book: DialogueBook
var random := RandomNumberGenerator.new()
## The one that is heard now, or null.
var current: DialogueRemark
## Enemies that fell in this session.
var fallen: Array[StringName] = []

var _part: HudRemark
var _sounds: DialogueSounds
var _player: PlayerController
var _party: Party
var _life: Damageable
var _director: EnemyDirector
var _clock: float = 0.0
var _line: int = 0
var _line_left: float = 0.0
var _rest_left: float = 6.0
var _rests: Dictionary[StringName, float] = {}
var _heard: Dictionary[StringName, float] = {}
var _until_watch: float = 0.0
var _quiet: float = 0.0
var _was_low: bool = false
var _was_night: int = -1
var _weather: StringName
var _is_fight_won: bool = false
var _calm: float = 0.0
var _portraits: Dictionary[StringName, Texture2D] = {}


func setup(of_book: DialogueBook, part: HudRemark, sounds: DialogueSounds) -> void:
	book = of_book
	_part = part
	_sounds = sounds
	random.randomize()


func attend(player: PlayerController) -> void:
	_player = player
	_life = Damageable.of(player)
	_party = player.get_node_or_null(^"Party") as Party
	if _party != null:
		_party.switched.connect(func(_index: int) -> void: notice(&"switched"))
	var tracker := get_tree().get_first_node_in_group(AreaTracker.GROUP) as AreaTracker
	if tracker != null:
		tracker.entered.connect(func(_area: String) -> void: notice(&"area"))
	var atlas := WorldAtlas.of(self)
	if atlas != null:
		atlas.found.connect(func(_mark: MapMark) -> void: notice(&"found"))


## Enemies share a director that is made on first use, so it is looked for, not asked for.
func _find_enemies() -> void:
	if is_instance_valid(_director):
		return
	_director = get_tree().get_first_node_in_group(EnemyDirector.GROUP) as EnemyDirector
	if _director != null:
		_director.engaged.connect(_on_engaged)
		_director.enemy_fell.connect(_on_fell)


func _on_engaged(enemy: Enemy) -> void:
	if enemy.is_passive:
		return
	if _is_named(enemy):
		notice(&"boss_met", {&"enemy": enemy.data.id})
	elif _director.fighting().size() <= 1:
		notice(&"fight_begun", {&"enemy": enemy.data.id})


func _on_fell(enemy: Enemy) -> void:
	if not enemy.data.id in fallen:
		fallen.append(enemy.data.id)
	if _is_named(enemy):
		notice(&"boss_fell", {&"enemy": enemy.data.id})
	else:
		_is_fight_won = true


## Soldiers without a name speak too, but nobody marks their coming and their fall.
func _is_named(enemy: Enemy) -> bool:
	return book.speakers.has(enemy.data.id) and not book.speakers[enemy.data.id].get("common", false)


# --- Choosing -------------------------------------------------------------------


## Tells of a moment. Returns whether somebody says something about it.
func notice(event: StringName, more: Dictionary = {}) -> bool:
	if not is_on or not is_instance_valid(_player) or get_tree().paused:
		return false
	var rule: Array = EVENTS[event]
	var urgency: int = rule[0]
	if current != null and urgency <= EVENTS[current.event][0]:
		return false
	if _rests.get(event, 0.0) > _clock or random.randf() > rule[2]:
		return false
	if _rest_left > (REST - URGENT_REST if urgency >= URGENT else 0.0):
		return false
	var facts := DialogueFacts.gather(_player)
	facts[&"fallen"] = fallen
	facts.merge(more, true)
	var remark := pick(event, facts)
	if remark == null:
		return false
	_say(remark)
	return true


## The remark that asks for the most and fits, among those that were not heard lately.
func pick(event: StringName, facts: Dictionary) -> DialogueRemark:
	var best: Array[DialogueRemark] = []
	var most := -1
	for remark in book.remarks:
		if remark.event != event or _heard.get(remark.id, -MEMORY) + MEMORY > _clock:
			continue
		if not DialogueFacts.fits(remark.when, facts) or not _are_here(remark, facts):
			continue
		var weight := DialogueFacts.weight(remark.when)
		if weight > most:
			most = weight
			best.clear()
		if weight == most:
			best.append(remark)
	return best[random.randi() % best.size()] if not best.is_empty() else null


## An enemy only speaks when the moment is about that enemy.
func _are_here(remark: DialogueRemark, facts: Dictionary) -> bool:
	return remark.lines.all(func(line: DialogueStep) -> bool:
		return line.who in PARTY or line.who == facts.get(&"enemy", &""))


func _say(remark: DialogueRemark) -> void:
	current = remark
	_heard[remark.id] = _clock
	rest(remark.event)
	_quiet = 0.0
	_line = 0
	_show_line()
	said.emit(remark)


func _show_line() -> void:
	var line := current.lines[_line]
	var words := book.text(line.line)
	_line_left = maxf(LEAST_TIME, 1.0 + words.length() / READING_PACE)
	var tone: Color = DialoguePage.TONES.get(book.speakers[line.who].get("tone", "white"), UiStyle.PAPER)
	_part.say(book.name_of(line.who), words, tone, _portrait_of(line.who), book.is_right_to_left())
	_sounds.play(&"remark", float(book.speakers[line.who].get("voice", 1.0)))


## Keeps one kind of remark back for its usual rest.
func rest(event: StringName) -> void:
	_rests[event] = _clock + EVENTS[event][1]


func hush() -> void:
	current = null
	_part.hide_now()


## The party already has pictures. An enemy's is taken once, when he speaks for the first time.
func _portrait_of(speaker: StringName) -> Texture2D:
	if _party != null:
		for index in range(_party.members.size()):
			if _party.members[index].id == speaker:
				return _party.portraits[index]
	if not _portraits.has(speaker):
		_portraits[speaker] = null
		_take_portrait(speaker)
	return _portraits[speaker]


func _take_portrait(speaker: StringName) -> void:
	var data := load(str(book.speakers[speaker].get("enemy", ""))) as EnemyData
	if data == null or data.model_path.is_empty():
		return
	ResourceLoader.load_threaded_request(data.model_path)
	while ResourceLoader.load_threaded_get_status(data.model_path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	var scene := ResourceLoader.load_threaded_get(data.model_path) as PackedScene
	if scene == null:
		# The next words may try again.
		_portraits.erase(speaker)
		return
	var figure := scene.instantiate() as Node3D
	var studio := PortraitStudio.new()
	add_child(studio)
	_portraits[speaker] = await studio.take(figure)
	studio.queue_free()
	figure.free()
	if current != null and current.lines[_line].who == speaker:
		_part.show_portrait(_portraits[speaker])


# --- Time -----------------------------------------------------------------------


func _process(delta: float) -> void:
	_clock += delta
	if current != null:
		_line_left -= delta
		if _line_left <= 0.0:
			_line += 1
			if _line < current.lines.size():
				_show_line()
			else:
				current = null
				_rest_left = REST
	else:
		_rest_left = maxf(_rest_left - delta, 0.0)
	if not is_on and current != null:
		hush()
	_part.update(delta, current != null)
	_until_watch -= delta
	if _until_watch <= 0.0 and is_instance_valid(_player):
		_until_watch = WATCH_INTERVAL
		_watch()


func _watch() -> void:
	_find_enemies()
	var is_low := _life != null and _life.is_alive() and _life.health < _life.maximum_health * LOW_HEALTH
	if is_low and not _was_low:
		notice(&"health_low")
	_was_low = is_low
	var is_fighting := _director != null and not _director.fighting().is_empty()
	_calm = 0.0 if is_fighting else _calm + WATCH_INTERVAL
	if _is_fight_won and _calm >= FIGHT_CALM:
		_is_fight_won = false
		notice(&"fight_won")
	if is_fighting:
		_quiet = 0.0
		return
	var clock := DayClock.of(self)
	if clock != null:
		var is_night := 1 if clock.night() > NIGHT else 0
		if _was_night >= 0 and is_night != _was_night:
			notice(&"night" if is_night == 1 else &"morning")
		_was_night = is_night
	var weather := DialogueFacts.weather_of(self)
	if weather != null:
		var spell := weather.spell_here()
		if not _weather.is_empty() and spell != _weather:
			notice(&"weather")
		_weather = spell
	_quiet += WATCH_INTERVAL
	if _quiet > LONELY_TIME:
		_quiet = LONELY_TIME * 0.5
		notice(&"explore")

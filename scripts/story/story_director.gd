class_name StoryDirector
extends Node
## Leads the tasks of the story. It opens each one when its time has come, watches the places,
## the fights, the talks, and the films that they ask for, and offers their talks through
## DialogueSpots, so a conversation of the story works like any other. docs/quests.md has the
## whole picture.

signal changed
signal opened(quest: StoryQuest)
signal finished(quest: StoryQuest)

const GROUP := &"story_director"
const WATCH_TIME := 0.25
## How near one comes to a place for a talk with the other character, and with a guest.
const TALK_REACH := 8.0
const GUEST_REACH := 5.0
## The spot of a talk that can be had anywhere floats this high above her, so that every other
## spot is nearer.
const FLOAT := 5.0
## After one talk of the story the next one waits a little.
const REST := 8.0
## A soldier belongs to a camp whose edge is this near.
const CAMP_ROOM := 40.0

var quests: Dictionary[StringName, StoryQuest] = {}
var record := StoryLog.new()
## Where the log is kept. Empty while nothing may be written, as in tests and tools.
var file: String = ""

var _player: PlayerController
var _talking: DialogueDirector
var _enemies: EnemyDirector
var _camps: WorldCamps
var _places := WorldPlaces.read()
## Spots and guests of the talks that are due, by task.
var _spots: Dictionary[StringName, DialogueSpot] = {}
var _guests: Dictionary[StringName, StoryGuest] = {}
var _leaving: Array[StoryGuest] = []
var _until_watch: float = 0.0
var _rest_left: float = 0.0
var _is_showing: bool = false
var _camp_of: Dictionary[StringName, String] = {}


static func of(node: Node) -> StoryDirector:
	return node.get_tree().get_first_node_in_group(GROUP) as StoryDirector


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	quests = StoryQuest.all()
	set_process(false)
	_begin.call_deferred()


func _begin() -> void:
	_player = get_tree().get_first_node_in_group(&"player") as PlayerController
	_talking = DialogueDirector.of(self)
	if _player == null or _talking == null:
		push_error("The story needs a player and a DialogueDirector.")
		return
	_enemies = EnemyDirector.of(self)
	_enemies.enemy_fell.connect(_on_fell)
	_talking.ended.connect(_on_talk_ended)
	for camps: WorldCamps in get_tree().root.find_children("*", "WorldCamps", true, false):
		_camps = camps
	_find_homes()
	if GameMenu.is_launched(owner if owner != null else self):
		file = StoryLog.FILE
		record.restore(quests, file)
	_remind()
	set_process(true)
	settle()


## Who lives in which camp, for those with a name; the easier camp comes first in the table.
func _find_homes() -> void:
	var table := WorldCamps.table()
	for camp: String in table:
		for member: String in table[camp]["members"]:
			if not member.is_empty() and not member.begins_with("trooper"):
				_camp_of[StringName(member)] = camp


## What was heard and who was beaten before counts for the other conversations, too.
func _remind() -> void:
	for id in quests:
		var quest := quests[id]
		var reached: int = quest.steps.size() if id in record.done else record.steps.get(id, StoryLog.WAITING)
		if quest.begin != null and (id in record.done or reached >= 0):
			_talking.heard[quest.begin.talk] = 1
		for index in range(maxi(reached, 0)):
			if quest.steps[index].kind == StoryQuest.Step.Kind.TALK:
				_talking.heard[quest.steps[index].talk] = 1
	_talking.remarks.fallen.assign(record.fallen)
	if _camps != null:
		_camps.leave_out(record.fallen)


# --- What is open -------------------------------------------------------------------


func is_open(id: StringName) -> bool:
	return record.steps.has(id)


## Open, but nobody has spoken about it yet.
func is_waiting(id: StringName) -> bool:
	return record.steps.get(id, 0) == StoryLog.WAITING


## The step that a task is at, or the talk that opens it. Null when it is not open.
func step_of(id: StringName) -> StoryQuest.Step:
	if not is_open(id):
		return null
	return quests[id].begin if is_waiting(id) else quests[id].steps[record.steps[id]]


func followed() -> StoryQuest:
	return quests.get(record.followed)


func follow(id: StringName) -> void:
	if is_open(id):
		record.followed = id
		_keep()


## How much of a step is done.
func progress(id: StringName) -> int:
	var step := step_of(id)
	if step == null:
		return 0
	match step.kind:
		StoryQuest.Step.Kind.GO:
			return record.seen.get(id, PackedStringArray()).size()
		StoryQuest.Step.Kind.BEAT:
			if step.who.is_empty():
				return mini(record.falls.get(step.at[0], 0), step.count)
			return mini(step.who.filter(func(person: StringName) -> bool: return person in record.fallen).size(), step.count)
	return 0


## Opens what may open and passes every step that is done already, until nothing moves.
func settle() -> void:
	var is_moving := true
	while is_moving:
		is_moving = false
		for quest: StoryQuest in quests.values():
			if quest.id in record.done:
				continue
			var is_closed := quest.closes_with in record.done
			if is_closed or not is_open(quest.id):
				if is_closed:
					record.steps.erase(quest.id)
				elif quest.after.all(func(other: StringName) -> bool: return other in record.done):
					record.steps[quest.id] = StoryLog.WAITING if quest.begin != null else 0
					_call_back(quest)
					if quest.begin == null:
						_announce_opened(quest)
					is_moving = true
				continue
			var step := step_of(quest.id)
			if step.kind in [StoryQuest.Step.Kind.GO, StoryQuest.Step.Kind.BEAT] and progress(quest.id) >= step.count:
				_pass_step(quest)
				is_moving = true
	if not is_open(record.followed):
		record.followed = _next_to_follow()
	_set_talks()
	_keep()


func _pass_step(quest: StoryQuest) -> void:
	var was_waiting := is_waiting(quest.id)
	record.seen.erase(quest.id)
	record.steps[quest.id] += 1
	if was_waiting:
		if quest.kind == StoryQuest.Kind.SIDE:
			record.followed = quest.id
		_announce_opened(quest)
	elif record.steps[quest.id] >= quest.steps.size():
		record.steps.erase(quest.id)
		record.done.append(quest.id)
		finished.emit(quest)


## The main story first. Several tasks may open at once, and only one of them is called out.
func _next_to_follow() -> StringName:
	for id in quests:
		if is_open(id) and (quests[id].kind == StoryQuest.Kind.MAIN or not is_waiting(id)):
			return id
	return &""


func _announce_opened(quest: StoryQuest) -> void:
	if quest.kind == StoryQuest.Kind.SIDE or not quests.values().any(func(other: StoryQuest) -> bool: return other.is_lead and other != quest and other.act == quest.act):
		opened.emit(quest)


## Somebody beaten before her time is back when the story asks for her.
func _call_back(quest: StoryQuest) -> void:
	for step in quest.steps:
		if _camps != null and not step.who.is_empty():
			_camps.call_back(step.who.filter(func(person: StringName) -> bool: return not person in record.fallen))


func _keep() -> void:
	if not file.is_empty():
		var error := record.save(file)
		if error != OK:
			push_warning("The story could not be saved: %s." % error_string(error))
	changed.emit()


# --- Where to go ----------------------------------------------------------------------


## Where the next thing of a task happens, or INF when it can be anywhere.
func goal_of(id: StringName) -> Vector3:
	var step := step_of(id)
	if step == null:
		return Vector3.INF
	if step.kind == StoryQuest.Step.Kind.TALK:
		return _talk_place(step)
	if not step.who.is_empty():
		for camp: String in WorldCamps.table():
			if step.who.any(func(person: StringName) -> bool: return not person in record.fallen and _camp_of.get(person) == camp):
				return _places.find(camp)["point"]
		return Vector3.INF
	var nearest := Vector3.INF
	for place in step.at:
		var point: Vector3 = _places.find(place)["point"]
		var is_nearer := not nearest.is_finite() or _gap(point) < _gap(nearest)
		if not place in record.seen.get(id, PackedStringArray()) and is_nearer:
			nearest = point
	return nearest


## Every talk that waits at a place now, with whatever would open or carry on a task.
func signs() -> Array[Vector3]:
	var found: Array[Vector3] = []
	for id in _spots:
		if not step_of(id).at.is_empty():
			found.append(_spots[id].global_position)
	return found


## The nearest of them that is not where the followed task leads, or INF.
func nearest_talk(reach: float) -> Vector3:
	var nearest := Vector3.INF
	var goal := goal_of(record.followed)
	for point in signs():
		if _gap(point) < reach and point != goal:
			nearest = point
			reach = _gap(point)
	return nearest


func _talk_place(step: StoryQuest.Step) -> Vector3:
	if step.at.is_empty():
		return Vector3.INF
	var place := _places.find(step.at[0])
	if step.spot.is_finite():
		var point: Vector3 = place["point"] + step.spot
		var height := _enemies.terrain_height(point)
		return Vector3(point.x, height, point.z) if is_finite(height) else point
	return place["landing"] if step.reach <= 0.0 and (place["landing"] as Vector3).is_finite() else place["point"]


## Metres over the ground.
func _gap(point: Vector3) -> float:
	return Vector2(point.x - _player.global_position.x, point.z - _player.global_position.z).length()


# --- Talks ----------------------------------------------------------------------------


## One spot for each talk that is due, and a body for whoever waits at it.
func _set_talks() -> void:
	for id: StringName in _spots.keys():
		var step := step_of(id)
		if step == null or step.kind != StoryQuest.Step.Kind.TALK or step.talk != _spots[id].talks[0]:
			_spots[id].queue_free()
			_spots.erase(id)
			if _guests.has(id):
				_guests[id].is_over = true
				_leaving.append(_guests[id])
				_guests.erase(id)
	for id: StringName in record.steps:
		var step := step_of(id)
		if step.kind != StoryQuest.Step.Kind.TALK or _spots.has(id):
			continue
		var spot := DialogueSpot.new()
		spot.name = String(step.talk).to_pascal_case()
		spot.talks = [step.talk]
		spot.is_sudden = step.is_sudden
		spot.radius = step.reach if step.reach > 0.0 else (TALK_REACH if step.guest.is_empty() else GUEST_REACH)
		spot.visible = false
		_spots[id] = spot
		add_child(spot)
		if not step.at.is_empty():
			spot.global_position = _talk_place(step)
			if not step.guest.is_empty():
				_guests[id] = StoryGuest.new(step.guest, spot.global_position, self)
		else:
			spot.radius = FLOAT * 1.5


func _on_talk_ended(talk: StringName) -> void:
	# A talk that is cut off because the world goes away was not heard.
	if not is_inside_tree() or not _talking.is_inside_tree():
		return
	for id: StringName in record.steps.keys():
		var step := step_of(id)
		if step != null and step.kind == StoryQuest.Step.Kind.TALK and step.talk == talk:
			_pass_step(quests[id])
			_rest_left = REST
			settle()


## Decides which spots can be used now.
func _watch_talks() -> void:
	var clock := DayClock.of(self)
	var hour := clock.hour if clock != null else 12.0
	var is_at_place := false
	for id in _spots:
		var step := step_of(id)
		var spot := _spots[id]
		if step.at.is_empty():
			continue
		var guest: StoryGuest = _guests.get(id)
		if guest != null:
			spot.guest_path = spot.get_path_to(guest.body) if guest.body != null else ^""
		var is_near := spot.global_position.distance_to(_player.global_position) <= spot.radius
		spot.visible = _rest_left <= 0.0 and step.fits_hour(hour) and (guest == null or guest.body != null)
		is_at_place = is_at_place or is_near and spot.visible
		if is_near and _rest_left <= 0.0 and _talking.refusal(spot.guest()).is_empty():
			if not step.fits_hour(hour) and not is_waiting(id) and clock != null and clock._hours_to_skip <= 0.0:
				# She waits here until the time has come, and the sky runs by.
				clock.skip_hours(fposmod(float(step.hours[0]) - hour, 24.0) + 0.1)
			_bring_speaker(step)
	var first := _first_floating()
	for id in _spots:
		if step_of(id).at.is_empty():
			_spots[id].global_position = _player.global_position + Vector3.UP * FLOAT
			_spots[id].visible = _rest_left <= 0.0 and not is_at_place and id == first


## Talks that can be had anywhere come one after the other: what cannot wait, then the task that
## is followed, and then the rest.
func _first_floating() -> StringName:
	var best := &""
	for id in quests:
		if not _spots.has(id) or not step_of(id).at.is_empty():
			continue
		if step_of(id).is_sudden:
			return id
		if best.is_empty() or id == record.followed:
			best = id
	return best


## Whoever is in play makes room for the one of the party who has a part in the talk.
func _bring_speaker(step: StoryQuest.Step) -> void:
	var party := _player.get_node_or_null(^"Party") as Party
	var cast := _talking.book.talks[step.talk].cast
	if party == null or party.members[party.active].id in cast or not party.can_switch():
		return
	for index in range(party.members.size()):
		if party.members[index].id in cast:
			party.switch_to(index)
			return


# --- Watching -------------------------------------------------------------------------


func _process(delta: float) -> void:
	_rest_left = maxf(_rest_left - delta, 0.0)
	for guest: StoryGuest in _guests.values():
		guest.update(delta, _player, _enemies)
	for guest: StoryGuest in _leaving.duplicate():
		if guest.update(delta, _player, _enemies):
			_leaving.erase(guest)
	_until_watch -= delta
	if _until_watch <= 0.0:
		_until_watch = WATCH_TIME
		watch()


func watch() -> void:
	if _is_showing or _talking.is_talking():
		return
	_watch_ways()
	_watch_talks()
	for id: StringName in record.steps:
		var step := step_of(id)
		if step.kind == StoryQuest.Step.Kind.FILM and _talking.refusal().is_empty():
			_show_film(quests[id], step.film)
			return


func _watch_ways() -> void:
	var is_new := false
	for id: StringName in record.steps:
		var step := step_of(id)
		if step.kind != StoryQuest.Step.Kind.GO:
			continue
		for place in step.at:
			var there := _places.find(place)
			var known: PackedStringArray = record.seen.get(id, PackedStringArray())
			if not place in known and _gap(there["point"]) < (step.reach if step.reach > 0.0 else float(there["reach"])):
				known.append(place)
				record.seen[id] = known
				is_new = true
	if is_new:
		settle()


func _show_film(quest: StoryQuest, film: StringName) -> void:
	var theatre := FilmTheatre.of(self)
	_is_showing = true
	if theatre == null or not await theatre.play(film):
		# The story must not stand still because a picture is missing.
		push_warning("The film %s was not shown." % film)
	if not is_inside_tree():
		return
	_is_showing = false
	_pass_step(quest)
	settle()


func _on_fell(enemy: Enemy) -> void:
	var id := enemy.data.id
	if _camp_of.has(id):
		var is_asked := record.steps.keys().any(func(quest: StringName) -> bool:
			return quests[quest].steps.any(func(step: StoryQuest.Step) -> bool: return id in step.who))
		if not is_asked or id in record.fallen:
			return
		record.fallen.append(id)
		if _camps != null:
			_camps.leave_out(record.fallen)
	else:
		var camp := _camp_near(enemy.global_position)
		if camp.is_empty():
			return
		record.falls[camp] = record.falls.get(camp, 0) + 1
	settle()


func _camp_near(point: Vector3) -> String:
	for camp: String in WorldCamps.table():
		var place := _places.find(camp)
		if (place["point"] as Vector3).distance_to(point) < float(place["radius"]) + CAMP_ROOM:
			return camp
	return ""

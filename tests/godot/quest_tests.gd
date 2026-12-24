extends SceneTree
## Headless checks of the tasks: their data, the file of the story, every talk at its place in
## the world, and the main story from the first morning to the last cup.
## godot --headless --fixed-fps 60 --path . --script res://tests/godot/quest_tests.gd

const WORLD_SCENE := "res://scenes/world/world.tscn"
const FILE := "user://quest_test.json"
const LONGEST_WAIT := 900

var _assertion_count := 0
var _failure_count := 0
var _world: Node
var _story: StoryDirector
var _talking: DialogueDirector
var _player: PlayerController
var _party: Party
var _clock: DayClock
var _told: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_data()
	_test_file()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	await _wait(60)
	_story = StoryDirector.of(_world)
	_talking = DialogueDirector.of(_world)
	_player = get_first_node_in_group(&"player") as PlayerController
	_party = _player.get_node(^"Party") as Party
	_clock = DayClock.of(_world)
	_clock.is_running = false
	_clock.hour = 12.0
	_expect(_story != null and _story.file.is_empty(), "the world leads the story, and a test writes nothing")
	_story.opened.connect(func(quest: StoryQuest) -> void: _told.append("+" + quest.id))
	_story.finished.connect(func(quest: StoryQuest) -> void: _told.append("-" + quest.id))
	await _test_first_road()
	await _test_masks()
	await _test_page()
	await _test_side()
	await _test_last_acts()
	print("Quest tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame


# --- Data -----------------------------------------------------------------------------


func _test_data() -> void:
	var quests := StoryQuest.all()
	var problems := DialogueCheck.problems(DialogueBook.shared(), FilmReel.names(), quests.values())
	_expect(problems.is_empty(), "the tasks have no mistakes: %s" % "; ".join(problems))
	_expect(quests.keys()[0] == &"first_road", "the first road comes first")
	_expect(quests.keys().find(&"seven_masks") < quests.keys().find(&"mask_noct"), "a lead comes before its parts")
	# Every task can be reached.
	var done: Array[StringName] = []
	var is_moving := true
	while is_moving:
		is_moving = false
		for quest: StoryQuest in quests.values():
			if not quest.id in done and quest.after.all(func(other: StringName) -> bool: return other in done):
				done.append(quest.id)
				is_moving = true
	_expect(done.size() == quests.size(), "every task can be reached")
	var broken := StoryQuest.from_data(&"broken", {"kind": "main", "steps": [{"kind": "go"}, {"kind": "fly"}, {"kind": "talk", "wrong": 1}]})
	_expect(broken.problems.size() >= 4, "mistakes are reported")


func _test_file() -> void:
	var quests := StoryQuest.all()
	var log := StoryLog.new()
	log.done = [&"first_road"]
	log.steps = {&"cups": 0, &"crown": StoryLog.WAITING}
	log.seen = {&"cups": PackedStringArray(["tea_house_112_-368"])}
	log.fallen = [&"noct"]
	log.falls = {"camp_-224_432": 4}
	log.followed = &"cups"
	_expect(log.save(FILE) == OK, "the story is written")
	var again := StoryLog.new()
	again.restore(quests, FILE)
	for key: StringName in [&"done", &"steps", &"seen", &"fallen", &"falls", &"followed"]:
		_expect(again.get(key) == log.get(key), "%s comes back" % key)
	for text: String in [
		"nonsense", "[]", "{}", '{"steps": {"cups": 99, "nobody": 1, "first_road": "x", "catch": -1}, "done": [3, "nobody"], "followed": "cups"}',
		'{"steps": [], "seen": 3, "fallen": {}, "falls": {"a": "b"}, "done": null}',
	]:
		var file := FileAccess.open(FILE, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		var damaged := StoryLog.new()
		damaged.restore(quests, FILE)
		_expect(damaged.steps.is_empty() and damaged.done.is_empty() and damaged.followed.is_empty(), "a damaged file is no story: %s" % text)
	for path: String in [FILE, FILE + ".broken"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


# --- In the world ---------------------------------------------------------------------


func _go(point: Vector3) -> void:
	await FastTravel.move(_player, point, point + Vector3(0.0, 0.0, 5.0))
	await _wait(30)


## Stands beside the place of a talk, takes the offer as a player would, and hears it out.
func _talk(quest: StringName, talk: StringName) -> void:
	var step := _story.step_of(quest)
	_expect(step != null and step.talk == talk, "%s waits for %s" % [quest, talk])
	if step == null or step.talk != talk:
		return
	_story.follow(quest)
	_story._rest_left = 0.0
	if not step.at.is_empty():
		var goal := _story.goal_of(quest)
		_expect(goal in _story.signs(), "%s has a sign" % talk)
		await _go(goal + (Vector3(2.0, 0.0, 0.0) if not step.guest.is_empty() else Vector3.ZERO))
		_expect(_player.global_position.distance_to(goal) < 4.0, "one can stand at %s, which is %s away" % [talk, _player.global_position - goal])
	for _frame in range(LONGEST_WAIT):
		if _talking.is_talking() or _talking._offer == talk:
			break
		await physics_frame
	if not _talking.is_talking():
		_expect(_talking._offer == talk, "%s is offered (%s, %s)" % [talk, _talking._offer, _talking.refusal()])
		_expect(_talking._accept_offer(), "%s begins" % talk)
	await _hear_out(talk)
	_expect(_story.step_of(quest) != step, "%s carries %s on" % [talk, quest])


func _hear_out(talk: StringName) -> void:
	for _frame in range(LONGEST_WAIT):
		if _talking.state == DialogueDirector.State.TALKING:
			break
		await process_frame
	_expect(_talking.run != null and _talking.run.talk.id == talk, "%s is heard" % talk)
	_talking.skip()
	for _frame in range(LONGEST_WAIT):
		if not _talking.is_talking():
			break
		await process_frame
	_expect(not _talking.is_talking() and not paused, "%s ends" % talk)
	await _wait(3)


func _beat(id: StringName, place: Vector3) -> void:
	var enemies := EnemyDirector.of(_world)
	var enemy := enemies.fetch(load("res://resources/enemies/masked/%s.tres" % id) as EnemyData, 1, place, Vector3.FORWARD, _world)
	enemies.enemy_fell.emit(enemy)
	enemies.give_back(enemy)


func _clear_camps() -> void:
	for spawner: EnemySpawner in _world.get_node(^"Actors/WorldCamps").get_children():
		spawner.is_enabled = false
		spawner.clear()


func _point(id: String) -> Vector3:
	return WorldPlaces.read().find(id)["point"]


func _test_first_road() -> void:
	_clear_camps()
	_expect(_story.record.steps.keys() == [&"first_road"] and _story.is_waiting(&"first_road"), "only the first road is open")
	_expect(_story.followed().id == &"first_road", "and it is followed")
	await _talk(&"first_road", &"first_morning")
	_expect(_told == ["+first_road"], "the task is called out")
	_expect(_story.goal_of(&"first_road") == _point("camp_-224_432"), "the camp is the goal")
	await _go(_point("camp_-224_432") + Vector3(50.0, 0.0, -40.0))
	await _wait(30)
	_expect(_story.record.steps[&"first_road"] == 1, "coming near is enough")
	for index in range(4):
		_expect(_story.progress(&"first_road") == index, "%d are beaten" % index)
		_beat(&"trooper_blade", _point("camp_-224_432"))
	await _talk(&"first_road", &"first_road_open")
	_expect(&"first_road" in _story.record.done, "the first road is open")
	_expect(_told.slice(1) == ["-first_road", "+seven_masks"], "one task ends and one is called out: %s" % [_told])
	_expect(_story.followed().id == &"seven_masks", "the seven are followed")
	_expect(_story.goal_of(&"seven_masks") == _point("camp_-128_-440"), "the easiest camp comes first")


func _test_masks() -> void:
	_beat(&"sovra", _point("leader_1536_-1000"))
	_expect(not &"sovra" in _story.record.fallen, "nobody falls before her time")
	var talks: Array[StringName] = [&"no_graves", &"same_words"]
	var count := 0
	for person: StringName in [&"noct", &"mirage", &"vesk", &"thorn", &"wisp", &"rook", &"cinder"]:
		var quest := StringName("mask_" + person)
		var camp := _story.quests[quest].steps[0].at[0]
		_beat(person, _point(camp))
		count += 1
		_expect(person in _story.record.fallen, "%s is beaten" % person)
		var spawner := _world.get_node(NodePath("Actors/WorldCamps/" + camp)) as EnemySpawner
		_expect(person in spawner.absent, "%s does not come back" % person)
		await _go(WorldPlaces.read().find(camp)["landing"])
		await _wait(30)
		await _talk(quest, StringName("after_" + person))
		_expect(quest in _story.record.done, "%s is done" % quest)
		if count in [2, 5]:
			await _talk(&"seven_masks", talks.pop_front())
	_expect(&"seven_masks" in _story.record.done, "all seven are beaten")


func _test_page() -> void:
	var menu := _world.get_node(^"GameMenu") as GameMenu
	menu.open_pause()
	menu._page.chosen.emit(&"tasks")
	var page := menu._page as QuestsPage
	_expect(page != null and page._rows.size() == 1, "the page lists the open main task")
	for index in range(3):
		page._tabs.pick(index)
		await process_frame
		_expect(root.gui_get_focus_owner() != null, "tab %d has a focus" % index)
	_expect(page._rows.size() == _story.record.done.size(), "finished tasks stay to be read")
	menu.resume()
	await _wait(5)


func _test_side() -> void:
	await _talk(&"blue_door", &"blue_door")
	_expect(_story.followed().id == &"blue_door", "a side task is followed once it was taken")
	await _talk(&"blue_door", &"blue_door_found")
	_expect(_story.followed().id == &"crown", "and then the main story again")
	await _talk(&"cups", &"cups_begin")
	for place: String in ["tea_house_480_-1720", "tea_house_112_-368"]:
		await _go(WorldPlaces.read().find(place)["landing"])
		await _wait(30)
	await _talk(&"cups", &"cups_end")
	await _talk(&"the_way_they_went", &"sea_begin")
	for place: String in ["colossus_344_1640", "ship_wreck_1424_1648"]:
		await _go(WorldPlaces.read().find(place)["landing"])
		await _wait(30)
	await _talk(&"the_way_they_went", &"sea_end")
	await _talk(&"three_bells", &"bells_begin")
	for place: String in ["bell_tower_-464_872", "bell_tower_-1664_608"]:
		await _go(WorldPlaces.read().find(place)["landing"])
		await _wait(30)
	await _talk(&"three_bells", &"bells_end")
	await _talk(&"star_iron", &"iron_begin")
	await _talk(&"star_iron", &"iron_end") if _story.record.steps.get(&"star_iron") == 1 else await _iron()
	for place: String in ["moon_gate_-1264_1072", "stone_ring_-1056_1248"]:
		await _go(WorldPlaces.read().find(place)["landing"])
		await _wait(30)
	_party.switch_to(1)
	await _talk(&"catch", &"wisp_caught")
	_expect(_party.members[_party.active].id == &"heroine", "whoever has a part comes to the talk")
	_expect(is_equal_approx(_clock.hour, 12.0), "the day stands still for a talk without an hour")
	await _talk(&"clean_air", &"noct_air")
	_expect(_clock.night() > 0.5, "the night came while they waited")
	_clock.hour = 21.0
	await _talk(&"late_star", &"star_begin")
	_clock.hour = 12.0


func _iron() -> void:
	await _go(WorldPlaces.read().find("giant_sword_-368_1280")["landing"])
	await _wait(30)
	await _talk(&"star_iron", &"iron_end")


func _test_last_acts() -> void:
	_story.follow(&"crown")
	await _talk(&"crown", &"one_left")
	await _go(WorldPlaces.read().find("leader_1536_-1000")["landing"])
	await _wait(30)
	_beat(&"sovra", _point("leader_1536_-1000"))
	await _talk(&"crown", &"after_sovra")
	await _talk(&"three_hundred", &"rook_gate")
	await _talk(&"three_hundred", &"rook_after")
	_expect(_story.is_open(&"late_star"), "the late star still waits")
	await _go(WorldPlaces.read().find("gate_row_-704_664")["landing"])
	await _film(&"lift")
	await _talk(&"open_road", &"the_truth")
	_expect(not _story.is_open(&"late_star") and not &"late_star" in _story.record.done, "what makes no sense any more goes")
	await _talk(&"her_voice", &"sovra_voices")
	await _talk(&"her_voice", &"make_up")
	await _talk(&"let_them_walk", &"at_the_tree")
	await _film(&"ending")
	await _talk(&"let_them_walk", &"more_cups")
	_expect(_story.record.steps.is_empty() and _story.followed() == null, "the story is told")
	_expect(_story.goal_of(&"") == Vector3.INF and HudQuest.words_of(_story)[1].is_empty(), "and nothing is left to do")


func _film(film: StringName) -> void:
	_story._rest_left = 0.0
	var films := FilmTheatre.of(_world)
	for _frame in range(LONGEST_WAIT):
		if films.is_playing():
			break
		await process_frame
	_expect(films.is_playing() and films.reel.id == film, "%s begins by itself" % film)
	films.skip()
	for _frame in range(LONGEST_WAIT * 4):
		if not films.is_playing():
			break
		await process_frame
	_expect(not films.is_playing(), "%s ends" % film)
	await _wait(10)

extends SceneTree
## Conversations: the files, every way through them, the scene that is given back as it was,
## interruptions, buttons, and the small remarks.
##   godot --headless --fixed-fps 60 --path . --script res://tests/godot/dialogue_tests.gd

const GROUND := "res://scenes/dialogue/dialogue_test_ground.tscn"
const PARTY_TALK := &"about_sovra"
const CHOICE_TALK := &"road_heroine"

var _assertion_count: int = 0
var _failure_count: int = 0
var _ground: DialogueTestGround
var _player: PlayerController
var _combat: PlayerCombat
var _party: Party
var _hud: CombatHud
var _talking: DialogueDirector


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_files()
	_test_every_way()
	_test_the_check_finds_mistakes()
	_test_conditions()
	_test_world_scene()
	await _build_ground()
	await _test_talk_gives_all_back()
	await _test_nobody_is_struck()
	await _test_refusals()
	await _test_offer()
	await _test_keyboard()
	await _test_gamepad()
	await _test_choices()
	await _test_log_auto_and_skip()
	await _test_right_to_left()
	await _test_interruptions()
	await _test_level_ground_is_liked()
	await _test_remarks()
	await _test_sovra()
	print("Dialogue tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		print("FAIL: ", description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame
		await process_frame


# --- Files ----------------------------------------------------------------------


func _test_files() -> void:
	var book := DialogueBook.shared()
	for problem in DialogueCheck.problems(book, FilmReel.names(), StoryQuest.all().values()):
		_expect(false, problem)
	_expect(book.talks.size() >= 8, "there are talks")
	for speaker: StringName in [&"heroine", &"maren", &"sovra", &"vesk", &"noct", &"rook", &"thorn", &"cinder", &"mirage", &"wisp"]:
		_expect(book.speakers.has(speaker), "%s can speak" % speaker)
		var has_remark := book.remarks.any(func(remark: DialogueRemark) -> bool:
			return remark.lines.any(func(line: DialogueStep) -> bool: return line.who == speaker))
		_expect(has_remark, "%s has small remarks" % speaker)
	var used := {}
	for remark in book.remarks:
		used[remark.event] = true
	for event in DialogueRemarks.EVENTS:
		_expect(used.has(event), "somebody has words for %s" % event)


## Walks every way through every talk.
func _test_every_way() -> void:
	var book := DialogueBook.shared()
	for id in book.talks:
		var talk := book.talks[id]
		var seen := {}
		var open: Array[Array] = [[]]
		var ways := 0
		while not open.is_empty() and ways < 500:
			var plan: Array = open.pop_back()
			var run := DialogueRun.new(talk, {&"times": &"first"})
			var taken := 0
			var steps := 0
			while run.advance() != null and steps < 200:
				steps += 1
				seen[run.now] = true
				if run.now.kind != DialogueStep.Kind.CHOICE:
					continue
				if taken >= plan.size():
					for answer in range(1, run.answers().size()):
						open.append(plan + _zeros(taken - plan.size()) + [answer])
					plan = plan + [0]
				run.choose(run.answers()[plan[taken]])
				taken += 1
			ways += 1
			_expect(run.is_over and steps < 200, "%s ends on the way %s" % [id, plan])
		for part in talk.parts:
			for step: DialogueStep in talk.parts[part]:
				if step.kind in [DialogueStep.Kind.LINE, DialogueStep.Kind.CHOICE, DialogueStep.Kind.EVENT]:
					_expect(seen.has(step), "%s: %s in part %s is reached" % [id, step.line, part])


func _zeros(count: int) -> Array:
	var list := []
	list.resize(maxi(count, 0))
	list.fill(0)
	return list


func _broken(parts: Dictionary, more: Dictionary = {}, words: Dictionary = {}) -> String:
	var book := DialogueBook.new()
	book.speakers = DialogueBook.shared().speakers
	var table := {&"t.a": "Hello.", &"t.b": "Yes."}
	for speaker in book.speakers:
		table[StringName("name." + speaker)] = String(speaker)
	table.merge(words, true)
	book.texts = {"en": table}
	var source := {"about": "", "cast": ["heroine", "maren"], "parts": parts}
	source.merge(more, true)
	book.talks[&"t"] = book.read_talk(&"t", source)
	return "\n".join(DialogueCheck.problems(book))


func _test_the_check_finds_mistakes() -> void:
	var line := {"who": "maren", "line": "a"}
	var second := {"who": "maren", "line": "b"}
	var end := {"end": true}
	var fine := _broken({"start": [line, second, end]})
	var mistakes := {
		"a speaker who does not exist": _broken({"start": [{"who": "nobody", "line": "a"}, second, end]}),
		"a dead end": _broken({"start": [line, second]}),
		"a jump to nowhere": _broken({"start": [line, second, {"go": "nowhere"}]}),
		"a part that nobody reaches": _broken({"start": [line, end], "lost": [second, end]}),
		"a step behind the end": _broken({"start": [line, end, second, end]}),
		"a circle": _broken({"start": [line, second, {"go": "start"}]}),
		"a line without words": _broken({"start": [line, second, {"who": "maren", "line": "c"}, end]}),
		"a line that is too long": _broken({"start": [line, second, end]}, {}, {&"t.b": "word ".repeat(40)}),
		"words that nobody says": _broken({"start": [line, end]}),
		"an unknown face": _broken({"start": [line, second.merged({"face": "Odd"}), end]}),
		"an unknown gesture": _broken({"start": [line, second.merged({"clip": "Backflip"}), end]}),
		"an unknown shot": _broken({"start": [line, second.merged({"shot": "moon"}), end]}),
		"an unknown condition": _broken({"start": [line, second, end]}, {"when": {"mood": "good"}}),
		"an unknown event": _broken({"start": [line, second, {"event": "explode"}, end]}),
	}
	_expect(fine.is_empty(), "a sound talk passes: " + fine)
	for mistake: String in mistakes:
		_expect(not str(mistakes[mistake]).is_empty(), "the check finds %s" % mistake)


func _test_conditions() -> void:
	var now := {&"player": &"maren", &"hours": 23.0, &"health": 0.4, &"fallen": [&"vesk"], &"armed": true}
	for pair: Array in [
		[{}, true], [{"player": "maren"}, true], [{"player": ["heroine", "maren"]}, true], [{"player": "heroine"}, false],
		[{"hours": [21, 5]}, true], [{"hours": [5, 21]}, false], [{"health_below": 0.5}, true], [{"health_below": 0.3}, false],
		[{"fallen": ["vesk"]}, true], [{"fallen": ["vesk", "rook"]}, false], [{"area": "city"}, false], [{"armed": true}, true],
	]:
		_expect(DialogueFacts.fits(pair[0], now) == pair[1], "condition %s" % [pair[0]])
	_expect(DialogueFacts.area_kind("Sector 07") == &"city" and DialogueFacts.area_kind("") == &"", "kinds of areas")


func _test_world_scene() -> void:
	var words := FileAccess.get_file_as_string("res://scenes/world/world.tscn")
	_expect(words.find('[node name="Dialogue"') in range(1, words.find('[node name="GameMenu"')), "the world has a dialogue director, before the menu")


# --- A talk ---------------------------------------------------------------------


func _build_ground() -> void:
	_ground = (load(GROUND) as PackedScene).instantiate() as DialogueTestGround
	root.add_child(_ground)
	current_scene = _ground
	_player = _ground.get_node(^"Player") as PlayerController
	_combat = _player.get_node(^"Combat") as PlayerCombat
	_party = _player.get_node(^"Party") as Party
	_hud = _player.get_node(^"CombatHud") as CombatHud
	_talking = _ground.get_node(^"Dialogue") as DialogueDirector
	# Remarks have a test of their own.
	DialogueRemarks.is_on = false
	for _try in range(900):
		await _wait(1)
		if not false in _party._is_ready and _ground.guest != null:
			break
	await _wait(60)
	_expect(_ground.guest != null, "Sovra waits")


func _state() -> Dictionary:
	var camera := root.get_camera_3d()
	var body := _player.get_node(^"VisualRoot/Character") as Node3D
	var clips := body.get_node(^"AnimationPlayer") as AnimationPlayer
	var active := {}
	for part in body.get_node(^"Skeleton3D").get_children():
		active[part.name] = part.get("active") if part is SkeletonModifier3D else part.get("visible")
	return {
		"camera": camera, "mouse": Input.mouse_mode, "paused": paused, "hud": _hud.visible,
		"place": _player.global_position.snappedf(0.02), "facing": snappedf((_player.get_node(^"VisualRoot") as Node3D).rotation.y, 0.001),
		"turns": _player.turns_with_view, "health": _combat.damageable.health, "guard": _combat.damageable.guard,
		"weapon": _combat.weapon, "action": _combat.action, "party": _party.active, "parts": active,
		"mode": body.process_mode, "clip": clips.current_animation, "libraries": clips.get_animation_library_list(),
		"driven": clips.callback_mode_process, "nodes": body.find_children("*", "", true, false).size() + _talking.find_children("*", "", true, false).size(),
		"orphans": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
	}


func _expect_same(before: Dictionary, what: String) -> void:
	var after := _state()
	for key: String in before:
		_expect(after[key] == before[key], "%s: %s comes back (%s, now %s)" % [what, key, before[key], after[key]])


func _begin(id: StringName, guest: Node3D = null) -> bool:
	var reason := _talking.start(id, guest)
	_expect(reason.is_empty(), "%s begins: %s" % [id, reason])
	return reason.is_empty() and await _until(DialogueDirector.State.TALKING)


func _until(state: DialogueDirector.State) -> bool:
	for _try in range(600):
		if _talking.state == state:
			return true
		await process_frame
	_expect(false, "state %s comes" % DialogueDirector.State.keys()[state])
	return false


func _talk_through() -> void:
	for _try in range(400):
		if not _talking.is_talking():
			return
		_talking.advance()
		await process_frame
		await process_frame
	_expect(false, "the talk ends")


func _test_talk_gives_all_back() -> void:
	for who in range(2):
		if _party.active != who:
			_party.switch_to(who)
			await _wait(90)
		var before := _state()
		if not await _begin(PARTY_TALK):
			return
		_expect(paused and not _hud.visible and _talking.page.visible, "the world waits and the hud is gone")
		_expect(root.get_camera_3d() is DialogueCamera, "the talk has its own camera")
		_expect(not _player.turns_with_view, "she does not turn with the view")
		var people := _talking.stage.actors
		var apart: Vector3 = people[&"heroine"].character.global_position - people[&"maren"].character.global_position
		_expect(apart.length() > 1.0 and apart.length() < 2.2, "they stand at an easy distance")
		var mine := people[_party.members[who].id].character
		var hers := people[_party.members[1 - who].id].character
		_expect(mine.global_basis.z.dot(mine.global_position.direction_to(hers.global_position)) > 0.95, "the player faces her")
		_expect(hers.global_basis.z.dot(hers.global_position.direction_to(mine.global_position)) > 0.95, "and she faces the player")
		await _talk_through()
		await _wait(5)
		_expect_same(before, "after a talk as %s" % _party.members[who].id)
	_party.switch_to(0)
	await _wait(90)


func _test_nobody_is_struck() -> void:
	var before := _combat.damageable.health
	if not await _begin(PARTY_TALK):
		return
	var hit := CombatHit.new()
	hit.damage = 50.0
	_expect(_combat.damageable.take(hit) == Damageable.Result.BLOCKED, "a blow in a talk is turned away")
	_expect(_combat.damageable.health == before, "and takes nothing")
	_talking.stop()
	await _wait(3)


func _test_refusals() -> void:
	var home := _player.global_position
	_expect(_talking.refusal().is_empty(), "a calm moment is fine: " + _talking.refusal())
	_player.global_position += Vector3.UP * 6.0
	await _wait(4)
	_expect(not _talking.refusal().is_empty(), "no talk in the air")
	_player.global_position = home
	_player.velocity = Vector3.ZERO
	await _wait(60)
	paused = true
	_expect(not _talking.refusal().is_empty(), "no talk while the game is paused")
	paused = false
	_player._is_swimming = true
	_expect(not _talking.refusal().is_empty(), "no talk in water")
	_player._is_swimming = false
	var health := _combat.damageable.health
	_combat.damageable.health = 0.0
	_expect(not _talking.refusal().is_empty(), "no talk when she is down")
	_combat.damageable.health = health
	_ground.guest.is_passive = false
	_expect(not _talking.refusal().is_empty(), "no talk with an enemy near")
	_expect(_talking.start(PARTY_TALK) != "" and not _talking.is_talking(), "and none begins")
	_ground.guest.is_passive = true
	await _wait(2)

	_expect(_talking.start(&"sovra_gate_maren", _ground.guest) != "", "only somebody of the talk can begin it")


func _test_offer() -> void:
	_talking.heard.clear()
	await _wait(240)
	_expect(not _talking.offer_text().is_empty(), "standing still brings an offer")
	_expect(_talking.offer_text().contains("Maren"), "it names the other one")
	_press(&"interact")
	await _wait(1)
	_expect(_talking.is_talking(), "the button accepts it")
	_talking.stop()
	await _wait(20)
	_expect(_talking.offer_text().is_empty(), "the offer rests after a talk")


# --- Buttons --------------------------------------------------------------------


func _press(action: StringName, is_down: bool = true) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = is_down
	event.strength = 1.0 if is_down else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _key(code: Key, is_down: bool = true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = is_down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _pad(button: JoyButton, is_down: bool = true) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = is_down
	event.pressure = 1.0 if is_down else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _test_keyboard() -> void:
	if not await _begin(PARTY_TALK):
		return
	var first := _talking.run.now
	await _wait(3)
	_expect(_talking.page.is_writing(), "the words write themselves")
	_key(KEY_E)
	_key(KEY_E, false)
	_expect(not _talking.page.is_writing() and _talking.run.now == first, "one press shows the whole line")
	_key(KEY_E)
	_key(KEY_E, false)
	_expect(_talking.run.now != first, "the next press goes on")
	var second := _talking.run.now
	for _press_number in range(2):
		_key(KEY_SPACE)
		_key(KEY_SPACE, false)
	_expect(_talking.run.now != second, "space goes on too")
	var third := _talking.run.now
	for _press_number in range(2):
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		Input.parse_input_event(click)
		Input.flush_buffered_events()
	_expect(_talking.run.now != third, "a click goes on")
	await _wait(2)
	_talking.stop()
	await _wait(3)
	_expect(_player.velocity.y <= 0.1 and _combat.action == PlayerCombat.Action.FREE, "no press reaches the game")


func _test_gamepad() -> void:
	if not await _begin(PARTY_TALK):
		return
	var first := _talking.run.now
	for _press_number in range(2):
		_pad(JOY_BUTTON_X)
		_pad(JOY_BUTTON_X, false)
	_expect(_talking.run.now != first, "X goes on")
	_pad(JOY_BUTTON_Y)
	_pad(JOY_BUTTON_Y, false)
	_expect(_talking.page.is_auto, "Y switches auto on")
	_pad(JOY_BUTTON_LEFT_SHOULDER)
	_pad(JOY_BUTTON_LEFT_SHOULDER, false)
	_expect(_talking.page.is_log_open(), "LB opens the log")
	await _wait(2)
	_talking.stop()
	await _wait(3)


func _to_choice() -> bool:
	for _try in range(40):
		if not _talking.page.answers.is_empty():
			return true
		_talking.advance()
		await process_frame
		await process_frame
	_expect(false, "the choice comes")
	return false


func _test_choices() -> void:
	for way in range(4):
		if not await _begin(CHOICE_TALK) or not await _to_choice():
			return
		var options := _talking.page.answers
		var wanted := options[1].to
		match way:
			0:
				_press(&"ui_down")
				_press(&"ui_down", false)
				_expect(_talking.page.chosen == 1, "down goes to the second answer")
				_key(KEY_E)
				_key(KEY_E, false)
			1:
				_key(KEY_2)
				_key(KEY_2, false)
			2:
				_pad(JOY_BUTTON_DPAD_DOWN)
				_pad(JOY_BUTTON_DPAD_DOWN, false)
				_pad(JOY_BUTTON_A)
				_pad(JOY_BUTTON_A, false)
			3:
				var box := _talking.page.answer_box(1)
				_expect(_talking.page.answer_at(box.get_center()) == 1, "the pointer finds the second answer")
				_talking.choose(1)
		_expect(_talking.page.answers.is_empty() and _talking.run._part == wanted, "way %d takes the second answer" % way)
		await _wait(2)
		_talking.stop()
		await _wait(3)


func _test_log_auto_and_skip() -> void:
	if not await _begin(PARTY_TALK):
		return
	_talking.advance()
	_talking.advance()
	_expect(_talking.page.log_length() == 2, "the log holds each line")
	_key(KEY_TAB)
	_key(KEY_TAB, false)
	var here := _talking.run.now
	_talking.advance()
	_expect(_talking.page.is_log_open() and _talking.run.now == here, "nothing goes on behind the log")
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE, false)
	_expect(not _talking.page.is_log_open() and _talking.is_talking(), "escape closes only the log")
	_key(KEY_F)
	_key(KEY_F, false)
	await _wait(600)
	_expect(_talking.run == null or _talking.run.now != here, "auto goes on by itself")
	_key(KEY_ESCAPE)
	await _wait(8)
	_expect(_talking.state == DialogueDirector.State.TALKING, "a short press does not skip")
	_key(KEY_ESCAPE, false)
	await _wait(60)
	_expect(_talking.is_talking() and _talking.page.skip_share == 0.0, "letting go takes it back")
	_key(KEY_ESCAPE)
	await _wait(50)
	_key(KEY_ESCAPE, false)
	_expect(_talking.state != DialogueDirector.State.TALKING, "holding it skips the talk")
	await _until(DialogueDirector.State.IDLE)
	await _wait(3)
	_expect(not paused and _hud.visible, "and the game goes on")


func _test_right_to_left() -> void:
	var book := DialogueBook.shared()
	if not await _begin(CHOICE_TALK) or not await _to_choice():
		return
	var left := _talking.page.answer_box(0)
	book.language = "ar"
	var right := _talking.page.answer_box(0)
	_expect(left.get_center().x > _talking.page.size.x * 0.5 and right.get_center().x < _talking.page.size.x * 0.5, "answers change sides")
	_expect(not book.text(&"ui.next").is_empty(), "a missing translation falls back")
	book.language = DialogueBook.FIRST_LANGUAGE
	_talking.stop()
	await _wait(3)


func _test_interruptions() -> void:
	var before := _state()
	_expect(_talking.start(PARTY_TALK).is_empty(), "a talk begins")
	await process_frame
	_talking.stop()
	await _wait(60)
	_expect(not _talking.is_talking(), "nothing comes after a stop")
	_expect_same(before, "stopped while it opens")
	if await _begin(PARTY_TALK):
		_talking.stop()
		await _wait(60)
		_expect_same(before, "stopped in a line")
	if await _begin(PARTY_TALK):
		_talking.skip()
		await process_frame
		_talking.stop()
		await _wait(60)
		_expect_same(before, "stopped while it closes")
	if await _begin(PARTY_TALK):
		_talking.stage.actors[&"maren"].character.queue_free()
		await _wait(5)
		_expect(not _talking.is_talking() and not paused and _hud.visible, "the talk ends when somebody is gone")
	if await _begin(PARTY_TALK):
		var parent := _talking.get_parent()
		parent.remove_child(_talking)
		_expect(not paused and _hud.visible and _combat.damageable.guard == before["guard"], "a director that leaves gives the game back")
		parent.add_child(_talking)
		await _wait(5)


## On a slope the other one stands beside her, not above or below.
func _test_level_ground_is_liked() -> void:
	var home := _player.global_position
	var slope := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(20.0, 1.0, 20.0)
	slope.add_child(shape)
	_ground.add_child(slope)
	slope.global_position = Vector3(40.0, 4.0, 0.0)
	slope.rotation.x = deg_to_rad(16.0)
	_player.global_position = Vector3(40.0, 4.8, 0.0)
	_player.velocity = Vector3.ZERO
	await _wait(90)
	var spot := DialogueStage.spot_beside(_player)
	_expect(spot.is_finite(), "there is room on a slope")
	_expect(absf(spot.y - _player.global_position.y) < 0.12, "at nearly the same height (%.2f)" % (spot.y - _player.global_position.y))
	slope.queue_free()
	_player.global_position = home
	_player.velocity = Vector3.ZERO
	await _wait(60)


# --- Remarks --------------------------------------------------------------------


func _test_remarks() -> void:
	var remarks := _talking.remarks
	var heard: Array[DialogueRemark] = []
	remarks.said.connect(func(remark: DialogueRemark) -> void: heard.append(remark))
	remarks._rest_left = 0.0
	_expect(not remarks.notice(&"explore") and heard.is_empty(), "the setting turns remarks off")
	DialogueRemarks.is_on = true
	_expect(remarks.notice(&"explore") and heard.size() == 1, "a quiet moment has a remark")
	_expect(not remarks.notice(&"explore"), "one at a time")
	_expect(remarks.notice(&"health_low") and remarks.current.event == &"health_low", "an urgent one goes first")
	remarks.hush()
	remarks._rest_left = 0.0
	_expect(not remarks.notice(&"health_low"), "each kind has its rest")
	remarks._clock += 90.0
	remarks._rest_left = DialogueRemarks.REST
	_expect(not remarks.notice(&"morning"), "all of them share a rest")
	remarks._rest_left = 0.0
	var ids := {}
	var count := 0
	for _try in range(12):
		remarks._clock += 25.0
		remarks._rests.clear()
		remarks._rest_left = 0.0
		remarks.current = null
		if remarks.notice(&"health_low"):
			count += 1
			ids[heard[-1].id] = true
	_expect(count > 0 and ids.size() == count, "nothing is said twice in a while")
	remarks._heard.clear()
	remarks._rests.clear()
	remarks._rest_left = 0.0
	remarks.current = null
	_expect(remarks.notice(&"boss_met", {&"enemy": &"vesk"}) and heard[-1].lines[0].who == &"vesk", "an elite speaks when he is met")
	_expect(remarks._part.visible or remarks.current != null, "it is on the picture")
	var plate := Rect2(remarks._part.position, HudRemark.EXTENT)
	_expect(plate.position.x >= 0.0 and plate.end.x < _hud.get_viewport().get_visible_rect().size.x * 0.5, "it stays at the edge")
	await _wait(60 * 9)
	_expect(remarks.current == null, "it goes by itself")
	DialogueRemarks.is_on = false


# --- Sovra ----------------------------------------------------------------------


func _test_sovra() -> void:
	var sovra := _ground.guest as CharacterEnemy
	_expect(_talking.refusal(sovra).is_empty(), "she can be talked to: " + _talking.refusal(sovra))
	var clips := sovra._clips
	var reached: Array[StringName] = []
	_talking.event_reached.connect(func(event: StringName, _guest: Node3D) -> void: reached.append(event))
	_talking.heard.clear()
	_player.global_position = _ground.place + Vector3(0.4, 0.0, 2.6)
	_player.velocity = Vector3.ZERO
	await _until(DialogueDirector.State.OPENING)
	_expect(_talking.run.talk.id == &"sovra_gate", "coming near begins her talk")
	if not await _until(DialogueDirector.State.TALKING):
		return
	_expect(_talking.stage.actors[&"sovra"].character == sovra._model, "she herself speaks")
	_expect(clips.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE, "and moves")
	await _talk_through()
	_expect(reached.size() == 1 and reached[0] == &"fight", "the talk ends in a fight, once")
	_expect(sovra.is_passive, "but she gives the player a moment")
	_expect(clips.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL and not clips.has_animation_library(&"talk"), "her body is her own again")
	await _wait(75)
	_expect(not sovra.is_passive, "then she fights")
	await _wait(30)
	_expect(not _talking.refusal().is_empty(), "and nobody talks now")

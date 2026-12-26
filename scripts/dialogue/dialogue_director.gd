class_name DialogueDirector
extends Node
## Begins, leads, and ends conversations. One node in a world is enough; it finds the player,
## offers a talk when one fits, and gives the game back exactly as it was. While a talk runs the
## game is paused, so nobody can be struck; only the air, the rain, and the animals go on.
##
## Others use it like this:
##   var talking := DialogueDirector.of(self)
##   if talking != null and talking.refusal().is_empty():
##       talking.start(&"sovra_gate", sovra)

signal began(talk: StringName)
signal line_shown(step: DialogueStep)
## A talk asked for something to happen, such as `fight`. `guest` is who took part, or null.
signal event_reached(event: StringName, guest: Node3D)
signal ended(talk: StringName)

enum State { IDLE, OPENING, TALKING, CLOSING }

const GROUP := &"dialogue_director"
const LAYER := 15
## Pictures that the hair and the coats need to come to rest behind the wipe.
const SETTLING_FRAMES := 10
const HOLD_TO_SKIP := 0.7
## Auto mode waits as long as the words take to read.
const FIGHT_DELAY := 1.0
const AUTO_REST := 1.2
const AUTO_PACE := 15.0
const OFFER_INTERVAL := 0.2
## A talk with the other character is offered after standing still for so long: soon when there
## is something new to say, and late when it was all heard before.
const CALM_NEW := 2.5
const CALM_OLD := 12.0
const STILL_SPEED := 0.2
## No talk with a live enemy this near.
const ENEMY_NEAR := 18.0
const LOG_STEP := 70.0
## What goes on while the rest of the world waits, as in the title.
const LIVING: Array[NodePath] = [^"BiomeWeather", ^"AreaAir", ^"AreaSound", ^"WaterSound", ^"Actors/Wildlife"]
const ACTIONS: Array[StringName] = [&"interact", &"ui_accept", &"jump"]

@export var player_path: NodePath

var state := State.IDLE
var book: DialogueBook
var remarks := DialogueRemarks.new()
var page := DialoguePage.new()
var stage: DialogueStage
var run: DialogueRun
var sounds := DialogueSounds.new()
## How often each talk was heard in this session. Nothing of it is saved.
var heard: Dictionary[StringName, int] = {}

var _player: PlayerController
var _hud: CombatHud
var _wipe := ScreenWipe.new()
var _prompt := HudPrompt.new()
var _remark_part := HudRemark.new()
var _guest: Node3D
var _offer: StringName
var _offer_spot: DialogueSpot
## A door within reach. It goes before a talk, because one is about to walk through it.
var _door: WorldDoor
var _until_offer: float = 0.0
var _still: float = 0.0
var _pending: DialogueStep
var _pause_left: float = 0.0
var _line_age: float = 0.0
var _skip_held: float = 0.0
var _is_skip_held: bool = false
## Who fights after this talk, a moment after the player has the game back.
var _opponent: Enemy
## The way that the stick is pushed; it counts once until it was let go.
var _stick_way: int = 0
## Undoes what a talk changed outside of its stage, last thing first.
var _debts: Array[Callable] = []
## A talk that was stopped must not go on after an await.
var _session: int = 0


static func of(node: Node) -> DialogueDirector:
	return node.get_tree().get_first_node_in_group(GROUP) as DialogueDirector


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	book = DialogueBook.shared()
	var under := CanvasLayer.new()
	under.layer = LAYER - 1
	add_child(under)
	var over := CanvasLayer.new()
	over.layer = LAYER
	add_child(over)
	under.add_child(_prompt)
	under.add_child(_remark_part)
	over.add_child(page)
	over.add_child(_wipe)
	add_child(sounds)
	remarks.name = "Remarks"
	remarks.process_mode = Node.PROCESS_MODE_PAUSABLE
	remarks.setup(book, _remark_part, sounds)
	add_child(remarks)
	page.lettered.connect(_on_lettered)
	_find_player.call_deferred()


func _exit_tree() -> void:
	stop()


func _find_player() -> bool:
	if is_instance_valid(_player):
		return true
	_player = get_node_or_null(player_path) as PlayerController
	if _player == null:
		_player = get_tree().get_first_node_in_group(&"player") as PlayerController
	if _player == null:
		return false
	_hud = _player.get_node_or_null(^"CombatHud") as CombatHud
	remarks.attend(_player)
	return true


# --- Whether and what -------------------------------------------------------------


func is_talking() -> bool:
	return state != State.IDLE


## Why no talk can begin now, or "" when one can. `guest` may be an enemy who takes part.
func refusal(guest: Node3D = null) -> String:
	if is_talking():
		return "somebody is talking"
	if not _find_player() or not _player.is_inside_tree():
		return "there is no player"
	if get_tree().paused or _hud != null and not _hud.visible:
		return "the game stands still"
	var combat := _player.get_node(^"Combat") as PlayerCombat
	if not combat.damageable.is_alive() or combat.action != PlayerCombat.Action.FREE:
		return "she is busy"
	if _player.is_swimming():
		return "she swims"
	if not _player.is_on_floor() or not _player.is_physics_processing():
		return "she is in the air"
	if _player.is_busy():
		return "she climbs or sits"
	if _player.is_crouching():
		return "she crouches"
	if _hud != null and _hud.is_fighting() and guest == null:
		return "there is a fight"
	return "an enemy is near" if _is_enemy_near(guest) else ""


func _is_enemy_near(guest: Node3D) -> bool:
	var director := get_tree().get_first_node_in_group(EnemyDirector.GROUP) as EnemyDirector
	if director == null:
		return false
	return director.enemies.any(func(enemy: Enemy) -> bool:
		var is_awake := enemy != guest and not enemy.is_passive and not enemy.is_asleep and enemy.state != Enemy.State.DEAD
		return is_awake and (enemy.is_engaged() or enemy.global_position.distance_to(_player.global_position) < ENEMY_NEAR))


## What is true now, for the conditions of a talk.
func facts(place: StringName = &"") -> Dictionary:
	var now := DialogueFacts.gather(_player)
	now[&"fallen"] = remarks.fallen
	now[&"heard"] = heard.keys()
	if not place.is_empty():
		now[&"place"] = place
	return now


## The talk that fits best: never heard before heard, then the most conditions, then whichever
## was heard least. `among` limits the search; without it called talks stay out.
func find_talk(among: Array[StringName] = [], place: StringName = &"") -> StringName:
	var now := facts(place)
	var best := &""
	var best_worth := -INF
	var ids: Array[StringName] = among
	if ids.is_empty():
		ids.assign(book.talks.keys())
	for id in ids:
		var talk: DialogueTalk = book.talks.get(id)
		if talk == null or _mine(talk).is_empty() or among.is_empty() and (talk.is_called or not talk.cast.all(_is_in_party)):
			continue
		now[&"times"] = &"again" if heard.has(id) else &"first"
		if not DialogueFacts.fits(talk.when, now):
			continue
		var worth: float = DialogueFacts.weight(talk.when) - 100.0 * heard.get(id, 0)
		if worth > best_worth:
			best_worth = worth
			best = id
	return best


func _is_in_party(speaker: StringName) -> bool:
	return _member(speaker) != null


func _member(speaker: StringName) -> PartyMember:
	var party := _player.get_node_or_null(^"Party") as Party
	for member in party.members if party != null else ([] as Array[PartyMember]):
		if member.id == speaker:
			return member
	return null


# --- The offer --------------------------------------------------------------------


func _look_for_offer() -> void:
	_offer = &""
	_offer_spot = null
	_door = WorldDoor.offered_to(_player)
	if not refusal().is_empty():
		_still = 0.0
		return
	var nearest := INF
	for spot: DialogueSpot in get_tree().get_nodes_in_group(DialogueSpot.GROUP):
		var gap := spot.global_position.distance_to(_player.global_position)
		if gap >= nearest or not spot.is_open_to(_player) or not refusal(spot.guest()).is_empty():
			continue
		var talk := find_talk(spot.talks, spot.place)
		if not talk.is_empty() and (not spot.is_sudden or not heard.has(talk)):
			nearest = gap
			_offer = talk
			_offer_spot = spot
	if _offer_spot != null:
		if _offer_spot.is_sudden:
			_accept_offer()
		return
	var pace := Vector2(_player.velocity.x, _player.velocity.z).length()
	_still = _still + OFFER_INTERVAL if pace < STILL_SPEED else 0.0
	if _still < CALM_NEW:
		return
	var talk := find_talk()
	if not talk.is_empty() and (not heard.has(talk) or _still >= CALM_OLD):
		_offer = talk


func offer_text() -> String:
	if is_instance_valid(_door) and not is_talking():
		return book.text(_door.offer())
	if _offer.is_empty() or is_talking():
		return ""
	var talk := book.talks[_offer]
	var mine := _mine(talk)
	var other := talk.cast[1] if talk.cast[0] == mine else talk.cast[0]
	return book.text(&"ui.talk_with") % book.name_of(other)


func _accept_offer() -> bool:
	var spot := _offer_spot
	var talk := _offer
	if talk.is_empty() or not start(talk, spot.guest() if spot != null else null).is_empty():
		return false
	if spot != null and spot.is_single:
		spot.is_spent = true
	return true


## Calls the other character for whatever fits the moment; "" when she comes.
func call_partner() -> String:
	var talk := find_talk() if _find_player() else &""
	return start(talk) if not talk.is_empty() else "there is nothing to say"


# --- A talk -----------------------------------------------------------------------


## Who the player is in a talk: the one in play, or whoever of the party belongs to it.
func _mine(talk: DialogueTalk) -> StringName:
	var party := _player.get_node_or_null(^"Party") as Party
	var active := party.members[party.active].id if party != null and not party.members.is_empty() else &""
	return active if active in talk.cast else &""


## Begins a talk and returns "", or returns why not. `guest` is somebody who stands in the
## world already and is the other person; without one the party's other character comes.
func start(id: StringName, guest: Node3D = null) -> String:
	var talk: DialogueTalk = book.talks.get(id)
	if talk == null:
		push_error("There is no talk named %s." % id)
		return "there is no such talk"
	var reason := refusal(guest)
	if not reason.is_empty():
		return reason
	var mine := _mine(talk)
	if mine.is_empty():
		return "the one in play has no part in it"
	var hers := talk.cast[1] if talk.cast[0] == mine else talk.cast[0]
	var spot := Vector3.INF
	if guest != null:
		if DialogueStage.body_of(guest) == null or not DialogueStage.can_reach(_player, guest):
			return "they cannot face each other"
	else:
		if _member(hers) == null:
			return "%s is not here" % hers
		spot = DialogueStage.spot_beside(_player)
		if not spot.is_finite():
			return "there is no room"
	_lead(talk, mine, hers, spot, guest)
	return ""


func _lead(talk: DialogueTalk, mine: StringName, hers: StringName, spot: Vector3, guest: Node3D) -> void:
	_session += 1
	var session := _session
	state = State.OPENING
	_guest = guest
	var known := facts(_offer_spot.place if _offer_spot != null else &"")
	known[&"times"] = &"again" if heard.has(talk.id) else &"first"
	run = DialogueRun.new(talk, known)
	heard[talk.id] = heard.get(talk.id, 0) + 1
	_offer = &""
	_prompt.hide_now()
	remarks.hush()
	if guest == null:
		ResourceLoader.load_threaded_request(_member(hers).scene_path)
	_hold_world()
	sounds.play(&"open")
	began.emit(talk.id)
	await _wipe.close()
	if session != _session:
		return
	var body := DialogueStage.body_of(guest) if guest != null else await _fetch(_member(hers).scene_path)
	if session != _session or body == null:
		if session == _session:
			stop()
		return
	stage = DialogueStage.new()
	add_child(stage)
	stage.arrange(_player, mine, hers, body, spot, guest)
	page.open(book)
	for _frame in range(SETTLING_FRAMES):
		await get_tree().process_frame
		if session != _session:
			return
	stage.camera.take(&"two", stage.actors[mine])
	state = State.TALKING
	_wipe.open()
	_go_on()


func _fetch(path: String) -> Node3D:
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	var scene := ResourceLoader.load_threaded_get(path) as PackedScene
	return scene.instantiate() as Node3D if scene != null else null


## Pauses the game, takes the interface and the pointer, and turns every blow away.
func _hold_world() -> void:
	var tree := get_tree()
	var camera := get_viewport().get_camera_3d()
	var mouse := Input.mouse_mode
	var life := Damageable.of(_player)
	var guard := life.guard
	var hud_was_shown := _hud != null and _hud.visible
	_debts.append(func() -> void:
		tree.paused = false
		life.guard = guard
		if _hud != null:
			_hud.visible = hud_was_shown
		if is_instance_valid(camera):
			camera.make_current()
		Input.mouse_mode = mouse
	)
	life.guard = func(_hit: CombatHit) -> bool: return true
	if _hud != null:
		_hud.visible = false
	var scene := tree.current_scene
	for path in LIVING:
		var node := scene.get_node_or_null(path) if scene != null else null
		if node != null:
			var mode := node.process_mode
			_debts.append(func() -> void:
				if is_instance_valid(node):
					node.process_mode = mode
			)
			node.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.paused = true
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN


func _go_on() -> void:
	var step := run.advance()
	while step != null and step.kind == DialogueStep.Kind.EVENT:
		_reach(step)
		step = run.advance()
	if step == null:
		_end()
	elif step.kind == DialogueStep.Kind.CHOICE:
		_hush()
		# She waits for the answer, and stands aside from the words to choose from.
		var waiting := stage.actors[_partner_of(step.who)]
		stage.watch(waiting, &"partner")
		stage.camera.take(&"close", waiting)
		stage.camera.make_room(-1.0 if book.is_right_to_left() else 1.0)
		page.show_answers(run.answers())
		_show_pointer()
	else:
		_pending = step
		_pause_left = step.pause
		if step.pause > 0.0:
			_hush()
			page.hide_line()
		else:
			_show_pending()


func _partner_of(person: StringName) -> StringName:
	return run.talk.cast[1] if run.talk.cast[0] == person else run.talk.cast[0]


func _hush() -> void:
	for actor: DialogueActor in stage.actors.values():
		actor.hush()


func _show_pending() -> void:
	var step := _pending
	_pending = null
	var words := book.text(step.line)
	var actor := stage.actors[step.who]
	_hush()
	stage.camera.show_line(step.shot, actor)
	stage.watch(actor, step.look)
	actor.say(step, words)
	page.show_line(step.who, words)
	_line_age = 0.0
	line_shown.emit(step)


func _reach(step: DialogueStep) -> void:
	event_reached.emit(step.event, _guest)
	if step.event == &"fight" and _guest is Enemy:
		_opponent = _guest as Enemy


func _let_fight(enemy: Variant) -> void:
	if is_instance_valid(enemy):
		(enemy as Enemy).is_passive = false


## One press: the whole line first, then the next one.
func advance() -> void:
	if state != State.TALKING or _pending != null or page.is_log_open():
		return
	if not page.answers.is_empty():
		choose(page.chosen)
	elif page.is_writing():
		page.finish_line()
	else:
		sounds.play(&"advance")
		_go_on()


func choose(index: int) -> void:
	if page.answers.is_empty() or index < 0 or index >= page.answers.size():
		return
	page.chosen = index
	var answer := page.answers[index]
	page.take_answer(answer.who)
	sounds.play(&"choose")
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	run.choose(answer)
	_go_on()


## Goes to the end at once. What the talk would have caused still happens.
func skip() -> void:
	if state != State.TALKING:
		return
	_pending = null
	var step := run.now
	while not run.is_over:
		if step != null and step.kind == DialogueStep.Kind.CHOICE:
			run.choose(run.answers()[0])
		elif step != null and step.kind == DialogueStep.Kind.EVENT:
			_reach(step)
		step = run.advance()
	_end()


func _end() -> void:
	state = State.CLOSING
	var session := _session
	sounds.play(&"close")
	page.hide_line()
	_hush()
	await _wipe.close()
	if session != _session:
		return
	_restore()
	_wipe.open()


## Ends a talk at once, without a picture between: for a scene that changes, or for anything
## that cannot wait.
func stop() -> void:
	if not is_talking():
		return
	run.stop()
	# Its slabs may be on their way, and nothing else would call them back.
	var over := _wipe.get_parent()
	_wipe.queue_free()
	_wipe = ScreenWipe.new()
	over.add_child(_wipe)
	_restore()


func _restore() -> void:
	_session += 1
	_pending = null
	_is_skip_held = false
	_skip_held = 0.0
	page.close()
	if stage != null:
		stage.clear()
		stage.queue_free()
		stage = null
	for index in range(_debts.size() - 1, -1, -1):
		_debts[index].call()
	_debts.clear()
	# The press that ended the talk must not also make her jump, crouch, or strike.
	for action: StringName in [&"jump", &"crouch", &"primary_action"]:
		Input.action_release(action)
	if _opponent != null:
		# Her first words were said just now.
		remarks.rest(&"boss_met")
		get_tree().create_timer(FIGHT_DELAY, false).timeout.connect(_let_fight.bind(_opponent))
		_opponent = null
	_guest = null
	_still = 0.0
	state = State.IDLE
	ended.emit(run.talk.id)


# --- Each picture -----------------------------------------------------------------


func _process(delta: float) -> void:
	if not is_talking():
		_until_offer -= delta
		if _until_offer <= 0.0:
			_until_offer = OFFER_INTERVAL
			_look_for_offer()
		var is_shown := _hud == null or _hud.visible and not get_tree().paused
		_prompt.update(delta, offer_text() if is_shown else "")
		(_prompt.get_parent() as CanvasLayer).visible = is_shown
		return
	if stage == null:
		return
	if not stage.is_whole():
		stop()
		return
	stage.advance(delta)
	if state != State.TALKING:
		return
	_skip_held = _skip_held + delta if _is_skip_held else 0.0
	page.skip_share = clampf(_skip_held / HOLD_TO_SKIP, 0.0, 1.0)
	if _skip_held >= HOLD_TO_SKIP:
		_is_skip_held = false
		skip()
		return
	if page.is_log_open():
		return
	if _pending != null:
		_pause_left -= delta
		if _pause_left <= 0.0:
			_show_pending()
		return
	if page.answers.is_empty() and not page.is_writing():
		_line_age += delta
		if page.is_auto and _line_age > AUTO_REST + book.text(run.now.line).length() / AUTO_PACE:
			_go_on()


func _on_lettered() -> void:
	if run != null and run.now != null:
		sounds.play(&"letter", float(book.speakers[run.now.who].get("voice", 1.0)))


# --- Buttons ----------------------------------------------------------------------


## The menu watches the device before this, because it stands later in the tree. A game without
## a menu has no other hints than these.
func _input(event: InputEvent) -> void:
	if not is_talking():
		return
	if event is InputEventMouseMotion:
		_point()
		return
	if state == State.TALKING and not event.is_echo():
		_take(event)
	elif page.is_log_open():
		_take_log(event)
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if is_talking() or not event.is_action_pressed(&"interact"):
		return
	if is_instance_valid(_door):
		_door.use(_player)
		get_viewport().set_input_as_handled()
	elif not _offer.is_empty() and _accept_offer():
		get_viewport().set_input_as_handled()


func _take(event: InputEvent) -> void:
	if event.is_action_released(&"ui_cancel"):
		_is_skip_held = false
	if event.is_action_pressed(&"dialogue_log"):
		page.toggle_log()
		sounds.play(&"point")
	elif page.is_log_open():
		_take_log(event)
	elif event.is_action_pressed(&"ui_cancel"):
		_is_skip_held = true
	elif event.is_action_pressed(&"dialogue_auto"):
		page.is_auto = not page.is_auto
		_line_age = 0.0
		sounds.play(&"point")
	elif not page.answers.is_empty():
		_take_choice(event)
	elif _is_go_on(event):
		advance()


func _is_go_on(event: InputEvent) -> bool:
	var button := event as InputEventMouseButton
	if button != null:
		return button.pressed and button.button_index == MOUSE_BUTTON_LEFT
	return ACTIONS.any(func(action: StringName) -> bool: return event.is_action_pressed(action))


func _take_choice(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var under := page.answer_at(page.get_local_mouse_position())
		if _is_go_on(event) and under >= 0:
			choose(under)
		return
	for index in range(page.answers.size()):
		if event is InputEventKey and event.is_action_pressed(StringName("weapon_%d" % (index + 1))):
			choose(index)
			return
	var way := int(event.is_action_pressed(&"ui_down") or event.is_action_pressed(&"move_backward")) - int(event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"move_forward"))
	if event is InputEventJoypadMotion:
		var before := _stick_way
		_stick_way = way
		if way == before:
			return
	if way != 0:
		page.move_choice(way)
		sounds.play(&"point")
	elif _is_go_on(event):
		choose(page.chosen)


func _take_log(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"interact"):
		page.toggle_log()
		return
	for pair: Array in [[&"ui_down", 1.0], [&"ui_up", -1.0], [&"move_backward", 1.0], [&"move_forward", -1.0], [&"camera_zoom_out", 1.0], [&"camera_zoom_in", -1.0]]:
		if event.is_action_pressed(pair[0], true):
			page.scroll_log(pair[1] * LOG_STEP)
			return


## The pointer chooses only when it moves, so it does not fight with the keys.
func _point() -> void:
	if page.answers.is_empty():
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var under := page.answer_at(page.get_local_mouse_position())
	if under >= 0 and under != page.chosen:
		page.chosen = under
		sounds.play(&"point")


func _show_pointer() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if InputGlyph.is_gamepad else Input.MOUSE_MODE_VISIBLE

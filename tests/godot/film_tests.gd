extends SceneTree
## Headless checks of the films: their data, a whole film in the world, skipping, and that
## the world is afterwards as it was before.

const WORLD_SCENE := "res://scenes/world/world.tscn"
const LONGEST_RUN := 9000

var _assertion_count := 0
var _failure_count := 0
var _world: Node
var _films: FilmTheatre
var _player: PlayerController


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_data()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	for _frame in range(30):
		await physics_frame
	_films = FilmTheatre.of(_world)
	_player = get_first_node_in_group(&"player") as PlayerController
	_expect(_films != null, "the world has a film theatre")
	await _test_whole_film(&"opening")
	await _test_whole_film(&"lift")
	await _test_whole_film(&"ending")
	await _test_start()
	await _test_stop()
	print("Film tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _test_data() -> void:
	var names := FilmReel.names()
	_expect(&"opening" in names and &"ending" in names and &"lift" in names, "all films are found")
	for film in names:
		var reel := FilmReel.read(film)
		_expect(reel.problems.is_empty(), "%s: %s" % [film, ", ".join(reel.problems)])
		# The film between them goes over into a talk, so it is quiet and has no title.
		if film != &"lift":
			_expect(ResourceLoader.exists(reel.music), "%s has its music" % film)
			_expect(not reel.shots[-1].card.is_empty(), "%s ends with a title" % film)
	var broken := FilmReel.from_data(&"broken", {"shots": [{"place": "house", "seconds": 0.0, "wrong": 1}]})
	_expect(not broken.problems.is_empty(), "an unknown word in a film is reported")


## Everything that a film borrows.
func _state() -> Dictionary:
	var state := {
		"paused": paused, "camera": root.get_camera_3d(), "hour": DayClock.of(_world).hour,
		"player": _player.visible, "hud": (_player.get_node(^"CombatHud") as CanvasLayer).visible,
		"where": _player.global_position.snapped(Vector3.ONE), "spells": (_world.get_node(^"BiomeWeather") as BiomeWeather)._spells.duplicate(),
	}
	for path in FilmTheatre.LIVING:
		var node := _world.get_node_or_null(path)
		_expect(node != null, "the world has %s" % path)
		if node != null:
			state[path] = node.process_mode
	return state


func _expect_same(before: Dictionary, film: String) -> void:
	var after := _state()
	for key: Variant in before:
		var is_same: bool = absf(before[key] - after[key]) < 0.1 if key is String and key == "hour" else before[key] == after[key]
		_expect(is_same, "%s gives back %s: %s, was %s" % [film, key, after[key], before[key]])
	_expect(not _films.is_playing() and _films._debts.is_empty() and _films.actors.is_empty(), "%s leaves nothing behind" % film)


func _test_whole_film(film: StringName) -> void:
	var before := _state()
	_films.play(film)
	_expect(_films.is_playing() and paused, "%s stops the game" % film)
	_expect(not await _films.play(film), "a film does not start twice")
	var seen: Dictionary[FilmShot, bool] = {}
	var said: Dictionary[int, bool] = {}
	for _frame in range(LONGEST_RUN):
		await process_frame
		if not _films.is_playing():
			break
		if _films._shot != null and _films._is_running:
			seen[_films._shot] = true
			if _films._next_line > 0:
				said[_films.reel.shots.find(_films._shot) * 100 + _films._next_line] = true
			for actor: DialogueActor in _films.actors.values():
				if actor.character.visible and not actor.character.global_position.is_finite():
					_expect(false, "%s stands somewhere" % actor.id)
			# Nobody waits for the whole film here.
			_films._time += 0.1
			if not _films.page.is_writing():
				_films._line_age += 0.2
	var reel := FilmReel.read(film)
	_expect(seen.size() == reel.shots.size(), "%s shows %d of %d shots" % [film, seen.size(), reel.shots.size()])
	var lines := 0
	for shot in reel.shots:
		lines += shot.lines.size()
	_expect(said.size() == lines, "%s says %d of %d lines" % [film, said.size(), lines])
	_expect_same(before, film)


func _hold_cancel(frames: int) -> void:
	for is_down: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = &"ui_cancel"
		event.pressed = is_down
		Input.parse_input_event(event)
		for _frame in range(frames if is_down else 2):
			await process_frame


## The first start shows the opening; holding cancel leaves it, and the game goes on.
func _test_start() -> void:
	var menu := _world.get_node(^"GameMenu") as GameMenu
	menu.settings = GameSettings.new()
	menu.open_title()
	menu._start()
	for _frame in range(600):
		await process_frame
		if _films._is_running:
			break
	_expect(_films.is_playing() and not menu.is_open(), "the first start shows the opening")
	_expect(not menu.settings.has_opening, "the opening is shown once")
	await _hold_cancel(8)
	_expect(not _films._wants_out, "a short press does not skip")
	await _hold_cancel(60)
	for _frame in range(600):
		if not _films.is_playing():
			break
		await process_frame
	_expect(not _films.is_playing(), "holding cancel skips the film")
	await create_timer(1.0).timeout
	_expect(not paused and not menu.is_open() and menu._hud.visible, "the game goes on after the skip")
	_expect(not _films.page.visible, "the bands have left the picture")
	_expect(root.get_camera_3d() == _player.get_node(^"CameraRig/Camera3D"), "the player's camera is back")
	menu.open_title()
	menu._start()
	await create_timer(1.0).timeout
	_expect(not _films.is_playing() and not paused, "the second start goes straight into the game")


func _test_stop() -> void:
	var before := _state()
	_films.play(&"opening")
	for _frame in range(90):
		await process_frame
	_films.stop()
	_expect_same(before, "a stopped film")
	for _frame in range(60):
		await process_frame
	_expect(not _films.is_playing() and not paused, "a stopped film stays stopped")

class_name FilmTheatre
extends Node
## Plays a FilmReel in the real world: borrows the camera, the hour, and the weather, puts the
## people of each shot in their places, and shows what they say on a FilmPage. The game stands
## still meanwhile. Whatever was changed is written down as a debt and paid back at the end,
## the same after the last shot, after a skip, and after stop().

signal ended(film: StringName)

const GROUP := &"film_theatre"
## Before the pages of the menu and its wipe.
const LAYER := 21
const HOLD_TO_SKIP := 0.7
## Reading time of a line after its last letter, as in the auto mode of a conversation.
const REST := 1.1
const PACE := 17.0
## A camera that jumps farther than this waits in the dark until the plants have grown.
const FAR_JUMP := 160.0
const LEAST_WAIT := 12
const LONGEST_WAIT := 240
## A slow picture must not swallow a line.
const LONGEST_STEP := 0.25
const LIVING: Array[NodePath] = [
	^"Regions", ^"Places", ^"FarLand", ^"SkyLight", ^"BiomeWeather", ^"AreaAir", ^"WaterSound", ^"Actors/Wildlife",
]
const MUSIC_BUS := &"Air"
const MUSIC_FADE := 1.5

var page := FilmPage.new()
var camera := Camera3D.new()
var _light := SpotLight3D.new()
var reel: FilmReel
var actors: Dictionary[StringName, DialogueActor] = {}

var _book: DialogueBook
var _places: WorldPlaces
var _stage := Node3D.new()
var _sounds := DialogueSounds.new()
var _music := AudioStreamPlayer.new()
var _arms: Dictionary[StringName, Array] = {}
var _debts: Array[Callable] = []
var _shot: FilmShot
var _origin: Vector3
var _glows: Array[FilmGlow] = []
var _time: float = 0.0
var _fade: float = 0.0
var _is_running: bool = false
## The line that is shown, the time since its last letter, and how many were begun.
var _line_age: float = 0.0
var _next_line: int = 0
var _is_line_open: bool = false
var _played: Dictionary[StringName, bool] = {}
var _is_skip_held: bool = false
var _skip_held: float = 0.0
var _wants_out: bool = false
var _session: int = 0


static func of(node: Node) -> FilmTheatre:
	return node.get_tree().get_first_node_in_group(GROUP) as FilmTheatre


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var layer := CanvasLayer.new()
	layer.layer = LAYER
	add_child(layer)
	layer.add_child(page)
	add_child(_stage)
	_stage.add_child(camera)
	_light.light_color = Color(1.0, 0.95, 0.9)
	_light.spot_range = 7.0
	_light.spot_angle = 26.0
	_light.spot_attenuation = 0.6
	_light.light_specular = 0.0
	_light.visible = false
	_stage.add_child(_light)
	add_child(_sounds)
	_music.bus = MUSIC_BUS
	add_child(_music)
	page.lettered.connect(_on_lettered)
	set_process(false)


func _exit_tree() -> void:
	stop()


func is_playing() -> bool:
	return reel != null


## Plays a film to its end and returns when the player has the picture back. False if it
## cannot be shown here.
func play(film: StringName) -> bool:
	if is_playing():
		return false
	var next := FilmReel.read(film)
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	_places = WorldPlaces.read()
	if not next.problems.is_empty() or player == null or not _knows_places(next):
		push_error("The film %s cannot be shown: %s" % [film, ", ".join(next.problems)])
		return false
	reel = next
	_session += 1
	var session := _session
	_book = DialogueBook.shared()
	_wants_out = false
	_is_skip_held = false
	_skip_held = 0.0
	page.open(_book)
	page.cover = Color.BLACK
	_hold_world(player)
	set_process(true)
	await _bring_cast()
	if session == _session:
		_start_music()
	for shot in reel.shots:
		if session != _session or _wants_out:
			break
		await _show(shot, session)
	if session != _session:
		return false
	await _finish(player, session)
	return session == _session


func _knows_places(film: FilmReel) -> bool:
	return film.shots.all(func(shot: FilmShot) -> bool: return not shot.card.is_empty() or not _places.find(shot.place).is_empty())


## Goes to the end at once.
func skip() -> void:
	_wants_out = true


## Ends without another picture: for a scene that goes away.
func stop() -> void:
	if not is_playing():
		return
	_session += 1
	_give_back()
	page.close()


# --- The world ----------------------------------------------------------------------


func _hold_world(player: PlayerController) -> void:
	var tree := get_tree()
	var world := tree.current_scene
	var was_paused := tree.paused
	var view := get_viewport().get_camera_3d()
	var mouse := Input.mouse_mode
	_debts.append(func() -> void:
		tree.paused = was_paused
		Input.mouse_mode = mouse
		if is_instance_valid(view):
			view.make_current()
	)
	tree.paused = true
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	if view != null:
		camera.far = view.far
		camera.near = view.near
	var hud := player.get_node_or_null(^"CombatHud") as CanvasLayer
	if hud != null:
		_keep(hud, &"visible", false)
	for path in LIVING:
		var node := world.get_node_or_null(path) if world != null else null
		if node != null:
			_keep(node, &"process_mode", Node.PROCESS_MODE_ALWAYS)
	var folk := player.get_parent()
	for body in folk.get_children():
		if body is Node3D and not body is Wildlife:
			_keep(body, &"visible", false)
	var clock := DayClock.of(self)
	if clock != null:
		_keep(clock, &"hour", clock.hour)
	var weather := world.get_node_or_null(^"BiomeWeather") as BiomeWeather if world != null else null
	if weather != null:
		var spells := weather._spells.duplicate()
		var left := weather._spell_left.duplicate()
		_debts.append(func() -> void:
			if is_instance_valid(weather):
				weather._spells = spells
				weather._spell_left = left
				weather.settle()
		)


func _keep(node: Node, property: StringName, wanted: Variant) -> void:
	var was: Variant = node.get(property)
	_debts.append(func() -> void:
		if is_instance_valid(node):
			node.set(property, was)
	)
	node.set(property, wanted)


## Puts everything back. The last picture is black by then.
func _give_back() -> void:
	set_process(false)
	_clear_shot()
	for actor: DialogueActor in actors.values():
		actor.leave()
	actors.clear()
	_arms.clear()
	_music.stop()
	for index in range(_debts.size() - 1, -1, -1):
		_debts[index].call()
	_debts.clear()
	var film := reel.id
	reel = null
	for action: StringName in [&"jump", &"crouch", &"primary_action"]:
		Input.action_release(action)
	ended.emit(film)


## The picture goes dark, the world comes back behind it, and the bands draw aside.
func _finish(player: PlayerController, session: int) -> void:
	page.hide_line()
	var quiet := create_tween()
	quiet.tween_property(_music, ^"volume_linear", 0.0, MUSIC_FADE)
	await _cover_to(1.0, 0.4)
	if session != _session:
		return
	_clear_shot()
	page.card_share = 0.0
	var home := player.get_node(^"CameraRig/Camera3D") as Camera3D
	home.make_current()
	# The land around her was let go while the camera was away.
	await _wait_for_land(player.global_position)
	for _frame in range(LONGEST_WAIT):
		if session != _session or _has_floor(player):
			break
		await get_tree().process_frame
	if session != _session:
		return
	_give_back()
	_draw_aside()


## The game goes on already while the bands leave the picture.
func _draw_aside() -> void:
	page.bands_wanted = 0.0
	var tween := create_tween()
	tween.tween_property(page, ^"cover:a", 0.0, FilmPage.BANDS_TIME)
	await tween.finished
	if not is_playing():
		page.close()


func _has_floor(player: PlayerController) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP, player.global_position + Vector3.DOWN * 40.0, 1, [player.get_rid()])
	return player.is_swimming() or not player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


## Until the plants that belong here have come, but never for long.
func _wait_for_land(_where: Vector3) -> void:
	var session := _session
	var streamer := get_tree().get_first_node_in_group(PlantStreamer.GROUP) as PlantStreamer
	var calm := 0
	for _frame in range(LONGEST_WAIT):
		await get_tree().process_frame
		if session != _session:
			return
		calm = calm + 1 if streamer == null or streamer._tasks.is_empty() else 0
		if calm >= LEAST_WAIT:
			return


# --- People -------------------------------------------------------------------------


func _bring_cast() -> void:
	var paths: Dictionary[StringName, String] = {}
	for person in reel.cast():
		paths[person] = _body_path(person)
		ResourceLoader.load_threaded_request(paths[person])
	for person in paths:
		while ResourceLoader.load_threaded_get_status(paths[person]) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
			if not is_playing():
				return
		var body := (ResourceLoader.load_threaded_get(paths[person]) as PackedScene).instantiate() as Node3D
		_stage.add_child(body)
		actors[person] = DialogueActor.new(person, body, true)
		_arm(person)
		body.visible = false


func _body_path(person: StringName) -> String:
	var enemy := str(_book.speakers[person].get("enemy", ""))
	if not enemy.is_empty():
		return (load(enemy) as EnemyData).model_path
	return (load("res://resources/party/%s.tres" % person) as PartyMember).scene_path


func _arm(person: StringName) -> void:
	var enemy := str(_book.speakers[person].get("enemy", ""))
	if enemy.is_empty():
		return
	var weapon := (load(enemy) as EnemyData).weapon
	if weapon != null:
		EnemyWeapon.teach(actors[person].character.get_node(^"AnimationPlayer") as AnimationPlayer)
		_arms[person] = weapon.hold(actors[person].character.get_node(^"Skeleton3D") as Skeleton3D)


func _place_cast(shot: FilmShot) -> void:
	for person in actors:
		actors[person].character.visible = false
	for part in shot.parts:
		var actor := actors[part.who]
		actor.character.visible = true
		actor.character.global_rotation = Vector3(0.0, deg_to_rad(part.facing), 0.0)
		actor.show_face(part.face)
		var clips := actor.character.get_node(^"AnimationPlayer") as AnimationPlayer
		var clip := part.clip
		if clip.is_empty():
			clip = (load(str(_book.speakers[part.who]["enemy"])) as EnemyData).weapon.idle_clip if part.is_armed else DialogueActor.IDLE
		actor._stance = clip
		clips.play(clip, 0.0)
		clips.seek(randf() * clips.current_animation_length, true)
		for hand: Node3D in _arms.get(part.who, []):
			hand.visible = part.is_armed
	_move_cast(shot, 0.0)
	for part in shot.parts:
		for springs: SpringBoneSimulator3D in actors[part.who].character.find_children("*", "SpringBoneSimulator3D", true, false):
			springs.reset()


func _move_cast(shot: FilmShot, share: float) -> void:
	for part in shot.parts:
		var spot := _origin + part.from.lerp(part.to, share)
		var ground := EnemySpawner.floor_at(_stage, Vector3(spot.x, _origin.y, spot.z) if part.is_lifted else spot)
		if part.is_lifted and ground.is_finite():
			ground.y += spot.y - _origin.y
		actors[part.who].character.global_position = ground if ground.is_finite() else spot
	for part in shot.parts:
		var actor := actors[part.who]
		if not part.watches.is_empty():
			actor.gaze.goal = actors[part.watches].eyes()
		elif part.gaze.is_finite():
			actor.gaze.goal = _origin + part.gaze
		else:
			actor.gaze.goal = actor.eyes() + actor.character.global_basis.z * 6.0


# --- Shots --------------------------------------------------------------------------


func _show(shot: FilmShot, session: int) -> void:
	var was := camera.global_position
	if shot.card.is_empty():
		var origin: Vector3 = _places.find(shot.place)["point"]
		var is_far := _shot == null or not camera.current or was.distance_to(origin + shot.from) > FAR_JUMP
		if is_far or shot.enter == FilmShot.Enter.BLACK:
			page.hide_line()
			page.cover = Color(0, 0, 0, page.cover.a)
			await _cover_to(1.0, 0.0 if page.cover.a > 0.99 else 0.35)
		elif shot.enter == FilmShot.Enter.WHITE:
			page.cover = Color.WHITE
		_clear_shot()
		_shot = shot
		_origin = origin
		_set_sky(shot)
		_place_cast(shot)
		_aim(0.0)
		camera.make_current()
		if is_far:
			await _wait_for_land(camera.global_position)
		if session != _session or _wants_out:
			return
		_set_sky(shot)
		if shot.enter == FilmShot.Enter.WHITE:
			page.cover = Color.WHITE
		for glow in shot.glows:
			_glows.append(FilmGlow.new(glow, _origin))
			_stage.add_child(_glows[-1])
	else:
		page.hide_line()
		await _cover_to(1.0, 0.8)
		_clear_shot()
		_shot = shot
		page.card = PackedStringArray(shot.card.map(func(key: StringName) -> String: return _book.text(key)))
	_fade = maxf(shot.fade_in, 0.0)
	_time = 0.0
	_next_line = 0
	_is_line_open = false
	_played.clear()
	_is_running = true
	if OS.is_stdout_verbose():
		print("Shot %d at %.1f s of the music" % [reel.shots.find(shot) + 1, _music.get_playback_position()])
	while session == _session and _is_running and not _wants_out:
		await get_tree().process_frame


func _set_sky(shot: FilmShot) -> void:
	var clock := DayClock.of(self)
	if clock != null:
		clock.hour = shot.hour
	var weather := get_tree().current_scene.get_node_or_null(^"BiomeWeather") as BiomeWeather
	if weather != null:
		weather.settle(shot.weather)


func _clear_shot() -> void:
	_is_running = false
	_shot = null
	for glow in _glows:
		glow.queue_free()
	_glows.clear()
	page.card_share = 0.0
	_light.visible = false


## The camera glides from its first to its last place and is slow at both ends.
func _aim(share: float) -> void:
	var soft := lerpf(share, smoothstep(0.0, 1.0, share), 0.6)
	camera.fov = lerpf(_shot.fov, _shot.fov_to, soft)
	var zero := _origin
	_light.visible = not _shot.subject.is_empty()
	if _light.visible:
		zero.y = actors[_shot.subject].character.global_position.y
	camera.look_at_from_position(zero + _shot.from.lerp(_shot.to, soft), zero + _shot.look.lerp(_shot.look_to, soft))
	if _light.visible:
		# From where the face points, as in a conversation: the shading has only two steps, and
		# light from the side would draw a hard edge across it.
		var actor := actors[_shot.subject]
		var eyes := actor.eyes()
		_light.light_energy = lerpf(DialogueCamera.DAY_LIGHT, DialogueCamera.NIGHT_LIGHT, DayClock.of(self).night())
		_light.look_at_from_position(eyes + actor.face_way() * 1.8 + (camera.global_position - eyes).normalized() * 0.6, eyes)


func _cover_to(share: float, time: float) -> void:
	if time <= 0.0:
		page.cover.a = share
		return
	var tween := create_tween()
	tween.tween_property(page, ^"cover:a", share, time)
	await tween.finished


## The seconds that a shot lasts at least, and longer while somebody still speaks.
func _length() -> float:
	return _shot.seconds


func _process(delta: float) -> void:
	if not is_playing():
		return
	_skip_held = _skip_held + delta if _is_skip_held else 0.0
	page.skip_share = clampf(_skip_held / HOLD_TO_SKIP, 0.0, 1.0)
	if _skip_held >= HOLD_TO_SKIP:
		skip()
	if not _is_running or _shot == null:
		return
	var step := minf(delta, LONGEST_STEP)
	_time += step
	_run_lines(step)
	var is_over := _time >= _length() and _next_line >= _shot.lines.size() and not _is_line_open
	var left := _length() - _time
	var shown := smoothstep(0.0, 1.0, _time / _fade) if _fade > 0.0 else 1.0
	if _shot.card.is_empty():
		_aim(clampf(_time / _length(), 0.0, 1.0))
		_move_cast(_shot, clampf(_time / _length(), 0.0, 1.0))
		for actor: DialogueActor in actors.values():
			actor.advance(step)
		for glow in _glows:
			glow.show_at(_time)
		for sound in _shot.sounds:
			if _time >= _shot.sounds[sound] and not _played.has(sound):
				_played[sound] = true
				_play(sound)
		page.cover.a = 1.0 - shown
		if _shot.fade_out > 0.0 and left < _shot.fade_out:
			page.cover = Color(0, 0, 0, smoothstep(0.0, 1.0, 1.0 - maxf(left, 0.0) / _shot.fade_out))
	else:
		page.card_share = shown * smoothstep(0.0, 0.8, left)
	if is_over:
		_is_running = false


func _play(sound: StringName) -> void:
	var voice := AudioStreamPlayer.new()
	voice.stream = SoundBank.load_takes(sound)
	voice.bus = &"World"
	_stage.add_child(voice)
	voice.finished.connect(voice.queue_free)
	voice.play()


func _start_music() -> void:
	if reel.music.is_empty() or not ResourceLoader.exists(reel.music):
		return
	_music.stream = load(reel.music) as AudioStream
	_music.volume_linear = 1.0
	_music.play()


# --- Words --------------------------------------------------------------------------


func _run_lines(delta: float) -> void:
	if _is_line_open:
		if page.is_writing():
			return
		_line_age += delta
		if _line_age > REST + page._words.text.length() / PACE:
			_close_line()
		return
	if _next_line < _shot.lines.size() and _time >= _shot.lines[_next_line].at:
		_open_line(_shot.lines[_next_line].step)
		_next_line += 1


func _open_line(step: DialogueStep) -> void:
	var words := _book.text(step.line)
	for actor: DialogueActor in actors.values():
		actor.hush()
	# Who only tells the story is not in the picture, and moves nothing.
	if _shot.parts.any(func(part: FilmShot.Part) -> bool: return part.who == step.who):
		var actor := actors[step.who]
		actor.show_face(step.face)
		if actor._face != null:
			actor._face.speak(words)
		if not step.clip.is_empty():
			actor.perform(step.clip)
	page.show_line(step.who, words)
	_line_age = 0.0
	_is_line_open = true


func _close_line() -> void:
	_is_line_open = false
	for actor: DialogueActor in actors.values():
		actor.hush()
	page.hide_line()


## A press shows the whole line, and the next one ends it.
func advance() -> void:
	if not _is_line_open:
		return
	if page.is_writing():
		page.finish_line()
	else:
		_close_line()


func _on_lettered() -> void:
	if _next_line > 0 and _shot != null:
		var step := _shot.lines[_next_line - 1].step
		_sounds.play(&"letter", float(_book.speakers[step.who].get("voice", 1.0)))


func _input(event: InputEvent) -> void:
	if not is_playing():
		return
	if event.is_action_released(&"ui_cancel"):
		_is_skip_held = false
	elif event.is_action_pressed(&"ui_cancel") and not event.is_echo():
		_is_skip_held = true
	elif event.is_pressed() and not event.is_echo():
		page.remind()
		var button := event as InputEventMouseButton
		if button != null and button.button_index == MOUSE_BUTTON_LEFT or DialogueDirector.ACTIONS.any(func(action: StringName) -> bool: return event.is_action_pressed(action)):
			advance()
	get_viewport().set_input_as_handled()

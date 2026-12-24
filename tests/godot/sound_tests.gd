extends SceneTree
## Checks that every sound the scripts ask for exists, keeps its place in the mix, and is
## chosen by the ground and the area.

const PLAYED := "(?:_play|play_sound|load_takes)\\((?:&\"(\\w+)\")(?: if [^,)]*? else &\"(\\w+)\")?"
const FOLDERS: Array[String] = ["res://scripts/combat", "res://scripts/world", "res://scripts/ui", "res://scripts/player"]

var _assertions := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_every_asked_sound_exists()
	_test_repeated_sounds_have_takes()
	_test_files_are_clean()
	_test_mix_order()
	_test_open_air()
	_test_buses()
	await _test_bank()
	_test_area_loops()
	await _test_steps_in_the_world()
	print("Sound tests: %d assertions, %d failures." % [_assertions, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(is_true: bool, message: String) -> void:
	_assertions += 1
	if not is_true:
		_failures += 1
		push_error(message)


func _test_every_asked_sound_exists() -> void:
	var pattern := RegEx.create_from_string(PLAYED)
	var names: Dictionary[String, bool] = {}
	for folder in FOLDERS:
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".gd"):
				for found in pattern.search_all(FileAccess.get_file_as_string(folder.path_join(file))):
					for group in range(1, found.get_group_count() + 1):
						if not found.get_string(group).is_empty():
							names[found.get_string(group)] = true
	for sound: StringName in StepDust.STEP_SOUNDS.values():
		names[String(sound)] = true
	for species: StringName in Wildlife.VOICES:
		for voice: StringName in Wildlife.VOICES[species].values():
			names[String(voice)] = true
	for tail in ["tail_open", "tail_city"]:
		names[tail] = true
	_expect(names.size() >= 28, "The scripts must ask for at least 28 sounds, found %d." % names.size())
	for sound in names:
		_expect(SoundBank.load_takes(sound) != null, "The sound %s must exist." % sound)


func _test_repeated_sounds_have_takes() -> void:
	for sound: StringName in [&"swing_light", &"hit_light", &"hit_heavy", &"pistol_shot", &"rifle_shot"] + StepDust.STEP_SOUNDS.values():
		var takes := SoundBank.load_takes(sound) as AudioStreamRandomizer
		_expect(takes.streams_count >= 3, "%s repeats, so it needs three takes or more." % sound)
	_expect(GroundKind.Kind.size() == StepDust.STEP_SOUNDS.size(), "Every kind of ground must have its step.")


func _test_files_are_clean() -> void:
	for file in DirAccess.get_files_at("res://assets/audio/combat"):
		if not file.ends_with(".wav"):
			continue
		var samples := _samples("res://assets/audio/combat/" + file)
		var peak := 0.0
		var end := 0.0
		for index in range(samples.size()):
			var value := absf(samples[index])
			peak = maxf(peak, value)
			if index >= samples.size() - 48:
				end = maxf(end, value)
		_expect(peak < 0.9 and peak > 0.03, "%s must be neither clipped nor lost (peak %.2f)." % [file, peak])
		_expect(end < peak * 0.05, "%s must fade out before it ends." % file)


func _test_mix_order() -> void:
	var order: Array[StringName] = [&"slam", &"hit_heavy", &"hit_light", &"rifle_shot", &"swing_light", &"step_concrete"]
	for index in range(order.size() - 1):
		_expect(
			_strongest_moment(order[index]) > _strongest_moment(order[index + 1]),
			"%s must be louder than %s." % [order[index], order[index + 1]]
		)


## Outdoors nothing answers at once: a shot is gone in a fifth of a second, and what the
## land returns begins only after the shot and stays far below it.
func _test_open_air() -> void:
	for sound: StringName in [&"pistol_shot", &"rifle_shot", &"hit_light"]:
		var samples := _samples(SoundBank.FOLDER % [sound, 1])
		_expect(samples.size() < 48000 * 0.3, "%s must not ring on like in a room." % sound)
	var tail := _samples(SoundBank.FOLDER % [&"tail_open", 1])
	var early := 0.0
	for index in range(0, 2 * 48 * 60):
		early = maxf(early, absf(tail[index]))
	_expect(early < 0.002, "The open land must answer after 60 ms, not at once.")
	_expect(
		_strongest_moment(&"tail_open") < _strongest_moment(&"pistol_shot") * 0.05,
		"The answer of the open land must stay far below the shot."
	)
	var world := AudioServer.get_bus_index(&"World")
	for effect in range(AudioServer.get_bus_effect_count(world)):
		_expect(not AudioServer.get_bus_effect(world, effect) is AudioEffectReverb, "The world is not a room.")


func _test_buses() -> void:
	for bus: StringName in [&"World", &"Air", &"Interface"]:
		_expect(AudioServer.get_bus_index(bus) > 0, "The bus %s must exist." % bus)
	var last := AudioServer.get_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	_expect(last is AudioEffectHardLimiter, "The master must end in a limiter.")
	_expect((last as AudioEffectHardLimiter).ceiling_db <= -1.0, "The limiter must leave 1 dB.")
	var duck := AudioServer.get_bus_effect(AudioServer.get_bus_index(&"Air"), 0) as AudioEffectCompressor
	_expect(duck != null and duck.sidechain == &"World", "The air must make way for blows.")


func _test_bank() -> void:
	var bank := SoundBank.new()
	root.add_child(bank)
	var first := bank.play(&"hit_light", Vector3.ZERO, -3.0)
	_expect(first != null and first.playing and first.bus == &"World", "A sound must play in the World bus.")
	_expect(bank.play(&"hit_light", Vector3.ZERO) == null, "Two targets of one blow must sound once.")
	_expect(bank.play(&"no_such_sound", Vector3.ZERO) == null, "An unknown sound must stay silent.")
	OS.delay_msec(SoundBank.ECHO_MSEC + 5)
	var second := bank.play(&"hit_light", Vector3.ZERO)
	_expect(second != null and second != first, "A new sound must not cut off one that still plays.")
	bank.queue_free()
	await process_frame


func _test_area_loops() -> void:
	_expect(AreaSound.loop_for("") == &"", "No area has no air.")
	_expect(AreaSound.loop_for("Snowfields") == &"snow", "The snow has its own wind.")
	_expect(AreaSound.loop_for("Sector 07") == &"city", "A named city has the city's air.")
	for loop: StringName in AreaSound.LOOPS.values() + [AreaSound.CITY]:
		var stream := load(AreaSound.FOLDER % loop) as AudioStreamWAV
		_expect(stream != null and stream.stereo and stream.get_length() > 20.0, "The loop %s must be long and stereo." % loop)
		var calls := SoundBank.load_takes(AreaSound.CALLS[loop]) as AudioStreamRandomizer
		_expect(calls != null and calls.streams_count >= 6, "The air %s needs six calls or more." % loop)


func _test_steps_in_the_world() -> void:
	var world := (load("res://scenes/world/world.tscn") as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	for _frame in range(20):
		await physics_frame
	var player := world.get_node("Actors/Player") as PlayerController
	var sounds := world.get_node("AreaSound") as AreaSound
	var bank := CombatEffects.of(player).get_node("Sounds") as SoundBank
	for place: Array in [
		[Vector3(90, NAN, 1072), &"step_concrete", &"city"],
		[Vector3(-211, NAN, -1406), &"step_snow", &"snow"],
	]:
		var point: Vector3 = place[0]
		if is_nan(point.y):
			var terrain := root.find_child("Terrain3D", true, false)
			point.y = (terrain.get("data") as Object).call("get_height", Vector3(point.x, 0, point.z)) + 0.2
		player.global_position = point
		player.velocity = Vector3.ZERO
		for _frame in range(30):
			await physics_frame
		Input.action_press("move_forward")
		for _frame in range(70):
			await physics_frame
		Input.action_release("move_forward")
		_expect(bank._last_played.has(place[1]), "Running here must sound like %s." % place[1])
		_expect(sounds.current_loop() == place[2], "The air here must be %s, not %s." % [place[2], sounds.current_loop()])
	_expect(bank.returns == &"tail_open", "Open land must answer as open land.")
	await _test_water(world, player, bank)
	world.queue_free()
	await process_frame


func _test_water(world: Node, player: PlayerController, bank: SoundBank) -> void:
	var lake: Vector4 = preload("res://scripts/world/landscape_builder.gd").LAKES[0]
	player.global_position = Vector3(lake.x, lake.w + 5.0, lake.y)
	player.velocity = Vector3.ZERO
	for _frame in range(90):
		await physics_frame
	_expect(bank._last_played.has(&"splash_in"), "Falling into a lake must splash.")
	Input.action_press("move_forward")
	for _frame in range(90):
		await physics_frame
	Input.action_release("move_forward")
	_expect(bank._last_played.has(&"swim"), "Swimming must be heard.")
	var water := world.get_node("WaterSound") as WaterSound
	var river := world.find_child("River0", true, false) as WaterSurface
	var ear := river.nearest_on_course(player.global_position)
	water._sample(ear + Vector3(0, 2, 0))
	_expect((water.get_node("River") as AudioStreamPlayer3D).playing, "A river must be heard from its bank.")
	water._sample(ear + Vector3(0, 900, 0))
	_expect(not (water.get_node("River") as AudioStreamPlayer3D).playing, "A far river must be silent.")
	water._sample(water._falls[0] + Vector3(20, 0, 0))
	_expect((water.get_node("Fall") as AudioStreamPlayer3D).playing, "A waterfall must be heard.")


func _samples(path: String) -> PackedFloat32Array:
	# The imported copy is compressed; the file itself holds the samples.
	var data := AudioStreamWAV.load_from_file(path, {"compress/mode": 0}).data
	var out := PackedFloat32Array()
	out.resize(data.size() / 2)
	for index in range(out.size()):
		out[index] = data.decode_s16(index * 2) / 32768.0
	return out


## The highest mean power over a tenth of a second.
func _strongest_moment(sound: StringName) -> float:
	var samples := _samples(SoundBank.FOLDER % [sound, 1])
	var best := 0.0
	for start in range(0, samples.size(), 2400):
		var power := 0.0
		for index in range(start, mini(start + 4800, samples.size())):
			power += samples[index] * samples[index]
		best = maxf(best, power)
	return best

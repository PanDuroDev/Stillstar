extends SceneTree
## Checks that every sound the scripts ask for exists, keeps its place in the mix, and is
## chosen by the ground and the area.

const PLAYED := "(?:_play|play_sound|load_takes|InterfaceSound\\.of\\(self\\)\\.play)\\((?:&\"(\\w+)\")(?: if [^,)]*? else &\"(\\w+)\")?"
const FOLDERS: Array[String] = ["res://scripts/combat", "res://scripts/world", "res://scripts/ui", "res://scripts/player", "res://scripts/characters"]
## Sounds heard in every fight or on every page need this many takes, all others two.
const FEW_TAKES := 2
const FIGHT_TAKES := 3

var _assertions := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_every_asked_sound_exists()
	_test_repeated_sounds_have_takes()
	_test_files_are_clean()
	_test_mix_order()
	_test_weapons()
	_test_enemies()
	_test_groups()
	_test_depth()
	_test_open_air()
	_test_buses()
	await _test_space()
	await _test_bank()
	await _test_interface()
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
	for land in SoundSpace.LANDS:
		names["tail_" + land] = true
	_expect(names.size() >= 28, "The scripts must ask for at least 28 sounds, found %d." % names.size())
	for sound in names:
		_has_takes(sound, FEW_TAKES, "A script")


func _test_repeated_sounds_have_takes() -> void:
	for sound: StringName in [&"swing_light", &"hit_light", &"hit_heavy", &"pistol_shot", &"rifle_shot"] + StepDust.STEP_SOUNDS.values():
		var takes := SoundBank.load_takes(sound) as AudioStreamRandomizer
		_expect(takes.streams_count >= 3, "%s repeats, so it needs three takes or more." % sound)
	_expect(GroundKind.Kind.size() == StepDust.STEP_SOUNDS.size(), "Every kind of ground must have its step.")


func _test_files_are_clean() -> void:
	for file in DirAccess.get_files_at("res://assets/audio/combat"):
		if not file.ends_with(".wav"):
			continue
		var samples := _both_ears("res://assets/audio/combat/" + file)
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


func _has_takes(sound: StringName, least: int, whose: String) -> void:
	var takes := SoundBank.load_takes(sound) as AudioStreamRandomizer
	_expect(takes != null and takes.streams_count >= least, "%s needs the sound %s in %d takes or more." % [whose, sound, least])


func _test_weapons() -> void:
	for file in ResourceLoader.list_directory("res://resources/combat"):
		var weapon := load("res://resources/combat/" + file) as WeaponData
		if weapon == null:
			continue
		# Nothing is drawn where there are only fists.
		var always: Array[StringName] = [weapon.ultimate_sound]
		if not weapon.is_bare:
			always.append(weapon.draw_sound)
		for sound in always + ([weapon.shot_sound] if weapon.is_gun() else [
			weapon.swing_sound, weapon.heavy_swing_sound, weapon.hit_sound, weapon.heavy_hit_sound,
		]):
			_has_takes(sound, FIGHT_TAKES, String(weapon.id))


## Every attack of every enemy warns, is raised, strikes, and lands with a sound of its own.
func _test_enemies() -> void:
	var weapons: Dictionary[StringName, StringName] = {}
	for file in ResourceLoader.list_directory("res://resources/enemies/masked"):
		var data := load("res://resources/enemies/masked/" + file) as EnemyData
		if data == null:
			continue
		var whose := String(data.id)
		for moment: StringName in [&"warning_parry", &"warning_dodge", &"glint", &"notice", &"hurt", &"blocked", &"daze", &"fall", &"step"]:
			_has_takes(data.sound_for(moment), FIGHT_TAKES, "%s, %s," % [whose, moment])
		var weapon := data.weapon
		_has_takes(weapon.ready_sound, FIGHT_TAKES, whose)
		for attack in data.attacks:
			if attack.vanishes:
				_has_takes(data.sound_for(&"vanish"), FIGHT_TAKES, whose)
			if attack.is_help():
				_has_takes(data.sound_for(&"order"), FIGHT_TAKES, whose)
				continue
			var swing := data.swing_of(attack)
			_expect(swing != null, "%s must strike with its weapon in %s." % [whose, attack.id])
			_has_takes(swing.strike_sound, FIGHT_TAKES, "%s, %s," % [whose, attack.id])
			if swing.is_contact:
				_has_takes(weapon.swing_sound, FIGHT_TAKES, whose)
			if not swing.blast_sound.is_empty() or attack.shape in [EnemyAttack.Shape.SPOT, EnemyAttack.Shape.SHOT]:
				_has_takes(swing.blast_sound, FIGHT_TAKES, "%s, %s," % [whose, attack.id])
			if attack.lingers > 0.0:
				_expect(ResourceLoader.exists(AreaSound.FOLDER % swing.linger_sound), "%s leaves ground that must be heard." % whose)
			for own: StringName in [weapon.swing_sound, swing.strike_sound]:
				if own.is_empty():
					continue
				var owner: StringName = weapons.get_or_add(own, weapon.id)
				_expect(owner == weapon.id, "%s and %s must not share %s." % [owner, weapon.id, own])
	_expect(weapons.size() >= 18, "The weapons of the enemies must sound unlike each other.")
	for file in ResourceLoader.list_directory("res://resources/enemies/families"):
		var family := load("res://resources/enemies/families/" + file) as EnemyFamily
		for sound: StringName in family.cues.values():
			_has_takes(sound, FIGHT_TAKES, String(family.id))


## Loudness by group: warnings lead what they warn of, and repeated things stay low.
func _test_groups() -> void:
	var warning := minf(_strongest_moment(&"warning_parry", true), _strongest_moment(&"warning_dodge", true))
	for sound: StringName in [&"verdict_swing", &"knell_swing", &"hook_swing", &"fang_swing", &"masked_hurt", &"trooper_notice", &"verdict_ready"]:
		_expect(warning > _strongest_moment(sound, true) * 1.5, "A warning must be stronger than %s." % sound)
	for sound: StringName in [&"ui_accept", &"ui_open", &"ui_back"]:
		_expect(_strongest_moment(sound) > _strongest_moment(&"ui_move"), "Moving must be quieter than %s." % sound)
	for sound: StringName in [&"fang_hit", &"bill_hit", &"fan_hit"]:
		_expect(_strongest_moment(&"verdict_slam") > _strongest_moment(sound), "A leader's blow must be stronger than %s." % sound)
	for file in ["fire", "poison"]:
		var loop := load(AreaSound.FOLDER % file) as AudioStreamWAV
		_expect(loop != null and loop.get_length() > 3.0, "%s must be a loop." % file)


## The layered sounds are wide, have a sharp front, and lose their highs before their lows.
func _test_depth() -> void:
	for sound: StringName in [&"swing_light", &"swing_heavy", &"saw_swing", &"hit_light", &"hit_heavy", &"saw_hit", &"pistol_shot", &"rifle_shot", &"sniper_shot", &"step_grass", &"step_rock", &"dodge"]:
		_expect((load(SoundBank.FOLDER % [sound, 1]) as AudioStreamWAV).stereo, "%s is near the listener and must be wide." % sound)
	_expect(not (load(SoundBank.FOLDER % [&"fang_hit", 1]) as AudioStreamWAV).stereo, "The blow of an enemy has one place and must be mono.")
	_expect(_samples(SoundBank.FOLDER % [&"pistol_shot", 1]).size() > 48000 * 0.35, "A shot must have a body behind its crack.")


## Outdoors nothing answers at once: what the land returns begins after the shot, far below it.
func _test_open_air() -> void:
	var tail := _samples(SoundBank.FOLDER % [&"tail_open", 1])
	var early := 0.0
	for index in range(0, 48 * 40):
		early = maxf(early, absf(tail[index]))
	_expect(early < 0.002, "The open land must answer after 40 ms, not at once.")
	_expect(
		_strongest_moment(&"tail_open") < _strongest_moment(&"pistol_shot") * 0.05,
		"The answer of the open land must stay far below the shot."
	)
	var world := AudioServer.get_bus_index(&"World")
	for effect in range(AudioServer.get_bus_effect_count(world)):
		_expect(not AudioServer.get_bus_effect(world, effect) is AudioEffectReverb, "Only the lands have reverbs, not the whole world.")
	for land in SoundSpace.LANDS:
		var bus := AudioServer.get_bus_index(SoundSpace.BUS % land)
		_expect(bus > 0 and AudioServer.get_bus_send(bus) == &"World", "The land %s must have a bus that leads to the world." % land)
		_expect(bus > 0 and AudioServer.get_bus_effect(bus, 1) is AudioEffectReverb, "The land %s must have its own reverb." % land)


## Walls, a roof, and the ground decide what answers, and a blade carries its sound along.
func _test_space() -> void:
	var bank := SoundBank.new()
	root.add_child(bank)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var hall := StaticBody3D.new()
	for side: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK, Vector3.UP]:
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		(shape.shape as BoxShape3D).size = Vector3(30, 30, 30)
		shape.position = side * 20.0
		hall.add_child(shape)
	for _frame in range(120):
		await physics_frame
	_expect(bank.space.strongest() == &"open" and bank.space.share_of(&"open") > 0.95, "An empty place must be open.")
	root.add_child(hall)
	for _frame in range(20):
		await physics_frame
	var between := bank.space.share_of(&"indoors")
	for _frame in range(280):
		await physics_frame
	_expect(bank.space.strongest() == &"indoors" and between < bank.space.share_of(&"indoors") * 0.8, "A roof must make the place a room, step by step.")
	hall.get_child(4).free()
	for _frame in range(300):
		await physics_frame
	_expect(bank.space.strongest() == &"street", "Walls without a roof must be a street.")
	var voice := bank.play(&"swing_light", Vector3.LEFT)
	bank.follow(voice, func() -> Vector3: return Vector3.RIGHT)
	var echoes := func() -> int: return bank.space._voices.filter(func(echo: AudioStreamPlayer3D) -> bool: return echo.playing).size()
	var before: int = echoes.call()
	_expect(before > 0 and bank.space._voices[0].stream == voice.stream, "The echo must be of the same take.")
	await process_frame
	await process_frame
	_expect(voice.global_position.is_equal_approx(Vector3.RIGHT), "A sound must follow its blade.")
	bank.space.is_silent = true
	bank.play(&"hit_light", Vector3.ZERO)
	_expect(echoes.call() <= before, "Under water no land may answer.")
	hall.queue_free()
	camera.queue_free()
	bank.queue_free()
	await process_frame


func _test_buses() -> void:
	for bus: StringName in [&"World", &"Air", &"Interface"] + SoundBank.BUSES:
		_expect(AudioServer.get_bus_index(bus) > 0, "The bus %s must exist." % bus)
	var last := AudioServer.get_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	_expect(last is AudioEffectHardLimiter, "The master must end in a limiter.")
	_expect((last as AudioEffectHardLimiter).ceiling_db <= -1.0, "The limiter must leave 1 dB.")
	var duck := AudioServer.get_bus_effect(AudioServer.get_bus_index(&"Air"), 0) as AudioEffectCompressor
	_expect(duck != null and duck.sidechain == &"World", "The air must make way for blows.")
	for bus: StringName in [&"Player", &"Enemies", &"Warning"]:
		var index := AudioServer.get_bus_index(bus)
		_expect(AudioServer.get_bus_send(index) == &"World", "%s must follow the volume of the world." % bus)
		if bus != &"Warning":
			var warned := AudioServer.get_bus_effect(index, 0) as AudioEffectCompressor
			_expect(warned != null and warned.sidechain == &"Warning", "%s must make way for warnings." % bus)
			_expect(index < AudioServer.get_bus_index(&"Warning"), "Warnings must be mixed before %s." % bus)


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
	_expect(bank.play(&"warning_parry", Vector3.ZERO, 0.0, SoundBank.Rank.WARNING) != null, "A warning must sound.")
	var again := bank.play(&"warning_parry", Vector3.ONE, 0.0, SoundBank.Rank.WARNING)
	_expect(again != null and again.bus == &"Warning", "A second enemy's warning must sound as well.")
	bank.queue_free()
	await process_frame
	await _test_crowd()


func _test_interface() -> void:
	var voices := InterfaceSound.of(root)
	_expect(InterfaceSound.of(root) == voices, "The interface must have one source of sound.")
	_expect(voices.can_process() and voices.process_mode == Node.PROCESS_MODE_ALWAYS, "Menus must be heard while the world stands still.")
	_expect(voices.play(&"pin_place"), "A pin must be heard.")
	_expect(not voices.play(InterfaceSound.MOVE), "What an entry does must not be followed by the sound of moving.")
	_expect(voices.play(&"target_set"), "Two different actions must both be heard.")
	_expect(not voices.play(&"no_such_sound"), "An unknown sound must stay silent.")
	voices.queue_free()
	await process_frame


## A crowd fills its own voices and leaves those of the player and the warnings alone.
func _test_crowd() -> void:
	var bank := SoundBank.new()
	root.add_child(bank)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var crowd: Array[StringName] = [
		&"fang_swing", &"bill_swing", &"verdict_swing", &"knell_swing", &"hook_swing", &"moon_throw", &"vanish", &"fan_gust",
		&"kiln_breath", &"kiln_blast", &"verdict_slam", &"hush_burst", &"hook_slam", &"masked_fall",
	]
	var warning := bank.play(&"warning_dodge", Vector3(0, 0, -30), 0.0, SoundBank.Rank.WARNING)
	var blow := bank.play(&"ultimate", Vector3.ZERO, 0.0, SoundBank.Rank.PLAYER)
	for index in range(crowd.size()):
		bank.play(crowd[index], Vector3(0, 0, -20.0 + index), 0.0, SoundBank.Rank.ENEMY)
	_expect(bank.voices_of(SoundBank.Rank.ENEMY) == SoundBank.RANK_VOICES[SoundBank.Rank.ENEMY], "Enemies must fill their voices and no more.")
	_expect(warning.playing and warning.bus == &"Warning" and blow.playing and blow.bus == &"Player", "A crowd must not take the voices of a warning or of the player.")
	_expect(bank.play(&"trooper_fall", Vector3(0, 0, -90), 0.0, SoundBank.Rank.ENEMY) == null, "The farthest enemy must be the one that is not heard.")
	_expect(bank.play(&"trooper_fall", Vector3(0, 0, -2), 0.0, SoundBank.Rank.ENEMY) != null, "The nearest enemy must be heard.")
	for index in range(6):
		bank.play(&"warning_dodge", Vector3(0, 0, index), 0.0, SoundBank.Rank.WARNING)
	_expect(bank.voices_of(SoundBank.Rank.WARNING) == SoundBank.RANK_VOICES[SoundBank.Rank.WARNING], "Warnings must have voices of their own.")
	bank.queue_free()
	camera.queue_free()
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
	_expect(bank.space.ground == &"snow", "Snow must answer as snow.")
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


## Every sample of a file. In a stereo file the ears take turns.
func _both_ears(path: String) -> PackedFloat32Array:
	# The imported copy is compressed; the file itself holds the samples.
	var data := AudioStreamWAV.load_from_file(path, {"compress/mode": 0}).data
	var out := PackedFloat32Array()
	out.resize(data.size() / 2)
	for index in range(out.size()):
		out[index] = data.decode_s16(index * 2) / 32768.0
	return out


## The middle between both ears, at the rate of the file.
func _samples(path: String) -> PackedFloat32Array:
	var samples := _both_ears(path)
	if not AudioStreamWAV.load_from_file(path, {"compress/mode": 0}).stereo:
		return samples
	var out := PackedFloat32Array()
	out.resize(samples.size() / 2)
	for index in range(out.size()):
		out[index] = (samples[index * 2] + samples[index * 2 + 1]) / 2.0
	return out


## The highest mean power over a tenth of a second. The ear is far less sensitive to low tones;
## with `is_clear` they count less, by 6 dB for each octave.
func _strongest_moment(sound: StringName, is_clear: bool = false) -> float:
	var samples := _samples(SoundBank.FOLDER % [sound, 1])
	if is_clear:
		for index in range(samples.size() - 1, 0, -1):
			samples[index] -= samples[index - 1]
	var best := 0.0
	for start in range(0, samples.size(), 2400):
		var power := 0.0
		for index in range(start, mini(start + 4800, samples.size())):
			power += samples[index] * samples[index]
		best = maxf(best, power)
	return best

extends SceneTree
## Headless checks of the day, the seasons, the climate field, and the weather of each climate.

const SNOW := Vector3(-211, 0, -1406)
const MEADOW := Vector3(112, 0, 128)
const DESERT := Vector3(1376, 0, 1414)
const SEA := Vector3(722, 0, 1543)
const WORLD_SCENE := "res://scenes/world/world.tscn"
const SHADERS := "res://resources/shaders/"

var _assertion_count := 0
var _failure_count := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_clock()
	_test_seasons()
	_test_colors_of_the_day()
	_test_light()
	_test_climate_field()
	_test_spells()
	_test_sound_levels()
	_test_shared_shader_code()
	_test_strokes()
	await _test_world()
	print("Weather tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await process_frame


func _test_clock() -> void:
	var clock := DayClock.new()
	_expect(clock.hour > 6.5 and clock.hour < 11.0, "the game opens in the morning")
	_expect(clock.season() in [DayClock.Season.SPRING, DayClock.Season.SUMMER], "it opens in spring or summer")
	_expect(clock.seasons() == Vector4.ZERO, "the opening day looks as the world was painted")
	clock.hour = 23.0
	clock.advance(2.0)
	_expect(is_equal_approx(clock.hour, 1.0), "the clock goes on past midnight")
	clock.year = 3.99
	clock.advance(24.0)
	_expect(clock.year < 0.5 and clock.season() == DayClock.Season.SPRING, "spring follows winter")
	clock.hour = 9.0
	clock.year = 1.0
	clock.minutes_per_day = 24.0
	for _second in range(24 * 60):
		clock._process(1.0)
	_expect(absf(clock.hour - 9.0) < 0.05, "a day lasts the minutes it is given")
	_expect(is_equal_approx(snappedf(clock.year, 0.001), snappedf(1.0 + 1.0 / clock.days_per_season, 0.001)), "a season lasts its days")
	clock.is_running = false
	var year := clock.year
	clock.skip_hours(3.0)
	clock.skip_season()
	for _step in range(400):
		clock._process(0.05)
	_expect(absf(clock.hour - 12.0) < 0.05, "skipped hours run by")
	_expect(clock.season() == DayClock.Season.AUTUMN and clock.year > year, "a skipped season leads to the next")
	clock.hour = 0.0
	_expect(clock.night() == 1.0, "midnight is night")
	clock.hour = 12.0
	_expect(clock.night() == 0.0, "noon is not")
	clock.free()


func _test_seasons() -> void:
	var before := DayClock.seasons_at(3.999)
	for step in range(400):
		var now := DayClock.seasons_at(step / 100.0)
		_expect((now - before).length() < 0.12, "no season begins at once, not even at the turn of the year")
		before = now
	for season in range(4):
		var middle := DayClock.seasons_at(season + 0.5)
		_expect(middle[season] > 0.95, "each season has its height")
		_expect(middle.max_axis_index() == season, "no other season is stronger then")


func _test_colors_of_the_day() -> void:
	var before := DayPalette.at(23.99)
	for step in range(24 * 50):
		var now := DayPalette.at(step / 50.0)
		for paint in DayPalette.COLORS:
			var change := (now.get(paint) as Color) - (before.get(paint) as Color)
			_expect(maxf(maxf(absf(change.r), absf(change.g)), absf(change.b)) < 0.04, "the %s changes smoothly" % paint)
		for level in DayPalette.LEVELS:
			_expect(absf(now.get(level) - before.get(level)) < 0.05, "the %s changes smoothly" % level)
		_expect(now.horizon.get_luminance() > 0.08 and now.fill.get_luminance() > 0.25, "no hour is black")
		before = now
	_expect(DayPalette.at(12.0).tint == Color.WHITE, "noon shows every colour as it is painted")
	_expect(DayPalette.at(0.0).horizon.b > DayPalette.at(0.0).horizon.r * 1.5, "the night is blue")
	_expect(DayPalette.at(18.5).horizon.r > DayPalette.at(18.5).horizon.b * 1.5, "the sunset is warm")


func _test_light() -> void:
	var authored := Basis.from_euler(Vector3(deg_to_rad(-48.0), deg_to_rad(-32.0), 0.0)).z
	_expect(rad_to_deg(SkyLight.light_direction(9.0).angle_to(authored)) < 1.0, "the opening light falls as it was authored")
	var before := SkyLight.light_direction(23.99)
	var was_moon := true
	for step in range(24 * 50):
		var hour := step / 50.0
		var now := SkyLight.light_direction(hour)
		_expect(now.is_normalized() and now.y > 0.2, "light comes from above at %.2f" % hour)
		var is_moon := SkyLight.is_moon_up(hour)
		if is_moon == was_moon:
			_expect(now.angle_to(before) < deg_to_rad(1.0), "the light moves smoothly at %.2f" % hour)
		else:
			_expect(DayPalette.at(hour).light_energy < 0.03, "sun and moon trade places in the dark")
		before = now
		was_moon = is_moon


func _test_climate_field() -> void:
	# From the northern snow through the meadow, and from there east into the desert.
	var line: Array[Vector3] = []
	for leg: Array in [[SNOW, MEADOW], [MEADOW, DESERT]]:
		var steps := ceili((leg[0] as Vector3).distance_to(leg[1]) / 4.0)
		for step in range(steps):
			line.append((leg[0] as Vector3).lerp(leg[1], step / float(steps)))
	var before := ClimateField.temperature(line[0])
	for place in line:
		var now := ClimateField.temperature(place)
		_expect(absf(now - before) < 0.05, "no climate begins with a line, at %s" % place)
		before = now
		var share := ClimateField.shares(ClimateField.sample(place))
		_expect(is_equal_approx(share.x + share.y + share.z + share.w, 1.0), "the shares add up")
	var snow := ClimateField.temperature(line[0])
	var meadow := ClimateField.temperature(MEADOW)
	var desert := ClimateField.temperature(line[-1])
	_expect(snow < ClimateField.FREEZING and snow < meadow - 0.2 and meadow < desert - 0.2, "it warms from snow to meadow to desert")
	var edge := snow
	for place in line:
		edge = ClimateField.temperature(place)
		if ClimateField.sample(place).r < 0.4:
			break
	_expect(edge > snow and edge < meadow, "the land beside the snow is colder than the meadow")
	_expect(ClimateField.temperature(line[0] + Vector3.UP * 150.0) < snow, "heights are colder")
	_expect(ClimateField.moisture(line[-1]) < ClimateField.moisture(MEADOW), "the desert is drier than the meadow")
	_expect(ClimateField.moisture(Vector3(254, 0, 369)) > 0.7, "a lake is wet")
	var ruled := {
		MEADOW: ClimateField.Climate.TEMPERATE, SNOW: ClimateField.Climate.SNOW,
		DESERT: ClimateField.Climate.DESERT, SEA: ClimateField.Climate.COAST,
	}
	for place: Vector3 in ruled:
		_expect(ClimateField.strongest(ClimateField.shares(ClimateField.sample(place))) == ruled[place], "%s has its climate" % place)


func _test_spells() -> void:
	var climates := ClimateField.Climate
	for climate in range(BiomeWeather.SPELLS.size()):
		_expect(BiomeWeather.SPELLS[climate].has(BiomeWeather.OPENING[climate]), "a climate opens with a spell it knows")
		for spell: StringName in BiomeWeather.SPELLS[climate]:
			_expect(BiomeWeather.KINDS.has(spell), "%s is described" % spell)
			_expect(BiomeWeather.KINDS[spell].size() == BiomeWeather.HEAT + 1, "%s is complete" % spell)
	for wrong: Array in [
		[climates.TEMPERATE, &"blizzard"], [climates.SNOW, &"heavy_rain"], [climates.SNOW, &"heat_haze"],
		[climates.DESERT, &"blizzard"], [climates.DESERT, &"heavy_rain"], [climates.COAST, &"dust"],
	]:
		_expect(not BiomeWeather.SPELLS[wrong[0]].has(wrong[1]), "%s does not belong there" % wrong[1])
	var desert := BiomeWeather.odds(climates.DESERT, Vector4.ZERO)
	_expect(desert[&"rain"] < 0.1 * desert[&"clear"], "rain is rare in the desert")
	var summer := BiomeWeather.odds(climates.TEMPERATE, Vector4(0, 1, 0, 0))
	var autumn := BiomeWeather.odds(climates.TEMPERATE, Vector4(0, 0, 1, 0))
	_expect(autumn[&"rain"] > summer[&"rain"], "autumn is wetter than summer")


func _test_sound_levels() -> void:
	var calm := WeatherSound.wanted(0.0, 0.0, 0.3, 0.5)
	for loop in WeatherSound.LOOPS:
		_expect(calm[loop] == 0.0, "%s is silent in dry weather" % loop)
		var stream := load(AreaSound.FOLDER % loop) as AudioStreamWAV
		_expect(stream != null and stream.stereo and stream.get_length() > 20.0, "%s is a long stereo loop" % loop)
	var light := WeatherSound.wanted(0.4, 0.0, 0.3, 0.0)
	var heavy := WeatherSound.wanted(1.0, 0.0, 0.7, 0.0)
	_expect(light[WeatherSound.RAIN_LIGHT] > 0.9 and light[WeatherSound.RAIN_HEAVY] < 0.1, "light rain patters")
	_expect(heavy[WeatherSound.RAIN_HEAVY] > 0.9 and heavy[WeatherSound.RAIN_LIGHT] < 0.1, "heavy rain roars")
	_expect(WeatherSound.wanted(0.5, 0.0, 0.3, 0.6)[WeatherSound.RAIN_WATER] > 0.5, "rain is heard on water")
	_expect(WeatherSound.wanted(0.0, 1.0, 1.0, 0.0)[WeatherSound.BLIZZARD] > 0.9, "a blizzard howls")
	var takes := SoundBank.load_takes(WeatherSound.THUNDER) as AudioStreamRandomizer
	_expect(takes != null and takes.streams_count >= 3, "thunder has several takes")
	_expect(takes.streams_count == WeatherSound.CLAP_AT.size(), "the clap of every take is known")


## Terrain3D does not resolve includes, so its shader holds a copy that must stay the same.
func _test_shared_shader_code() -> void:
	var shared := FileAccess.get_file_as_string(SHADERS + "climate.gdshaderinc").replace("\r", "").strip_edges()
	var terrain := FileAccess.get_file_as_string(SHADERS + "terrain.gdshader").replace("\r", "")
	_expect(shared.length() > 1000 and terrain.contains(shared), "terrain.gdshader has the current climate.gdshaderinc")


## Where lightning strikes, how long its thunder takes, and that its shape fits the mesh.
func _test_strokes() -> void:
	var chance := RandomNumberGenerator.new()
	chance.seed = 5
	var eye := Vector3(100.0, 20.0, 50.0)
	var flat := func(_point: Vector3) -> float: return 4.0
	var closed: Array[Vector3] = [Vector3(100.0, -100.0, 90.0), Vector3(400.0, -500.0, 300.0)]
	var strokes: Array[StormStrike] = []
	for _index in range(400):
		strokes.append(StormStrike.choose(chance, eye, Vector3.FORWARD, flat, closed))
	var open := strokes.filter(func(one: StormStrike) -> bool: return not one.is_hidden)
	_expect(open.size() > 200 and open.size() < 400, "most strokes come down and some stay in the clouds")
	_expect(open.all(func(one: StormStrike) -> bool: return is_equal_approx(one.foot.y, 4.0) and one.top.y > one.foot.y + 250.0), "each runs from the clouds to the ground")
	_expect(open.all(func(one: StormStrike) -> bool: return StormStrike.is_free(one.foot, closed)), "none falls on a closed place")
	_expect(strokes.all(func(one: StormStrike) -> bool: return one.distance >= StormStrike.NEAREST and one.distance <= StormStrike.FARTHEST), "none falls beside the player")
	_expect(open.all(func(one: StormStrike) -> bool: return absf(Vector2(one.foot.x - eye.x, one.foot.z - eye.z).length() - one.distance) < 0.01), "its distance is the true one")
	strokes.sort_custom(func(a: StormStrike, b: StormStrike) -> bool: return a.distance < b.distance)
	var is_ordered := true
	for index in range(1, strokes.size()):
		is_ordered = is_ordered and strokes[index].delay >= strokes[index - 1].delay
	_expect(is_ordered and strokes[-1].delay > strokes[0].delay + 0.8, "the farther the stroke, the later the thunder")
	_expect(strokes.any(func(one: StormStrike) -> bool: return one.nearness() > 0.5), "some are near")
	_expect(strokes.all(func(one: StormStrike) -> bool: return one.points.size() == StormStrike.POINTS), "every shape fits the mesh")
	_expect(FileAccess.get_file_as_string(SHADERS + "storm_bolt.gdshader").contains("points[%d]" % StormStrike.POINTS), "and the shader")
	_expect(strokes[0].points != strokes[1].points, "no two are alike")
	var nowhere := StormStrike.choose(chance, eye, Vector3.FORWARD, func(_point: Vector3) -> float: return -INF, closed)
	_expect(nowhere.is_hidden, "without ground it stays in the clouds")

	# Two beats and no more: the light rises twice, and only once when the guard refuses the second.
	for beats: Array in [[1.0, 0.75, 2], [1.0, 0.0, 1], [0.0, 0.0, 0]]:
		var rises := 0
		var was := 0.0
		for step in range(-20, 200):
			var light := StormBolt.beat(step * 0.01, beats[0], beats[1])
			rises += 1 if light > was + 0.02 else 0
			was = light
		_expect(rises == beats[2] and was == 0.0, "%d beats of light" % beats[2])


## One stroke in the world: drawn, heard, still under water and in a pause, and gone afterwards.
func _test_lightning(world: Node, weather: BiomeWeather, camera: Camera3D) -> void:
	var bolt := weather.bolt
	var closed := weather._closed_places()
	var places := WorldPlaces.read().places
	_expect(closed.size() > places.size(), "the places of the map and the people are closed")
	for place: Dictionary in places:
		if not place["kind"] in [&"house", &"city", &"camp", &"leader", &"world_tree", &"sky_island"]:
			continue
		var point: Vector3 = place["point"]
		_expect(not StormStrike.is_free(point, closed), "nothing strikes %s" % place["title"])
	var player := get_first_node_in_group(&"player") as Node3D
	_expect(not StormStrike.is_free(player.global_position + Vector3(20, 0, 20), closed), "nor the player")

	var chance := RandomNumberGenerator.new()
	chance.seed = 9
	var strike: StormStrike
	for _attempt in range(200):
		strike = StormStrike.choose(chance, camera.global_position, Vector3.FORWARD, weather._ground_at, closed)
		if strike.nearness() > 0.4:
			break
	_expect(strike.nearness() > 0.4, "a near stroke is found")
	_expect(absf(weather._ground_at(strike.foot) - strike.foot.y) < 0.1, "it ends on the land or the water")
	var heard: Array[StormStrike] = []
	bolt.thundered.connect(func(one: StormStrike) -> void: heard.append(one))
	var nodes := get_node_count()
	var step := 1.0 / 60.0
	var health := (player.get_node(^"Combat") as PlayerCombat).damageable.health
	weather._until_bolt = INF
	bolt.begin(strike)
	var brightest := 0.0
	var clock := 0.0
	var heard_at := INF
	while clock < strike.delay + 3.0:
		bolt.advance(step, camera.global_position, false)
		clock += step
		brightest = maxf(brightest, bolt.flash)
		if not heard.is_empty() and heard_at == INF:
			heard_at = clock
			_expect(bolt._murmur_age <= step, "the glow in the clouds begins with the thunder")
			var voice := weather.get_node(^"WeatherSound/Thunder") as AudioStreamPlayer
			_expect(voice.playing, "and its sound in the same frame")
		if clock > 0.12 and clock < 0.16:
			_expect(bolt._sheet.visible and bolt._light.visible and bolt._mark.visible, "the stroke, its light, and its mark are drawn")
			_expect(bolt.direction.dot((strike.top - camera.global_position).normalized()) > 0.99, "its light comes from its place")
			_expect((-bolt._light.global_basis.z).dot(bolt.direction) < -0.99, "on the land as in the clouds")
	_expect(brightest > 0.8, "it is bright")
	_expect(absf(heard_at - strike.delay) < 0.2, "the thunder comes when its distance says")
	_expect(not bolt.is_playing() and not bolt.is_thunder_coming(), "nothing goes on after it")
	_expect(get_node_count() == nodes, "and nothing is left behind")
	_expect((player.get_node(^"Combat") as PlayerCombat).damageable.health == health, "it hurts nobody")

	bolt.begin(strike)
	for _frame in range(20):
		bolt.advance(step, camera.global_position, true)
		_expect(not bolt.is_playing(), "nothing is drawn under water")
	bolt.still(true)
	CombatEffects.of(world).overlay._flashed_at.clear()
	bolt.begin(strike)
	for _frame in range(10):
		bolt.advance(step, camera.global_position, false)
	_expect(bolt.flash > 0.0, "a stroke is on its way")
	paused = true
	_expect(not bolt.is_playing(), "a pause puts out its light")
	weather._until_bolt = 0.0
	for _frame in range(5):
		weather._strike(1.0)
	_expect(not bolt.is_playing() and weather._until_bolt == 0.0, "nothing strikes while the game rests")
	_expect(bolt.is_thunder_coming(), "its thunder waits for the game")
	paused = false
	weather._until_bolt = INF
	weather.settle(&"heavy_rain")
	_expect(not bolt.is_thunder_coming(), "another sky forgets it")

	# The guard of the flashes counts them together with those of a fight.
	var guard := CombatEffects.of(world).overlay
	guard._flashed_at.clear()
	for _flash in range(EffectScreen.MOST_FLASHES):
		guard.may_flash()
	bolt.begin(strike)
	for _frame in range(40):
		bolt.advance(step, camera.global_position, false)
		_expect(bolt.flash == 0.0, "no fourth flash within a second")
	_expect(bolt._sheet.visible, "but the stroke itself is still drawn")
	guard._flashed_at.clear()
	EffectScreen.flashes = 0.0
	bolt.still(true)
	bolt.begin(strike)
	for _frame in range(40):
		bolt.advance(step, camera.global_position, false)
		_expect(bolt.glow == 0.0, "no light with FLASHES at 0")
	EffectScreen.flashes = 1.0
	bolt.still(true)


func _test_world() -> void:
	var world := (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	await _wait(10)
	var clock := world.get_node(^"DayClock") as DayClock
	var weather := world.get_node(^"BiomeWeather") as BiomeWeather
	var rainfall := weather.get_node(^"Rainfall") as Rainfall
	var sound := weather.get_node(^"WeatherSound") as WeatherSound
	var sun := world.get_node(^"Sun") as DirectionalLight3D
	var environment := (world.get_node(^"WorldEnvironment") as WorldEnvironment).environment
	_expect(DayClock.of(weather) == clock, "the clock is found by its group")
	_expect(weather.spell_here() == &"clear" and weather.rain == 0.0, "the first morning is clear")
	_expect(environment.fog_light_color.is_equal_approx(Color(0.62, 0.84, 0.97)), "the first haze is the painted one")
	_expect(is_equal_approx(sun.light_energy, 1.2), "the first sunlight is the painted one")

	var camera := Camera3D.new()
	world.add_child(camera)
	camera.global_position = Vector3(112, 12, 128)
	camera.make_current()
	weather.settle(&"heavy_rain")
	for _frame in range(80):
		await physics_frame
	_expect(weather.rain > 0.9 and weather.snowfall < 0.05, "heavy rain falls on the meadow")
	_expect(weather.wetness() > 0.9 and weather.overcast() > 0.9, "the ground is wet and the sky grey")
	_expect((rainfall.get_child(0) as Node3D).visible, "the rain is drawn")
	_expect(sun.light_energy > 0.5, "a storm is not dark")
	_test_lightning(world, weather, camera)
	var ground: Vector3 = GroundKind.below(weather, camera.global_position, 60.0)["position"]
	_expect(absf(rainfall.cover_at(camera.global_position) - ground.y) < 1.0, "the rain knows where the ground is")
	camera.global_position = Vector3(254, 15, 369)
	for _frame in range(80):
		await physics_frame
	_expect(absf(rainfall.cover_at(camera.global_position) - 7.149) < 0.2, "the rain ends at the water of a lake")
	_expect(rainfall.water_share() > 0.9, "water all around is counted")

	# A roof keeps the rain out.
	var roof := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(12, 1, 12)
	roof.add_child(shape)
	world.add_child(roof)
	roof.global_position = camera.global_position + Vector3.UP * 6.0
	for _frame in range(60):
		await physics_frame
	_expect(rainfall.cover_at(camera.global_position) > camera.global_position.y, "no rain falls below a roof")
	roof.free()

	camera.global_position = Vector3(112, 12, 128)
	await _wait(3)
	for climate in range(4):
		weather.begin(climate, BiomeWeather.OPENING[climate])
		weather._spell_left[climate] = INF  # No new spell may begin while it dries.
	for _step in range(400):
		weather._process(0.5)
		sound._process(0.5)
	_expect(weather.rain == 0.0 and weather.wetness() == 0.0, "nothing is left of the rain when it has dried")
	_expect(weather._fresh_snow == Vector4.ZERO and weather.bolt.glow == 0.0, "nor of snow or lightning")
	_expect(not rainfall.get_children().any(func(curtain: Node3D) -> bool: return curtain.visible), "nothing is drawn")
	for loop in WeatherSound.LOOPS:
		_expect(sound.level_of(loop) == 0.0, "%s has faded" % loop)

	clock.is_running = false
	clock.year = 3.5
	weather.settle(&"rain")
	_expect(weather.snowfall > 0.3 and weather.rain < 0.05, "in winter the meadow's rain is snow")
	_expect(weather._fresh_snow.x > 0.3, "and it stays on the ground")
	clock.year = 1.0
	camera.global_position = SNOW + Vector3.UP * 125.0
	weather.settle(&"blizzard")
	_expect(weather.snowfall > 0.9 and weather.whiteout() > 0.5, "a blizzard closes the view in the snowfields")
	camera.global_position = DESERT + Vector3.UP * 32.0
	weather.settle(&"heat_haze")
	clock.hour = 13.0
	_expect(weather.heat() > 0.9, "the desert shimmers at noon")
	clock.hour = 0.0
	_expect(weather.heat() == 0.0, "and not at night")
	var known := {}
	for _press in range(BiomeWeather.SPELLS[ClimateField.Climate.DESERT].size()):
		weather.hurry_on()
		known[weather.spell_here()] = true
	_expect(known.size() == BiomeWeather.SPELLS[ClimateField.Climate.DESERT].size(), "the key walks through every spell of a place")
	for action: String in ["skip_time", "next_weather", "next_season"]:
		_expect(InputMap.has_action(action), "%s has a key" % action)
	_expect(WeatherKeys.describe(2, 18.5, &"heavy_rain") == "Autumn  |  18:30  |  Heavy Rain", "the note reads well")
	var event := InputEventAction.new()
	event.action = "skip_time"
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	for _step in range(60):
		clock._process(0.05)
	_expect(absf(clock.hour - WeatherKeys.HOURS_PER_PRESS) < 0.2, "the key lets hours run by")
	world.free()

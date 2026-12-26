extends SceneTree
## Drawn effects: the palette and its reserved colours, shaders, pools that begin and end,
## the guard of the flashes, and warnings that show the true place of a blow.
##   godot --headless --fixed-fps 60 --path . --script res://tests/godot/effects_tests.gd

const WEAPONS := "res://resources/combat/"
const ENEMY_FOLDERS: Array[String] = ["res://resources/enemies/masked/", "res://resources/enemies/placeholders/"]
const SHADERS := "res://resources/shaders/"
const EFFECT_SCRIPTS := "res://scripts/effects/"
const REPEATS := 200
## Milliseconds that the reading of all sounds may take on a busy machine.
const READING_TIME := 60000
## Metres beside a border in which the check of an area is silent.
const BORDER := 0.06
## Nobody stands closer to an enemy's middle than their two bodies allow.
const BODIES := 0.8

var _assertion_count: int = 0
var _failure_count: int = 0
var _home: Node3D
var _effects: CombatEffects


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_palette()
	_test_one_place_for_colours()
	_test_shaders()
	_test_areas_match_blows()
	_test_motifs()
	_test_projectile_picture()
	_test_thin_trail()
	await _build()
	await _test_each_begins_and_ends()
	await _test_nothing_piles_up()
	await _test_pools_have_an_end()
	await _test_numbers()
	await _test_flash_guard()
	await _test_screen_moments()
	await _test_warning_signs()
	await _test_far_effects()
	await _test_far_hit_in_a_scope()
	_test_setting()
	print("Effects tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		print("FAIL: ", description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await process_frame


func _build() -> void:
	_home = Node3D.new()
	root.add_child(_home)
	current_scene = _home
	var camera := Camera3D.new()
	_home.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 2.0, 6.0), Vector3.UP)
	camera.make_current()
	_effects = CombatEffects.of(_home)
	await _wait(2)
	# Sounds are read on other threads in real time, and would be counted as left behind.
	var latest := Time.get_ticks_msec() + READING_TIME
	while not _effects.sounds()._coming.is_empty() and Time.get_ticks_msec() < latest:
		await process_frame


# --- Colours ---------------------------------------------------------------------


func _test_palette() -> void:
	for problem in EffectPalette.shared().problems():
		_expect(false, "palette: " + problem)
	for file in DirAccess.get_files_at(WEAPONS):
		var weapon := load(WEAPONS + file.trim_suffix(".remap")) as WeaponData
		_expect(EffectPalette.has(weapon.id), "%s has colours of its own" % weapon.id)
	for data in _enemies():
		_expect(data.tone() != null, "%s has colours" % data.id)
		_expect(not EffectPalette.is_reserved(data.tone().base), "%s does not wear a warning" % data.id)
		if data.weapon != null:
			_expect(EffectPalette.has(data.weapon.owner), "%s has colours of its own" % data.weapon.owner)
	_expect(EffectPalette.is_reserved(EffectPalette.tone(&"parry").base), "gold is known as reserved")
	_expect(EffectPalette.is_reserved(EffectPalette.tone(&"dodge").base), "red is known as reserved")
	_expect(not EffectPalette.is_reserved(Color.WHITE), "white is free")
	_expect(EffectPalette.tone(&"nobody") == EffectPalette.tone(&"plain"), "an unknown name is plain")
	var clash := EffectTone.new()
	clash.base = Color(1.0, 0.7, 0.1)
	var palette := EffectPalette.new()
	palette.tones = { &"plain": EffectPalette.tone(&"plain"), &"parry": clash, &"dodge": clash, &"thief": clash }
	_expect(palette.problems().size() > 0, "the check finds a stolen warning colour")


## A colour written into a script would be missing from the palette's checks.
func _test_one_place_for_colours() -> void:
	for file in DirAccess.get_files_at(EFFECT_SCRIPTS):
		if file.ends_with(".gd") and file not in ["effect_tone.gd"]:
			var text := FileAccess.get_file_as_string(EFFECT_SCRIPTS + file)
			_expect(not text.contains("Color("), "%s takes its colours from the palette" % file)
	for path: String in ["res://scripts/combat/strike_effects.gd", "res://scripts/combat/weapon_model.gd", "res://scripts/enemies/enemy_warning.gd", "res://scripts/enemies/enemy_shot.gd", "res://scripts/enemies/enemy_patch.gd", "res://scripts/world/storm_bolt.gd"]:
		_expect(not FileAccess.get_file_as_string(path).contains("Color(1"), "%s takes its colours from the palette" % path)


func _test_shaders() -> void:
	var count := 0
	for file in DirAccess.get_files_at(SHADERS):
		if not file.ends_with(".gdshader"):
			continue
		var shader := load(SHADERS + file) as Shader
		count += 1
		# A shader that does not compile lists nothing.
		if shader.code.contains("\nuniform "):
			_expect(not shader.get_shader_uniform_list().is_empty(), "%s compiles" % file)
	_expect(count > 20, "the shaders were found")


# --- Pools -----------------------------------------------------------------------


func _all_effects() -> Dictionary[String, Callable]:
	var tone := EffectPalette.tone(&"sword")
	var middle := Vector3.UP
	var ahead := Vector3.FORWARD
	return {
		"a light blow": func() -> void: HitEffects.blow(_effects, middle, ahead, tone, HitEffects.Weight.LIGHT),
		"a medium blow": func() -> void: HitEffects.blow(_effects, middle, ahead, tone, HitEffects.Weight.MEDIUM),
		"a heavy blow": func() -> void: HitEffects.blow(_effects, middle, ahead, tone, HitEffects.Weight.HEAVY),
		"an ultimate blow": func() -> void: HitEffects.blow(_effects, middle, ahead, tone, HitEffects.Weight.ULTIMATE),
		"a bullet in a body": func() -> void: HitEffects.shot_landed(_effects, middle, ahead, tone, true),
		"a blow on the player": func() -> void: HitEffects.on_player(_effects, middle, ahead, tone, true),
		"a pistol": func() -> void: HitEffects.shot(_effects, middle, middle + ahead * 9.0, tone, 0),
		"a rifle": func() -> void: HitEffects.shot(_effects, middle, middle + ahead * 9.0, tone, 1),
		"a sniper": func() -> void: HitEffects.shot(_effects, middle, middle + ahead * 9.0, tone, 2),
		"a lance": func() -> void: HitEffects.lance(_effects, middle, middle + ahead * 9.0, tone, false),
		"a bullet in a wall": func() -> void: HitEffects.shot_struck(_effects, middle, Vector3.BACK, tone, true),
		"a slam": func() -> void: HitEffects.slam(_effects, Vector3.ZERO, Vector3.UP, tone, 1.0),
		"a parry": func() -> void: HitEffects.parry(_effects, middle),
		"a dodge": func() -> void: HitEffects.dash(_effects, middle, ahead),
		"a perfect dodge": func() -> void: HitEffects.perfect_dodge(_effects, middle, 0.2),
		"a blow from above": func() -> void: EnemyEffects.strike_ground(_effects, Vector3.ZERO, 3.0, tone),
		"breath": func() -> void: EnemyEffects.breath(_effects, middle, ahead, 5.0, 0.2, tone),
		"a gust": func() -> void: EnemyEffects.gust(_effects, middle, ahead, 7.0, tone),
		"a thrust": func() -> void: EnemyEffects.thrust(_effects, middle, ahead, 2.0, tone),
		"a sickle that falls": func() -> void: EnemyEffects.thrust(_effects, middle, ahead, 2.0, EffectPalette.tone(&"vesk"), true),
		"a sentence": func() -> void: EnemyEffects.thrust(_effects, middle, ahead, 2.0, EffectPalette.tone(&"sovra"), true),
		"a projectile that leaves": func() -> void: EnemyEffects.shot_began(_effects, middle, ahead, tone, 0.4),
		"what a projectile loses": func() -> void: EnemyEffects.shot_shed(_effects, middle, ahead, tone),
		"a projectile that falls apart": func() -> void: EnemyEffects.shot_faded(_effects, middle, ahead, tone),
		"burning ground": func() -> void: EnemyEffects.patch_breathed(_effects, middle, tone),
		"a shade on the ground": func() -> void: EnemyEffects.patch_breathed(_effects, middle, EffectPalette.tone(&"noct")),
		"fire from above": func() -> void: EnemyEffects.strike_ground(_effects, Vector3.ZERO, 3.0, EffectPalette.tone(&"cinder")),
		"a spent projectile": func() -> void: EnemyEffects.shot_ended(_effects, middle, ahead, tone),
		"vanishing": func() -> void: EnemyEffects.vanish(_effects, middle, tone, true),
		"a daze": func() -> void: EnemyEffects.daze(_effects, middle),
		"a fall": func() -> void: EnemyEffects.fall(_effects, middle, 1.0, tone),
		"an order": func() -> void: EnemyEffects.order(_effects, middle, middle + ahead * 4.0, tone),
		"healing": func() -> void: BodyEffects.mend(_effects, middle),
		"a splash": func() -> void: BodyEffects.splash(_effects, middle, 1.0),
		"arriving": func() -> void: BodyEffects.arrive(_effects, Vector3.ZERO, tone),
		"a discovery": func() -> void: BodyEffects.discover(_effects, Vector3.ZERO),
		"a casing": func() -> void: _effects.stage.casing(middle, Vector3.UP, 1.0),
		"a crescent": func() -> void: _arc(tone),
	}


func _arc(tone: EffectTone) -> void:
	var grips := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	var tips := PackedVector3Array([Vector3(-1, 1, 0), Vector3(0, 1, -1), Vector3(1, 1, 0)])
	_effects.stage.arc(grips, tips, 1.5, tone, 0.1, 0.2, 0.5)


func _test_each_begins_and_ends() -> void:
	var all := _all_effects()
	for name in all:
		_expect(_effects.stage.playing() == 0, "nothing plays before %s" % name)
		all[name].call()
		_expect(_effects.stage.playing() > 0, "%s is drawn" % name)
		var frames := 0
		while _effects.stage.playing() > 0 and frames < 600:
			await process_frame
			frames += 1
		_expect(_effects.stage.playing() == 0, "%s ends" % name)
	for sheet: GeometryInstance3D in _effects.stage.find_children("*", "GeometryInstance3D", true, false):
		if sheet.visible:
			_expect(false, "a picture stays visible after its end")


func _test_nothing_piles_up() -> void:
	var nodes := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var objects := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
	var all := _all_effects()
	for repeat in range(REPEATS):
		for name in all:
			all[name].call()
		if repeat % 20 == 0:
			await process_frame
	await _wait(600)
	_expect(_effects.stage.playing() == 0, "all pictures end after %d repeats" % REPEATS)
	_expect(Performance.get_monitor(Performance.OBJECT_NODE_COUNT) <= nodes, "no nodes are left after %d repeats" % REPEATS)
	_expect(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT) <= objects + 2.0, "no materials are left after %d repeats" % REPEATS)


func _test_pools_have_an_end() -> void:
	for _index in range(REPEATS):
		HitEffects.blow(_effects, Vector3.UP, Vector3.RIGHT, EffectPalette.tone(&"sword"), HitEffects.Weight.ULTIMATE)
	_expect(_effects.stage.playing() <= _effects.stage.room(), "a storm of blows stays within the pools")
	_expect(_effects.stage.playing() < 110, "a storm of one kind of blow uses only its own pools")
	_expect(EffectStage.MOST_SHARDS * EffectStage.SHARD_COUNTS[0] <= 600, "the splinters on the screen are bounded")
	await _wait(120)


func _test_numbers() -> void:
	var nodes := _effects.get_child_count()
	for index in range(REPEATS):
		_effects.number(Vector3.UP, index, Color.WHITE, index % 2 == 0)
	await _wait(90)
	_expect(_effects.get_child_count() == nodes, "damage numbers are used again")
	var is_any_left := _effects.find_children("*", "Label3D", false, false).any(func(one: Label3D) -> bool: return one.visible)
	_expect(not is_any_left, "damage numbers leave")
	await _test_numbers_stand_apart()


## Twelve hits in a second on one enemy and on another right beside it.
func _test_numbers_stand_apart() -> void:
	var camera := root.get_camera_3d()
	var covered := 0
	var seen := 0
	for hit in range(12):
		var target := Vector3(0.25 * (hit % 2), 1.7, 0.0)
		_effects.number(target, 16 + hit * 37, Color.WHITE, hit % 3 == 0)
		for _frame in range(5):
			await process_frame
			var boxes: Array[Rect2] = []
			for label: Label3D in _effects.find_children("*", "Label3D", false, false):
				if label.visible:
					var size := label.font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size)
					var share := root.get_visible_rect().size.y * 0.5 / tan(deg_to_rad(camera.fov * 0.5)) * label.pixel_size
					size = Vector2(size.x, label.font_size * 0.7) * share
					boxes.append(Rect2(camera.unproject_position(label.global_position) - size * 0.5, size))
			seen = maxi(seen, boxes.size())
			for one in range(boxes.size()):
				for other in range(one):
					covered += int(boxes[one].intersects(boxes[other]))
	_expect(seen > 5, "quick hits show many numbers at once")
	_expect(covered == 0, "no number lies on another, but %d times" % covered)
	await _wait(90)


func _test_flash_guard() -> void:
	await _wait(90)
	var screen := _effects.overlay
	var allowed := 0
	for _frame in range(60):
		allowed += int(screen.may_flash())
		await process_frame
	_expect(allowed == EffectScreen.MOST_FLASHES, "no more than three large flashes in a second, but %d" % allowed)
	await _wait(90)
	_expect(screen.may_flash(), "a second later it may flash again")
	EffectScreen.flashes = 0.0
	await _wait(90)
	var tone := EffectPalette.tone(&"sword")
	screen.finish(tone, 0.0)
	_expect(not screen.is_drawing(), "without flashes the picture never turns into a drawing")
	EffectScreen.flashes = 1.0
	await _wait(90)
	var told: Array[float] = []
	var listen := func(seconds: float) -> void: told.append(seconds)
	screen.great_moment.connect(listen)
	screen.finish(tone, 0.0)
	screen.great_moment.disconnect(listen)
	_expect(told.size() == 1 and told[0] >= EffectScreen.SPLIT_TIME, "the interface hears of it and how long it lasts")
	_expect(screen.is_drawing(), "with them the last blow is a drawing")
	screen.slow(0.1)
	await _wait(90)
	_expect(not screen.is_playing(), "the picture is itself again")


## One moment at a time, the greater first, and never too many.
func _test_screen_moments() -> void:
	var screen := _effects.overlay
	var tone := EffectPalette.tone(&"sword")
	for moment: EffectScreen.Moment in EffectScreen.Moment.values():
		_expect(EffectScreen.MOMENTS.has(moment), "moment %d has a form" % moment)
		await _wait(70)
		_expect(screen.play(moment, tone), "moment %d is shown" % moment)
		await _wait(80)
		_expect(not screen.is_playing(), "moment %d leaves nothing on the screen" % moment)
	_expect(screen.play(EffectScreen.Moment.HURT, tone), "a wound is shown")
	_expect(not screen.play(EffectScreen.Moment.DASH, tone), "a dodge does not wipe a wound away")
	await _wait(80)
	_expect(screen.play(EffectScreen.Moment.DASH, tone), "a dodge is shown")
	_expect(screen.play(EffectScreen.Moment.HURT, tone), "a wound takes its place")
	await _wait(80)
	var small := 0
	var great := 0
	for _frame in range(50):
		small += int(screen.play(EffectScreen.Moment.DASH, tone))
		await process_frame
	for _frame in range(4):
		great += int(screen.play(EffectScreen.Moment.HURT, tone))
	_expect(small == EffectScreen.MOST_FLASHES - 1, "small moments leave room for a great one")
	_expect(great == 1, "and all together keep the limit")
	await _wait(80)
	screen.life = HudVitals.LOW * 0.5
	await _wait(60)
	_expect(screen.is_playing(), "a low health stays on the screen")
	screen.life = 0.0
	await _wait(60)
	_expect(not screen.is_playing(), "and leaves with the last of it")
	screen.life = 1.0


func _test_far_effects() -> void:
	var far := Vector3(0.0, 0.0, -200.0)
	HitEffects.blow(_effects, far, Vector3.RIGHT, EffectPalette.tone(&"sword"), HitEffects.Weight.ULTIMATE)
	_expect(_effects.stage.playing() == 0, "nobody pays for a blow 200 m away")
	HitEffects.blow(_effects, Vector3(0, 0, -30), Vector3.RIGHT, EffectPalette.tone(&"sword"), HitEffects.Weight.HEAVY)
	var far_count := _effects.stage.playing()
	await _wait(90)
	HitEffects.blow(_effects, Vector3.UP, Vector3.RIGHT, EffectPalette.tone(&"sword"), HitEffects.Weight.HEAVY)
	_expect(far_count > 0 and far_count < _effects.stage.playing(), "a far blow has fewer layers")
	await _wait(90)


## The eye is 420 m away and looks through a scope of four.
func _test_far_hit_in_a_scope() -> void:
	var camera := root.get_camera_3d()
	var usual := camera.fov
	var far := Vector3(0.0, 0.0, -414.0)
	camera.fov = ThirdPersonCameraRig.magnified_fov(usual, 4.0)
	HitEffects.shot_landed(_effects, far, Vector3.FORWARD, EffectPalette.tone(&"sniper"), false)
	_expect(_effects.stage.playing() > 0, "a hit at 420 m is drawn in the scope")
	var widest := 0.0
	for sheet: GeometryInstance3D in _effects.stage.find_children("*", "GeometryInstance3D", true, false):
		if sheet.visible:
			widest = maxf(widest, sheet.global_basis.get_scale().x)
	var share := widest / (2.0 * 420.0 * tan(deg_to_rad(camera.fov * 0.5)))
	_expect(share > 0.04, "it covers more than a twenty-fifth of the picture's height, but %.3f" % share)
	camera.fov = usual
	await _wait(90)


# --- Projectiles -----------------------------------------------------------------


## Fighters who throw or carry fire, glass, and shade must be told apart without their colour.
func _test_motifs() -> void:
	var seen: Dictionary[EffectTone.Motif, StringName] = {}
	for id: StringName in [&"thorn", &"cinder", &"mirage", &"wisp", &"vesk", &"noct", &"sovra", &"rook", &"machine", &"trooper"]:
		var motif := EffectPalette.tone(id).motif
		_expect(not seen.has(motif), "%s has a motif of its own" % id)
		seen[motif] = id
	_expect(seen.size() == EffectTone.Motif.size(), "every motif is in use")


func _test_projectile_picture() -> void:
	var shots := 0
	for data in _enemies():
		for attack in data.attacks:
			if attack.shape != EnemyAttack.Shape.SHOT:
				continue
			shots += 1
			_expect(EnemyShot.radius_of(attack) >= EnemyShot.LEAST_RADIUS, "%s of %s can be seen" % [attack.id, data.resource_path])
			_expect(EnemyShot.radius_of(attack) >= attack.width * 0.5, "%s of %s is drawn as wide as it strikes" % [attack.id, data.resource_path])
	_expect(shots > 3, "the shots were found")


## The trail of a blade that points along its own way still has a width.
func _test_thin_trail() -> void:
	var middle := Vector3(0.0, 1.0, 0.0)
	var outer := Vector3(1.0, 1.0, 0.0)
	var inner := SlashTrail.widened(outer, outer, Vector3.BACK, middle, 0.4)
	_expect(is_equal_approx(inner.distance_to(outer), 0.4), "a thin sheet is widened")
	_expect(inner.distance_to(middle) < outer.distance_to(middle), "towards the middle of the swing")
	_expect(SlashTrail.widened(middle, outer, Vector3.BACK, middle, 0.4) == middle, "a broad sheet stays as it is")


func _test_setting() -> void:
	var settings := GameSettings.new()
	_expect(&"flashes" in GameSettings.GROUPS[&"play"], "flashes are a setting that is kept")
	_expect(is_equal_approx(settings.flashes, 1.0), "flashes are on at first")


# --- Warnings --------------------------------------------------------------------


func _enemies() -> Array[EnemyData]:
	var found: Array[EnemyData] = []
	for folder in ENEMY_FOLDERS:
		for file in DirAccess.get_files_at(folder):
			var data := load(folder + file.trim_suffix(".remap")) as EnemyData
			if data != null:
				found.append(data)
	return found


## Compares the drawn area with the rule of the blow itself, at places all around.
func _test_areas_match_blows() -> void:
	var count := 0
	for data in _enemies():
		for attack in data.attacks:
			var is_told := attack.shape == EnemyAttack.Shape.SPOT or attack.parry_time <= 0.0
			var is_place := attack.shape in [EnemyAttack.Shape.FAN, EnemyAttack.Shape.LINE, EnemyAttack.Shape.SPOT]
			_expect(EnemyWarning.has_area(attack) == (is_told and is_place), "%s of %s shows its place" % [attack.id, data.id])
			if EnemyWarning.has_area(attack):
				count += 1
				_compare(data, attack)
	_expect(count >= 7, "areas were compared")


func _compare(data: EnemyData, attack: EnemyAttack) -> void:
	var is_spot := attack.shape == EnemyAttack.Shape.SPOT
	var travel := attack.lunge_length(data.acceleration) if attack.lunge > 0.0 else 0.0
	var body := Enemy.BODY_DEPTH if data.swing_of(attack) != null and not is_spot else 0.0
	var kind := EnemyWarning.kind_of(attack)
	var measures := EnemyWarning.measures_of(attack, travel, body)
	var wrong := 0
	var far := measures.z + 1.0
	for row in range(41):
		for column in range(41):
			var place := Vector3((column / 20.0 - 1.0) * far, 0.0, (row / 20.0 - 1.0) * far)
			# The aim runs along +z here, as in the shader.
			var inside := EnemyWarning.inside(kind, measures, place.x, place.z, travel, body)
			if absf(inside) < BORDER or (not is_spot and place.length() < BODIES):
				continue
			if (inside > 0.0) != _is_struck(attack, place, travel, body):
				wrong += 1
	_expect(wrong == 0, "%s of %s strikes where its warning lies, but %d places differ" % [attack.id, data.id, wrong])


func _is_struck(attack: EnemyAttack, place: Vector3, travel: float, body: float) -> bool:
	for step in range(21):
		var from := Vector3(0.0, 0.0, travel * step / 20.0)
		if from.distance_to(place) < 0.01:
			return true
		if attack.covers(from, Vector3.BACK, Vector3.ZERO, place + (from - place).limit_length(body)):
			return true
		if travel <= 0.0:
			break
	return false


func _test_warning_signs() -> void:
	var warning := EnemyWarning.new(1.75)
	_home.add_child(warning)
	var parry := EnemyAttack.new()
	var dodge := EnemyAttack.new()
	dodge.parry_time = 0.0
	warning.show_at(parry, 0.1, Vector3.ZERO, Vector3.FORWARD, Vector3.ZERO)
	var whole: Vector4 = warning._ring.get_instance_shader_parameter(&"form")
	_expect(warning._ring.visible and not warning._area.visible, "a parry is answered at the body")
	warning.show_at(dodge, 0.1, Vector3.ZERO, Vector3.FORWARD, Vector3.ZERO)
	var broken: Vector4 = warning._ring.get_instance_shader_parameter(&"form")
	_expect(whole != broken, "the two signs differ in shape, not only in colour")
	_expect(warning._area.visible, "a blow that must be dodged shows its place")
	warning.stop()
	_expect(not warning._ring.visible and not warning._area.visible, "a warning ends at once")
	warning.queue_free()
	await _wait(1)

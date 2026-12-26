extends SceneTree
## Headless checks of the interface: pages, focus, going back, settings, the hints of each
## device, and the room between the parts at common sizes. The player's own settings file is
## never written.

const WORLD_SCENE := "res://scenes/world/world.tscn"
const SETTINGS_FILE := "user://test_interface_settings.cfg"
const SIZES: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440),
	Vector2i(2560, 1080), Vector2i(1920, 1200),
]

var _assertion_count := 0
var _failure_count := 0
var _menu: GameMenu
var _hud: CombatHud
var _player: PlayerController
var _combat: PlayerCombat
var _words: Array[HudPart] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var own_file := FileAccess.get_file_as_bytes(GameSettings.FILE)
	_test_settings_file()
	_test_quality()
	_test_weapon_shapes()
	_test_glyphs()
	_test_heading()
	_test_style()
	var world := (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	for _frame in range(30):
		await physics_frame
	_menu = world.get_node(^"GameMenu") as GameMenu
	_player = world.get_node(^"Actors/Player") as PlayerController
	_hud = _player.get_node(^"CombatHud") as CombatHud
	_combat = _player.get_node(^"Combat") as PlayerCombat
	# These tests need every weapon, not only those of the first character.
	_combat.weapons = (_player.get_node(^"Party") as Party).arsenal
	await _test_pages()
	await _test_focus()
	await _test_settings_page()
	await _test_look()
	await _test_devices()
	await _test_title()
	await _test_new_page()
	await _test_portrait()
	await _test_gaze()
	await _test_party()
	await _test_sizes()
	await _test_quiet()
	await _test_fight()
	await _test_groups()
	_test_targets()
	await _test_hints()
	_menu.settings = GameSettings.new()
	_menu._apply_settings()
	_expect(FileAccess.get_file_as_bytes(GameSettings.FILE) == own_file, "the player's own settings are untouched")
	print("Interface tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _tap(action: String) -> void:
	for is_down: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = is_down
		event.strength = 1.0 if is_down else 0.0
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func _frames(count: int) -> void:
	for _frame in range(count):
		await process_frame


func _focus() -> Control:
	return root.gui_get_focus_owner()


# --- Without a world ------------------------------------------------------------


func _test_settings_file() -> void:
	var settings := GameSettings.new()
	var odd := {
		&"look_scale": 1.7, &"stick_scale": 0.7, &"is_look_inverted": true, &"shake": 0.25, &"flashes": 0.35, &"volume": 0.6,
		&"world_volume": 0.5, &"air_volume": 0.4, &"interface_volume": 0.3, &"display": 1, &"has_vsync": false,
		&"shadows": 1, &"render_scale": 0.75, &"smoothing": 3, &"interface_size": 1.1, &"does_hud_fade": false, &"has_hints": false, &"minimap": 1, &"text_speed": 2, &"has_remarks": false, &"has_opening": false,
	}
	_expect(odd.size() == GameSettings.keys().size(), "every setting is tried")
	for key: StringName in odd:
		settings.set(key, odd[key])
	settings.learned_hints = ["move"]
	_expect(settings.save(SETTINGS_FILE) == OK, "settings are written")
	var again := GameSettings.new()
	again.restore(SETTINGS_FILE)
	_expect(again.learned_hints == PackedStringArray(["move"]), "what the player learned is kept")
	for key: StringName in odd:
		_expect(is_equal_approx(float(again.get(key)), float(odd[key])), "%s comes back" % key)
	again.reset(&"sound")
	_expect(again.volume == 1.0 and again.air_volume == 1.0, "a page goes back to its defaults")
	_expect(is_equal_approx(again.look_scale, 1.7), "the other pages stay")

	var broken := ConfigFile.new()
	for pair: Array in [["display", 9], ["render_scale", 0.0], ["interface_size", 44.0], ["shadows", "many"], ["stick_scale", NAN]]:
		broken.set_value(GameSettings.SECTION, pair[0], pair[1])
	broken.save(SETTINGS_FILE)
	var safe := GameSettings.new()
	safe.restore(SETTINGS_FILE)
	_expect(safe.display == 2 and safe.render_scale == 0.5 and safe.shadows == 2, "damaged settings are put right")
	_expect(is_equal_approx(safe.interface_size, 1.2) and safe.stick_scale == 1.0, "damaged sizes are put right")
	var old := ConfigFile.new()
	old.set_value(GameSettings.SECTION, "is_fullscreen", true)
	old.save(SETTINGS_FILE)
	var moved := GameSettings.new()
	moved.restore(SETTINGS_FILE)
	_expect(moved.display == GameSettings.Display.BORDERLESS, "the old full screen setting is understood")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))


func _test_quality() -> void:
	var settings := GameSettings.new()
	_expect(settings.quality() == 2, "the game comes in high quality")
	for index in range(4):
		settings.choose_quality(index)
		_expect(settings.quality() == index, "preset %d knows itself" % index)
	settings.render_scale = 0.55
	_expect(settings.quality() == GameSettings.CUSTOM, "other values are a custom quality")


func _test_weapon_shapes() -> void:
	for id: StringName in [&"sword", &"greatsword", &"spear", &"pistol", &"rifle", &"sniper"]:
		_expect(id in WeaponShapes.SHAPES, "%s has a side view" % id)
		for layer: Array in WeaponShapes.SHAPES[id].values():
			for points: PackedVector2Array in layer:
				if Geometry2D.triangulate_polygon(points).is_empty():
					_expect(false, "each part of %s can be filled" % id)
		_expect(WeaponShapes.length_within(id, 90.0, 30.0) <= 90.0, "%s fits its row" % id)


func _test_glyphs() -> void:
	var used: Array = HudHints.HINTS.values().map(func(hint: Array) -> Array: return hint[1])
	for group: Array in ControlsPage.GROUPS:
		for row: Array in group[1]:
			used.append(row[1])
	for actions: Array in used:
		_expect(InputGlyph.draw_row(null, Vector2.ZERO, actions, 28.0, false) > 0.0, "%s has a key" % str(actions))
		if actions[0] != &"weapon_1":
			_expect(InputGlyph.draw_row(null, Vector2.ZERO, actions, 28.0, true) > 0.0, "%s has a gamepad part" % str(actions))
	var walk: Array = [&"move_forward", &"move_left", &"move_backward", &"move_right"]
	_expect(InputGlyph.draw_row(null, Vector2.ZERO, walk, UiStyle.KEY, true) == UiStyle.KEY, "one stick is drawn once")


func _test_heading() -> void:
	_expect(is_equal_approx(HudCompass.heading_of(Vector3.FORWARD), 0.0), "-Z is north")
	_expect(is_equal_approx(HudCompass.heading_of(Vector3.RIGHT), 90.0), "+X is east")
	_expect(is_equal_approx(HudCompass.heading_of(Vector3.LEFT), 270.0), "-X is west")


## The rules in UiStyle: letters that can be read, colours that can be told apart, and no
## screen with a size of its own.
func _test_style() -> void:
	# 18 pixels on a screen of 1080 lines is the least for a player at a desk; the design has 900.
	_expect(UiStyle.TYPE_SCALE.min() * 1080.0 / 900.0 >= 18.0, "the smallest letters can be read")
	for index in range(1, UiStyle.TYPE_SCALE.size()):
		_expect(UiStyle.TYPE_SCALE[index] >= UiStyle.TYPE_SCALE[index - 1] * 1.2, "each size is told apart from the last")
	for length: float in [UiStyle.MARGIN, UiStyle.INSET, UiStyle.LEFT, SlantButton.HIGH, MenuRow.HIGH, MapFilter.HIGH, MapPage.CARD, MapPage.CARD_HEAD, ListPage.LIST, WidePage.FIELD, WidePage.TABS]:
		_expect(fmod(length, UiStyle.UNIT) == 0.0, "%d lies on the grid" % length)
	_expect(fmod(HudHints.ROW, UiStyle.UNIT * 0.5) == 0.0, "inside a part half a unit is allowed")
	# The worst ground for a plate is snow, which shows through it as white.
	for plate: Color in [UiStyle.INK, UiStyle.SHADE, Color(UiStyle.INK, UiStyle.INK_COVER)]:
		var ground := Color.WHITE.blend(plate)
		for tone: Color in [UiStyle.PAPER, UiStyle.LIME, UiStyle.GOLD, UiStyle.VIOLET_LIGHT, UiStyle.GRAY]:
			_expect(UiStyle.contrast(tone, ground) >= 4.5, "%s on ink over snow: %.1f" % [tone, UiStyle.contrast(tone, ground)])
		# Red is for bars and for large numbers only, which need less.
		_expect(UiStyle.contrast(UiStyle.RED, ground) >= 3.0, "red on ink over snow")
	for tone: Color in [UiStyle.PAPER, UiStyle.LIME, UiStyle.GOLD]:
		_expect(UiStyle.contrast(UiStyle.INK, tone) >= 4.5, "ink on %s" % tone)
	_expect(UiStyle.trim("A NAME THAT IS FAR TOO LONG", 120.0, UiStyle.SMALL).ends_with("...") and UiStyle.text_width(UiStyle.trim("A NAME THAT IS FAR TOO LONG", 120.0, UiStyle.SMALL), UiStyle.SMALL) <= 120.0, "a long name ends in its room")
	var bare := RegEx.create_from_string("UiStyle\\.(write|text_width|trim)\\(.*, (9|[1-9]\\d)(,|\\))|font_size\", \\d")
	var files: Array[String] = ["res://scripts/combat/scope_view.gd", "res://scripts/story/film_page.gd"]
	for file in DirAccess.get_files_at("res://scripts/ui"):
		if file.ends_with(".gd"):
			files.append("res://scripts/ui/" + file)
	for file in files:
		var found := bare.search(FileAccess.get_file_as_string(file))
		_expect(found == null, "%s takes its letters from UiStyle: %s" % [file.get_file(), found.get_string() if found != null else ""])


# --- The menu -------------------------------------------------------------------


func _test_pages() -> void:
	_expect(not _menu.is_open() and _hud.visible, "the world starts without a menu")
	_tap("pause_game")
	await _frames(2)
	_expect(_menu._page == _menu._pause and paused and not _hud.visible, "pause opens its page")
	await _frames(40)
	_expect(_menu._backdrop.visible and _menu._backdrop.amount == 1.0, "the world below the ink goes out of focus")
	_expect(_menu._view != null and _menu._view.current and _menu._view.is_portrait, "the character stands beside the page")
	var head := _menu._view.unproject_position(_player.global_position + Vector3.UP * 1.5)
	_expect(head.x > _menu._pause.edge() + 150.0 and head.x < _menu._pause.size.x - 60.0, "she is clear of the ink")
	for target: StringName in [&"tasks", &"controls", &"settings", &"quit"]:
		_menu._page.chosen.emit(target)
		_expect(_menu._page == _menu._pages[target], "%s opens" % target)
		_expect(_menu._pages.values().filter(func(page: MenuPage) -> bool: return page.visible).size() == 1, "one page is shown")
		_expect(_focus() != null and _menu._page.is_ancestor_of(_focus()), "%s has a chosen entry" % target)
		_tap("ui_cancel")
		_expect(_menu._page == _menu._pause, "cancel leaves %s" % target)
	_menu._page.chosen.emit(&"settings")
	_tap("pause_game")
	_expect(_menu._page == _menu._pause, "the pause button also goes one step back")
	_tap("ui_cancel")
	_expect(not _menu.is_open() and not paused and _hud.visible, "cancel on the pause page resumes")
	await _frames(40)
	_expect(_menu._view == null and (_menu._rig.get_node(^"Camera3D") as Camera3D).current, "the game's own camera returns")
	_expect(_player.get_node(^"VisualRoot/Character").process_mode == Node.PROCESS_MODE_INHERIT, "the character belongs to the game again")
	_expect(not _menu._backdrop.visible, "the world is sharp again and the blur costs nothing")


func _test_focus() -> void:
	_menu.open_pause()
	await _frames(30)
	var names: Array[String] = []
	for _step in range(_menu._pause._entries.size() + 1):
		names.append(_focus().name)
		_tap("ui_down")
	_expect(names == (["Resume", "Map", "Tasks", "Controls", "Settings", "Quit", "Resume"] as Array[String]), "down goes round the list")
	_tap("ui_up")
	_expect(_focus().name == "Resume", "up goes back")
	for _step in range(4):
		_tap("ui_down")
	_tap("ui_accept")
	await _frames(2)
	_expect(_menu._page == _menu._options, "accept opens the chosen page")
	_tap("ui_cancel")
	_expect(_focus().name == "Settings", "the page remembers where it was left")
	_focus().release_focus()
	await _frames(2)
	_expect(_focus() != null, "focus is never lost")
	for way: String in ["ui_left", "ui_right"]:
		_tap(way)
		_expect(_focus() != null and _menu._pause.is_ancestor_of(_focus()), "%s stays on the page" % way)
	_menu.resume()


func _test_settings_page() -> void:
	_menu.open_pause()
	_menu._page.chosen.emit(&"settings")
	await _frames(30)
	var page := _menu._options
	var settings := _menu.settings
	_expect(_focus().name == "MouseSensitivity", "the first setting is chosen")
	_tap("ui_right")
	_expect(is_equal_approx(settings.look_scale, 1.05), "right raises it")
	_expect(is_equal_approx(_menu._rig.look_scale, 1.05), "the camera hears of it")
	_tap("ui_left")
	_expect(is_equal_approx(settings.look_scale, 1.0), "left lowers it")
	_tap("menu_next")
	await _frames(2)
	_expect(page._tabs.index == 1 and _focus().name == "MasterVolume", "the next tab opens on its first setting")
	for step in range(3):
		var buses: Array[StringName] = [&"World", &"Air", &"Interface"]
		_tap("ui_down")
		for _press in range(10):
			_tap("ui_left")
		var bus := AudioServer.get_bus_index(buses[step])
		_expect(absf(AudioServer.get_bus_volume_linear(bus) - 0.5) < 0.01, "%s turns down" % buses[step])
	_expect(AudioServer.get_bus_volume_linear(0) > 0.99, "the master stays")
	_tap("ui_down")
	_tap("ui_accept")
	_expect(settings.air_volume == 1.0, "the last row restores the page")

	_tap("menu_next")
	await _frames(2)
	_expect(page.blur == 0.0, "the picture page shows a clear world")
	var quality := page._rows[&"quality"] as SlantChoice
	quality.grab_focus()
	_tap("ui_left")
	_tap("ui_left")
	_expect(settings.quality() == 0 and is_equal_approx(root.scaling_3d_scale, 0.7), "low quality draws a smaller world")
	_expect(root.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA and root.msaa_3d == Viewport.MSAA_DISABLED, "low quality smooths cheaply")
	(page._rows[&"smoothing"] as SlantChoice).grab_focus()
	_tap("ui_right")
	_expect(quality.value == GameSettings.CUSTOM, "one other value makes the quality custom")
	quality.grab_focus()
	_tap("ui_right")
	_expect(settings.quality() == 3 and root.msaa_3d == Viewport.MSAA_4X, "from custom, right is the best quality")
	settings.reset(&"picture")
	_menu._apply_settings()

	_tap("menu_next")
	await _frames(2)
	_expect(_focus().name == "InterfaceSize", "the interface tab opens")
	_tap("ui_right")
	_tap("ui_right")
	_expect(is_equal_approx(root.content_scale_factor, 1.2), "the interface grows")
	_expect(is_equal_approx(_menu._rig.look_scale, 1.2), "the mouse keeps its speed in a larger interface")
	_tap("ui_right")
	_expect(is_equal_approx(settings.interface_size, 1.2), "it stops at the largest size")
	settings.reset(&"interface")
	_menu._apply_settings()
	_tap("menu_next")
	_expect(page._tabs.index == 0, "the tabs go round")
	_menu.resume()


func _test_look() -> void:
	_menu.settings.is_look_inverted = true
	_menu._apply_settings()
	var up := InputMap.action_get_events(&"camera_look_up")[0] as InputEventJoypadMotion
	_expect(up.axis_value > 0.0, "the stick is turned round")
	_menu._apply_settings()
	up = InputMap.action_get_events(&"camera_look_up")[0] as InputEventJoypadMotion
	_expect(up.axis_value > 0.0, "applying twice does not turn it back")
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(3.0, 5.0)
	_menu._input(motion)
	_expect(motion.relative == Vector2(3.0, -5.0), "the mouse is turned round")
	_menu.settings.is_look_inverted = false
	_menu._apply_settings()
	up = InputMap.action_get_events(&"camera_look_up")[0] as InputEventJoypadMotion
	_expect(up.axis_value < 0.0, "and back again")
	_menu.settings.shake = 0.0
	_menu._apply_settings()
	_expect(_menu._rig.motion.amount == 0.0, "the shake can be turned off")
	_menu.settings.shake = 1.0
	_menu._apply_settings()
	await _frames(1)


func _test_devices() -> void:
	_menu.open_pause()
	await _frames(30)
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_DPAD_DOWN
	press.pressed = true
	for _step in range(3):
		Input.parse_input_event(press.duplicate())
		Input.flush_buffered_events()
	_expect(InputGlyph.is_gamepad, "a gamepad button changes the hints")
	_expect(_focus().name == "Controls", "the cross moves the choice")
	var accept := InputEventJoypadButton.new()
	accept.button_index = JOY_BUTTON_A
	accept.pressed = true
	Input.parse_input_event(accept)
	Input.flush_buffered_events()
	accept = accept.duplicate()
	accept.pressed = false
	Input.parse_input_event(accept)
	Input.flush_buffered_events()
	await _frames(2)
	_expect(_menu._page == _menu._controls and _menu._controls._tabs.index == 1, "A opens the controls at the gamepad")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F9
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	await _frames(2)
	_expect(not InputGlyph.is_gamepad and _menu._controls._tabs.index == 0, "a key turns the page to the keyboard")
	var back := InputEventJoypadButton.new()
	back.button_index = JOY_BUTTON_B
	back.pressed = true
	Input.parse_input_event(back)
	Input.flush_buffered_events()
	_expect(_menu._page == _menu._pause, "B goes back")
	var drift := InputEventJoypadMotion.new()
	drift.axis = JOY_AXIS_LEFT_X
	drift.axis_value = 0.2
	InputGlyph.is_gamepad = false
	_menu._input(drift)
	_expect(not InputGlyph.is_gamepad, "a drifting stick changes nothing")
	Input.parse_input_event(back.duplicate())
	Input.flush_buffered_events()
	_menu.resume()
	for _frame in range(5):
		await physics_frame
	_expect(not _player.is_crouching(), "the press that closes the menu does nothing in the world")


func _test_title() -> void:
	# film_tests.gd starts with the opening film.
	_menu.settings.has_opening = false
	_menu.open_title()
	await _frames(20)
	_expect(_menu._page == _menu._title and paused, "the title stops the world")
	var logo := _menu._title._word as TitleLogo
	_expect(logo != null and logo.has_picture() and logo.size.x > 400.0, "the title shows the logo")
	_expect(logo.accessibility_name == ProjectSettings.get_setting("application/config/name"), "the logo says the game's name")
	var bare := TitleLogo.new(["STILL", "STAR"], 148, "res://missing.png")
	_expect(not bare.has_picture() and bare.size.x > 200.0 and bare._halves[0].visible, "the name is written when the logo is missing")
	bare.free()
	_expect(OS.get_user_data_dir().ends_with("app_userdata/Stylized Open World"), "the player's files stay in their folder")
	_tap("ui_cancel")
	_expect(_menu._page == _menu._pages[&"quit"], "cancel on the title asks before leaving")
	_expect(_focus().name == "Stay", "staying is chosen first")
	_tap("ui_accept")
	_expect(_menu._page == _menu._title, "staying returns to the title")
	_menu._title.chosen.emit(&"start")
	await _frames(120)
	_expect(not _menu.is_open() and not paused and _hud.visible, "start hands over to the world")


func _test_new_page() -> void:
	var page := ListPage.new(["EXTRA"], [["BACK", &"back"]])
	_menu.add_page(&"extra", page)
	_menu.open_pause()
	_menu._page.chosen.emit(&"extra")
	_expect(_menu._page == page and _focus().name == "Back", "another page needs only a name")
	_tap("ui_accept")
	_expect(_menu._page == _menu._pause, "and goes back like the others")
	_menu.resume()
	await _frames(2)


## The menu gives the character back as it found her.
func _test_portrait() -> void:
	var clips := _menu._clips()
	clips.play(&"Jog_Fwd")
	clips.seek(0.3)
	_menu.open_pause()
	await _frames(10)
	_expect(clips.current_animation == "Idle", "she stands still for the portrait")
	_menu.resume()
	_expect(clips.current_animation == "Jog_Fwd" and absf(clips.current_animation_position - 0.3) < 0.05, "she goes on where she was")
	await _frames(20)
	_player.global_position += Vector3.UP * 30.0
	for _frame in range(20):
		await physics_frame
	var game_view := _menu._rig.get_node(^"Camera3D") as Camera3D
	_menu.open_pause()
	_expect(not _menu._view.is_portrait, "in the air she keeps her pose")
	_expect(_menu._view.global_position.is_equal_approx(game_view.global_position), "and the view keeps its place")
	_menu.resume()
	for _frame in range(200):
		await physics_frame


## She looks at the player until an entry is touched, and then at each entry in turn.
func _test_gaze() -> void:
	_menu.open_pause()
	await _frames(40)
	var view := _menu._view
	_expect(view.is_portrait and not view.looks_at.is_finite(), "at first she looks into the camera")
	_expect(view._gaze.point.distance_to(view.global_position) < 0.01, "and her head is turned to it")
	var before := view._gaze._head_way
	for _step in range(2):
		await _tap("ui_down")
		await _frames(40)
		var entry := _focus().get_global_rect()
		_expect(entry.has_point(view.looks_at), "she looks at the entry that is chosen")
		_expect(before.angle_to(view._gaze._head_way) > deg_to_rad(1.5), "and her head follows")
		before = view._gaze._head_way
	_menu._on_chosen(&"settings")
	await _frames(40)
	_expect(_focus().get_global_rect().has_point(view.looks_at), "on the next page too")
	_menu.resume()
	await _frames(5)
	_menu.open_pause()
	await _frames(5)
	_expect(not _menu._view.looks_at.is_finite(), "a new visit begins with the camera again")
	var still := InputEventMouseMotion.new()
	still.position = Vector2(root.size) - Vector2.ONE
	_menu._input(still)
	_expect(not _menu._is_touched, "a pointer beside the entries touches none")
	_menu.resume()
	await _frames(5)


# --- Room -----------------------------------------------------------------------


func _ids(weapons: Array[WeaponData]) -> Array:
	return weapons.map(func(weapon: WeaponData) -> StringName: return weapon.id)


## Needs no second character: the player's own scene plays both parts.
func _test_party() -> void:
	var own: Party = _player.get_node(^"Party")
	var skeleton := _player.get_node(^"VisualRoot/Character/Skeleton3D") as Skeleton3D
	var party := Party.new()
	var twin := PartyMember.new()
	twin.id = &"twin"
	twin.scene_path = own.members[0].scene_path
	twin.weapon_ids = [&"pistol", &"rifle", &"sniper"]
	var ghost := PartyMember.new()
	ghost.id = &"ghost"
	ghost.scene_path = "res://assets/characters/nobody.scn"
	party.members = [own.members[0], twin, ghost]
	own.set_process_unhandled_input(false)
	_player.add_child(party)
	_expect(party.members.size() == 2, "a character without a scene is left out")
	for _frame in range(120):
		await process_frame
	_hud._party.party = party
	_hud._party._lit.clear()
	_hud._party.update(0.5)
	_expect(_hud._party.visible, "two characters stand at the edge")
	_expect(_ids(_combat.weapons) == [&"sword", &"greatsword", &"spear"], "the first character has the blades")
	_combat.equip(1)
	var body := skeleton.get_node(^"Body")
	_combat.damageable.health = 40.0
	_tap("next_character")
	for _frame in range(5):
		await physics_frame
	_expect(party.active == 1 and skeleton.get_node(^"Body") != body, "the button brings the other character")
	_expect(_combat.damageable.health == 100.0 and party.health_of(0) < 0.45, "each keeps her own health")
	_expect(_combat.weapon.id == &"pistol" and not &"sword" in _ids(_combat.weapons), "the other has the guns, and draws one")
	_expect(_ids(_combat.weapons).size() == party.arsenal.size() - 3, "no weapon is left without an owner")
	_hud._rack.update(0.1, 1.0)
	_expect(is_equal_approx(_hud._rack.size.x, HudRack.PITCH * (_combat.weapons.size() - 1) + HudRack.SLOT.x), "the rack shows only her weapons")
	_combat.equip(1)
	for part: String in ["Face", "Hair", "SpringBones", "CoatCloth", "PoseOverlay"]:
		_expect(skeleton.has_node(part), "%s is there after the switch" % part)
	_expect(skeleton.get_node(^"PoseOverlay").get_index() < skeleton.get_node(^"SpringBones").get_index(), "the hair still follows the final pose")
	_expect(not body.is_inside_tree(), "the first body waits outside the world")
	party.request_next()
	await physics_frame
	_expect(party.active == 1, "a second switch waits for its rest")
	for _frame in range(70):
		await physics_frame
	_combat.action = PlayerCombat.Action.DOWN
	_combat._action_left = 5.0
	party.request_next()
	for _frame in range(3):
		await physics_frame
	_expect(party.active == 1, "nobody switches while lying down")
	_combat._stop_action()
	party.request_next()
	for _frame in range(3):
		await physics_frame
	_expect(party.active == 0 and skeleton.get_node(^"Body") == body, "and back again")
	_expect(_combat.weapon.id == &"greatsword", "she draws the weapon that she held last")
	_expect(_combat.damageable.health > 40.0 and _combat.damageable.health < 60.0, "waiting heals slowly")
	_combat.damageable.restore()
	_combat.equip(-1)
	_combat.weapons = party.arsenal
	own.set_process_unhandled_input(true)


func _test_sizes() -> void:
	# Room for four characters.
	var team := _hud._party.party
	while team.members.size() < 4:
		team.members.append(team.members[0])
		team.portraits.append(null)
		team._health.append(1.0)
		team._is_ready.append(false)
		team._wardrobe.append([])
		team._rests.append({})
	_hud._party.update(0.1)
	for data in _combat.weapons:
		var room := HudRack.SLOT.x - HudRack.SLOT.y * UiStyle.SLANT
		var wide := WeaponShapes.length_within(data.id, HudRack.LENGTH * WeaponShapes.size_of(data.id), HudRack.SLOT.y)
		_expect(wide <= room - 10.0, "%s stays inside its slot" % data.id)
	# One more weapon than has been traced, which must neither fail nor run out of room.
	var own_weapons := _combat.weapons
	var stranger := own_weapons[3].duplicate() as WeaponData
	stranger.id = &"stranger"
	var more: Array[WeaponData] = own_weapons.duplicate()
	while more.size() < 5:
		more.append(stranger)
	_combat.weapons = more
	_expect(WeaponShapes.length_within(&"stranger", 90.0, 30.0) > 0.0, "an untraced weapon has a plain shape")
	_hud._rack.update(0.1, 1.0)
	_expect(is_equal_approx(_hud._rack.size.x, HudRack.PITCH * (more.size() - 1) + HudRack.SLOT.x), "the rack has a place for each weapon")
	_combat.weapon = _combat.weapons[3]
	for window_size in SIZES:
		for scale: float in [0.8, 1.0, 1.2]:
			root.size = window_size
			root.content_scale_factor = scale
			await _frames(3)
			var label := "%dx%d at %d%%" % [window_size.x, window_size.y, roundi(scale * 100.0)]
			_check_hud(label)
			_check_menu(label)
	_combat.weapon = null
	_combat.weapons = own_weapons
	root.size = Vector2i(1600, 900)
	root.content_scale_factor = 1.0


func _check_hud(label: String) -> void:
	var screen := Rect2(Vector2.ZERO, _hud._banner.size).grow(-UiStyle.MARGIN)
	_hud._banner._name = "FALLEN DISTRICT"
	# At rest, and with a leader above the count of blows, which is when most is to be seen.
	for group: HudGroup in [_hud._way, _hud._self, _hud._arms, _hud._foe]:
		group.update(10.0, true)
	_hud._combo._place(true)
	# These two belong to the conversations and share the same room.
	if _words.is_empty():
		_words = [HudRemark.new(), HudPrompt.new()]
		for part in _words:
			_hud.add_child(part)
	(_words[0] as HudRemark).say("MAREN", "Words", UiStyle.PAPER, null, false)
	var fight: Array[HudPart] = [_hud._vitals, _hud._skills, _hud._weapons, _hud._rack, _hud._hints, _hud._combo, _hud._notice, _hud._party, _hud._minimap, _hud._quest, _hud._leader]
	fight.append_array(_words)
	var boxes: Dictionary[String, Rect2] = {"banner": _hud._banner.bounds()}
	for part in fight:
		var home := (part.get_parent() as Control).position if part.get_parent() is HudGroup else Vector2.ZERO
		boxes[(part.get_script() as Script).get_global_name()] = Rect2(part.position + home, part.size)
	var names := boxes.keys()
	for first in range(names.size()):
		_expect(screen.encloses(boxes[names[first]]), "%s keeps to the margin, %s" % [names[first], label])
		for second in range(first + 1, names.size()):
			_expect(not boxes[names[first]].intersects(boxes[names[second]]), "%s and %s stay apart, %s" % [names[first], names[second], label])


func _check_menu(label: String) -> void:
	for page: MenuPage in _menu._pages.values():
		page._layout()
		var foot := page.size.y - MenuPage.FOOT
		var hints := page.write_hints(null, Vector2.ZERO)
		_expect(hints < page.edge() - page.size.y * 0.5 * UiStyle.SLANT - UiStyle.LEFT or page is MapPage, "the hints stay on the ink, %s" % label)
		var groups: Array = [page._entries]
		if page is SettingsPage:
			groups = (page as SettingsPage)._pages.values()
		for entries: Array in groups:
			var above := 0.0
			for entry: Control in entries:
				var box := entry.get_rect()
				_expect(box.position.y >= above and box.end.y <= foot, "%s has room, %s" % [entry.name, label])
				# The cut leans, so the lower right corner is the narrow one.
				var cut: float = page.call(&"edge") - (box.end.y - page.size.y * 0.5) * UiStyle.SLANT
				_expect((box.position.x >= UiStyle.MARGIN or entry.get_parent() != page) and box.end.x <= cut, "%s stays on the ink, %s" % [entry.name, label])
				above = box.end.y
	for page: MenuPage in [_menu._pause, _menu._controls, _menu._options, _menu._pages[&"tasks"], _menu._pages[&"quit"]]:
		_expect((page.get(&"_word") as CutWord).position == Vector2(UiStyle.LEFT, ListPage.HEAD), "every headline stands at the same place, %s" % label)
	var task := _menu._pause.task_box()
	_expect(task.end.y < _menu._pause.size.y - MenuPage.FOOT and task.end.x < _menu._pause.edge() - (task.end.y - _menu._pause.size.y * 0.5) * UiStyle.SLANT, "the task has room on the pause page, %s" % label)
	var title := _menu._title
	var word := title._word.get_rect()
	_expect(word.position.y > 40.0 and word.end.y < title._entries[0].position.y, "the title clears its list, %s" % label)
	_expect(word.end.x < title.edge() - (word.end.y - title.size.y * 0.5) * UiStyle.SLANT, "the title stays on the ink, %s" % label)
	var controls := _menu._controls
	var lines := ControlsPage.HEAD * 2.0 + ControlsPage.ROW * 8.0 + 16.0
	_expect(controls.field().position.y + lines < controls.size.y - MenuPage.FOOT, "all controls fit, %s" % label)
	var options := _menu._options
	_expect(options.field().position.y + 8 * options.pitch() + 40.0 < options.size.y - MenuPage.FOOT, "the help line fits, %s" % label)


# --- In the world ---------------------------------------------------------------


func _settle(seconds: float) -> void:
	var step := 0.05
	for _step in range(roundi(seconds / step)):
		_hud._process(step)
	await process_frame


func _test_quiet() -> void:
	# Far from the machines and at rest.
	_player.set_physics_process(false)
	_player.velocity = Vector3.ZERO
	_player.global_position += Vector3(300.0, 60.0, 0.0)
	_hud._banner.visible = false
	# A hint that still has to be learned would keep the corner.
	_hud.has_hints = false
	await _settle(12.0)
	for part: HudPart in [_hud._vitals, _hud._skills, _hud._weapons, _hud._minimap]:
		_expect(not part.is_visible_in_tree(), "%s leaves a quiet screen" % (part.get_script() as Script).get_global_name())
	_combat.damageable.health = 50.0
	await _settle(1.0)
	_expect(_hud._vitals.is_visible_in_tree() and _hud._party.is_visible_in_tree(), "health stays while it is not full")
	_combat.damageable.restore()
	_combat.equip(2)
	await _settle(0.5)
	_expect(_hud._weapons.is_visible_in_tree() and _hud._skills.is_visible_in_tree() and _hud._rack.visible, "drawing a weapon brings the skills and the rack")
	await _settle(4.0)
	_expect(not _hud._rack.visible, "the rack leaves after the choice")
	_combat.equip(-1)
	_hud.has_hints = true
	_hud.does_fade = false
	await _settle(1.0)
	_expect(_hud._vitals.is_visible_in_tree() and _hud._minimap.is_visible_in_tree(), "the parts stay if the player wants them")
	_hud.does_fade = true


func _test_fight() -> void:
	var foe := (load("res://scenes/combat/training_sentinel.tscn") as PackedScene).instantiate() as TrainingSentinel
	foe.is_passive = true
	foe.position = Vector3(104.0, 60.0, 108.0)
	current_scene.get_node(^"Actors").add_child(foe)
	await _settle(0.5)
	_player.global_position = foe.global_position + Vector3(0.0, 0.1, 3.0)
	_combat.equip(0)
	await _settle(1.0)
	_expect(_hud.is_fighting() and _hud._vitals.is_visible_in_tree() and _hud._weapons.is_visible_in_tree(), "an enemy nearby starts a fight on the screen")
	for _blow in range(3):
		var hit := CombatHit.new()
		hit.damage = 10.0
		hit.daze = 5.0
		hit.source = _player
		foe.damageable.take(hit)
	await _settle(0.1)
	_expect(_hud._combo.hits == 3 and is_equal_approx(_hud._combo.damage, 30.0), "blows are counted once each")
	_expect(_hud._combo.visible, "the count is shown")
	await _settle(HudCombo.LASTS + 1.0)
	_expect(not _hud._combo.visible, "the count ends")
	var blow := CombatHit.new()
	blow.damage = 80.0
	blow.source = foe
	_combat.damageable.take(blow)
	await _settle(0.1)
	_expect(_hud._targets._hurt_left > 0.0, "a blow shows its direction")
	_combat.damageable.restore()
	_combat.equip(-1)
	foe.queue_free()


## How much of a part is on the screen, its group included.
static func _seen(part: HudPart) -> float:
	return part.modulate.a * (part.get_parent() as CanvasItem).modulate.a if part.is_visible_in_tree() else 0.0


## The parts of a corner come and go as one, and only towards their corner.
func _test_groups() -> void:
	_player.velocity = Vector3.ZERO
	_combat.damageable.restore()
	# The blow of the last test threw her down, and nobody draws a weapon lying.
	_combat._stop_action()
	_combat.equip(-1)
	_hud._quest._news_left = 0.0
	_hud._hints._uses.clear()
	var corners: Dictionary[HudGroup, Array] = {
		_hud._way: [_hud._minimap], _hud._self: [_hud._vitals, _hud._party], _hud._arms: [_hud._weapons, _hud._skills],
	}
	# In and out again, and back in the middle of leaving.
	for order: Array in [[0, 6.0], [-1, 5.0], [0, 0.3], [-1, 9.0]]:
		_combat.equip(order[0])
		_expect((_combat.weapon != null) == (order[0] == 0), "she draws and puts away")
		_hud._fight_left = 1.0 if order[0] == 0 else 0.0
		for _step in range(roundi(float(order[1]) / 0.05)):
			_hud._process(0.05)
			for group in corners:
				var seen: Array = corners[group].filter(func(part: HudPart) -> bool: return part.visible).map(_seen)
				if seen.any(func(share: float) -> bool: return not is_equal_approx(share, seen[0])):
					_expect(false, "the parts of a corner have one opacity: %s" % [seen])
					return
	_expect(true, "the parts of a corner have one opacity at every moment")
	for group in corners:
		group.hide_now()
		group.update(10.0, true)
		_expect(group.presence == 1.0 and group.position == Vector2.ZERO, "a corner comes to rest at its margin")
		group.update(HudGroup.LINGER * 0.5, false)
		_expect(group.presence == 1.0, "a short change is not seen")
		group.update(HudGroup.LINGER, false)
		group.update(0.1, false)
		var away := group.position.sign()
		_expect(group.presence < 1.0 and away == group.corner * 2.0 - Vector2.ONE, "it leaves towards its own corner")
	_expect(HudGroup.inset_of(Vector2(2560.0, 1080.0)) == 0.0 and HudGroup.inset_of(Vector2(3840.0, 1080.0)) > 0.0, "the corners stay in reach on the widest screens")
	# For a great moment all of them leave, whatever they show, and come back in step.
	_hud.does_fade = false
	_combat.equip(0)
	# Without a real frame: her body stands still for these tests, and then her hands are emptied.
	for _step in range(20):
		_hud._process(0.05)
	var action := _combat.action
	_combat.action = PlayerCombat.Action.STRIKING
	_combat._is_ultimate = true
	_hud.step_aside(0.3)
	_hud._process(0.5)
	_hud._process(0.05)
	_expect(corners.keys().all(func(group: HudGroup) -> bool: return not group.visible), "the corners wait for the end of an ultimate")
	_combat._is_ultimate = false
	_combat.action = action
	_hud.step_aside(1.0)
	_hud._process(0.01)
	_expect(corners.keys().all(func(group: HudGroup) -> bool: return not group.visible), "all corners step aside")
	_hud._process(0.99)
	_hud._process(0.05)
	var back := corners.keys().map(func(group: HudGroup) -> float: return group.presence)
	_expect(back[0] > 0.0 and back.min() == back.max(), "and come back together: %s" % [back])
	_hud.does_fade = true
	# The task leaves a fight to the map, and comes back after it.
	_hud._quest._facts = []
	_hud._quest.presence = 1.0
	_hud._fight_left = 5.0
	for _step in range(20):
		_hud._process(0.05)
	_expect(not _hud._quest.visible and _hud._minimap.is_visible_in_tree(), "in a fight the map stays without the task")
	# What still matters stays: a charge that moves, and few rounds.
	_combat.equip(3)
	_hud._change_left = 0.0
	_hud._fight_left = 0.0
	_combat._add_energy(5.0)
	_hud._process(0.05)
	_expect(_hud._arms._linger == HudGroup.LINGER, "the weapon stays while its charge changes")
	_hud._charge_left = 0.0
	_combat.gunplay._rounds[&"rifle"] = 1
	_hud._process(0.05)
	_expect(_hud._arms._linger == HudGroup.LINGER, "the weapon stays while its rounds run low")
	_combat.gunplay._rounds[&"rifle"] = 30
	_combat.equip(-1)


## Bars make room for each other, and an enemy who only noticed something shows a sign.
func _test_targets() -> void:
	var targets := _hud._targets
	targets._taken.clear()
	var bars: Array[Rect2] = []
	for index in range(4):
		bars.append(targets._find_room(Rect2(400.0 + index * 10.0, 300.0, 88.0, 6.0), index == 0))
	for first in range(bars.size()):
		for second in range(first + 1, bars.size()):
			_expect(not bars[first].grow_side(SIDE_RIGHT, HudTargets.SPIKE_ROOM).intersects(bars[second]), "bar %d and %d stay apart" % [first, second])
	_expect(HudGuide.MARGIN.y - 36.0 >= UiStyle.MARGIN + HudWeapons.EXTENT.y + UiStyle.UNIT * 2.0 + HudRack.HIGH, "a sign at the edge stays above the rack, with its distance")
	targets._taken.clear()
	targets._find_room(Rect2(400.0, 300.0, 88.0, 6.0), false)
	_expect(targets._find_room(Rect2(530.0, 300.0, 88.0, 6.0), false).position.y < 300.0, "a bar leaves room for the spike of its neighbour")
	_expect(targets._signs.get(Enemy.State.NOTICING) == "?", "somebody who noticed something is marked")
	_expect(targets._signs.size() == HudTargets.SIGNS.keys().filter(func(state: StringName) -> bool: return Enemy.State.has(state)).size(), "states that do not exist are left out")


func _test_hints() -> void:
	_hud._hints._uses.clear()
	_expect(_hud._hints.wanted_hints(true) == ([&"draw"] as Array[StringName]), "near an enemy the weapon is hinted at")
	_expect(&"move" in _hud._hints.wanted_hints(false), "a new player is told how to walk")
	_hud._hints._uses[&"move"] = HudHints.USES_TO_LEARN
	_expect(&"move" not in _hud._hints.wanted_hints(false), "what is known is no longer said")
	_combat.equip(0)
	_expect(_hud._hints.wanted_hints(true).size() == HudHints.MOST_IN_FIGHT, "two hints at most in a fight")
	_hud._hints.remember(["attack", "heavy"])
	_expect(not &"attack" in _hud._hints.wanted_hints(true) and _hud._hints.wanted_hints(true).size() == 2, "what was learned makes room for the next")
	_hud._hints.remember([])
	_combat.equip(3)
	_combat.gunplay._rounds[&"rifle"] = 0
	_expect(_hud._hints.wanted_hints(true) == ([&"reload"] as Array[StringName]), "an empty gun says how to reload")
	_combat.equip(-1)
	_hud.has_hints = false
	await _settle(2.0)
	_expect(not _hud._hints.visible, "hints can be turned off")
	_hud.has_hints = true

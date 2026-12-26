extends SceneTree
## Headless checks of the map: places on the screen and back, limits, the journal and damaged
## files, discovery, targets, travel, the pages with keys and a gamepad, and the picture of
## the land against the real one. The player's own files are never written.

const WORLD_SCENE := "res://scenes/world/world.tscn"
const FILE := "user://test_world_map.json"
const SIZES: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440),
	Vector2i(2560, 1080), Vector2i(1920, 1200),
]

var _assertion_count := 0
var _failure_count := 0
var _menu: GameMenu
var _hud: CombatHud
var _player: PlayerController
var _atlas: WorldAtlas
var _page: MapPage


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var own_files := [FileAccess.get_file_as_bytes(GameSettings.FILE), FileAccess.get_file_as_bytes(MapJournal.FILE)]
	_test_view()
	_test_journal()
	_test_damaged_files()
	_test_other_world()
	_test_rim()
	var world := (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	for _frame in range(40):
		await physics_frame
	_menu = world.get_node(^"GameMenu") as GameMenu
	_player = world.get_node(^"Actors/Player") as PlayerController
	_hud = _player.get_node(^"CombatHud") as CombatHud
	_atlas = WorldAtlas.of(world)
	_page = _menu._map
	_test_land()
	_test_places()
	_test_shared_places()
	_test_discovery()
	_test_marks()
	await _test_page()
	await _test_pins()
	await _test_gamepad()
	await _test_sizes()
	await _test_minimap()
	_test_area_names()
	await _test_guide()
	await _test_landings()
	await _test_travel()
	_expect([FileAccess.get_file_as_bytes(GameSettings.FILE), FileAccess.get_file_as_bytes(MapJournal.FILE)] == own_files, "the player's own files are untouched")
	print("Map tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _send(action: String, is_down: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = is_down
	event.strength = 1.0 if is_down else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(action: String) -> void:
	_send(action, true)
	_send(action, false)


func _frames(count: int) -> void:
	for _frame in range(count):
		await process_frame


## Waits in the game's own time, however fast the frames come.
func _settle(seconds: float) -> void:
	var left := seconds
	while left > 0.0:
		await process_frame
		left -= root.get_process_delta_time()


func _place(kind: StringName) -> MapMark:
	for mark in _atlas.places:
		if mark.kind == kind:
			return mark
	return null


# --- Without a world ------------------------------------------------------------


func _test_view() -> void:
	for land: Rect2 in [Rect2(-1024, -1024, 2048, 2048), Rect2(-2048, -2048, 4096, 4096), Rect2(100, -700, 3000, 3000)]:
		var view := MapView.new()
		view.world = land
		view.frame = Rect2(380.0, 0.0, 1220.0, 842.0)
		view.middle = land.get_center() + Vector2(90.0, -140.0)
		for scale: float in [0.01, 0.7, 1.9, 90.0]:
			view.scale = scale
			view.settle()
			_expect(view.scale >= view.smallest() and view.scale <= MapView.LARGEST, "the scale has limits")
			for place: Vector2 in [land.position, land.get_center(), land.end, land.position + Vector2(301.5, 77.25)]:
				_expect(view.to_world(view.to_screen(place)).distance_to(place) < 0.05, "a place comes back from the screen")
		view.scale = 1.0
		view.middle = land.get_center()
		var point := view.frame.get_center() + Vector2(210.0, -130.0)
		var held := view.to_world(point)
		for factor: float in [1.3, 1.3, 0.7]:
			view.zoom(factor, point)
			_expect(view.to_world(point).distance_to(held) < 0.05, "the place under the pointer stays")
		_expect(view.to_screen(held + Vector2(0.0, -10.0)).y < point.y, "north is up")
		for push: Vector2 in [Vector2(99999, 0), Vector2(-99999, 0), Vector2(0, 99999), Vector2(0, -99999)]:
			view.pan(push)
			var seen := Rect2(view.to_world(view.frame.position), view.frame.size / view.scale)
			_expect(land.grow(0.5).encloses(seen), "the view stops at the edge of the world")
		view.is_loose = true
		view.pan(Vector2(99999.0, 0.0))
		_expect(is_equal_approx(view.middle.x, land.position.x), "a cross reaches the edge and no farther")
		view.is_loose = false
		view.zoom(0.0001, point)
		_expect(view.middle.is_equal_approx(land.get_center()), "the whole world stands in the middle")
		_expect(view.frame.encloses(Rect2(view.to_screen(land.position), land.size * view.scale)), "the whole world fits")


func _journal() -> MapJournal:
	var journal := MapJournal.new()
	journal.world = Rect2(-1024.0, -1024.0, 2048.0, 2048.0)
	return journal


func _test_journal() -> void:
	var journal := _journal()
	_expect(journal.open_share() == 0.0 and not journal.is_open(Vector2.ZERO), "nothing is seen at first")
	_expect(journal.open_land(Vector2(100.0, 50.0), 110.0), "land opens")
	_expect(not journal.open_land(Vector2(100.0, 50.0), 110.0), "and only once")
	_expect(journal.is_open(Vector2(150.0, 50.0)) and not journal.is_open(Vector2(400.0, 50.0)), "it opens around the place")
	_expect(not journal.is_open(Vector2(99999.0, 0.0)), "nothing outside the world is open")
	journal.open_land(Vector2(-1024.0, 1024.0), 110.0)
	_expect(journal.find("lake:1:2") and not journal.find("lake:1:2"), "a place is found once")
	var first := journal.add_pin(Vector3(10.0, 4.0, -20.0), "  Good\n view ", 1, 2)
	var second := journal.add_pin(Vector3(1.0, 2.0, 3.0))
	_expect(first.title == "Good view" and second.title == "Pin", "names are clean and never empty")
	journal.rename(second, "x".repeat(200))
	_expect(second.title.length() == MapJournal.LONGEST_NAME, "names have a longest length")
	_expect(journal.add_pin(Vector3(5000.0, 0.0, 0.0)) == null and journal.add_pin(Vector3(NAN, 0.0, 0.0)) == null, "no pins outside the world")
	journal.change_pin(second, -1, MapMark.COLORS.size())
	_expect(second.shape == MapMark.SHAPES.size() - 1 and second.tint == 0, "shapes and colours go round")
	journal.target = second.id
	journal.hide_group(&"water", true)
	_expect(journal.save(FILE) == OK and not journal.is_changed, "the journal is written")
	var again := _journal()
	again.restore(FILE)
	_expect(again._cells == journal._cells and again.is_found("lake:1:2"), "land and places come back")
	_expect(again.pins.size() == 2 and again.pins[0].title == "Good view" and again.pins[0].shape == 1 and again.pins[0].tint == 2, "pins come back")
	_expect(again.pins[0].point.distance_to(first.point) < 0.1, "at their places")
	_expect(again.target == again.pins[1].id and again.hidden == ([&"water"] as Array[StringName]), "so do the target and hidden groups")
	again.remove_pin(again.pins[1])
	_expect(again.target.is_empty() and again.pins.size() == 1, "a removed pin is no target")
	while again.pins.size() < MapJournal.MOST_PINS:
		again.add_pin(Vector3.ZERO)
	_expect(again.add_pin(Vector3.ZERO) == null, "there is a largest number of pins")
	_expect(again.save("user://no/such/folder/map.json") != OK and again.is_changed, "a failed save is known, and tried again")


func _write(text: String) -> void:
	var file := FileAccess.open(FILE, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _test_damaged_files() -> void:
	for text: String in ["", "{", "[1, 2]", "null", "\u0000\u0001garbage"]:
		_write(text)
		var journal := _journal()
		journal.restore(FILE)
		_expect(journal.pins.is_empty() and journal.open_share() == 0.0, "an unreadable file is an empty journal")
		_expect(not FileAccess.file_exists(FILE) and FileAccess.file_exists(FILE + ".broken"), "and is put aside")
	DirAccess.remove_absolute(FILE + ".broken")
	_write(JSON.stringify({
		"world": [-1024, -1024, 2048], "land": "!!not base64", "found": [1, null, "city:1:1", "y".repeat(500)], "target": 7,
		"hidden": ["water", "water", "nonsense", 3],
		"pins": [4, {}, {"x": "a", "z": 1}, {"x": 9e9, "z": 0}, {"x": 5, "z": 6, "name": ["a"], "shape": 77, "color": -4, "y": "high"}, {"x": 1, "z": 2, "name": "Ok"}],
	}))
	var kept := _journal()
	kept.restore(FILE)
	_expect(kept.open_share() == 0.0 and kept.is_found("city:1:1") and kept.target.is_empty(), "sound parts of a damaged file are kept")
	_expect(kept.pins.size() == 2 and kept.pins[0].title == "Pin" and kept.pins[1].title == "Ok", "sound pins are kept")
	_expect(kept.pins[0].shape == MapMark.SHAPES.size() - 1 and kept.pins[0].tint == 0, "their numbers are put right")
	_expect(kept.hidden == ([&"water"] as Array[StringName]), "unknown groups are left out")
	_write(JSON.stringify({"world": [-1024, -1024, 2048], "land": Marshalls.raw_to_base64(PackedByteArray([1, 2, 3])), "pins": {"x": 1}}))
	var short := _journal()
	short.restore(FILE)
	_expect(short._cells.size() == short.side * short.side and short.pins.is_empty(), "land of a wrong size is left out")
	DirAccess.remove_absolute(FILE)


func _test_other_world() -> void:
	var old := _journal()
	old.open_land(Vector2.ZERO, 300.0)
	old.find("lake:1:2")
	old.add_pin(Vector3(900.0, 0.0, 900.0), "Far")
	old.add_pin(Vector3(20.0, 0.0, 30.0), "Near")
	old.save(FILE)
	var large := MapJournal.new()
	large.world = Rect2(-2048.0, -2048.0, 4096.0, 4096.0)
	large.restore(FILE)
	_expect(large.side == 128 and large.open_share() == 0.0 and not large.is_found("lake:1:2"), "another world starts unseen")
	_expect(large.pins.size() == 2, "pins inside it stay")
	var small := MapJournal.new()
	small.world = Rect2(-512.0, -512.0, 1024.0, 1024.0)
	small.restore(FILE)
	_expect(small.pins.size() == 1 and small.pins[0].title == "Near", "pins outside it go")
	DirAccess.remove_absolute(FILE)


func _test_rim() -> void:
	var middle := HudMinimap.PLATE.size * 0.5
	_expect(HudMinimap.holds(middle, 11.0) and not HudMinimap.holds(Vector2(2.0, 2.0), 11.0), "the plate knows its corners")
	var shape := UiStyle.corners(HudMinimap.PLATE)
	for index in range(24):
		var rim := HudMinimap.to_rim(middle + Vector2.from_angle(TAU * index / 24.0) * 900.0, 6.0)
		_expect(Geometry2D.is_point_in_polygon(rim, shape), "a far sign stays on the plate")
		_expect((rim - middle).normalized().dot(Vector2.from_angle(TAU * index / 24.0)) > 0.999, "and shows the way")
	_expect(MapIcon.distance_text(12.4) == "12 M" and MapIcon.distance_text(403.0) == "405 M" and MapIcon.distance_text(1520.0) == "1.5 KM", "distances are short")


# --- The world --------------------------------------------------------------------


## The picture must be made again when the land changes: tools/build_map_land.gd.
func _test_land() -> void:
	var land := _atlas.land
	var terrain := GroundKind.find_terrain(self)
	var data := terrain.get("data") as Object
	var heights := land.height.get_image()
	var cells: Array = data.call("get_region_locations")
	_expect(is_equal_approx(land.world.get_area(), float(cells.size()) * pow(terrain.get("region_size"), 2.0)), "the picture covers the whole land")
	_expect(land.world.encloses(land.limit) and land.limit.get_area() > land.world.get_area() * 0.3, "the walls stand on the land")
	var worst := 0.0
	var side := heights.get_width()
	var random := RandomNumberGenerator.new()
	random.seed = 5
	for _try in range(400):
		var spot := Vector2i(random.randi_range(4, side - 5), random.randi_range(4, side - 5))
		var place := land.world.position + (Vector2(spot) + Vector2.ONE * 0.5) * land.world.size.x / side
		var drawn := heights.get_pixelv(spot).r
		var lowest := INF
		var highest := -INF
		for step: Vector2 in [Vector2.ZERO, Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var height := float(data.call("get_height", Vector3(place.x + step.x, 0.0, place.y + step.y)))
			lowest = minf(lowest, height)
			highest = maxf(highest, height)
		# On a cliff one texel covers many heights, and any of them is right.
		worst = maxf(worst, maxf(lowest - drawn, drawn - highest))
	_expect(worst < 0.5, "the picture has the heights of the land (%.2f m off)" % worst)
	var edges := land.shores_and_streets.get_image()
	edges.decompress()
	side = edges.get_width()
	var wrong := 0
	for _try in range(600):
		var place := land.world.position + Vector2(random.randf(), random.randf()) * land.world.size * 0.998
		var point := Vector3(place.x, _player.ground_height_at(Vector3(place.x, 0.0, place.y)), place.y)
		var is_wet := WaterSurface.highest_level_at(self, point) > point.y
		var shore := edges.get_pixelv(Vector2i((place - land.world.position) / land.world.size * side)).r - 0.5
		if absf(shore) > 0.12 and is_wet != (shore > 0.0):
			wrong += 1
	_expect(wrong <= 2, "the picture has the waters of the land (%d wrong)" % wrong)
	_expect(land.area_names.size() == land.area_places.size() and land.area_names.size() >= 3, "areas have names")
	for index in range(land.area_names.size()):
		var place := land.area_places[index]
		_expect(land.limit.has_point(place), "%s stands on the land" % land.area_names[index])


func _test_places() -> void:
	var ids := {}
	for mark in _atlas.places:
		_expect(not mark.id in ids, "%s has an id of its own" % mark.title)
		ids[mark.id] = true
		_expect(_atlas.land.limit.has_point(mark.place()), "%s is inside the walls" % mark.title)
		_expect(not mark.group().is_empty(), "%s can be filtered" % mark.title)
	var cities := get_nodes_in_group(AreaTracker.CITY_GROUP)
	_expect(_atlas.places.filter(func(mark: MapMark) -> bool: return mark.kind == &"city").size() == cities.size(), "every city is there")
	var lakes := get_nodes_in_group(WaterSurface.GROUP).filter(func(water: WaterSurface) -> bool: return water.course.is_empty() and is_finite(water.radius))
	_expect(_atlas.places.filter(func(mark: MapMark) -> bool: return mark.kind == &"lake").size() == lakes.size(), "every lake is there")
	for mark in _atlas.places:
		if mark.kind == &"fall":
			_expect(WaterSurface.highest_level_at(self, mark.point + Vector3(0.0, 60.0, 0.0)) > -INF or mark.point.y > -10.0, "a fall ends in water")


func _test_shared_places() -> void:
	const SHARED := "user://test_places.tres"
	var script := GDScript.new()
	script.source_code = "extends Resource\n@export var places: Array[Dictionary] = []\n"
	script.reload()
	var list: Resource = script.new()
	var rows: Array[Dictionary] = [
		{"id": "home", "kind": &"house", "title": "House", "point": Vector3(50.0, 0.0, 60.0), "reach": 20.0, "landing": Vector3(48.0, 0.0, 60.0), "facing": Vector3(50.0, 0.0, 60.0)},
		{"id": "town", "kind": &"city", "title": "Only Town", "point": Vector3(80.0, 0.0, 10.0), "reach": 90.0},
		{"id": "odd", "kind": &"nonsense", "title": "Odd", "point": Vector3.ZERO}, {"id": "bad", "point": "no"},
	]
	list.set("places", rows)
	ResourceSaver.save(list, SHARED)
	_atlas.places_file = SHARED
	_atlas._gather()
	var home := _place(&"house")
	_expect(home != null and home.id == "home" and home.landing == Vector3(48.0, 0.0, 60.0), "the shared list gives places")
	var towns := _atlas.places.filter(func(mark: MapMark) -> bool: return mark.kind == &"city")
	_expect(towns.size() == 1 and towns[0].title == "Only Town", "its kinds replace what the nodes say")
	_expect(_place(&"lake") != null and not _atlas.places.any(func(mark: MapMark) -> bool: return mark.id == "odd"), "other kinds stay, and unknown ones are left out")
	_atlas.places_file = "res://no_such_file.tres"
	_atlas._gather()
	_expect(_place(&"city").title != "Only Town", "without the file the nodes are enough")
	DirAccess.remove_absolute(SHARED)


func _test_discovery() -> void:
	var start := _place(&"start")
	_expect(_atlas.is_found(start), "the starting point is known")
	var fall := _place(&"fall")
	_expect(not _atlas.is_found(fall) and not _atlas.is_shown(fall), "a far fall is not shown")
	_atlas.journal.open_land(fall.place(), 100.0)
	_expect(_atlas.is_shown(fall) and not _atlas.is_found(fall), "open land shows that something is there")
	var heard: Array[MapMark] = []
	_atlas.found.connect(func(mark: MapMark) -> void: heard.append(mark))
	var home := _player.global_position
	var summit := _place(&"summit")
	_player.global_position = summit.point
	_atlas.look_around()
	_expect(_atlas.is_found(summit) and summit in heard, "coming there finds it")
	_expect(_atlas.journal.is_open(summit.place() + Vector2(0.0, 220.0)), "a summit shows the land around it")
	_atlas.look_around()
	_expect(heard.count(summit) == 1, "it is announced once")
	_atlas.refresh_veil()
	_expect(_atlas._shown_land == _atlas.journal.land_version, "the picture of the veil follows")
	_player.global_position = home


func _test_marks() -> void:
	var camp := Node3D.new()
	root.add_child(camp)
	camp.global_position = _player.global_position + Vector3(30.0, 0.0, 0.0)
	WorldAtlas.mark_node(camp, &"leader", "Test Leader")
	var shown := _atlas._camps()
	_expect(shown.size() == 1 and shown[0].title == "Test Leader" and shown[0].group() == &"enemies", "a camp marks itself")
	_atlas.aim_for(shown[0])
	camp.global_position += Vector3(10.0, 0.0, 0.0)
	_expect(_atlas.target() != null and _atlas.target().point.is_equal_approx(camp.global_position), "the mark follows it")
	camp.global_position = Vector3(-900.0, 0.0, -900.0)
	_expect(_atlas._camps().is_empty(), "closed land hides it")
	camp.set_meta(&"map_kind", &"nonsense")
	camp.global_position = _player.global_position
	_expect(_atlas._camps().is_empty(), "unknown kinds are left out")
	camp.free()
	_expect(_atlas.target() == null, "a target that is gone is none")
	_atlas.aim_for(null)


# --- The page ---------------------------------------------------------------------


func _test_page() -> void:
	_tap("open_world_map")
	await _frames(3)
	_expect(_menu._page == _page and paused and not _hud.visible, "the button opens the map and stops the world")
	_expect(root.disable_3d, "the hidden world is not drawn")
	await _settle(0.4)
	_expect(_page.board.has_focus(), "the map takes the keys")
	var here := _page.board.view.to_screen(MapLand.place_of(_player.global_position))
	_expect(here.distance_to(_page.board.view.frame.get_center()) < 3.0, "it opens at the player")
	var before := _page.board.view.middle
	_send("move_right", true)
	await _settle(0.2)
	_send("move_right", false)
	_expect(_page.board.view.middle.x > before.x and _page.board._uses_cross, "keys move it")
	_tap("camera_reset")
	await _settle(0.8)
	_expect(_page.board.view.middle.distance_to(before) < 1.0, "a key brings the player back")
	var scale := _page.board.view.scale
	_page.board.zoom(1.5, _page.board.view.frame.get_center())
	await _settle(0.8)
	_expect(is_equal_approx(snappedf(_page.board.view.scale / scale, 0.01), 1.5), "the wheel zooms softly to its step")
	var pointer := InputEventMouseButton.new()
	pointer.button_index = MOUSE_BUTTON_LEFT
	pointer.pressed = true
	pointer.position = Vector2(900.0, 400.0)
	_page.board._on_mouse(pointer)
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(960.0, 400.0)
	drag.relative = Vector2(60.0, 0.0)
	before = _page.board.view.middle
	_page.board._gui_input(drag)
	pointer.pressed = false
	pointer.position = drag.position
	_page.board._on_mouse(pointer)
	_expect(_page.board.view.middle.x < before.x and not _page.is_card_open(), "dragging moves the map and chooses nothing")
	_tap("menu_previous")
	_expect(root.gui_get_focus_owner() == _page._filters[0], "a button reaches the legend")
	_tap("ui_down")
	_expect(root.gui_get_focus_owner() == _page._filters[1], "down goes on in it")
	_tap("ui_accept")
	_expect(&"summits" in _atlas.journal.hidden, "a group is switched off")
	_expect(not _page.board._marks.any(func(mark: MapMark) -> bool: return mark.kind == &"summit"), "and leaves the map")
	_tap("ui_accept")
	_expect(not &"summits" in _atlas.journal.hidden, "and on again")
	_tap("ui_cancel")
	_expect(_page.board.has_focus() and _menu._page == _page, "cancel leaves the legend first")
	_tap("ui_cancel")
	_expect(not _menu.is_open() and not paused and _hud.visible and not root.disable_3d, "and then the map")
	_menu.open_pause()
	_menu._page.chosen.emit(&"map")
	_expect(_menu._page == _page, "the pause page leads to the map")
	_tap("open_world_map")
	_expect(_menu._page == _menu._pause and not root.disable_3d, "its own button goes back there")
	_menu.resume()


func _test_pins() -> void:
	_menu.open_map()
	await _frames(20)
	var place := MapLand.place_of(_player.global_position) + Vector2(60.0, -40.0)
	_page._on_touched(null, place)
	_expect(_page.is_card_open() and _page._card[0].has_focus(), "touching ground opens its card")
	_tap("ui_accept")
	await _frames(2)
	_expect(_atlas.journal.pins.size() == 1 and _page._card_mark == _atlas.journal.pins[0], "a pin is placed and its card opens")
	var pin := _atlas.journal.pins[0]
	_expect(pin.place().distance_to(place) < 0.01 and absf(pin.point.y - _player.ground_height_at(pin.point)) < 0.1, "it stands on the ground")
	var title := _page._card[1] as MapName
	title.grab_focus()
	_expect(_page.is_typing(), "its name can be typed")
	title.text = "My Camp"
	title.text_changed.emit(title.text)
	_tap("open_world_map")
	_expect(_menu._page == _page and pin.title == "My Camp", "letters do not close the map")
	(_page._card[2] as SlantChoice).turn(1)
	(_page._card[3] as SlantChoice).turn(1)
	_expect(pin.shape == 1 and pin.tint == 1, "shape and colour change")
	_page._card[0].grab_focus()
	_tap("ui_accept")
	await _frames(2)
	_expect(_atlas.target() == pin and not _page.is_card_open(), "it becomes the target")
	_page._on_touched(pin, pin.place())
	_expect((_page._card[0] as SlantButton)._label == "CLEAR TARGET", "the card knows the target")
	_tap("ui_cancel")
	_expect(not _page.is_card_open() and _menu._page == _page, "cancel closes the card first")
	_page._on_touched(pin, pin.place())
	(_page._card[4] as SlantButton).pressed.emit()
	_expect(_atlas.journal.pins.is_empty() and _atlas.target() == null, "deleting takes pin and target away")
	_page._on_pin_wanted(_atlas.land.world.position)
	_expect(_atlas.journal.pins.is_empty(), "no pin stands behind the walls")
	_menu.resume()


func _test_gamepad() -> void:
	var button := InputGlyph.event_for(&"open_world_map", true) as InputEventJoypadButton
	_expect(button != null and button.button_index == JOY_BUTTON_BACK, "the map has a gamepad button")
	for action in InputMap.get_actions():
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton and event.button_index == JOY_BUTTON_BACK:
				_expect(action == &"open_world_map", "which nothing else uses, %s" % action)
	InputGlyph.is_gamepad = true
	_menu.open_map()
	await _frames(20)
	_expect(_page.board._uses_cross, "a cross stands in for the pointer")
	for hint in _page.hints():
		_expect(InputGlyph.draw_row(null, Vector2.ZERO, hint[0], 26.0, true) > 0.0, "%s has a button" % hint[1])
	var scale := _page.board.view.scale
	_send("map_zoom_out", true)
	await _settle(0.3)
	_send("map_zoom_out", false)
	_expect(_page.board.view.scale < scale, "a trigger zooms")
	var start := _place(&"start")
	_page.board.view.middle = start.place() + Vector2(12.0, 0.0) / _page.board.view.scale
	await _settle(0.6)
	_expect(_page.board.view.middle.distance_to(start.place()) < 2.0, "the cross settles on a mark")
	_tap("ui_accept")
	_expect(_page._card_mark == start, "accept opens its card")
	_expect((_page._card[0] as SlantButton)._label == "TRAVEL", "a found place offers travel")
	_tap("ui_cancel")
	_tap("interact")
	_expect(_atlas.journal.pins.size() == 1, "a button places a pin at the cross")
	_atlas.journal.remove_pin(_atlas.journal.pins[0])
	_tap("ui_cancel")
	_tap("ui_cancel")
	InputGlyph.is_gamepad = false
	_expect(not _menu.is_open(), "the same buttons lead out")


func _test_sizes() -> void:
	_menu.open_map()
	for window_size in SIZES:
		for scale: float in [0.8, 1.0, 1.2]:
			root.size = window_size
			root.content_scale_factor = scale
			await _frames(2)
			var label := "%dx%d at %d%%" % [window_size.x, window_size.y, roundi(scale * 100.0)]
			var foot := _page.size.y - MenuPage.FOOT - 12.0
			var panel := _page.panel_box()
			var above := _page._word.position.y + _page._word.size.y
			_expect(above < panel.position.y + 68.0, "the headline clears the words below, %s" % label)
			for filter in _page._filters:
				var box := filter.get_rect()
				_expect(box.position.y >= panel.position.y + MapPage.FILTERS and box.end.y < foot, "%s has room, %s" % [filter.name, label])
				_expect(panel.encloses(box), "%s stays on the plate, %s" % [filter.name, label])
			_atlas.journal.pins.clear()
			_page._on_pin_wanted(MapLand.place_of(_player.global_position))
			var card := _page.card_box()
			_expect(card.position.y >= 0.0 and card.end.y <= foot and card.end.x <= _page.size.x, "the largest card fits, %s" % label)
			_expect(card.position.x > panel.end.x, "and clears the legend, %s" % label)
			for row in _page._card:
				_expect(card.encloses(row.get_rect()), "%s stays in the card, %s" % [row.name, label])
			_page._close_card()
			_expect(_page.hint_box().end.x < _page.size.x - 290.0, "the hints clear the measure, %s" % label)
	_atlas.journal.pins.clear()
	root.size = Vector2i(1600, 900)
	root.content_scale_factor = 1.0
	_menu.resume()


# --- In the world -----------------------------------------------------------------


func _test_minimap() -> void:
	var small := _hud._minimap
	_player.velocity = Vector3.ZERO
	_hud._rest_left = 5.0
	await _settle(0.4)
	_expect(small.is_visible_in_tree() and not _hud._compass.visible, "the small map takes the place of the compass")
	var names := ["Fallen District", "Sector 07"]
	for look: String in AreaTracker.NAMES["green"]:
		names.append("%s Coast" % look)
	for land: Dictionary in AreaTracker.NAMES.values():
		names.append_array(land.values())
	for name: String in names:
		_expect(UiStyle.text_width(name.to_upper(), UiStyle.SMALL) + UiStyle.text_width("9.9 KM", UiStyle.SMALL) + 16.0 <= HudMinimap.EXTENT.x, "%s has room under the small map, with the distance" % name)
		_expect(UiStyle.text_width(name.to_upper(), UiStyle.TEXT) <= MapPage.PANEL.x - UiStyle.INSET * 2.0, "%s has room on the legend" % name)
	for place: Dictionary in WorldPlaces.read().places:
		_expect(str(place["title"]).length() <= 16, "%s is a short name" % place["title"])
	small.mode = HudMinimap.Mode.TURNING
	small._here = Vector2.ZERO
	small._heading = PI * 0.5
	_expect(small._on_plate(Vector2(10.0, 0.0)).distance_to(HudMinimap.PLATE.size * 0.5 + Vector2(0.0, -10.0 * HudMinimap.SCALE)) < 0.01, "looking east puts the east on top")
	small.mode = HudMinimap.Mode.NORTH_UP
	_expect(small._on_plate(Vector2(0.0, -10.0)).distance_to(HudMinimap.PLATE.size * 0.5 + Vector2(0.0, -10.0 * HudMinimap.SCALE)) < 0.01, "or north stays there")
	var enemy := (load("res://scenes/combat/training_sentinel.tscn") as PackedScene).instantiate() as TrainingSentinel
	enemy.is_passive = true
	enemy.position = _player.position + Vector3(6.0, 0.5, 0.0)
	_player.get_parent().add_child(enemy)
	await _settle(0.2)
	_expect(enemy in _atlas.enemies_near(), "enemies nearby are known")
	_expect(not enemy in _atlas.enemies_near(0.5), "far ones are not")
	enemy.queue_free()
	_menu.settings.minimap = HudMinimap.Mode.OFF
	_menu._apply_settings()
	_hud._rest_left = 5.0
	await _settle(0.6)
	_expect(not small.visible, "the setting switches it off")
	_hud._banner.visible = false
	_hud._fight_left = 0.0
	_hud._rest_left = 5.0
	await _settle(0.2)
	_expect(_hud._compass.is_visible_in_tree(), "and the compass returns")
	_menu.settings.minimap = HudMinimap.Mode.TURNING
	_menu._apply_settings()


## Names of wide areas stay off the signs and inside the picture.
func _test_area_names() -> void:
	var board := _page.board
	var middle := board.size * 0.5
	var extent := Vector2(200.0, 27.0)
	board._taken.clear()
	board._icons.assign([Rect2(middle, Vector2.ZERO).grow(20.0)])
	var box := board._find_area_room(middle, extent)
	_expect(box.has_area() and not box.intersects(board._icons[0]), "a name makes room for a sign")
	_expect(not board._find_area_room(Vector2(40.0, middle.y), extent).has_area(), "a name that would be cut off waits")


func _test_guide() -> void:
	var guide := _hud._guide
	guide.size = Vector2(1600.0, 900.0)
	var camera := root.get_camera_3d()
	var ahead := -camera.global_basis.z
	ahead.y = 0.0
	for way: float in [0.0, 0.6, 1.6, 3.1, -1.6]:
		var pin := _atlas.journal.add_pin(_player.global_position + ahead.normalized().rotated(Vector3.UP, way) * 150.0)
		_atlas.aim_for(pin)
		guide.update(0.5, 1.0)
		_expect(guide.visible and Rect2(Vector2.ZERO, guide.size).has_point(guide._at), "the sign stays on the screen")
		if way == 0.0:
			_expect(not guide._is_outside, "ahead it stands at its place")
		if absf(way) > 1.0:
			_expect(guide._is_outside, "behind it stands at the edge")
		if absf(way) == 1.6:
			_expect(signf(guide._at.x - 800.0) == -signf(way), "on the right side")
		_atlas.journal.remove_pin(pin)
	guide.update(0.5, 1.0)
	_expect(not guide.visible, "without a target it is gone")
	var near := _atlas.journal.add_pin(_player.global_position + Vector3(2.0, 0.0, 0.0))
	_atlas.aim_for(near)
	_atlas.look_around()
	_expect(_atlas.target() == null and near in _atlas.journal.pins, "a reached target is done, and its pin stays")
	_atlas.journal.remove_pin(near)


func _test_landings() -> void:
	await physics_frame
	for mark in _atlas.places:
		var spot := FastTravel.landing_for(_player, mark, _atlas.land.limit.grow(-6.0))
		_expect(spot.is_finite(), "%s has a landing" % mark.title)
		if not spot.is_finite():
			continue
		_expect(absf(spot.y - _player.ground_height_at(spot)) < 1.1, "%s: on the ground" % mark.title)
		_expect(WaterSurface.highest_level_at(self, spot) < spot.y, "%s: dry" % mark.title)
		_expect(_atlas.land.limit.has_point(MapLand.place_of(spot)), "%s: inside the walls" % mark.title)
		if mark.kind == &"fall":
			_expect(absf(spot.y - mark.point.y) < FastTravel.LEVEL + 0.1, "%s: at its foot" % mark.title)


func _test_travel() -> void:
	var combat := _player.get_node(^"Combat") as PlayerCombat
	_expect(FastTravel.refusal(_player, true) != "", "nobody travels out of a fight")
	combat.action = PlayerCombat.Action.DOWN
	_expect(FastTravel.refusal(_player, false) != "", "nor lying down")
	combat._stop_action()
	_player.global_position += Vector3.UP * 30.0
	for _frame in range(3):
		await physics_frame
	_expect(FastTravel.refusal(_player, false) != "", "nor falling")
	for _frame in range(240):
		await physics_frame
	_expect(FastTravel.refusal(_player, false) == "", "but standing she may")
	var goal := _place(&"summit")
	_menu.open_map()
	await _frames(20)
	_hud._fight_left = 5.0
	_menu._travel(goal)
	_expect(_menu._page == _page and _page._note_left > 0.0, "the map says why not")
	_hud._fight_left = 0.0
	_menu._travel(goal)
	_expect(_menu._wipe.is_busy(), "the wipe covers the journey")
	var waited := 0
	while _menu._wipe.is_busy() and waited < 900:
		waited += 1
		await process_frame
	_expect(waited < 900 and not paused and not _menu.is_open() and _hud.visible, "the game goes on")
	_expect(_player.is_on_floor() and _player.is_physics_processing(), "she stands when the wipe opens")
	_expect(MapLand.place_of(_player.global_position).distance_to(goal.place()) < 40.0, "she is there")
	_expect(not root.disable_3d, "the world is drawn again")
	# Ground that never comes brings her home.
	var home := _player.global_position
	var is_there := await FastTravel.move(_player, Vector3(90000.0, 900.0, 90000.0), Vector3.ZERO)
	_expect(not is_there and _player.global_position.distance_to(home) < 2.0, "without ground she returns")

extends SceneTree
## Headless checks of breaking stones, area dust, area names, settings, and the menu.

const PLAYER_SCENE := "res://scenes/player/player.tscn"
const WORLD_SCENE := "res://scenes/world/world.tscn"
const SETTINGS_FILE := "user://test_settings.cfg"
## Milliseconds that the cutting of a stone may take on a busy machine.
const CUTTING_TIME := 20000

var _assertion_count := 0
var _failure_count := 0
var _player: PlayerController
var _combat: PlayerCombat


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_ground_kinds()
	_test_area_names()
	_test_toughness()
	_test_cuts()
	_test_settings()
	await _build_arena()
	_test_stone_rules()
	await _test_blade_breaks_stone()
	await _test_low_stone()
	await _test_outcrop_only_chips()
	await _test_mesh_as_parent()
	await _test_buried_rubble()
	await _test_bullets()
	await _test_slam_breaks_stones()
	await _test_chunks_rest()
	await _test_shot_on_the_screen()
	await _test_low_health_follows()
	_test_dust_pool()
	await _test_world()
	print("World effects tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame


func _press(action: String, is_down: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = is_down
	event.strength = 1.0 if is_down else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _test_ground_kinds() -> void:
	var kinds := GroundKind.Kind
	_expect(GroundKind.of_texture(Vector3(3, 0, 0.2)) == kinds.SNOW, "the base layer wins below half")
	_expect(GroundKind.of_texture(Vector3(0, 4, 0.8)) == kinds.SAND, "the overlay wins above half")
	_expect(GroundKind.of_texture(Vector3(NAN, NAN, NAN)) == kinds.SOIL, "outside the terrain is plain soil")
	_expect(GroundKind.of_texture(Vector3(9, 0, 0)) == kinds.SOIL, "an unknown layer is plain soil")
	var recipes := DustRecipe.all()
	_expect(recipes.size() == kinds.size(), "every kind of ground has its dust")
	var looks := {}
	for recipe in recipes:
		_expect(recipe.bit_mesh != null and recipe.puff_material != null, "a recipe is complete")
		looks["%s %s %s" % [recipe.puff_color, recipe.puff_life, recipe.bit_drift]] = true
	_expect(looks.size() == recipes.size(), "no two kinds of dust are alike")


func _test_area_names() -> void:
	_expect(AreaTracker.land_name(Vector3(131, 0, 146)) == "Skybell Meadow", "the start lies in the Skybell Meadow")
	_expect(AreaTracker.kind_at(self, Vector3(-211, 0, -1406)) == AreaTracker.SNOWFIELDS, "snow makes the snowfields")
	_expect(AreaTracker.kind_at(self, Vector3(1434, 0, 1583)) == AreaTracker.DESERT, "sand inland is desert")
	_expect(AreaTracker.land_name(Vector3(-211, 0, -1406)) != AreaTracker.land_name(Vector3(1081, 0, 639)), "two snowfields have two names")


func _test_toughness() -> void:
	_expect(StoneBreaker.toughness_for(0.5) <= 1.0, "a pebble breaks at the first touch")
	var boulder := StoneBreaker.toughness_for(2.2)
	_expect(boulder > 42.0 and boulder < 200.0, "a boulder takes a few blows")
	_expect(is_inf(StoneBreaker.toughness_for(9.0)), "a great outcrop never breaks")


func _test_cuts() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(2, 2, 2)
	var solid := MeshSolid.of(box)
	var corners := solid.points.size()
	var halves := solid.cut(Plane(Vector3.UP, 0.5))
	_expect(is_equal_approx(halves[0].bounds.size.y, 0.5), "the upper part is as high as the cut")
	_expect(is_equal_approx(halves[1].bounds.size.y, 1.5), "the lower part is the rest")
	_expect(is_equal_approx(_volume(halves[0]), 2.0), "the upper part is closed")
	_expect(is_equal_approx(_volume(halves[1]), 6.0), "the lower part is closed")
	_expect(solid.points.size() == corners, "a cut leaves its source as it was")
	_expect(solid.cut(Plane(Vector3.UP, 5.0))[0].is_empty(), "a plane beside the solid cuts nothing off")
	var pieces := solid.shatter(Vector3.ONE, 9)
	var total := 0.0
	for piece in pieces:
		total += _volume(piece)
	_expect(pieces.size() == 9 and absf(total - 8.0) < 0.01, "the pieces together are the whole stone")


## Right only for a closed solid whose sides all face outwards.
func _volume(solid: MeshSolid) -> float:
	var corners := solid.faces()
	var total := 0.0
	for at in range(0, corners.size(), 3):
		total -= corners[at].dot(corners[at + 1].cross(corners[at + 2])) / 6.0
	return total


func _test_settings() -> void:
	var settings := GameSettings.new()
	settings.look_scale = 1.75
	settings.volume = 0.4
	settings.shake = 0.0
	_expect(settings.save(SETTINGS_FILE) == OK, "settings are written")
	var again := GameSettings.new()
	again.restore(SETTINGS_FILE)
	_expect(is_equal_approx(again.look_scale, 1.75), "the mouse setting comes back")
	_expect(is_equal_approx(again.volume, 0.4) and again.shake == 0.0, "volume and shake come back")
	var broken := ConfigFile.new()
	broken.set_value("settings", "volume", "loud")
	broken.set_value("settings", "look_scale", 900.0)
	broken.save(SETTINGS_FILE)
	var safe := GameSettings.new()
	safe.restore(SETTINGS_FILE)
	_expect(safe.volume == 1.0 and safe.look_scale == 3.0, "damaged settings are put right")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_FILE))


func _build_arena() -> void:
	var ground := _stone(Vector3(400, 1, 400), Vector3(0, -0.5, 0))
	ground.remove_from_group(StoneBreaker.STONE_GROUP)
	ground.add_to_group(GroundKind.CONCRETE_GROUP)
	var spawn := Marker3D.new()
	spawn.name = "PlayerSpawnPoint"
	root.add_child(spawn)
	_player = (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	root.add_child(_player)
	_combat = _player.get_node(^"Combat") as PlayerCombat
	# These tests need every weapon, not only those of the first character.
	_combat.weapons = (_player.get_node(^"Party") as Party).arsenal
	await _wait(8)


## A box of stone the way a city's rubble is made: a body in the group, with a mesh child.
func _stone(size: Vector3, place: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.add_to_group(StoneBreaker.STONE_GROUP)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = size
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	(mesh.mesh as BoxMesh).size = size
	body.add_child(shape)
	body.add_child(mesh)
	root.add_child(body)
	body.global_position = place
	return body


func _reset(weapon: int) -> void:
	_combat.gunplay.interrupt()
	_combat._stop_action()
	_combat.equip(weapon)
	_combat._command = &""
	_combat._combo_left = 0.0
	_combat._combo_index = 0
	_player.velocity = Vector3.ZERO
	_player.global_position = Vector3(0, 0.05, 0)
	_player.get_node(^"VisualRoot").rotation.y = 0.0
	await _wait(20)


func _attack(command: StringName, frames: int = 90) -> void:
	_combat.request(command)
	await _wait(frames)
	await _finish_cuts()


## Stones are cut on other threads and take real time, while a headless run hurries through
## its frames: a second of the game can be over before the first piece is ready.
func _finish_cuts() -> void:
	var cuts := StoneBreaker.of(_player)._cuts
	var latest := Time.get_ticks_msec() + CUTTING_TIME
	while not cuts._jobs.is_empty() and Time.get_ticks_msec() < latest:
		await process_frame


func _test_stone_rules() -> void:
	var rubble := _stone(Vector3.ONE, Vector3(30, 0.5, 30))
	_expect(StoneBreaker.is_stone(rubble), "a body in the group is a stone")
	rubble.remove_from_group(StoneBreaker.STONE_GROUP)
	_expect(not StoneBreaker.is_stone(rubble), "any other body is not")
	var props := Node3D.new()
	props.name = "PropsRoot"
	root.add_child(props)
	rubble.name = "Rock001"
	rubble.reparent(props)
	_expect(StoneBreaker.is_stone(rubble), "a region's rock is a stone by its name and place")
	_expect(not StoneBreaker.is_stone(null), "nothing is not a stone")
	rubble.add_to_group(GroundKind.CONCRETE_GROUP)
	var kind := GroundKind.of_surface(self, rubble, rubble.global_position)
	_expect(kind == GroundKind.Kind.CONCRETE, "the concrete group decides the dust")
	props.free()


func _test_blade_breaks_stone() -> void:
	await _reset(0)
	var stone := _stone(Vector3(1.6, 1.6, 1.0), Vector3(0, 0.8, -1.5))
	stone.set_meta(StoneBreaker.TOUGHNESS_META, 60.0)
	stone.set_meta(StoneBreaker.COLOR_META, Color.RED)
	await _attack(&"attack")
	var mesh := stone.get_child(1) as MeshInstance3D
	var breaker := StoneBreaker.of(_player)
	_expect(stone.visible and stone.collision_layer == 1, "one light cut does not break it")
	_expect(mesh.material_overlay != null, "the cut leaves a crack")
	_expect(breaker._wounds[stone.get_instance_id()].color == Color.RED, "metadata gives the colour")
	await _attack(&"attack")
	await _attack(&"attack")
	_expect(not stone.visible and stone.collision_layer == 0, "more cuts shatter it and free the way")
	_expect(not breaker._wounds.has(stone.get_instance_id()), "a broken stone is forgotten")
	var flying := breaker._chunks._chunks.filter(func(chunk: StoneChunks.Chunk) -> bool: return chunk.left > 0.0)
	_expect(flying.size() >= StoneChunks.FEWEST, "pieces are left behind")
	stone.free()


func _test_low_stone() -> void:
	await _reset(0)
	var pebble := _stone(Vector3(0.5, 0.25, 0.5), Vector3(0, 0.12, -1.3))
	await _attack(&"attack")
	_expect(not pebble.visible, "a cut also sweeps up a pebble on the ground")
	pebble.free()


func _test_outcrop_only_chips() -> void:
	await _reset(1)
	var outcrop := _stone(Vector3(12, 9, 9), Vector3(0, 4.0, -6.0))
	for _cut in range(8):
		await _attack(&"attack", 40)
	_expect(outcrop.visible and outcrop.collision_layer == 1, "a great outcrop stands")
	var wound: StoneBreaker.Wound = StoneBreaker.of(_player)._wounds.get(outcrop.get_instance_id())
	_expect(wound != null and wound.damage > 0.0, "but it is chipped")
	_expect(wound != null and wound.marks.size() <= StoneBreaker.MOST_CRACKS, "its cracks stay few")
	outcrop.free()


func _test_mesh_as_parent() -> void:
	await _reset(0)
	var stone := _stone(Vector3(1.0, 1.6, 0.8), Vector3(0, 0.8, -1.4))
	var mesh := stone.get_child(1) as MeshInstance3D
	stone.remove_child(mesh)
	root.add_child(mesh)
	mesh.global_position = stone.global_position
	stone.reparent(mesh)
	stone.set_meta(StoneBreaker.TOUGHNESS_META, 1.0)
	await _attack(&"attack")
	_expect(not mesh.visible and stone.collision_layer == 0, "a mesh above its body breaks too")
	mesh.free()


func _test_buried_rubble() -> void:
	await _wait(300)
	await _reset(1)
	# The arena's floor is at 0: most of this stone lies inside it, as city rubble does.
	var stone := _stone(Vector3(1.4, 1.4, 1.4), Vector3(0, -0.2, -1.5))
	stone.add_to_group(GroundKind.CONCRETE_GROUP)
	stone.set_meta(StoneBreaker.TOUGHNESS_META, 1.0)
	await _attack(&"attack", 100)
	_expect(not stone.visible, "half buried rubble breaks")
	var pieces := 0
	for chunk in StoneBreaker.of(_player)._chunks._chunks:
		if chunk.left > 0.0:
			pieces += 1
			_expect(chunk.body.global_position.y > 0.0, "its pieces rest on the pavement")
	_expect(pieces >= StoneChunks.FEWEST, "its pieces are still there to see")
	stone.free()


func _test_bullets() -> void:
	for index: int in [2, 3]:
		await _reset(index)
		var stone := _stone(Vector3(2.4, 3.0, 0.8), Vector3(0, 1.5, -5.0))
		stone.set_meta(StoneBreaker.TOUGHNESS_META, 30.0)
		var shots := 0
		while stone.visible and shots < 12:
			shots += 1
			await _attack(&"attack", 1)
			_combat._was_trigger_pulled = true
			await _wait(30)
			await _finish_cuts()
		_expect(not stone.visible and shots > 1, "bullets break a stone, but not the first one")
		stone.free()


func _test_slam_breaks_stones() -> void:
	await _reset(1)
	var stones: Array[StaticBody3D] = []
	for side: float in [-1.0, 1.0]:
		stones.append(_stone(Vector3.ONE, Vector3(side, 0.4, -1.4)))
	_player.global_position.y = 5.0
	await _wait(2)
	await _attack(&"heavy", 150)
	for stone in stones:
		_expect(not stone.visible, "a falling attack breaks the stones around it")
		stone.free()


func _test_chunks_rest() -> void:
	await _wait(300)
	var chunks := StoneBreaker.of(_player)._chunks
	_expect(chunks.get_child_count() == StoneChunks.POOL, "pieces come from a fixed pool")
	for chunk in chunks._chunks:
		if chunk.left > 0.0 or chunk.body.visible:
			_expect(false, "every piece goes away in time")
			return
	_expect(not chunks.is_physics_processing(), "a pool at rest costs nothing")


## The beat at the edges belongs to whoever is fighting now.
func _test_low_health_follows() -> void:
	await _reset(-1)
	var party := _player.get_node(^"Party") as Party
	var screen := CombatEffects.of(_player).overlay
	var first := party.active
	var hurt := (first + 1) % party.members.size()
	while not party._is_ready[hurt]:
		await process_frame
	# Little enough that she is still low after what heals her during the test.
	party._health[hurt] = HudVitals.LOW * 0.2
	await _wait(30)
	_expect(screen._low == 0.0, "a wounded friend who waits does not beat on the screen")
	party.switch_to(hurt)
	await _wait(30)
	_expect(party.active == hurt and screen._low == 1.0 and screen._edges.visible, "her low health shows as she comes in")
	party.switch_to(first)
	await _wait(30)
	_expect(party.active == first and screen._low == 0.0, "and leaves with her")


## The scope's dark tube would hide the spikes at the edges.
func _test_shot_on_the_screen() -> void:
	await _wait(80)
	var screen := CombatEffects.of(_player).overlay
	var rig := _combat.camera_rig
	var sniper := _combat.weapons[4]
	rig._scope_blend = 1.0
	_combat._effects.show_shot(Vector3.FORWARD, sniper)
	_expect(screen._left <= 0.0, "a shot in the scope leaves the edges alone")
	rig._scope_blend = 0.0
	_combat._effects.show_shot(Vector3.FORWARD, sniper)
	_expect(screen._left > 0.0, "a shot from the hip marks them")
	await _wait(80)


func _test_dust_pool() -> void:
	var dust := GroundDust.of(_player)
	var emitters := dust.get_child_count()
	for index in range(120):
		dust.burst(index % 7 as GroundKind.Kind, Vector3.ZERO, Vector3.UP, Vector3.UP, 3.0, 500)
	_expect(dust.get_child_count() == emitters, "dust comes from a fixed pool")
	for emitter: CPUParticles3D in dust.get_children():
		_expect(emitter.amount <= GroundDust.MOST_BITS, "one burst stays small")
	var water := WaterSurface.new()
	water.radius = 5.0
	root.add_child(water)
	water.global_position = Vector3(50, 0.5, 50)
	_expect(not dust.stir_below(Vector3(50, 1, 50), Vector3.UP, 1.0, 5), "there is no dust under water")
	_expect(dust.stir_below(Vector3(60, 1, 50), Vector3.UP, 1.0, 5), "there is dust beside it")
	_expect(not dust.stir_below(Vector3(60, 9, 50), Vector3.UP, 1.0, 5), "there is no dust in the air")
	water.free()


func _test_world() -> void:
	for node in root.get_children():
		if node is Node3D:
			node.free()
	var world := (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(world)
	current_scene = world
	await _wait(60)
	var menu := world.get_node(^"GameMenu") as GameMenu
	var player := world.get_node(^"Actors/Player") as PlayerController
	var combat := player.get_node(^"Combat") as PlayerCombat
	_expect(not GameMenu.is_launched(world), "a script run is not a launched game")
	_expect(not menu.is_open() and not paused, "tests control the player at once")
	_expect((world.get_node(^"AreaTracker") as AreaTracker).area == "Skybell Meadow", "the game starts in the meadow")
	var kind := GroundKind.of_terrain(self, player.global_position)
	_expect(kind == GroundKind.Kind.GRASS, "the spawn point stands on grass")

	_press("primary_action", true)
	_press("primary_action", false)
	combat._is_trigger_held = true
	_press("pause_game", true)
	_press("pause_game", false)
	await process_frame
	_expect(menu.is_open() and paused, "the pause action opens the menu")
	_expect(not combat._is_trigger_held, "a pause lets go of the trigger")
	_expect(not player.get_node(^"CombatHud").visible, "the menu replaces the interface")
	_expect(root.gui_get_focus_owner() is SlantButton, "an entry is chosen for keys and gamepad")
	for _step in range(3):
		_press("ui_down", true)
		_press("ui_down", false)
	_press("ui_accept", true)
	_press("ui_accept", false)
	await process_frame
	_expect(menu._page == menu._controls, "down and accept open the controls")
	_press("ui_cancel", true)
	_press("ui_cancel", false)
	_expect(menu._page == menu._pause, "cancel goes back")
	_press("pause_game", true)
	_press("pause_game", false)
	_expect(not menu.is_open() and not paused, "the pause action resumes")

	await _test_trees(world, player)

	var city := Node3D.new()
	city.add_to_group(AreaTracker.CITY_GROUP)
	city.set_meta(&"radius", 40.0)
	city.set_meta(&"area_name", "Old Quarter")
	world.add_child(city)
	city.global_position = player.global_position
	await _wait(90)
	_expect((world.get_node(^"AreaTracker") as AreaTracker).area == "Old Quarter", "a city names itself")
	_expect((world.get_node(^"AreaAir") as AreaAir)._target_ash == 1.0, "ash drifts over a city")


func _test_trees(world: Node, player: PlayerController) -> void:
	var feller := TreeFeller.of(player)
	var colliders := world.find_child("TreeColliders", true, false) as TreeColliders
	_expect(is_inf(TreeFeller.toughness_for(3.4, false)), "the great tree is never felled")
	for height: float in [0.6, 1.5]:
		var body: CollisionObject3D
		var shape := -1
		var foot := Vector3.INF
		for cell: CollisionObject3D in colliders.get_children():
			for index in range(cell.get_shape_owners().size()):
				var spot := TreeFeller.foot_of(cell, index)
				var is_new := not feller._trees.has(spot) and spot.distance_to(player.global_position) < 90.0
				if is_new and not cell.is_shape_owner_disabled(cell.shape_find_owner(index)):
					body = cell
					shape = index
					foot = spot
		var point := foot + Vector3(0.0, height, 0.3)
		var first := feller.strike(body, shape, point, Vector3.BACK, Vector3.RIGHT, 20.0)
		_expect(first == TreeFeller.Result.CHIPPED, "one light blow does not fell a tree")
		var tree: TreeFeller.Trunk = feller._trees[foot]
		point.y = tree.foot.y + height
		_expect(tree.node.global_position.distance_to(foot) < 0.5, "the struck tree stands where it stood")
		var last := feller.strike(body, shape, point, Vector3.BACK, Vector3.RIGHT, 500.0)
		_expect(last == TreeFeller.Result.FELLED, "enough damage fells it")
		_expect(body.is_shape_owner_disabled(tree.shape_owner), "a felled trunk no longer blocks the way")
		_expect(is_equal_approx(tree.cut, height), "the trunk is cut where it was hit")
		_expect(tree.way.dot(Vector3.BACK) < 0.0, "it falls away from the blow")
		await _wait(400)
		_expect(tree.node == null and not feller.is_physics_processing(), "it breaks up and costs nothing more")

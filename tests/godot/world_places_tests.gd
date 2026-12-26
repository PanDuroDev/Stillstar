extends SceneTree
## Checks of the large world: its places and what others read from them, how evenly they are
## spread, the end of the world, the plants that come and go, and a walk through the house,
## the camps, and against the border.
## godot --headless --fixed-fps 60 --path . --script res://tests/godot/world_places_tests.gd

const WORLD_SCENE := "res://scenes/world/world.tscn"
## From docs/world_generation.md. A walker looks for something new every 150 to 250 m.
const MEAN_WAY := 110.0
const FARTHEST_WAY := 260.0
const KINDS := [&"city", &"camp", &"leader", &"house", &"viewpoint", &"island", &"world_tree", &"sky_island", &"landmark"]
const WALK_CELL := 16

var _assertions := 0
var _failures := 0
var _world: Node
var _player: PlayerController
var _data: Object
var _places: WorldPlaces


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_places = WorldPlaces.read()
	_test_entries()
	_test_climates()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	for _frame in range(30):
		await physics_frame
	# The walks through the camps need them empty; world_camps_tests.gd looks at who lives there.
	_world.get_node(^"Actors/WorldCamps").process_mode = Node.PROCESS_MODE_DISABLED
	_player = _world.get_node(^"Actors/Player") as PlayerController
	_data = GroundKind.find_terrain(self).get("data")
	_test_spread()
	_test_ground()
	_test_names()
	_test_plants()
	_test_current()
	_test_sky_lands()
	_test_world_tree()
	await _test_house()
	await _test_door()
	_test_camp_data()
	_test_stronghold_stairs()
	await _test_camps()
	await _test_enemies_fit()
	await _test_border()
	print("World places tests: %d assertions, %d failures." % [_assertions, _failures])
	_world.queue_free()
	await process_frame
	quit(0 if _failures == 0 else 1)


## The floating lands carry their water and trees, and one of them the lamp that the story tells of.
func _test_sky_lands() -> void:
	var lands := _world.find_children("*", "SkyLand", true, false)
	var lamps := lands.filter(func(land: SkyLand) -> bool: return land.lamp_point().is_finite())
	_expect(lands.size() >= _places.of_kind(&"sky_island").size() * 3, "every sky island has lesser lands around it (%d)" % lands.size())
	_expect(lamps.size() == 1, "one lamp is lit in the sky (%d)" % lamps.size())
	for land: SkyLand in lands:
		var at := land.global_position
		var size := land.global_basis.get_scale().y
		_expect(land.get_node_or_null(^"Fall") != null and land.get_node_or_null(^"Pond") != null, "%s has water" % land.name)
		var foot := maxf(_height(at.x, at.z), LandscapeBuilder.SEA_LEVEL)
		_expect(at.y - land.drop * size > foot, "%s: its water ends in the air" % land.name)
	if lamps.size() == 1:
		var home: Vector3 = _places.of_kind(&"house")[0]["point"]
		var lamp: Vector3 = (lamps[0] as SkyLand).lamp_point()
		var space := _player.get_world_3d().direct_space_state
		var sight := PhysicsRayQueryParameters3D.create(lamp + (home - lamp).normalized() * 3.0, lamp + (home - lamp).normalized() * 90.0)
		_expect(space.intersect_ray(sight).is_empty(), "nothing on the island hides the lamp from the house")
		_expect(lamp.distance_to(home) < 450.0, "the lamp is near enough to be seen from the house")


## One can walk through the gate into the hollow of the World Tree.
func _test_world_tree() -> void:
	var tree := _world.find_children("WorldTree", "StaticBody3D", true, false)[0] as Node3D
	var space := _player.get_world_3d().direct_space_state
	var body := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.6
	capsule.height = 2.2
	body.shape = capsule
	var free := true
	for step in range(30):
		var spot := tree.global_transform * Vector3(0.0, 0.0, 33.0 - step)
		spot.y = maxf(_height(spot.x, spot.z), tree.global_position.y + 0.2) + 1.5
		body.transform.origin = spot
		for hit: Dictionary in space.intersect_shape(body):
			if hit["collider"] == tree:
				free = false
	_expect(free, "the way into the World Tree is free")


func _expect(condition: bool, description: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + description)


func _height(x: float, z: float) -> float:
	return _data.call("get_height", Vector3(x, 0.0, z))


func _test_entries() -> void:
	var ids := {}
	for place in _places.places:
		var id: String = place["id"]
		_expect(not ids.has(id), "%s is used once" % id)
		ids[id] = true
		_expect(place["kind"] in KINDS, "%s has a known kind" % id)
		_expect(not String(place["title"]).is_empty() and float(place["reach"]) > 0.0, "%s has a title and a reach" % id)
		if place["kind"] != &"sky_island":
			_expect(_places.has_point(place["point"]), "%s lies inside the border" % id)
	_expect(_places.of_kind(&"house").size() == 1 and _places.of_kind(&"leader").size() == 1 and _places.of_kind(&"city").size() == 2, "one house, one leader, two cities")
	_expect(_places.of_kind(&"camp").size() >= 16, "many camps")
	for camp in _places.of_kind(&"camp") + _places.of_kind(&"leader"):
		var points: PackedVector3Array = camp["points"]
		_expect(points.size() >= int(camp["strength"]), "%s has room for its enemies (%d of %d)" % [camp["id"], points.size(), camp["strength"]])


## Follows the ground from the house as a walker does, and asks for the nearest place there.
func _test_spread() -> void:
	var side := int(LandscapeBuilder.plan["size"]) / WALK_CELL
	var start := Vector2i(Vector2(131.0, 146.0) / WALK_CELL) + Vector2i.ONE * (side / 2)
	var ways: Array[Vector2i] = [start]
	var known := {start: true}
	var total := 0.0
	var farthest := 0.0
	var lonely := Vector3.ZERO
	while not ways.is_empty():
		var cell: Vector2i = ways.pop_back()
		var here := Vector3((cell.x - side / 2) * WALK_CELL, 0.0, (cell.y - side / 2) * WALK_CELL)
		here.y = _height(here.x, here.z)
		var nearest := INF
		# The plan also has the lakes and falls, which the map reads from their own nodes.
		for place: Dictionary in LandscapeBuilder.plan["places"]:
			nearest = minf(nearest, maxf(Vector2(place["x"] - here.x, place["z"] - here.z).length() - float(place["radius"]), 0.0))
		total += nearest
		if nearest > farthest:
			farthest = nearest
			lonely = here
		for way: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := cell + way
			var there := here + Vector3(way.x, 0.0, way.y) * WALK_CELL
			if known.has(next) or not _places.has_point(there):
				continue
			there.y = _height(there.x, there.z)
			if there.y > LandscapeBuilder.SEA_LEVEL and absf(there.y - here.y) < WALK_CELL * 0.9:
				known[next] = true
				ways.append(next)
	print("Nearest place: %.0f m on average, %.0f m at most, at %s, over %.1f km2" % [total / known.size(), farthest, lonely, known.size() * WALK_CELL * WALK_CELL / 1e6])
	_expect(known.size() * WALK_CELL * WALK_CELL > 9e6, "most of the land can be reached on foot")
	_expect(total / known.size() < MEAN_WAY, "something of interest is near on average")
	_expect(farthest < FARTHEST_WAY, "no lonely area")


## Snow, desert, and green land each lie in many quarters of the world, not in one.
func _test_climates() -> void:
	var quarters := {}
	for x in range(-1984, 2048, 32):
		for z in range(-1984, 2048, 32):
			var climate := ClimateField.strongest(ClimateField.shares(ClimateField.sample(Vector3(x, 0.0, z))))
			var quarter := Vector2i(floori(x / 1024.0), floori(z / 1024.0))
			if not quarters.has(climate):
				quarters[climate] = {}
			quarters[climate][quarter] = quarters[climate].get(quarter, 0) + 1
	for climate: ClimateField.Climate in ClimateField.Climate.values():
		var many: Array = (quarters[climate] as Dictionary).values().filter(func(cells: int) -> bool: return cells > 24)
		_expect(many.size() >= 7, "climate %d lies in many of the 16 quarters (%d)" % [climate, many.size()])


func _test_ground() -> void:
	for place in _places.places:
		var id: String = place["id"]
		var landing: Vector3 = place["landing"]
		if landing.is_finite():
			_expect(absf(_height(landing.x, landing.z) - landing.y) < 0.3, "%s has its landing on the ground" % id)
			_expect(WaterSurface.highest_level_at(self, landing) < landing.y + 0.2, "%s has a dry landing" % id)
		if place["kind"] in [&"camp", &"leader"]:
			for point: Vector3 in place["points"]:
				var above := point.y - _height(point.x, point.z)
				_expect(above > -0.2 and above < 5.6, "%s has its enemies on a floor (%.1f)" % [id, above])
	var home := _places.of_kind(&"house")[0]
	_expect(_player.global_position.distance_to(home["point"]) < 45.0, "the game begins beside the house")


func _test_names() -> void:
	var names := {}
	for district: Dictionary in LandscapeBuilder.plan["districts"]:
		var name := AreaTracker.land_name(Vector3(district["x"], 0.0, district["z"]))
		_expect(not name.is_empty(), "every district has a name")
		names[name] = true
	# Far apart, two may share a name: a short one is worth more than one of its own.
	_expect(names.size() >= 15, "separate areas have names of their own (%d)" % names.size())
	_expect(AreaTracker.kind_at(self, LandscapeBuilder.place_named("Sector 07").get("point", Vector3(88, 0, 1072))) == AreaTracker.CITY, "a far city is known from anywhere")


func _test_plants() -> void:
	var streamer := get_first_node_in_group(PlantStreamer.GROUP) as PlantStreamer
	streamer.set_process(false)
	streamer.fill(Vector3(131, 0, 146))
	var region: Object = _data.call("get_region", Vector2i.ZERO)
	_expect((region.get("instances") as Dictionary).has(0) and (region.get("instances") as Dictionary).has(1), "grass and trees stand at the start")
	streamer.fill(Vector3(1500, 0, 1500))
	_expect(not (region.get("instances") as Dictionary).has(0), "grass far away is let go")
	# A tile without a file, and one whose file is broken, leave bare ground and no error.
	var folder := streamer.folder
	streamer.folder = "res://resources/world"
	streamer.fill(Vector3(-1500, 0, 1500))
	_expect(streamer._tasks.is_empty(), "missing plant files are passed over")
	streamer._tasks[WorkerThreadPool.add_task(func() -> void: pass)] = [0, Vector2i(-6, 5), []]
	streamer.fill(Vector3(-1500, 0, 1500))
	_expect(streamer._tasks.is_empty(), "a tile that could not be read stays bare")
	streamer.folder = folder
	streamer.fill(Vector3(131, 0, 146))
	_expect((region.get("instances") as Dictionary).has(0), "the grass comes back")
	# After a jump the ground must not stay bare while trees far away are read.
	var own := root.get_camera_3d()
	var eye := Camera3D.new()
	_world.add_child(eye)
	eye.make_current()
	for spot: Vector3 in [Vector3(700, 60, 90), Vector3(-280, 60, 480)]:
		eye.global_position = spot
		streamer._process(0.0)
		var tile := Vector2i((Vector2(spot.x, spot.z) / streamer._tile_size).floor())
		_expect(streamer._layers.all(func(layer: PlantStreamer.Layer) -> bool: return layer.tiles.get(tile, false)), "trees and grass stand in the first picture after a jump to %s" % spot)
	own.make_current()
	eye.free()
	streamer.set_process(true)


func _test_current() -> void:
	var edge := _world.get_node(^"WorldEdge") as WorldEdge
	_expect(edge.current_at(Vector3(131, 0, 146)).length() < 0.01, "no current inland")
	var swim := _player.movement_config.swim_speed
	for spot: Vector3 in [Vector3(-2010, -6, 100), Vector3(300, -6, 1985)]:
		var push := edge.current_at(spot)
		_expect(push.length() > swim * 1.3 and push.dot(Vector3(spot.x, 0, spot.z)) < 0.0, "the sea turns swimmers back at %s (%.1f m/s)" % [spot, push.length()])


func _put(at: Vector3) -> void:
	FastTravel._place(_player, at, at + Vector3.FORWARD * 10.0)
	_player.velocity = Vector3.ZERO
	_player.global_position = at
	# Collision is built around the camera, which needs a moment to arrive.
	for _frame in range(20):
		await physics_frame
		_player.global_position = at
		_player.velocity = Vector3.ZERO
	(_world.find_child("TreeColliders", true, false) as TreeColliders).build_around(at)


## Walks towards a point as a player does, and returns how near she came.
func _walk(to: Vector3, seconds: float, run := false, jump := false) -> float:
	var nearest := INF
	for frame in range(int(seconds * 60.0)):
		var rig := _player.get_node(^"CameraRig") as ThirdPersonCameraRig
		var way := (to - _player.global_position).slide(Vector3.UP)
		nearest = minf(nearest, way.length())
		if way.length() < 0.5:
			break
		var local := rig.get_view_basis().inverse() * way.normalized()
		var flat := Vector2(local.x, local.z).normalized()
		_press("move_right", maxf(flat.x, 0.0))
		_press("move_left", maxf(-flat.x, 0.0))
		_press("move_backward", maxf(flat.y, 0.0))
		_press("move_forward", maxf(-flat.y, 0.0))
		_press("sprint", 1.0 if run else 0.0)
		_press("jump", 1.0 if jump and frame % 40 < 4 else 0.0)
		await physics_frame
	for action in ["move_right", "move_left", "move_backward", "move_forward", "sprint", "jump"]:
		_press(action, 0.0)
	return nearest


func _press(action: String, strength: float) -> void:
	if strength > 0.01:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _test_house() -> void:
	var home := _places.of_kind(&"house")[0]
	var house := _world.find_child("Home", true, false) as Node3D
	var inside := house.global_transform * Vector3(-1.6, 0.4, 1.9)
	await _put(home["landing"] + Vector3.UP * 0.1)
	_expect(await _walk(inside, 5.0) > 1.0, "a shut door keeps one out")
	_use_near_door()
	_expect(await _walk(inside, 6.0) < 0.6, "one can walk in through the front door")
	_expect(_player.global_position.y > house.global_position.y + 0.2, "she stands on the floor of the house")
	# The steps must carry her from a standstill anywhere on them, as when she has just knocked.
	var stuck: Array[float] = []
	for tenth in range(50, 66):
		var at := house.global_transform * Vector3(-1.6, 0.0, tenth * 0.1)
		at.y = house.global_position.y + 0.5
		await _put(at)
		if await _walk(inside, 3.0) > 0.6:
			stuck.append(tenth * 0.1)
	_expect(stuck.is_empty(), "she walks in from every spot on the steps, not from %s" % [stuck])
	var rig := _player.get_node(^"CameraRig") as ThirdPersonCameraRig
	_expect(rig.get_view_basis().determinant() > 0.5, "the camera keeps working inside")
	_expect(await _walk(house.global_transform * Vector3(3.6, 0.4, 1.6), 5.0) < 0.6, "there is room to walk inside")
	await _walk(house.global_transform * Vector3(4.4, 0.4, 1.6), 3.0)
	_use_near_door()
	_expect(await _walk(house.global_transform * Vector3(7.6, 0.4, 2.0), 5.0) < 0.6, "the side door leads to the terrace")


func _use_near_door() -> void:
	var door := WorldDoor.offered_to(_player)
	_expect(door != null and door.use(_player), "a door is offered at %s" % _player.global_position)


## The front door from both sides: away from her, never through her, and by itself for enemies.
func _test_door() -> void:
	var house := _world.find_child("Home", true, false) as Node3D
	var front := house.global_transform * Vector3(-1.6, 0.4, 4.1)
	var doors := get_nodes_in_group(WorldDoor.GROUP)
	doors.sort_custom(func(a: WorldDoor, b: WorldDoor) -> bool: return a.global_position.distance_to(front) < b.global_position.distance_to(front))
	var door := doors[0] as WorldDoor
	var uses: Array = []
	door.used.connect(func(by: Node3D, is_opening: bool, handle: Vector3) -> void: uses.append([by, is_opening, handle]))
	if door.is_open:
		door.shut()
		await _frames(90)
	for side: float in [1.0, -1.0]:
		await _put(door.to_global(Vector3(0.0, 0.05, side * 1.2)))
		_expect(door.use(_player), "she can open the door")
		var hinge := door.get_child(0) as Node3D
		await _frames(12)
		_expect(absf(door._swing) > 0.05 and absf(door._swing) < 1.0, "the door swings and does not jump")
		await _frames(60)
		_expect(door.to_local(hinge.to_global(Vector3.RIGHT)).z * side < -0.5, "the door opens away from her")
		await _put(door.to_global(Vector3(0.0, 0.05, 0.0)))
		_expect(not door.use(_player) and door.is_open, "it does not shut on her")
		await _put(door.to_global(Vector3(0.0, 0.05, side * 1.4)))
		_expect(door.use(_player), "she can shut it")
		await _frames(90)
		_expect(not door.is_open and is_zero_approx(door._swing), "the door is shut again")
		_expect(_player.global_position.distance_to(door.to_global(Vector3(0.0, 0.05, side * 1.4))) < 0.3, "it does not push her")
	_expect(uses.size() == 4 and uses[0][0] == _player and uses[0][1] and not uses[1][1], "used tells who opened and who shut")
	_expect(uses.all(func(row: Array) -> bool: return (row[2] as Vector3).distance_to(door.middle()) < 1.5), "the hand finds the handle")
	# Somebody on the enemies' layer walks through.
	var walker := CharacterBody3D.new()
	walker.collision_layer = WorldDoor.ENEMY_LAYER
	walker.collision_mask = 0
	var body := CollisionShape3D.new()
	body.shape = CapsuleShape3D.new()
	body.position.y = 1.0
	walker.add_child(body)
	_world.add_child(walker)
	await _put(door.to_global(Vector3(6.0, 0.05, 6.0)))
	var way := door.global_basis.z
	walker.global_position = door.to_global(Vector3(0.0, 0.0, -2.8))
	await _frames(30)
	_expect(not door.is_open, "an enemy who only stands there opens nothing")
	for _frame in range(150):
		walker.velocity = way * 2.0
		walker.move_and_slide()
		await physics_frame
	_expect(door.is_open, "the door opens for an enemy who walks towards it")
	walker.global_position = door.to_global(Vector3(0.0, 0.0, 9.0))
	await _frames(330)
	_expect(not door.is_open, "and shuts behind her")
	# Without a place in the world she would seem to walk from its middle.
	walker.global_position = door.to_global(Vector3(0.0, 0.0, -2.8))
	walker.velocity = Vector3.ZERO
	await _frames(10)
	walker.velocity = (door.global_position * Vector3(1, 0, 1)).normalized() * 2.0
	_world.remove_child(walker)
	door._let_enemies_through(0.0)
	_expect(not door.is_open, "whoever has just left the world opens nothing")
	walker.free()


func _frames(count: int) -> void:
	for _frame in range(count):
		await physics_frame


## What enemies read about a camp is true: ways in, free walks, and things that give cover.
func _test_camp_data() -> void:
	for camp in _places.of_kind(&"camp") + _places.of_kind(&"leader"):
		var id: String = camp["id"]
		var gates: Array = camp["gates"]
		_expect(gates.size() >= 2, "%s has two ways in" % id)
		_expect((gates[0]["out"] as Vector3).dot(camp["gate"]) > 0.99, "%s names its main gate first" % id)
		for gate: Dictionary in gates:
			_expect(gate["width"] >= 3.0, "%s has wide gates" % id)
			for side: float in [-3.0, -1.5, 1.5, 3.0]:
				_expect(_hit_at(gate["point"] + gate["out"] * side).is_empty(), "%s: the way through a gate is free %.1f m from it (%s)" % [id, side, _hit_at(gate["point"] + gate["out"] * side)])
			var door := _door_at(gate["point"])
			_expect((door != null) == (gate["state"] == &"door"), "%s: a door stands where the data says so" % id)
			_expect(door == null or door.clear_width() >= 3.0, "%s: its door is wide enough" % id)
		var posts: Array = camp["posts"]
		_expect(posts.size() == (camp["points"] as PackedVector3Array).size(), "%s has a duty for each point" % id)
		_expect(posts[0]["duty"] == &"leader", "%s: the first point is the leader's" % id)
		for index in range(posts.size()):
			_expect(posts[index]["point"] == camp["points"][index] and is_equal_approx((posts[index]["look"] as Vector3).length(), 1.0), "%s: post %d fits its point" % [id, index])
			var stand: Vector3 = posts[index]["point"]
			if absf(stand.y - _height(stand.x, stand.z)) < 0.1:
				_expect(_hit_at(stand).is_empty(), "%s: nothing stands on post %d (%s)" % [id, index, _hit_at(stand)])
		for walk: String in ["patrol", "rounds"]:
			_test_walk(id, walk, camp[walk])
		var cover: Array = camp["cover"]
		_expect(cover.size() >= 4, "%s has places to fight behind (%d)" % [id, cover.size()])
		for spot: Dictionary in cover:
			var at: Vector3 = spot["point"]
			_expect(_hit_at(at).is_empty(), "%s: one can stand behind cover (%s)" % [id, _hit_at(at)])
			var low := at + Vector3.UP * 0.7
			var shot := PhysicsRayQueryParameters3D.create(low + spot["to"] * 5.0, low, 1)
			_expect(not _player.get_world_3d().direct_space_state.intersect_ray(shot).is_empty(), "%s: cover stops a shot" % id)


## The stairs of the stronghold begin in its yard and end on the walk of its wall.
func _test_stronghold_stairs() -> void:
	var middle: Vector3 = _places.of_kind(&"leader")[0]["point"]
	var stairs := _world.find_children("FortStairs*", "StaticBody3D", true, false)
	_expect(stairs.size() == 2, "the stronghold has two stairs")
	for flight: Node3D in stairs:
		var foot := flight.global_position - middle
		var head := flight.to_global(Vector3(0.0, 0.0, -9.0)) - middle
		_expect(foot.length() < head.length() and head.length() < 46.0, "the stairs lead from the yard up to the wall")


func _test_walk(id: String, walk: String, line: PackedVector3Array) -> void:
	_expect(line.size() >= 4, "%s has its %s" % [id, walk])
	var blocked := ""
	for index in range(line.size()):
		var from := line[index]
		var to := line[(index + 1) % line.size()]
		var steps := ceili(from.distance_to(to))
		for step in range(steps):
			var hit := _hit_at(from.lerp(to, float(step) / steps))
			if not hit.is_empty():
				blocked = "%s on leg %d" % [hit, index]
	_expect(blocked.is_empty(), "%s: the %s are free (%s)" % [id, walk, blocked])


func _door_at(point: Vector3) -> WorldDoor:
	for door: WorldDoor in get_nodes_in_group(WorldDoor.GROUP):
		if Vector2(door.global_position.x - point.x, door.global_position.z - point.z).length() < 0.5:
			return door
	return null


## Name of a built thing that a person at this place would touch, or "".
func _hit_at(point: Vector3) -> String:
	var body := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.5
	body.shape = capsule
	body.transform.origin = Vector3(point.x, _height(point.x, point.z) + 1.15, point.z)
	body.collision_mask = 1
	for hit: Dictionary in _player.get_world_3d().direct_space_state.intersect_shape(body):
		var thing := hit["collider"] as Node
		if thing is StaticBody3D:
			return String(thing.name)
	return ""


func _test_camps() -> void:
	for camp in _places.of_kind(&"camp") + _places.of_kind(&"leader"):
		var gate: Vector3 = camp["gate"]
		var point: Vector3 = camp["point"]
		var out := float(camp["radius"]) + 4.0
		var start := point + gate * out
		start.y = _height(start.x, start.z) + 0.1
		await _put(start)
		var door := _door_at(camp["gates"][0]["point"])
		if door != null:
			door.open(start)
		var goal := point + gate * 5.0
		var near := await _walk(goal, out / 6.0 + 4.0, true)
		_expect(near < 0.8, "%s can be entered by its gate (%.1f m left)" % [camp["id"], near])


## A real squad moves into a camp as docs/enemies.md says, and stands on its ground.
func _test_enemies_fit() -> void:
	var camp := _places.of_kind(&"camp").filter(func(place: Dictionary) -> bool: return place["size"] == "fort")[0] as Dictionary
	var director := EnemyDirector.of(_player)
	var before := director.enemies.duplicate()
	var middle: Vector3 = camp["point"]
	var gate: Vector3 = camp["gate"]
	var watch := middle + gate * 110.0
	watch.y = _height(watch.x, watch.z) + 0.1
	await _put(watch)
	var spawner := EnemySpawner.make(load("res://resources/enemies/masked/trooper_squad.tres"), middle, gate, camp["points"])
	_world.add_child(spawner)
	for _frame in range(900):
		await physics_frame
		_player.global_position = watch
		_player.velocity = Vector3.ZERO
	var squad := director.enemies.filter(func(enemy: Enemy) -> bool: return is_instance_valid(enemy) and not before.has(enemy))
	_expect(squad.size() >= 3, "a squad moves into the camp (%d)" % squad.size())
	for enemy: Enemy in squad:
		var at := enemy.global_position
		_expect(at.y > _height(at.x, at.z) - 0.3 and Vector2(at.x - middle.x, at.z - middle.z).length() < float(camp["radius"]) + 12.0, "an enemy stands in the camp, at %s" % at)
	spawner.queue_free()


## Runs and jumps at the border from inside; nobody may end up beyond the cliff.
func _test_border() -> void:
	var border := _places.border
	for index in range(border.size()):
		var on := border[index].lerp(border[(index + 1) % border.size()], 0.5)
		var way := _places.inwards(Vector3(on.x, 0.0, on.y) * 0.97)
		var outward := -Vector3(way.x, 0.0, way.z)
		var start := Vector3(on.x, 0.0, on.y) - outward * 60.0
		var ground := _height(start.x, start.z)
		if ground < LandscapeBuilder.SEA_LEVEL - 1.0:
			start.y = LandscapeBuilder.SEA_LEVEL - 1.0
		else:
			start.y = ground + 0.1
		await _put(start)
		await _walk(start + outward * 400.0, 22.0, true, true)
		var beyond := -_places.inwards(_player.global_position).y
		_expect(beyond < 45.0, "border %d holds (%.0f m beyond)" % [index, beyond])

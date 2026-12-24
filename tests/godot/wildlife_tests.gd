extends SceneTree
## Headless checks of the animals: each stays where it belongs, they run from danger, their
## number stays bounded, and nothing can aim at them or strike them.

const WORLD_SCENE := "res://scenes/world/world.tscn"
const STEP := 1.0 / 60.0
const FAR_AWAY := Vector3(0, -1000, 0)
const MEADOW := Vector3(100, 0, 140)
const STREET := Vector3(90, 0, 1042)
const LAKE := Vector3(254, 7, 369)
const SEA := Vector3(722, -6, 1543)
const WOOD := Vector3(360, 0, 162)
const WOOD_REACH := 40.0
const WOOD_SPOTS := 40
const BEACH := Vector3(-91, 0, 1603)
const RIVER := Vector3(994, 20, -74)

var _assertion_count := 0
var _failure_count := 0
var _world: Node
var _wildlife: Wildlife
var _terrain: Node
var _player: PlayerController


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_models()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(_world)
	for _frame in range(4):
		await physics_frame
	_wildlife = _world.get_node(^"Actors/Wildlife") as Wildlife
	_player = _world.get_node(^"Actors/Player") as PlayerController
	_terrain = GroundKind.find_terrain(self)
	_wildlife.set_process(false)
	_wildlife.clear()
	var given := OS.get_cmdline_user_args()
	_wildlife.random.seed = int(given[0]) if not given.is_empty() else 7
	_wildlife.threat = FAR_AWAY
	await _test_fish(&"koi", LAKE)
	await _test_fish(&"darter", RIVER)
	await _test_fish(&"discus", SEA)
	await _test_ducks()
	await _go_to(MEADOW)
	_test_birds()
	await _go_to(WOOD)
	_test_flight_round_trees()
	await _go_to(MEADOW)
	_test_voices()
	await _test_pets_walk()
	await _go_to(MEADOW)
	_test_pet_moods()
	await _test_habitat()
	await _test_population()
	await _test_gulls_have_a_place()
	await _test_combat_scares()
	await _go_to(MEADOW)
	_test_pets_turn_round()
	print("Wildlife tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if not condition:
		_failure_count += 1
		printerr("FAIL: " + description)


## Brings the camera to a place, because only the ground and the trunks near it are solid.
func _go_to(place: Vector3) -> void:
	var here := place
	here.y = maxf(Habitat.terrain_height(_terrain, place), LandscapeBuilder.SEA_LEVEL) + 0.1
	await FastTravel.move(_player, here, here + Vector3.FORWARD * 10.0)
	(_world.find_child("TreeColliders", true, false) as TreeColliders).build_around(here)
	(_world.find_child("PlantStreamer", true, false) as PlantStreamer).fill(here)
	await physics_frame
	await physics_frame


func _on_ground(place: Vector3) -> Vector3:
	return Habitat.drop_to_ground(_wildlife, place)


## The ground as the physics world has it, to check the heights that animals work out.
func _true_ground(place: Vector3) -> float:
	var hit := Habitat._cast(_wildlife, place + Vector3.UP * 0.8, place + Vector3.DOWN * 3.0)
	return NAN if hit.is_empty() else (hit["position"] as Vector3).y


func _test_models() -> void:
	for species: StringName in FishSchool.KINDS.keys() + BirdFlock.KINDS.keys() + [&"duck"]:
		var mesh := Wildlife.mesh_of(species)
		_expect(mesh != null and mesh.get_surface_count() == 1, "%s is one mesh" % species)
		_expect(int(mesh.get_meta(&"coats", 0)) >= 2, "%s has several coats" % species)
		_expect(mesh.surface_get_material(0) is ShaderMaterial, "%s has its paint" % species)
	for species: StringName in Pet.KINDS:
		_expect((Pet.COATS[species] as Array).size() >= 3, "%s has three coats or more" % species)
		var model := Wildlife.pet_model(species).instantiate()
		var skeleton := model.get_node(^"Skeleton3D") as Skeleton3D
		for bone in ["Hips", "Chest", "Head", "EarL", "EarR", "Tail1", "FrontFootL", "HindFootR"]:
			_expect(skeleton.find_bone(bone) >= 0, "%s has the bone %s" % [species, bone])
		for coat: String in Pet.COATS[species]:
			_expect(ResourceLoader.exists("res://assets/animals/%s_%s.tres" % [species, coat]), "%s is painted %s" % [species, coat])
		model.free()


func _test_fish(species: StringName, home: Vector3) -> void:
	home.y = WaterSurface.highest_level_at(self, home)
	var school := FishSchool.new()
	_wildlife.add_child(school)
	_wildlife.schools.append(school)
	school.start(species, home, _wildlife)
	school.set_process(false)
	while not school.room.measure(school):
		await physics_frame
	school._fill()
	_expect(school.is_ready and school.count() >= 4, "%s fill their water" % species)
	var least := INF
	var above := -INF
	var farthest := 0.0
	var start := school.center()
	for step in range(1500):
		if step == 900:
			_wildlife.threat = school.animal_position(0) + Vector3(0.5, 0.2, 0.4)
		school.advance(STEP)
		farthest = maxf(farthest, school.center().distance_to(start))
		if step % 12 == 0:
			for index in range(school.count()):
				var place := school.animal_position(index)
				above = maxf(above, place.y - WaterSurface.highest_level_at(self, place))
				least = minf(least, place.y - Habitat.terrain_height(_terrain, place))
	_expect(above < -0.05, "%s stay under the surface, highest %.2f" % [species, above])
	_expect(least > 0.0, "%s stay over the bed, lowest %.2f" % [species, least])
	_expect(farthest > 1.5, "%s swim about" % species)
	# Somebody in the middle of the school: it opens around them.
	var intruder := school.animal_position(0) + Vector3(0.4, 0.0, 0.3)
	_wildlife.threat = intruder
	for _step in range(110):
		school.advance(STEP)
	var nearest := INF
	for index in range(school.count()):
		nearest = minf(nearest, school.animal_position(index).distance_to(intruder))
	_expect(nearest > 1.2, "%s flee from a swimmer, nearest %.2f" % [species, nearest])
	_wildlife.threat = FAR_AWAY
	_wildlife.give_up(school)


func _test_ducks() -> void:
	var raft := DuckRaft.new()
	_wildlife.add_child(raft)
	_wildlife.rafts.append(raft)
	raft.start(LAKE, _wildlife)
	raft.set_process(false)
	while not raft.room.measure(raft):
		await physics_frame
	raft._fill()
	var worst := 0.0
	for step in range(1200):
		raft.advance(STEP)
		if step % 20 == 0:
			for index in range(raft.count()):
				var place := raft.animal_position(index)
				worst = maxf(worst, absf(place.y - WaterSurface.highest_level_at(self, place)))
	_expect(raft.is_ready and worst < 0.1, "ducks float on the lake, off by %.2f" % worst)
	_wildlife.threat = raft.center() + Vector3(1, 0, 1)
	# Each on its own: a raft that scatters all round keeps its middle.
	var away := func() -> float:
		var total := 0.0
		for index in range(raft.count()):
			total += raft.animal_position(index).distance_to(_wildlife.threat)
		return total / raft.count()
	var before: float = away.call()
	for _step in range(120):
		raft.advance(STEP)
	_expect(away.call() > before + 1.0, "ducks paddle away from a swimmer")
	_wildlife.threat = FAR_AWAY
	_wildlife.give_up(raft)


func _test_birds() -> void:
	var heard: Array[StringName] = []
	var listen := func(_species: StringName, sound: StringName, _place: Vector3) -> void: heard.append(sound)
	_wildlife.sounded.connect(listen)
	var home := _on_ground(MEADOW)
	var flock := BirdFlock.new()
	_wildlife.add_child(flock)
	_expect(flock.start(&"sparrow", home, _wildlife), "sparrows find room in the meadow")
	flock.set_process(false)
	_wildlife.flocks.append(flock)
	var off := 0.0
	for step in range(600):
		flock.advance(STEP)
		for index in range(flock.count()):
			var feet := flock._spots[index]
			off = maxf(off, absf(feet.y - _true_ground(feet)))
	_expect(off < 0.06, "feeding birds keep their feet on the ground, off by %.3f" % off)
	_expect(not flock.is_flying(), "calm birds stay down")
	_wildlife.threat = flock.center() + Vector3(2.0, 0.0, 0.0)
	flock.advance(STEP)
	_expect(flock.is_flying() and heard.has(&"take_off"), "birds take off when somebody comes near")
	for _step in range(180):
		flock.advance(STEP)
	var lowest := INF
	for index in range(flock.count()):
		lowest = minf(lowest, flock.animal_position(index).y - home.y)
	_expect(lowest > 2.0, "the whole flock is up after three seconds, lowest %.1f" % lowest)
	for _step in range(60 * 60):
		flock.advance(STEP)
		if not flock.is_flying():
			break
	_expect(not flock.is_flying(), "the flock lands again")
	_expect(flock.center().distance_to(_wildlife.threat) > 10.0, "it lands away from the danger")
	for index in range(flock.count()):
		var feet := flock._spots[index]
		_expect(absf(feet.y - _true_ground(feet)) < 0.06, "a landed bird stands on the ground")
		_expect(WaterSurface.highest_level_at(self, feet) < feet.y, "a landed bird is not in water")
	_wildlife.threat = FAR_AWAY
	_wildlife.sounded.disconnect(listen)
	_wildlife.give_up(flock)


## Every tree near a place: the way from the world into its crown's box, and that box. Read from
## the terrain by the test itself, to check what the birds make of it.
func _crowns_near(place: Vector3, reach: float) -> Array:
	var found := []
	for region: Object in _terrain.get("data").call("get_regions_active"):
		var corner := Vector2(region.get("location") as Vector2i) * float(_terrain.get("region_size")) * float(_terrain.get("vertex_spacing"))
		var plants: Dictionary = region.get("instances")
		for mesh_id: int in plants:
			var asset: Object = _terrain.get("assets").call("get_mesh_asset", mesh_id)
			if not String(asset.get("name")).begins_with("tree_"):
				continue
			var leaves: PackedVector3Array = (asset.call("get_mesh", 0) as Mesh).surface_get_arrays(1)[Mesh.ARRAY_VERTEX]
			var box := AABB(leaves[0], Vector3.ZERO)
			for leaf in leaves:
				box = box.expand(leaf)
			for cell: Vector2i in plants[mesh_id]:
				for spot: Transform3D in plants[mesh_id][cell][0]:
					spot.origin += Vector3(corner.x, 0.0, corner.y)
					if Vector2(spot.origin.x - place.x, spot.origin.z - place.z).length() < reach:
						found.append([spot.affine_inverse(), box])
	return found


## Flocks that start in a wood rise out of it and land again without passing through leaves,
## trunks, or rocks.
func _test_flight_round_trees() -> void:
	for species: StringName in [&"sparrow", &"dove", &"bluebird"]:
		# As in play, a flock that finds no room under the crowns tries another spot. Enough of
		# the wood must have room, so a wood that is too dense still fails.
		var flock: BirdFlock = null
		var home := Vector3.INF
		var with_room := 0
		for _spot in range(WOOD_SPOTS):
			var spot := _on_ground(WOOD + Vector3(_wildlife.random.randf_range(-WOOD_REACH, WOOD_REACH), 0.0, _wildlife.random.randf_range(-WOOD_REACH, WOOD_REACH)))
			var tried := BirdFlock.new()
			_wildlife.add_child(tried)
			if not spot.is_finite() or not tried.start(species, spot, _wildlife):
				tried.free()
				continue
			with_room += 1
			if flock == null:
				flock = tried
				home = spot
			else:
				tried.free()
		_expect(with_room * 3 >= WOOD_SPOTS, "%s find room between the trees, at %d of %d spots" % [species, with_room, WOOD_SPOTS])
		if flock == null:
			continue
		var trees := _crowns_near(home, 75.0)
		flock.set_process(false)
		for _step in range(240):
			flock.advance(STEP)
		_wildlife.threat = flock.center() + Vector3(2, 0, 1)
		var inside := 0
		var struck := 0
		var was := PackedVector3Array()
		was.resize(flock.count())
		was.fill(Vector3.INF)
		for step in range(60 * 90):
			flock.advance(STEP)
			for index in range(flock.count()):
				var bird := flock._spots[index]
				if flock.state_of(index) < BirdFlock.State.FLYING:
					was[index] = Vector3.INF
					continue
				if step % 6 == 0:
					for tree: Array in trees:
						var box: AABB = tree[1]
						var off := ((tree[0] as Transform3D) * bird - box.get_center()) / (box.size * 0.5)
						inside += 1 if off.length_squared() < 1.0 else 0
					if was[index].is_finite():
						struck += 0 if Habitat.is_clear(_wildlife, was[index] + Vector3.UP * 0.1, bird + Vector3.UP * 0.1) else 1
					was[index] = bird
			if step > 60 and not flock.is_flying():
				break
		_expect(trees.size() > 40, "the wood has trees, %d" % trees.size())
		_expect(inside == 0, "%s fly round the crowns, %d times inside one" % [species, inside])
		_expect(struck == 0, "%s fly into nothing solid, %d times" % [species, struck])
		_expect(not flock.is_flying(), "%s come down again near a wood" % species)
		_wildlife.threat = FAR_AWAY
		flock.free()


## A call comes from the bird that calls, and stays with it in the air.
func _test_voices() -> void:
	var flock := BirdFlock.new()
	_wildlife.add_child(flock)
	_expect(flock.start(&"bluebird", _on_ground(MEADOW), _wildlife), "bluebirds find room in the meadow")
	flock.set_process(false)
	var calls: Array[Vector3] = []
	var listen := func(_species: StringName, sound: StringName, place: Vector3) -> void:
		if sound == &"call":
			calls.append(place)
	_wildlife.sounded.connect(listen)
	for _step in range(60 * 30):
		var before := calls.size()
		flock.advance(STEP)
		if calls.size() > before:
			var gap := INF
			for spot in flock._spots:
				gap = minf(gap, spot.distance_to(calls[-1]))
			_expect(gap < 0.1, "a call comes from one of the birds, %.2f m off" % gap)
	_expect(calls.size() >= 3, "a flock is heard again and again, %d calls in 30 s" % calls.size())
	_wildlife.threat = flock.center() + Vector3(1, 0, 0)
	for _step in range(90):
		flock.advance(STEP)
	_wildlife._speaking.clear()
	_wildlife._last_voice.clear()
	OS.delay_msec(40)
	flock._speak(&"call", 0)
	_expect(_wildlife._speaking.size() == 1, "a call is played")
	if not _wildlife._speaking.is_empty():
		var speaker: AudioStreamPlayer3D = _wildlife._speaking[0][0]
		var from := speaker.global_position
		_expect(from.is_equal_approx(flock._spots[0]), "a call is played at the bird")
		for _step in range(20):
			flock.advance(STEP)
		_wildlife._carry_voices()
		_expect(speaker.global_position.is_equal_approx(flock._spots[0]), "a voice goes with a flying bird")
		_expect(speaker.global_position.distance_to(from) > 0.5, "the bird did fly on")
	_wildlife.sounded.disconnect(listen)
	_wildlife.threat = FAR_AWAY
	flock.free()


## Songbirds from inland have filled their places before the player walks to the beach.
func _test_gulls_have_a_place() -> void:
	_wildlife.clear()
	_wildlife.player = _player
	var beach := BEACH
	var inland := beach + Vector3(0, 0, -75)
	for place: Vector3 in [inland, beach]:
		place.y = Habitat.terrain_height(_terrain, place) + 0.1
		_player.global_position = place
		_wildlife._first_looks = 0
		var waited := 0.0
		while waited < (60.0 if place.z == inland.z else 8.0):
			_wildlife._process(STEP)
			waited += STEP
			if place.z == beach.z and _wildlife.flocks.any(func(flock: BirdFlock) -> bool: return flock.species == &"gull"):
				break
		if place.z == inland.z:
			_expect(_wildlife.flocks.size() >= 3, "songbirds fill their places inland")
		else:
			_expect(waited < 8.0, "gulls come to a beach within 8 s, waited %.1f" % waited)
	await physics_frame


func _pet(species: StringName, coat: String, place: Vector3) -> Pet:
	var pet := Pet.new()
	_wildlife.add_child(pet)
	pet.start(species, coat, _on_ground(place), _wildlife)
	pet.set_process(false)
	_wildlife.pets.append(pet)
	return pet


## Paws hold still while they carry weight, on grass and on pavement, at a walk and at a run.
func _test_pets_walk() -> void:
	for place: Vector3 in [MEADOW, STREET]:
		await _go_to(place)
		for species: StringName in Pet.KINDS:
			for pace: String in ["walk", "run"]:
				var pet := _pet(species, Pet.COATS[species][0], place)
				pet._go(pet.global_position + Vector3(9, 0, 0), Pet.KINDS[species][pace], 1.0)
				var length := pet._way[0].distance_to(pet._way[-1])
				pet.mood = Pet.Mood.WANDER
				pet._until_thought = INF
				var slid := 0.0
				var sunk := 0.0
				var farthest := 0.0
				var before := PackedVector3Array()
				var was_down: Array[bool] = []
				var from := pet.global_position
				for _step in range(200):
					before.clear()
					was_down.clear()
					for paw in range(4):
						before.append(pet.rig.paw_position(paw))
						was_down.append(pet.rig.is_paw_down(paw))
					pet.advance(STEP)
					for paw in range(4):
						if was_down[paw] and pet.rig.is_paw_down(paw):
							slid = maxf(slid, before[paw].distance_to(pet.rig.paw_position(paw)))
							sunk = maxf(sunk, absf(before[paw].y - _true_ground(before[paw])))
							farthest = maxf(farthest, before[paw].distance_to(pet.global_position))
				var name := "%s at a %s near %s" % [species, pace, place]
				_expect(pet.global_position.distance_to(from) > minf(float(Pet.KINDS[species][pace]) * 1.6, length * 0.7), name + " gets along")
				_expect(slid < 0.001, name + " does not slide, moved %.3f" % slid)
				_expect(sunk < (0.05 if place == MEADOW else 0.25), name + " treads on the ground, off by %.3f" % sunk)
				_expect(farthest < 0.95, name + " keeps its paws under it, %.2f" % farthest)
				_wildlife.pets.erase(pet)
				pet.free()


## Whichever way it faces at first, a running pet turns to its way and does not circle its start.
func _test_pets_turn_round() -> void:
	for species: StringName in Pet.KINDS:
		for part in range(48):
			var pet := _pet(species, Pet.COATS[species][0], MEADOW)
			pet._yaw = TAU * part / 48.0
			pet._go(pet.global_position + Vector3(9, 0, 0), Pet.KINDS[species]["run"], 1.0)
			pet._wanted_speed = Pet.KINDS[species]["run"] * 1.08
			pet.mood = Pet.Mood.WANDER
			pet._until_thought = INF
			var from := pet.global_position
			for _step in range(200):
				pet.advance(STEP)
			var gone := pet.global_position.distance_to(from)
			_expect(gone > 4.0, "%s turned %d degrees gets along, moved %.2f" % [species, roundi(360.0 * part / 48.0), gone])
			_wildlife.pets.erase(pet)
			pet.free()


func _test_pet_moods() -> void:
	var rabbit := _pet(&"rabbit", "white", MEADOW)
	_wildlife.threat = rabbit.global_position + Vector3(3, 0, 0)
	for _step in range(150):
		rabbit.advance(STEP)
	_expect(rabbit.global_position.distance_to(_wildlife.threat) > 6.0, "a rabbit runs from the player")
	var cat := _pet(&"cat", "calico", MEADOW + Vector3(0, 0, 12))
	_wildlife.threat = cat.global_position + Vector3(6, 0, 0)
	_wildlife.threat_speed = 0.0
	cat._until_thought = 0.0
	var met := false
	for _step in range(60 * 20):
		cat.advance(STEP)
		met = met or cat.global_position.distance_to(_wildlife.threat) < 2.4
	_expect(met, "a cat comes to a player who stands still")
	_expect(cat.global_position.distance_to(_wildlife.threat) > 0.5, "a cat does not stand in the player")
	_wildlife.raise_alarm(cat.global_position + Vector3(1, 0, 0), 20.0)
	var start := cat.global_position
	for _step in range(90):
		cat.advance(STEP)
	_expect(cat.global_position.distance_to(start) > 2.5, "a cat runs from a fight")
	_wildlife._alarm_left = 0.0
	_wildlife.threat = FAR_AWAY
	_wildlife.clear()


func _test_habitat() -> void:
	await _go_to(LAKE)
	_expect(not _on_ground(LAKE).is_finite(), "nobody stands in a lake")
	await _go_to(MEADOW)
	_expect(_on_ground(MEADOW).is_finite(), "the meadow is open ground")
	var trees := _world.find_child("TreeColliders", true, false) as TreeColliders
	var trunk := trees.trunks[0]
	for tree in trees.trunks:
		if Vector2(tree.x - MEADOW.x, tree.z - MEADOW.z).length() < 120.0:
			trunk = tree
			break
	_expect(not _on_ground(Vector3(trunk.x, trunk.y, trunk.z)).is_finite(), "nobody stands in a trunk")
	var props := _world.find_child("PropsRoot", true, false)
	var rocks := props.get_children().filter(func(rock: Node3D) -> bool: return rock.global_position.distance_to(_player.global_position) < 200.0)
	var refused := 0
	for rock: Node3D in rocks:
		refused += 0 if _on_ground(rock.global_position).is_finite() else 1
	_expect(rocks.size() >= 5 and refused >= rocks.size() - 1, "nobody stands in a rock, refused %d of %d" % [refused, rocks.size()])
	_expect(_wildlife.suits(&"sparrow", MEADOW) and not _wildlife.suits(&"gull", MEADOW), "small birds have the meadow")
	_expect(not _wildlife.suits(&"sparrow", STREET), "flocks leave the city alone")


## Hundreds of plans in different areas: the numbers stay bounded and the kinds fit.
func _test_population() -> void:
	_wildlife.player = _player
	for area: Array in [["meadow", MEADOW], ["lake", LAKE + Vector3(26, 0, 0)], ["city", STREET], ["coast", BEACH]]:
		var place: Vector3 = area[1]
		await _go_to(place)
		place = _player.global_position
		_wildlife.threat = place
		_wildlife._last_threat = place
		_wildlife._first_looks = 100000
		for plan in range(240):
			_wildlife._until_plan = 0.0
			_wildlife._process(STEP)
			if plan % 8 == 0:
				await physics_frame
		var seen := {}
		for group: WildlifeSwarm in _wildlife.schools + _wildlife.flocks + _wildlife.rafts:
			seen[group.species] = true
			_expect(group.center().distance_to(place) < Wildlife.FLOCK_END + 5.0, "far groups are let go")
		for pet in _wildlife.pets:
			seen[pet.species] = true
			_expect(Habitat.is_outdoors(_wildlife, pet.global_position), "a pet is under the open sky")
		print("  %s: %d animals %s" % [area[0], _wildlife.animal_count(), seen.keys()])
		_expect(_wildlife.schools.size() <= Wildlife.MOST_SCHOOLS and _wildlife.flocks.size() <= 4, "groups stay few")
		_expect(_wildlife.pets.size() <= Wildlife.MOST_PETS and _wildlife.animal_count() <= 130, "animals stay few")
		match area[0]:
			"meadow":
				_expect(seen.has(&"cat") and seen.has(&"dog") and seen.has(&"rabbit"), "the pets live where the game starts")
				_expect(seen.has(&"sparrow") or seen.has(&"dove") or seen.has(&"bluebird"), "birds live in the meadow")
				_expect(not seen.has(&"koi") and not seen.has(&"gull"), "no fish or gulls in the meadow")
			"lake":
				_expect(seen.has(&"koi") or seen.has(&"darter"), "fish live in the lake")
				_expect(seen.has(&"duck"), "ducks live on the lake")
			"city":
				_expect(seen.has(&"cat") and not seen.has(&"dog") and not seen.has(&"rabbit"), "stray cats have the city")
			"coast":
				_expect(seen.has(&"gull"), "gulls live at the coast")
	_test_untouchable()


func _test_untouchable() -> void:
	_expect(_wildlife.find_children("*", "CollisionObject3D", true, false).is_empty(), "no animal has a body to strike")
	var is_target := false
	for node: Node in _wildlife.find_children("*", "", true, false):
		is_target = is_target or node.is_in_group(PlayerCombat.TARGET_GROUP) or node is Damageable
	_expect(not is_target, "no animal can be aimed at or hurt")


func _test_combat_scares() -> void:
	# Found again by itself, as in the game, which is when it starts to listen.
	_wildlife.player = null
	_wildlife._sense(STEP)
	_wildlife._alarm_left = 0.0
	var combat := _player.get_node(^"Combat") as PlayerCombat
	combat.equip(0)
	combat.gunplay.fired.emit(_player.global_position, _player.global_position + Vector3.FORWARD)
	_expect(_wildlife.is_alarmed_at(_player.global_position + Vector3(30, 0, 0)), "a shot is heard far off")
	_expect(not _wildlife.is_alarmed_at(_player.global_position + Vector3(80, 0, 0)), "but not everywhere")
	await process_frame

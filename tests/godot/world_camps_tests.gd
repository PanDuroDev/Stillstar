extends SceneTree
## Checks who lives in the camps of the open world: the table, and every camp as it fills.
## godot --headless --fixed-fps 60 --path . --script res://tests/godot/world_camps_tests.gd

const WORLD_SCENE := "res://scenes/world/world.tscn"
const LEADER := "sovra"
const ELITES := ["cinder", "mirage", "noct", "rook", "thorn", "vesk", "wisp"]
const FIRST_FIGHT := "camp_-224_432"
const NIGHT_CAMP := "camp_-128_-440"
## Points higher than this above the middle of a camp are the floors of its towers.
const TOWER := 3.0

var _assertions := 0
var _failures := 0
var _world: Node
var _player: PlayerController
var _director: EnemyDirector
var _clock: DayClock
var _camps := WorldPlaces.read().of_kind(&"camp") + WorldPlaces.read().of_kind(&"leader")
var _table := WorldCamps.table()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_table()
	_test_order()
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	await _wait(30)
	_player = _world.get_node(^"Actors/Player") as PlayerController
	_director = EnemyDirector.of(_player)
	_clock = DayClock.of(_player)
	_clock.is_running = false
	_clock.hour = 12.0
	_test_homes()
	for place in _camps:
		await _test_camp(place)
	await _test_night()
	print("World camps tests: %d assertions, %d failures." % [_assertions, _failures])
	_world.queue_free()
	await process_frame
	quit(0 if _failures == 0 else 1)


func _expect(condition: bool, description: String) -> void:
	_assertions += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + description)


func _wait(frames: int) -> void:
	for _frame in range(frames):
		await physics_frame


func _members(id: String) -> Array:
	return (_table[id]["members"] as Array).filter(func(member: String) -> bool: return member != "")


func _data(member: String) -> EnemyData:
	return load(WorldCamps.DATA % member) as EnemyData


func _test_table() -> void:
	_expect(_table.size() == _camps.size(), "every row has its camp (%d and %d)" % [_table.size(), _camps.size()])
	var named := {}
	for place in _camps:
		var id: String = place["id"]
		_expect(_table.has(id), "%s has a row" % id)
		if not _table.has(id):
			continue
		_expect(_table[id]["title"] == place["title"], "%s is called %s" % [id, place["title"]])
		var members: Array = _table[id]["members"]
		var points: PackedVector3Array = place["points"]
		_expect(members.size() <= points.size(), "%s has a point for each of them" % id)
		var count := _members(id).size()
		var strength: int = place["strength"]
		_expect(count < strength if id == FIRST_FIGHT else count == strength, "%s has as many as it is made for (%d of %d)" % [id, count, strength])
		var cost := 0
		for index in range(members.size()):
			var member: String = members[index]
			if member == "":
				continue
			var data := _data(member)
			cost += data.rank.budget_cost
			if data.rank.id != &"common":
				named[member] = named.get(member, 0) + 1
				_expect(index == 0, "%s leads %s" % [member, id])
			if points[index].y - (place["point"] as Vector3).y > TOWER:
				_expect(data.role.id == &"ranged", "%s has a marksman on its tower" % id)
		_expect(cost <= EnemyDirector.BUDGET, "%s fits the budget (%d)" % [id, cost])
	for one: String in ELITES + [LEADER]:
		_expect(named.get(one, 0) == 1, "%s lives in exactly one place" % one)
	var throne: String = WorldPlaces.read().of_kind(&"leader")[0]["id"]
	_expect(_table[throne]["members"][0] == LEADER, "Sovra is in her stronghold")


## The farther from the house, the harder, and the stronghold is the hardest.
func _test_order() -> void:
	var home: Vector3 = WorldPlaces.read().of_kind(&"house")[0]["point"]
	var camps := WorldPlaces.read().of_kind(&"camp")
	camps.sort_custom(func(one: Dictionary, other: Dictionary) -> bool:
		return home.distance_to(one["point"]) < home.distance_to(other["point"]))
	_expect(camps[0]["id"] == FIRST_FIGHT and _table[FIRST_FIGHT]["level"] == 1, "the first fight is the nearest and of level 1")
	var highest := 0
	for place in camps:
		var level := int(_table[place["id"]]["level"])
		_expect(level >= highest, "%s is no easier than those before it" % place["id"])
		highest = maxi(highest, level)
	_expect(int(_table[WorldPlaces.read().of_kind(&"leader")[0]["id"]]["level"]) > highest, "the stronghold is the hardest")


func _test_homes() -> void:
	for place in _camps:
		var habitat := EnemySpawner.habitat_at(self, place["point"])
		for member: String in _members(place["id"]):
			var data := _data(member)
			var is_owl := data.hours == EnemyData.Hours.NIGHT
			_expect(data.lives_at(habitat, is_owl, &""), "%s may live in %s" % [member, place["id"]])
			_expect(data.hours == EnemyData.Hours.ANY or (is_owl and place["id"] == NIGHT_CAMP), "%s is there at any hour" % member)


## Before the gate, looking at the camp, as a player who comes along the road.
func _stand(place: Dictionary, away: float) -> void:
	var at: Vector3 = place["point"] + place["gate"] * (float(place["radius"]) + away)
	at.y = maxf(_director.terrain_height(at), LandscapeBuilder.SEA_LEVEL) + 0.1
	FastTravel._place(_player, at, place["point"])
	_player.set_physics_process(false)
	_player.global_position = at


func _spawner(place: Dictionary) -> EnemySpawner:
	return _world.get_node("Actors/WorldCamps/" + String(place["id"])) as EnemySpawner


## Fills while the player comes nearer, and everyone still stands at her point once the
## ground there is solid and she is awake.
func _test_camp(place: Dictionary) -> void:
	var id: String = place["id"]
	_stand(place, 125.0)
	await _wait(480)
	var spawner := _spawner(place)
	var expected := _members(id).filter(func(member: String) -> bool: return _data(member).hours != EnemyData.Hours.NIGHT).size()
	_expect(spawner.living() == expected, "%s fills before one is there: %d of %d" % [id, spawner.living(), expected])
	_stand(place, 12.0)
	for _frame in range(60):
		await physics_frame
		_director.player_life.restore()
	for post in spawner.sites[0].posts:
		if post.enemy == null or post.enemy.is_engaged():
			continue
		var off := post.enemy.global_position - post.spot
		_expect(post.enemy.global_basis.is_equal_approx(Basis.IDENTITY), "%s of %s is not turned by her spawner" % [post.group.data.id, id])
		_expect(post.enemy.aim().dot(place["posts"][post.index]["look"]) > 0.7, "%s of %s looks where its post looks" % [post.group.data.id, id])
		_expect(off.length() < 0.8, "%s keeps her place in %s, not %s from it" % [post.group.data.id, id, off.snapped(Vector3.ONE * 0.1)])


## The hunter of the night comes after dusk and goes in the morning; her troopers stay.
func _test_night() -> void:
	var place := WorldPlaces.read().find(NIGHT_CAMP)
	_stand(place, 600.0)
	await _wait(120)
	_clock.hour = 0.0
	_stand(place, 125.0)
	await _wait(480)
	var spawner := _spawner(place)
	_expect(spawner.living() == _members(NIGHT_CAMP).size(), "all of %s are there at night: %d" % [NIGHT_CAMP, spawner.living()])
	_clock.hour = 12.0
	await _wait(120)
	_expect(spawner.living() == _members(NIGHT_CAMP).size() - 1, "by day only the troopers: %d" % spawner.living())
	_stand(place, 600.0)
	await _wait(120)
	_expect(spawner.living() == 0, "a camp that is far is taken away")

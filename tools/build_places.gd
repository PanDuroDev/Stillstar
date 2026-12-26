extends SceneTree
## Makes resources/world/places.tres from the plan of the world and its finished ground, and
## scenes/world/places.tscn with the camps, the house, and the landmarks. Run it after
## tools/create_first_terrain_region.gd and tools/build_place_assets.gd:
## godot --headless --path . --script res://tools/build_places.gd

const REGION := "res://scenes/world/regions/validation_meadow.tscn"
const Landscape = preload("res://scripts/world/landscape_builder.gd")
const CampPlan = preload("res://scripts/world/camp_plan.gd")
const ASSETS := "res://assets/places"
const SCENE := "res://scenes/world/places.tscn"
## How many shapes each kind of landmark has; neighbours differ in size and turn as well.
const SHAPES := {
	"obelisk": 3, "giant_sword": 2, "bell_tower": 3, "moon_gate": 3, "windmill": 2, "gate_row": 3, "tea_house": 3, "koi_banners": 2,
	"lantern_shrine": 2, "glow_caps": 2, "pillars": 3, "stone_faces": 2, "lighthouse": 3, "stone_ring": 3, "ship_wreck": 2, "rock_arch": 3,
	"ice_arch": 2, "crystals": 3, "colossus": 2, "sky_wreck": 2, "sea_gate": 1, "lookout": 2,
}
## Kinds whose size must not change, because doors, steps, or seats would stop to fit.
const FIXED := ["tea_house", "windmill", "bell_tower", "lookout", "lighthouse", "lantern_shrine", "sea_gate"]
## The house's front looks to the start, and its terrace to the pond.
const HOME_TURN := -2.21
## The floating island above the house, whose lamp is lit every night.
const LAMP_ISLAND := 4
const LAMP_ISLAND_NEARER := 0.38
## Kinds of the plan that the map and others know by their own names.
const OWN_KINDS := ["city", "camp", "leader", "house", "viewpoint", "island", "world_tree", "sky_island"]
## Read from the water itself by everyone who needs them.
const SKIPPED := ["waterfall", "lake", "ice"]
const CAMP_NAMES := {
	"forest": ["Hollow Bough", "Greenwatch", "Owl Post", "Mossgate", "Deepwood Yard", "Fernwall"],
	"desert": ["Dustmark", "Redledge Camp", "Kiln Post", "Sunscar Yard", "Drywell Fort", "Amber Watch"],
	"snow": ["Frostgate", "White Post", "Rime Yard", "Coldhorn Camp", "Icefall Watch", "Pale Fort"],
	"coast": ["Saltwatch", "Driftwood Camp", "Tidewall", "Gull Post", "Foamgate", "Anchor Yard"],
	"green": ["Millfield Camp", "Hillgate", "Barrow Post", "Longgrass Yard", "Crossway Fort", "Lark Watch"],
}
## How many enemies a camp of a size is made for, and how many spawn points it has.
const CAMP_STRENGTH := {"outpost": 3, "camp": 5, "fort": 8, "stronghold": 14}
## Which files of resources/enemies/masked would suit a camp: the common soldiers of its
## setting, and who leads them. Nobody is placed here.
const CAMP_LIVES := {
	"forest": ["trooper_squad", "thorn", "vesk"], "desert": ["trooper_squad", "cinder", "mirage"],
	"snow": ["trooper_squad", "rook"], "coast": ["trooper_squad", "wisp"], "green": ["trooper_squad", "noct"],
}
const LEADER_LIVES := ["sovra", "sovra_guard", "vesk_squad", "trooper_squad"]
const PREFIXES := ["Old", "Still", "High", "Far", "Lost", "First", "Last", "Low", "Bright"]

var _data: Object
var _scene: Node3D
var _group: Node3D
var _counts := {}


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	var region := (load(REGION) as PackedScene).instantiate()
	root.add_child(region)
	await process_frame
	_data = region.get_node(^"TerrainRoot/Terrain3D").get("data")
	var found := WorldPlaces.new()
	found.border = Landscape.BORDER
	var used := {}
	_scene = Node3D.new()
	_scene.name = "Places"
	for source: Dictionary in Landscape.plan["places"]:
		if source["kind"] in SKIPPED:
			continue
		var place := _entry(source, used)
		_group = Node3D.new()
		_group.name = String(place["id"]).to_pascal_case()
		_scene.add_child(_group)
		_group.owner = _scene
		_build_place(source, place)
		found.places.append(place)
	var error := ResourceSaver.save(found, WorldPlaces.PATH)
	var packed := PackedScene.new()
	packed.pack(_scene)
	if error == OK:
		error = ResourceSaver.save(packed, SCENE)
	print("Things: ", _scene.find_children("*", "StaticBody3D", true, false).size())
	_scene.free()
	print("Places: ", found.places.size(), " ", error_string(error))
	region.queue_free()
	await process_frame
	quit(error)


func _ground(x: float, z: float) -> Vector3:
	return Vector3(x, _data.call("get_height", Vector3(x, 0.0, z)), z)


func _entry(source: Dictionary, used: Dictionary) -> Dictionary:
	var kind: String = source["kind"]
	var point := _ground(source["x"], source["z"])
	var radius: float = source["radius"]
	var place := {
		"kind": StringName(kind if kind in OWN_KINDS else "landmark"), "title": source["title"], "point": point,
		"reach": radius + (14.0 if kind != "city" else -20.0), "landing": Vector3.INF, "facing": Vector3.INF, "radius": radius,
	}
	if kind not in OWN_KINDS:
		place["model"] = kind
	if kind == "camp":
		var names: Array = CAMP_NAMES[source["setting"]]
		var number: int = used.get(source["setting"], 0)
		used[source["setting"]] = number + 1
		place["title"] = names[number % names.size()]
	elif kind in ["viewpoint", "island", "sky_island"] or kind not in OWN_KINDS:
		var number: int = used.get(kind, 0)
		used[kind] = number + 1
		if number > 0 or kind == "viewpoint":
			place["title"] = "%s %s" % [PREFIXES[number % PREFIXES.size()], source["title"]]
			if number >= PREFIXES.size():
				place["title"] += " %d" % (number / PREFIXES.size() + 1)
	place["id"] = "%s_%d_%d" % [kind, roundi(source["x"]), roundi(source["z"])]
	if kind == "island":
		point.y = maxf(point.y, Landscape.SEA_LEVEL)
	if kind in ["camp", "leader"]:
		place["size"] = source["size"]
		place["setting"] = source["setting"]
		place["strength"] = CAMP_STRENGTH[source["size"]]
		place["suits"] = PackedStringArray(CAMP_LIVES[source["setting"]] if kind == "camp" else LEADER_LIVES)
	if kind not in ["sky_island", "island", "sea_gate"]:
		place["landing"] = _landing(point, radius)
		place["facing"] = point + Vector3.UP * 1.5
	return place


## Level dry ground at the edge of a place, on the side towards home first.
func _landing(point: Vector3, radius: float) -> Vector3:
	var home: Dictionary = Landscape.place_named("Home")
	var first := Vector2(float(home["x"]) - point.x, float(home["z"]) - point.z).angle()
	var best := Vector3.INF
	var least := INF
	for ring: float in [1.05, 1.35, 1.8]:
		for step in range(16):
			var angle := first + (step + 1) / 2 * (1 if step % 2 == 0 else -1) * TAU / 16.0
			var out := radius * ring + 3.0
			var spot := _ground(point.x + cos(angle) * out, point.z + sin(angle) * out)
			if spot.y < Landscape.SEA_LEVEL + 1.0 or _is_wet(spot):
				continue
			var worst := absf(spot.y - point.y) * 0.05 + step * 0.03 + ring * 0.2
			for side: Vector2 in [Vector2(2, 0), Vector2(-2, 0), Vector2(0, 2), Vector2(0, -2)]:
				worst += absf(_ground(spot.x + side.x, spot.z + side.y).y - spot.y)
			if worst < least:
				least = worst
				best = spot
	return best


func _is_wet(spot: Vector3) -> bool:
	return WaterSurface.highest_level_at(self, spot) > spot.y - 0.3


func _put(model: String, at: Transform3D, folder := ASSETS) -> void:
	var thing := (load(folder.path_join(model + ".tscn")) as PackedScene).instantiate() as Node3D
	thing.name = model.to_pascal_case()
	thing.transform = at
	_group.add_child(thing, true)
	thing.owner = _scene


func _turned(turn: float, size: float, at: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), at)


func _build_place(source: Dictionary, place: Dictionary) -> void:
	var kind: String = source["kind"]
	var point: Vector3 = place["point"]
	var number: int = _counts.get(kind, 0)
	_counts[kind] = number + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(place["id"])
	# Fronts look to where people arrive.
	var ahead: Vector3 = place["landing"] - point if (place["landing"] as Vector3).is_finite() else Vector3(-point.x, 0.0, -point.z)
	var turn := atan2(ahead.x, ahead.z)
	if source.has("gate"):
		turn = atan2(source["gate"][0], source["gate"][1])
	match kind:
		"city":
			pass
		"camp", "leader":
			_build_camp(source, place, turn, number)
		"house":
			_build_home(place)
		"world_tree":
			_put("world_tree", _turned(turn, 1.0, point))
			var life := WorldTree.new()
			life.name = "Leaves"
			life.transform = _turned(turn, 1.0, point)
			_group.add_child(life)
			life.owner = _scene
		"giant_tree":
			_put(["giant_trunk_a", "giant_trunk_b"][number % 2], _turned(turn, rng.randf_range(0.9, 1.15), point))
			_grow(point, 20.0, 8.5, 13, 2.4, number)
		"blossom_tree":
			_put(["giant_trunk_b", "giant_trunk_a"][number % 2], _turned(turn, 1.0, point))
			_grow(point, 18.0, 9.0, 15, 2.2, number, true)
			for angle: float in [0.7, 2.6, 4.4]:
				_put("stone_lantern", _turned(angle, 1.0, _ground(point.x + cos(angle) * 11.0, point.z + sin(angle) * 11.0)))
		"relay":
			_put("beacon_green", _turned(turn, 0.8 + 0.12 * (number % 3), point), "res://assets/ruins")
			for angle: float in [1.0, 3.1, 5.2]:
				_put("relay_pylon_green", _turned(angle, 1.0, _ground(point.x + cos(angle) * 14.0, point.z + sin(angle) * 14.0)), "res://assets/ruins")
		"sky_island":
			if number == LAMP_ISLAND:
				# Nearer to the house than the plan has it, and out of the snow of its mountain.
				var home: Dictionary = Landscape.place_named("Home")
				var nearer := Vector2(point.x, point.z).lerp(Vector2(home["x"], home["z"]), LAMP_ISLAND_NEARER)
				point = _ground(nearer.x, nearer.y)
			_build_sky_island(point, number, rng)
			place["point"] = Vector3(point.x, maxf(point.y, Landscape.SEA_LEVEL), point.z)
		"island":
			_put("moon_gate_" + "abc"[number % 3], _turned(turn, 0.75, point))
			for side: float in [-1.0, 1.0]:
				_put("stone_lantern", _turned(turn, 1.0, _ground(point.x + side * 5.0 * cos(turn), point.z - side * 5.0 * sin(turn))))
		_:
			var model: String = "lookout" if kind == "viewpoint" else kind
			var size := 1.0 if model in FIXED else rng.randf_range(0.82, 1.2)
			if kind == "sea_gate":
				point.y = Landscape.SEA_LEVEL
			elif kind == "viewpoint":
				turn += PI
			_put("%s_%s" % [model, "abc"[number % int(SHAPES[model])]], _turned(turn, size, point))


## A floating island that looks towards the house, with lesser lands drifting around it.
func _build_sky_island(point: Vector3, number: int, rng: RandomNumberGenerator) -> void:
	var foot := maxf(point.y, Landscape.SEA_LEVEL)
	# The one with the lamp stands higher, clear of the trees around the house.
	var is_lit := number == LAMP_ISLAND
	var high := foot + (138.0 if is_lit else 78.0 + (number % 3) * 9.0)
	var size := 1.35 if is_lit else 1.0
	var home: Dictionary = Landscape.place_named("Home")
	var turn := atan2(float(home["x"]) - point.x, float(home["z"]) - point.z)
	var model := "sky_island_" + ("d" if is_lit else "abc"[number % 3])
	_put_sky_land(model, _turned(turn, size, Vector3(point.x, high, point.z)), high - foot)
	for index in range(3):
		# Never before the island's face, where the view from the house lies.
		var angle := turn + PI + (index - 1) * 1.35 + rng.randf_range(-0.25, 0.25)
		var out := rng.randf_range(50.0, 66.0) * size
		var at := Vector3(point.x + sin(angle) * out, high + [15.0, -9.0, 24.0][index] + rng.randf_range(-3.0, 3.0), point.z + cos(angle) * out)
		# Clear of the slope of a mountain beside it, with room for its water.
		var under := maxf(_ground(at.x, at.z).y, Landscape.SEA_LEVEL)
		at.y = maxf(at.y, under + 52.0)
		_put_sky_land("sky_rock_" + "ab"[(number + index) % 2], _turned(rng.randf() * TAU, rng.randf_range(0.8, 1.15), at), at.y - under)


func _put_sky_land(model: String, at: Transform3D, above: float) -> void:
	_put(model, at)
	var life := SkyLand.new()
	life.name = model.to_pascal_case() + "Life"
	life.transform = at
	life.land = model
	life.drop = clampf(above * 0.62 / at.basis.get_scale().y, 20.0, 58.0)
	_group.add_child(life, true)
	life.owner = _scene


func _grow(point: Vector3, high: float, reach: float, count: int, size: float, number: int, is_pink := false) -> void:
	var crown := GreatCrown.new()
	crown.name = "Crown"
	crown.position = point
	crown.height = high
	crown.reach = reach
	crown.count = count
	crown.size = size
	crown.number = number
	crown.is_pink = is_pink
	_group.add_child(crown)
	crown.owner = _scene


func _build_camp(source: Dictionary, place: Dictionary, turn: float, number: int) -> void:
	var plan := CampPlan.new(source["size"], source["setting"], source["radius"], number)
	var middle := _turned(turn, 1.0, place["point"])
	for model: String in plan.things:
		for spot: Transform3D in plan.things[model]:
			var at := middle * spot
			at.origin.y = _ground(at.origin.x, at.origin.z).y + spot.origin.y
			_put(model, at)
	var points := PackedVector3Array()
	for spot in plan.points:
		var at := middle * spot
		at.y = _ground(at.x, at.z).y + spot.y
		points.append(at)
	place["points"] = points
	_describe_camp(plan, middle, place)
	place["gate"] = Vector3(sin(turn), 0.0, cos(turn))
	# One arrives where the path meets the gate.
	var before := _ground(place["point"].x + sin(turn) * (float(place["radius"]) + 10.0), place["point"].z + cos(turn) * (float(place["radius"]) + 10.0))
	if before.y > Landscape.SEA_LEVEL + 1.0 and not _is_wet(before):
		place["landing"] = before


## What enemies need to know about the camp, on the finished ground; see docs/world_places.md.
func _describe_camp(plan: CampPlan, middle: Transform3D, place: Dictionary) -> void:
	var gates: Array[Dictionary] = []
	for gate in plan.gates:
		gates.append({"point": _grounded(middle, gate["point"]), "out": middle.basis * gate["out"], "width": gate["width"], "state": gate["state"]})
	var posts: Array[Dictionary] = []
	for index in range(plan.posts.size()):
		posts.append({"point": place["points"][index], "look": middle.basis * plan.posts[index]["look"], "duty": plan.posts[index]["duty"]})
	var cover: Array[Dictionary] = []
	for one in plan.cover:
		cover.append({"point": _grounded(middle, one["point"]), "to": middle.basis * one["to"], "high": one["high"], "wide": one["wide"]})
	place["gates"] = gates
	place["posts"] = posts
	place["cover"] = cover
	for walk: StringName in [&"patrol", &"rounds"]:
		var line := PackedVector3Array()
		for spot: Vector3 in plan.get(walk):
			line.append(_grounded(middle, spot))
		place[String(walk)] = line


func _grounded(middle: Transform3D, spot: Vector3) -> Vector3:
	var at := middle * spot
	return Vector3(at.x, _ground(at.x, at.z).y + spot.y, at.z)


func _build_home(place: Dictionary) -> void:
	var middle := _turned(HOME_TURN, 1.0, place["point"])
	# The highest ground under the walls decides, so that no grass comes through the floor.
	var top := -INF
	for x: float in [-5.5, 0.0, 5.5, 10.0]:
		for z: float in [-4.2, 0.0, 4.2]:
			var at := middle * Vector3(x, 0.0, z)
			top = maxf(top, _ground(at.x, at.z).y)
	middle.origin.y = top - 0.12
	_put("home", middle)
	# In the middle of the walls, at the front and towards the terrace.
	_put("door_home", middle * Transform3D(Basis.IDENTITY, Vector3(-1.6, 0.31, 4.09)))
	_put("door_home", middle * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(5.39, 0.31, 1.6)))
	var garden := [
		["flower_bed_a", 2.9, 5.6, 0.0], ["flower_bed_b", -5.6, 6.0, 0.0], ["mailbox", 0.4, 10.2, 0.2], ["stone_lantern", -3.6, 9.0, 0.0],
		["stone_lantern", 12.4, 5.6, 0.0], ["vegetables", -9.4, -1.0, 0.1], ["garden_bench", 13.2, -4.2, -0.9], ["flower_bed_b", 12.6, 1.0, PI * 0.5],
		["flower_bed_a", 0.0, -6.4, 0.0],
	]
	for row: Array in garden:
		_garden(middle, row[0], row[1], row[2], row[3])
	# A white fence around the garden, open where the path comes in.
	for index in range(9):
		var along := -12.0 + index * 3.0
		_garden(middle, "fence", along, -9.0, 0.0)
		if absf(along + 1.6) > 2.6:
			_garden(middle, "fence", along, 11.6, 0.0)
	for index in range(6):
		_garden(middle, "fence", -13.5, -7.4 + index * 3.1, PI * 0.5)
	# On the lawn before the house the two may talk in the evening.
	var talk := DialogueSpot.new()
	talk.name = "TalkAtHome"
	talk.place = &"home"
	talk.radius = 5.0
	var lawn := middle * Vector3(6.4, 0.0, 9.0)
	talk.position = _ground(lawn.x, lawn.z)
	_group.add_child(talk)
	talk.owner = _scene
	var doorstep := middle * Vector3(-1.6, 0.0, 8.0)
	place["landing"] = _ground(doorstep.x, doorstep.z)
	place["facing"] = middle.origin + Vector3.UP * 1.5
	place["turn"] = HOME_TURN


func _garden(middle: Transform3D, model: String, x: float, z: float, turn: float) -> void:
	var at := middle * Transform3D(Basis(Vector3.UP, turn), Vector3(x, 0.0, z))
	at.origin.y = _ground(at.origin.x, at.origin.z).y
	_put(model, at)

extends SceneTree
## Makes resources/world/places.tres from the plan of the world and its finished ground.
## Run it after tools/create_first_terrain_region.gd:
## godot --headless --path . --script res://tools/build_places.gd

const REGION := "res://scenes/world/regions/validation_meadow.tscn"
const Landscape = preload("res://scripts/world/landscape_builder.gd")
## Kinds of the plan that the map and others know by their own names.
const OWN_KINDS := ["city", "camp", "leader", "house", "viewpoint", "island", "world_tree", "sky_island"]
## Read from the water itself by everyone who needs them.
const SKIPPED := ["waterfall", "lake", "ice"]
const CAMP_NAMES := {
	"forest": ["Hollow Bough Camp", "Greenwatch", "Owl Post", "Mossgate", "Deepwood Yard", "Fernwall"],
	"desert": ["Dustmark", "Redledge Camp", "Kiln Post", "Sunscar Yard", "Drywell Fort", "Amber Watch"],
	"snow": ["Frostgate", "White Post", "Rime Yard", "Coldhorn Camp", "Icefall Watch", "Pale Fort"],
	"coast": ["Saltwatch", "Driftwood Camp", "Tidewall", "Gull Post", "Foamgate", "Anchor Yard"],
	"green": ["Millfield Camp", "Hillgate", "Barrow Post", "Longgrass Yard", "Crossway Fort", "Lark Watch"],
}
## How many enemies a camp of a size is made for, and how many spawn points it has.
const CAMP_STRENGTH := {"outpost": 3, "camp": 5, "fort": 8, "stronghold": 14}
const CAMP_LIVES := {
	"forest": "a trooper group with Thorn or Vesk", "desert": "a trooper group with Cinder or Mirage",
	"snow": "a trooper group with Rook", "coast": "a trooper group with Wisp", "green": "a trooper group with Noct at night",
}
const PREFIXES := ["Old", "Silent", "High", "Far", "Lost", "First", "Last", "Low", "Bright"]

var _data: Object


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
	for source: Dictionary in Landscape.plan["places"]:
		if source["kind"] in SKIPPED:
			continue
		found.places.append(_entry(source, used))
	var error := ResourceSaver.save(found, WorldPlaces.PATH)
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
		place["suits"] = CAMP_LIVES[source["setting"]] if kind == "camp" else "Sovra with her elites and troopers"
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

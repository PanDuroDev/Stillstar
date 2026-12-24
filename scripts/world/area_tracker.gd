class_name AreaTracker
extends Node
## Names the area the player stands in, for the interface, and tells its kind, for sounds.
## Cities name themselves: a Node3D in the group `ruined_city` with the metadata `radius` and
## `area_name`. Everywhere else the climate map and the plan's districts give both, so any
## point of the world has an answer, near the player or not.

signal entered(area: String)

const GROUP := &"area_tracker"
const CITY_GROUP := &"ruined_city"
const SAMPLE_INTERVAL := 0.4
## A new area must hold this many samples, so a border does not flicker.
const SAMPLES_TO_ENTER := 2
const MEADOW := "Meadow"
const SNOWFIELDS := "Snowfields"
const DESERT := "Desert"
const COAST := "Coast"
const CITY := "City"
const KINDS: Dictionary[ClimateField.Climate, String] = {
	ClimateField.Climate.TEMPERATE: MEADOW, ClimateField.Climate.SNOW: SNOWFIELDS,
	ClimateField.Climate.DESERT: DESERT, ClimateField.Climate.COAST: COAST,
}
## What a district's land is called, by the climate and the look that tools/plan_world.py gave it.
## Short, because the small map has room for about fifteen letters.
const NAMES := {
	"green": {"Skybell": "Skybell Meadow", "Goldgrass": "Goldgrass", "Blossom": "Blossom Fields", "Windgrass": "Windgrass", "Lavender": "Lavender Fields"},
	"forest": {"Cedar": "Cedar Woods", "Blossom": "Blossom Woods", "Maple": "Maple Woods", "Glowcap": "Glowcap Dell", "Bamboo": "Bamboo Grove"},
	"desert": {"Red Rock": "Red Canyons", "Gold Dune": "Golden Dunes", "Rose Sand": "Rose Sands", "Crystal": "Crystal Sands"},
	"snow": {"White Birch": "Birch Snows", "Blue Ice": "Blue Ice", "Starfrost": "Starfrost"},
}

@export var player_path: NodePath

var area: String = ""
## MEADOW, SNOWFIELDS, DESERT, COAST, or CITY.
var kind: String = ""

var _candidate: String = ""
var _held: int = 0
var _until_sample: float = 0.0


## The city whose circle holds a point, or null.
static func city_at(tree: SceneTree, point: Vector3) -> Node3D:
	for city: Node3D in tree.get_nodes_in_group(CITY_GROUP):
		var gap := city.global_position - point
		if Vector2(gap.x, gap.z).length() < float(city.get_meta(&"radius", 0.0)):
			return city
	return null


static func kind_at(tree: SceneTree, point: Vector3) -> String:
	if city_at(tree, point) != null:
		return CITY
	return KINDS[ClimateField.strongest(ClimateField.shares(ClimateField.sample(point)))]


## The name of the land around a point outside the cities.
static func land_name(point: Vector3) -> String:
	var climate := ClimateField.strongest(ClimateField.shares(ClimateField.sample(point)))
	var district := LandscapeBuilder.district_at(point.x, point.z)
	match climate:
		ClimateField.Climate.SNOW: return NAMES["snow"][district["snow"]]
		ClimateField.Climate.DESERT: return NAMES["desert"][district["desert"]]
		ClimateField.Climate.COAST: return "%s Coast" % district["green"]
	var land := "forest" if district["main"] == "forest" else "green"
	return NAMES[land][district[land]]


func _ready() -> void:
	add_to_group(GROUP)


func _process(delta: float) -> void:
	_until_sample -= delta
	if _until_sample > 0.0:
		return
	_until_sample = SAMPLE_INTERVAL
	var player := get_node_or_null(player_path) as Node3D
	if player != null:
		_consider(_area_at(player.global_position))
		kind = kind_at(get_tree(), player.global_position)


func _area_at(point: Vector3) -> String:
	var city := city_at(get_tree(), point)
	if city != null:
		return str(city.get_meta(&"area_name", "Ruined City"))
	return land_name(point)


func _consider(found: String) -> void:
	if found.is_empty() or found == area:
		_candidate = area
		_held = 0
		return
	_held = _held + 1 if found == _candidate else 1
	_candidate = found
	if _held >= SAMPLES_TO_ENTER or area.is_empty():
		area = found
		entered.emit(area)

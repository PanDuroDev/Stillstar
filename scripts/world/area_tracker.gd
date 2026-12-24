class_name AreaTracker
extends Node
## Names the area the player stands in, for the interface. Cities name themselves: a Node3D
## in the group `ruined_city` with the metadata `radius` and `area_name`.

signal entered(area: String)

const GROUP := &"area_tracker"
const CITY_GROUP := &"ruined_city"
const SAMPLE_INTERVAL := 0.4
## A new area must hold this many samples, so a border does not flicker.
const SAMPLES_TO_ENTER := 2
## Sand this close above the sea is the coast.
const COAST_HEIGHT := 9.0

@export var player_path: NodePath
@export var sea_path: NodePath
## Sand west of this line is a beach, not the desert.
@export var desert_west_edge := 540.0

var area: String = ""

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


## The area that a kind of ground belongs to, or "" where it fits several.
static func name_for(kind: GroundKind.Kind, is_east: bool, above_sea: float) -> String:
	match kind:
		GroundKind.Kind.SNOW:
			return "Snowfields"
		GroundKind.Kind.GRASS:
			return "Meadow"
		GroundKind.Kind.RED_ROCK:
			return "Desert"
		GroundKind.Kind.SAND:
			if is_east:
				return "Desert"
			return "Coast" if above_sea < COAST_HEIGHT else ""
	return ""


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


func _area_at(point: Vector3) -> String:
	var city := city_at(get_tree(), point)
	if city != null:
		return str(city.get_meta(&"area_name", "Ruined City"))
	var sea := get_node_or_null(sea_path) as Node3D
	var above_sea := point.y - sea.global_position.y if sea != null else INF
	return name_for(GroundKind.of_terrain(get_tree(), point), point.x > desert_west_edge, above_sea)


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

class_name WorldAtlas
extends Node
## Knows every place that the map can show, and watches the player discover them. The map,
## the small map, the compass, and the sign in the world all ask here. See docs/world_map.md.
##
## Nothing is made up: cities, waters, falls, and bridges are read from the nodes of the
## world, and summits from its terrain.

## The player came to a place for the first time.
signal found(mark: MapMark)
## Pins, the target, or the hidden groups are not what they were.
signal changed

const GROUP := &"world_atlas"
## Nodes that mark themselves, such as camps; see mark_node().
const MARK_GROUP := &"map_mark"
const MARK_KINDS: Array[StringName] = [&"camp", &"leader"]
const SAMPLE_TIME := 0.4
const SAVE_TIME := 15.0
## Land opens this far around the player, and this far from a summit.
const SIGHT := 110.0
const FAR_SIGHT := 300.0
const ENEMY_SIGHT := 70.0
## A target nearer than this has been reached.
const ARRIVAL := 10.0
const LEAST_FALL := 5.0
const Landscape = preload("res://scripts/world/landscape_builder.gd")

@export var player_path: NodePath
@export var region_path: NodePath
## A resource with an array `places`. Each entry, a Dictionary or an object, has id, kind,
## title, point, and reach, and may have landing and facing. Its kinds replace what is read
## from the nodes; without the file the nodes are enough.
@export_file("*.tres", "*.res") var places_file: String = ""

var journal := MapJournal.new()
var places: Array[MapMark] = []
var land: MapLand
## What the journal has opened, for the shader.
var veil: ImageTexture
## Where the journal is kept. Empty while nothing may be written, as in tests and tools.
var file: String = ""

var _shown_land: int = -1
var _until_sample: float = 0.0
var _until_save: float = SAVE_TIME
var _marks_of_nodes: Dictionary[int, MapMark] = {}

@onready var player: PlayerController = get_node(player_path) as PlayerController
@onready var _region: Node = get_node(region_path)


static func of(node: Node) -> WorldAtlas:
	return node.get_tree().get_first_node_in_group(GROUP) as WorldAtlas


## Puts a thing on the map: a camp or its leader. The mark follows it, shows once the land
## around it is open, and goes when the node does. The group and the metadata can also be
## set in the editor.
static func mark_node(node: Node3D, kind: StringName, title: String) -> void:
	node.set_meta(&"map_kind", kind)
	node.set_meta(&"map_title", title)
	node.add_to_group(MARK_GROUP)


func _ready() -> void:
	add_to_group(GROUP)
	land = load(MapLand.PATH) as MapLand
	journal.world = land.world
	veil = ImageTexture.create_from_image(journal.veil())
	if GameMenu.is_launched(owner):
		file = MapJournal.FILE
		journal.restore(file)
		_ground_pins.call_deferred()
	_gather.call_deferred()


## Pins from an older world stand on the ground of this one, and those beyond its walls go.
func _ground_pins() -> void:
	for pin: MapMark in journal.pins.duplicate():
		if not land.limit.has_point(pin.place()):
			journal.remove_pin(pin)
		else:
			pin.point = ground_at(pin.place())


## The ground, or the water above it.
func ground_at(place: Vector2) -> Vector3:
	var point := Vector3(place.x, 0.0, place.y)
	var height := player.ground_height_at(point)
	point.y = maxf(height, WaterSurface.highest_level_at(get_tree(), point)) if is_finite(height) else 0.0
	return point


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		save()


func save() -> void:
	_until_save = SAVE_TIME
	if not file.is_empty() and journal.is_changed:
		var error := journal.save(file)
		if error != OK:
			push_warning("The map could not be saved: %s." % error_string(error))


# --- Places -------------------------------------------------------------------------


func _gather() -> void:
	places.clear()
	var shared := _add_shared()
	_add(&"start", "Starting Point", (player.get_node(player.spawn_point_path) as Node3D).global_position)
	for city: Node3D in get_tree().get_nodes_in_group(AreaTracker.CITY_GROUP):
		if not &"city" in shared:
			_add(&"city", str(city.get_meta(&"area_name", "Ruined City")), city.global_position, float(city.get_meta(&"radius", 80.0)) * 0.8)
		for thing: Node3D in city.get_children():
			var model := thing.scene_file_path.get_file()
			if model.begins_with("beacon"):
				_add(&"beacon", "Beacon", thing.global_position, 20.0)
			elif model.begins_with("leaning_tower"):
				_add(&"tower", "Leaning Tower", thing.global_position, 28.0)
	_add(&"crater", "Crater", Vector3(Landscape.CRATER_CENTER.x, 0.0, Landscape.CRATER_CENTER.y), 22.0)
	_add(&"island", "Island", Vector3(Landscape.SEA_ISLAND.x, 0.0, Landscape.SEA_ISLAND.y), 45.0)
	for water: WaterSurface in get_tree().get_nodes_in_group(WaterSurface.GROUP):
		if not water.course.is_empty():
			_add_river(water.course)
		elif is_finite(water.radius):
			_add(&"lake", "Lake", water.global_position, water.radius + 15.0)
	for ice: Node3D in _region.find_children("Ice*", "StaticBody3D", true, false):
		_add(&"ice", "Frozen Lake", ice.global_position, 60.0)
	for bridge: Node3D in _region.find_children("Bridge*", "Node3D", true, false):
		if bridge.get_parent().name == &"StructuresRoot":
			_add(&"bridge", "Bridge", bridge.global_position, 25.0)
	for top in land.summits:
		_add(&"summit", "Summit %d M" % roundi(top.y), top, 30.0)
	for mark in places:
		if mark.kind == &"start" and journal.find(mark.id):
			journal.open_land(mark.place(), SIGHT)
	changed.emit()


## Takes the places of the shared list and returns the kinds that it knows.
func _add_shared() -> Array[StringName]:
	var kinds: Array[StringName] = []
	if places_file.is_empty() or not ResourceLoader.exists(places_file):
		return kinds
	var entries: Variant = load(places_file).get(&"places")
	for entry: Variant in entries if entries is Array else []:
		if not (entry is Dictionary or entry is Object) or not entry.get(&"point") is Vector3:
			continue
		var reach: Variant = entry.get(&"reach")
		var mark := MapMark.new(StringName(str(entry.get(&"kind"))), str(entry.get(&"title")), entry.get(&"point"), reach if reach is float else 40.0)
		mark.id = str(entry.get(&"id"))
		if entry.get(&"landing") is Vector3:
			mark.landing = entry.get(&"landing")
		if entry.get(&"facing") is Vector3:
			mark.facing = entry.get(&"facing")
		if mark.group().is_empty():
			push_warning("The map has no sign for the kind %s." % mark.kind)
			continue
		places.append(mark)
		if not mark.kind in kinds:
			kinds.append(mark.kind)
	return kinds


func _add(kind: StringName, title: String, point: Vector3, reach: float = 40.0) -> void:
	var height := player.ground_height_at(point)
	places.append(MapMark.new(kind, title, Vector3(point.x, height if is_finite(height) else point.y, point.z), reach))


## The falls of a river and the place where it meets the sea.
func _add_river(course: PackedVector4Array) -> void:
	var top := NAN
	for index in range(1, course.size() + 1):
		var from := course[index - 1]
		var is_falling := false
		if index < course.size():
			var to := course[index]
			is_falling = from.y - to.y > Vector2(from.x - to.x, from.z - to.z).length() * 0.5
		if is_falling and is_nan(top):
			top = from.y
		elif not is_falling and not is_nan(top):
			if top - from.y >= LEAST_FALL:
				_add(&"fall", "Waterfall %d M" % roundi(top - from.y), Vector3(from.x, from.y, from.z), 45.0)
			top = NAN
	var end := course[course.size() - 1]
	if absf(end.y - Landscape.SEA_LEVEL) < 1.0:
		_add(&"mouth", "River Mouth", Vector3(end.x, end.y, end.z), 60.0)


## Everything that belongs on the map now: places, camps, and pins.
func marks() -> Array[MapMark]:
	var all: Array[MapMark] = places.duplicate()
	all.append_array(_camps())
	all.append_array(journal.pins)
	return all


func _camps() -> Array[MapMark]:
	var shown: Array[MapMark] = []
	for node in get_tree().get_nodes_in_group(MARK_GROUP):
		var thing := node as Node3D
		var kind := StringName(str(node.get_meta(&"map_kind", "")))
		if thing == null or not kind in MARK_KINDS:
			continue
		var key := thing.get_instance_id()
		if not key in _marks_of_nodes:
			var made := MapMark.new(kind, "", thing.global_position, 0.0)
			made.id = "node:%s" % thing.get_path()
			made.node = weakref(thing)
			_marks_of_nodes[key] = made
		var mark := _marks_of_nodes[key]
		mark.title = str(node.get_meta(&"map_title", String(kind).capitalize())).left(MapJournal.LONGEST_NAME)
		mark.point = thing.global_position
		if journal.is_open(mark.place()):
			shown.append(mark)
	return shown


## Living enemies around the player, for the small map.
func enemies_near(reach: float = ENEMY_SIGHT) -> Array[Node3D]:
	var near: Array[Node3D] = []
	for node: Node3D in get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		var life := Damageable.of(node)
		if life != null and life.is_alive() and node.global_position.distance_to(player.global_position) < reach:
			near.append(node)
	return near


func is_found(mark: MapMark) -> bool:
	return mark.is_pin() or mark.node != null or journal.is_found(mark.id)


## A place shows on open land, and a pin always.
func is_shown(mark: MapMark) -> bool:
	if mark.group() in journal.hidden and mark.id != journal.target:
		return false
	return is_found(mark) or journal.is_open(mark.place())


## Name of the area around a point, in the words of the AreaTracker.
func area_of(point: Vector3) -> String:
	var tracker := get_tree().get_first_node_in_group(AreaTracker.GROUP) as AreaTracker
	return tracker._area_at(point) if tracker != null else ""


# --- The target ---------------------------------------------------------------------


func target() -> MapMark:
	if journal.target.is_empty():
		return null
	for mark in marks():
		if mark.id == journal.target:
			return mark
	return null


func aim_for(mark: MapMark) -> void:
	journal.target = mark.id if mark != null else ""
	touch()


## Tells everyone that something was changed by hand.
func touch() -> void:
	journal.is_changed = true
	changed.emit()


# --- Watching -----------------------------------------------------------------------


func _process(delta: float) -> void:
	_until_save -= delta
	if _until_save <= 0.0:
		save()
	_until_sample -= delta
	if _until_sample > 0.0:
		return
	_until_sample = SAMPLE_TIME
	look_around()


func look_around() -> void:
	var here := MapLand.place_of(player.global_position)
	if not land.world.has_point(here):
		return
	journal.open_land(here, SIGHT)
	for mark in places:
		if here.distance_to(mark.place()) < mark.reach and journal.find(mark.id):
			if mark.kind == &"summit":
				journal.open_land(mark.place(), FAR_SIGHT)
			found.emit(mark)
	var goal := target()
	if goal != null and here.distance_to(goal.place()) < maxf(goal.reach * 0.9, ARRIVAL):
		aim_for(null)
	refresh_veil()


func refresh_veil() -> void:
	if _shown_land != journal.land_version:
		_shown_land = journal.land_version
		veil.update(journal.veil())

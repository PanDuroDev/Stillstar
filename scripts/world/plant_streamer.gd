class_name PlantStreamer
extends Node
## Keeps the plants around the camera and no others: trees as far as they are drawn, grass and
## flowers only near. Four times the land holds 1.3 million plants, and Terrain3D would keep
## all of them on the video card. Files are read and unpacked on worker threads.

const GROUP := &"plant_streamer"
const PLAN_INTERVAL := 0.2
## Metres past which a group is let go again, beyond where it is asked for.
const SPARE := 90.0
## An eye that moves this far in one frame has jumped: a start, a journey, or a cut.
const JUMP := 40.0
## After a jump, all that grows this near stands before the next picture.
const AT_ONCE := 60.0
## Low plants bend away from the player, and from the nearest others that walk this near to the eye.
const WALKERS := 4
const WALKER_REACH := 26.0
const WALKER_GROUPS: Array[StringName] = [&"player", PlayerCombat.TARGET_GROUP]
const BEND_RADIUS := 0.85

## One set of meshes that come and go together.
class Layer:
	var meshes: PackedInt32Array
	var reach: float
	var tiles: Dictionary[Vector2i, bool] = {}

@export_dir var folder: String = ""
@export var tree_meshes: PackedInt32Array
@export var low_meshes: PackedInt32Array
@export_range(100.0, 1500.0, 1.0) var tree_reach: float = 660.0
@export_range(40.0, 400.0, 1.0) var low_reach: float = 100.0

var _layers: Array[Layer] = []
var _terrain: Object
var _tile_size: float = 256.0
var _until_plan: float = 0.0
var _last_eye := Vector3.INF
## Running tasks: task id -> [layer index, tile, box that the worker fills].
var _tasks: Dictionary[int, Array] = {}
## Trees of tiles where one was felled, which must not grow back.
var _kept: Dictionary[Vector2i, Dictionary] = {}
var _touched: Dictionary[Vector2i, bool] = {}
var _reading := Mutex.new()
var _low_paints: Array[ShaderMaterial] = []
var _walkers: Array[Node3D] = []


func _ready() -> void:
	add_to_group(GROUP)
	_terrain = GroundKind.find_terrain(get_tree())
	if _terrain == null:
		set_process(false)
		return
	_tile_size = float(_terrain.get("region_size")) * float(_terrain.get("vertex_spacing"))
	for pair: Array in [[tree_meshes, tree_reach], [low_meshes, low_reach]]:
		var layer := Layer.new()
		layer.meshes = pair[0]
		layer.reach = pair[1]
		_layers.append(layer)
	_low_paints = _find_low_paints()


## The materials of the low plants, each once.
func _find_low_paints() -> Array[ShaderMaterial]:
	var paints: Array[ShaderMaterial] = []
	var assets: Object = _terrain.get("assets")
	for mesh in low_meshes:
		var kind: Object = assets.call("get_mesh_asset", mesh) if assets != null else null
		var model := kind.call("get_mesh", 0) as Mesh if kind != null else null
		var paint := model.surface_get_material(0) as ShaderMaterial if model != null else null
		if paint != null and paint.shader.resource_path.ends_with("foliage_wind.gdshader") and not paints.has(paint):
			paints.append(paint)
	return paints


## Marks the trees of a tile as changed by the player.
static func remember(tree: SceneTree, tile: Vector2i) -> void:
	var streamer := tree.get_first_node_in_group(GROUP) as PlantStreamer
	if streamer != null:
		streamer._touched[tile] = true


func path_of(tile: Vector2i) -> String:
	return folder.path_join("%d_%d.res" % [tile.x, tile.y])


func _process(delta: float) -> void:
	_finish_one()
	_bend_plants()
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	if not _last_eye.is_finite() or eye.distance_to(_last_eye) > JUMP:
		fill(eye, AT_ONCE)
	_last_eye = eye
	_until_plan -= delta
	if _until_plan > 0.0:
		return
	_until_plan = PLAN_INTERVAL
	_plan(eye)
	_walkers = _find_walkers(eye)


func _find_walkers(eye: Vector3) -> Array[Node3D]:
	var near: Array[Node3D] = []
	for group in WALKER_GROUPS:
		for node in get_tree().get_nodes_in_group(group):
			var walker := node as Node3D
			if walker != null and walker.global_position.distance_squared_to(eye) < WALKER_REACH * WALKER_REACH:
				near.append(walker)
	near.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	return near.slice(0, WALKERS)


func _bend_plants() -> void:
	var spots := PackedVector4Array()
	for walker in _walkers:
		if is_instance_valid(walker) and walker.is_inside_tree():
			var at := walker.global_position
			spots.append(Vector4(at.x, at.y, at.z, BEND_RADIUS))
	spots.resize(WALKERS)
	for paint in _low_paints:
		paint.set_shader_parameter("walkers", spots)


## Asks for the nearest first, trees or low plants, out to `reach` at most.
func _plan(eye: Vector3, reach := INF) -> void:
	var wanted: Array[Vector3i] = []
	for index in range(_layers.size()):
		var layer := _layers[index]
		for tile: Vector2i in layer.tiles.keys():
			if layer.tiles[tile] and _gap(eye, tile) > layer.reach + SPARE:
				_let_go(index, tile)
		var far := minf(layer.reach, reach)
		var low := Vector2i(((Vector2(eye.x, eye.z) - Vector2.ONE * far) / _tile_size).floor())
		var high := Vector2i(((Vector2(eye.x, eye.z) + Vector2.ONE * far) / _tile_size).floor())
		for z in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				var tile := Vector2i(x, z)
				if not layer.tiles.has(tile) and _gap(eye, tile) < far and ResourceLoader.exists(path_of(tile)):
					wanted.append(Vector3i(x, z, index))
	wanted.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return _gap(eye, Vector2i(a.x, a.y)) < _gap(eye, Vector2i(b.x, b.y)))
	for next in wanted:
		if _tasks.size() >= 4:
			return
		_ask_for(next.z, Vector2i(next.x, next.y))


func _gap(eye: Vector3, tile: Vector2i) -> float:
	var middle := (Vector2(tile) + Vector2.ONE * 0.5) * _tile_size
	var away := (Vector2(eye.x, eye.z) - middle).abs() - Vector2.ONE * _tile_size * 0.5
	return away.max(Vector2.ZERO).length()


func _ask_for(index: int, tile: Vector2i) -> void:
	var layer := _layers[index]
	layer.tiles[tile] = false
	if index == 0 and _kept.has(tile):
		_show(index, tile, _kept[tile])
		return
	var box := []
	var path := path_of(tile)
	var meshes := layer.meshes
	var work := func() -> void:
		# Through the cache: without it Godot reads the script again too, and may leave it off.
		_reading.lock()
		var file := ResourceLoader.load(path) as PlantTile
		_reading.unlock()
		if file == null:
			push_error("Could not read the plants in %s." % path)
		box.append(file.unpack(meshes) if file != null else {})
	_tasks[WorkerThreadPool.add_task(work)] = [index, tile, box]


## Shows at most one tile in a frame.
func _finish_one() -> void:
	for task: int in _tasks:
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			var job := _tasks[task]
			_tasks.erase(task)
			_show(job[0], job[1], _plants_of(job[2]))
			return


## A tile whose file could not be read stays bare.
static func _plants_of(box: Array) -> Dictionary:
	return box[0] if not box.is_empty() and box[0] is Dictionary else {}


func _show(index: int, tile: Vector2i, plants: Dictionary) -> void:
	_layers[index].tiles[tile] = true
	var region: Object = _terrain.get("data").call("get_region", tile)
	if region == null:
		return
	var all: Dictionary = region.get("instances")
	for mesh: int in plants:
		for cell: Vector2i in plants[mesh]:
			plants[mesh][cell][2] = true
		all[mesh] = plants[mesh]
	region.set("instances", all)
	for mesh: int in plants:
		_terrain.get("instancer").call("update_mmis", mesh, tile, false)


func _let_go(index: int, tile: Vector2i) -> void:
	_layers[index].tiles.erase(tile)
	var region: Object = _terrain.get("data").call("get_region", tile)
	if region == null:
		return
	var all: Dictionary = region.get("instances")
	var gone := {}
	for mesh in _layers[index].meshes:
		if all.has(mesh):
			gone[mesh] = all[mesh]
			_terrain.get("instancer").call("clear_by_region", region, mesh)
			all.erase(mesh)
	region.set("instances", all)
	if index == 0 and _touched.has(tile):
		_kept[tile] = gone


## Waits until everything stands that a place needs, or what is nearer to it than `reach`.
func fill(eye: Vector3, reach := INF) -> void:
	for _round in range(400):
		_plan(eye, reach)
		if _tasks.is_empty():
			return
		for task: int in _tasks.keys():
			WorkerThreadPool.wait_for_task_completion(task)
			var job := _tasks[task]
			_tasks.erase(task)
			_show(job[0], job[1], _plants_of(job[2]))


func _exit_tree() -> void:
	for task: int in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()

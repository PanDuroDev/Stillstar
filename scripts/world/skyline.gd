class_name Skyline
extends RefCounted
## How high things stand around a flock of birds: tree crowns, rocks, and buildings on a fine
## grid, and the ground on a coarse one. It is measured once, a small piece per call, while the
## birds feed. Then a bird asks it for the way ahead at the cost of reading an array.

const HALF := 64.0
## Cells of the fine grid are a metre wide.
const SIZE := 128
const GROUND_CELL := 4
const GROUND_SIZE := 33
const BLOCK := 16
const BLOCKS := 8
const PROBE := 2
## Birds keep this far from leaves, beside half the width of a cell.
const CLEARANCE := 0.5
const HALF_DIAGONAL := 0.71
## Shrubs and grass below this are no obstacle.
const LOW := 1.5
const TALLEST := 75.0

var center: Vector3
var is_ready: bool = false

var _corner: Vector2i
var _tops := PackedFloat32Array()
var _ground := PackedFloat32Array()
var _steps: Array[Callable] = []
var _terrain: Node
## Bodies known to be terrain or trunks, whose heights come from the terrain itself.
var _known: Array[RID] = []


func _init(from: Node3D, middle: Vector3) -> void:
	center = middle
	_corner = Vector2i(roundi(middle.x - HALF), roundi(middle.z - HALF))
	_tops.resize(SIZE * SIZE)
	_tops.fill(-INF)
	_terrain = GroundKind.find_terrain(from.get_tree())
	for row in range(GROUND_SIZE):
		_steps.append(_measure_ground.bind(row))
	var cell := roundi(TreeFeller.INSTANCE_CELL)
	for z in range(floori(float(_corner.y) / cell), floori(float(_corner.y + SIZE) / cell) + 1):
		for x in range(floori(float(_corner.x) / cell), floori(float(_corner.x + SIZE) / cell) + 1):
			_steps.append(_measure_trees.bind(Vector2i(x, z)))
	for index in range(BLOCKS * BLOCKS):
		_steps.append(_measure_block.bind(Vector2i(index % BLOCKS, index / BLOCKS)))
	_steps.reverse()


## Does some more of the measuring. Returns true when all is known.
func measure(from: Node3D, steps: int = 1) -> bool:
	for _step in range(steps):
		if _steps.is_empty():
			break
		(_steps.pop_back() as Callable).call(from)
	is_ready = _steps.is_empty()
	return is_ready


## The top of whatever stands at a place, -INF over open ground, and INF past the edge.
func top_at(x: float, z: float) -> float:
	var column := floori(x) - _corner.x
	var row := floori(z) - _corner.y
	if column < 0 or row < 0 or column >= SIZE or row >= SIZE:
		return INF
	return _tops[row * SIZE + column]


func ground_at(x: float, z: float) -> float:
	var u := clampf((x - _corner.x) / GROUND_CELL, 0.0, GROUND_SIZE - 1.001)
	var v := clampf((z - _corner.y) / GROUND_CELL, 0.0, GROUND_SIZE - 1.001)
	var index := int(v) * GROUND_SIZE + int(u)
	var near := lerpf(_ground[index], _ground[index + 1], fmod(u, 1.0))
	var far := lerpf(_ground[index + GROUND_SIZE], _ground[index + GROUND_SIZE + 1], fmod(u, 1.0))
	return lerpf(near, far, fmod(v, 1.0))


## Whether a tree's crown hangs over a place, for one who has no skyline yet.
static func is_under_tree(terrain: Node, place: Vector3) -> bool:
	var cell := Vector2i((Vector2(place.x, place.z) / TreeFeller.INSTANCE_CELL).floor())
	for z in range(-1, 2):
		for x in range(-1, 2):
			for tree in trees_in(terrain, cell + Vector2i(x, z)):
				if Vector2(tree.x - place.x, tree.z - place.z).length() < tree.w + CLEARANCE + HALF_DIAGONAL:
					return true
	return false


## The trees of one square of the terrain's plants: x, top, z, and the reach of the crown.
## They are drawn as instances, so the physics world only knows their trunks.
static func trees_in(terrain: Node, cell: Vector2i) -> Array[Vector4]:
	var found: Array[Vector4] = []
	var width := TreeFeller.INSTANCE_CELL * float(terrain.get("vertex_spacing"))
	var middle := Vector3((cell.x + 0.5) * width, 0.0, (cell.y + 0.5) * width)
	var region: Object = (terrain.get("data") as Object).call("get_regionp", middle)
	if region == null:
		return found
	var across := float(terrain.get("region_size")) * float(terrain.get("vertex_spacing"))
	var corner := Vector2(region.get("location") as Vector2i) * across
	var inner := Vector2i(((Vector2(middle.x, middle.z) - corner) / width).floor())
	var plants: Dictionary = region.get("instances")
	for mesh_id: int in plants:
		if not plants[mesh_id].has(inner):
			continue
		var asset: Object = (terrain.get("assets") as Object).call("get_mesh_asset", mesh_id)
		var title := String(asset.get("name"))
		if not (title.begins_with("tree_") or title.begins_with("cactus")):
			continue
		var box := (asset.call("get_mesh", 0) as Mesh).get_aabb()
		var reach := maxf(maxf(-box.position.x, box.end.x), maxf(-box.position.z, box.end.z))
		for spot: Transform3D in plants[mesh_id][inner][0]:
			var size := spot.basis.y.length()
			# A felled tree stays in the list without any size.
			if box.end.y * size > LOW:
				found.append(Vector4(
					spot.origin.x + corner.x, spot.origin.y + box.end.y * size, spot.origin.z + corner.y, reach * size
				))
	return found


func _measure_ground(_from: Node3D, row: int) -> void:
	var data := _terrain.get("data") as Object if _terrain != null else null
	for column in range(GROUND_SIZE):
		var place := Vector3(_corner.x + column * GROUND_CELL, 0.0, _corner.y + row * GROUND_CELL)
		var height: float = data.call("get_height", place) if data != null else NAN
		_ground.append(center.y if is_nan(height) else maxf(height, LandscapeBuilder.SEA_LEVEL))


func _measure_trees(_from: Node3D, cell: Vector2i) -> void:
	if _terrain == null:
		return
	for tree in trees_in(_terrain, cell):
		var reach := tree.w + CLEARANCE + HALF_DIAGONAL
		for row in range(maxi(floori(tree.z - reach) - _corner.y, 0), mini(ceili(tree.z + reach) - _corner.y, SIZE)):
			var away := row + _corner.y + 0.5 - tree.z
			var across := sqrt(maxf(reach * reach - away * away, 0.0))
			var first := maxi(floori(tree.x - across) - _corner.x, 0)
			for index in range(row * SIZE + first, row * SIZE + mini(ceili(tree.x + across) - _corner.x, SIZE)):
				_tops[index] = maxf(_tops[index], tree.y + CLEARANCE)


## Rocks and buildings: one question for the whole block, and only where something stands there
## a ball is dropped on it every other metre, one row per step.
func _measure_block(from: Node3D, block: Vector2i) -> void:
	var corner := _corner + block * BLOCK
	var space := from.get_world_3d().direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(BLOCK + 2.0, TALLEST * 2.0, BLOCK + 2.0)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = Habitat.WORLD_MASK
	query.transform.origin = Vector3(corner.x + BLOCK * 0.5, center.y, corner.y + BLOCK * 0.5)
	var is_built := false
	var is_new := true
	while is_new and not is_built:
		is_new = false
		query.exclude = _known
		for hit in space.intersect_shape(query):
			var body := hit["collider"] as Node
			if body == null or body.is_class("Terrain3D") or TreeFeller.is_tree(body) or body.is_in_group(&"player"):
				if hit["rid"] not in _known:
					_known.append(hit["rid"])
					is_new = true
			else:
				is_built = true
	if is_built:
		for row in range(0, BLOCK, PROBE):
			_steps.append(_measure_row.bind(corner + Vector2i(0, row)))


func _measure_row(from: Node3D, corner: Vector2i) -> void:
	var space := from.get_world_3d().direct_space_state
	var ball := SphereShape3D.new()
	ball.radius = PROBE * HALF_DIAGONAL + CLEARANCE
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = Habitat.WORLD_MASK
	query.shape = ball
	query.exclude = _known
	query.motion = Vector3.DOWN * TALLEST
	var z := corner.y
	for x in range(corner.x, corner.x + BLOCK, PROBE):
		var ground := ground_at(x + PROBE * 0.5, z + PROBE * 0.5)
		query.transform.origin = Vector3(x + PROBE * 0.5, ground + TALLEST, z + PROBE * 0.5)
		var fall := space.cast_motion(query)
		if fall[0] >= 1.0:
			continue
		var top := ground + TALLEST * (1.0 - fall[0])
		for index: int in [0, 1, SIZE, SIZE + 1]:
			index += (z - _corner.y) * SIZE + x - _corner.x
			_tops[index] = maxf(_tops[index], top)

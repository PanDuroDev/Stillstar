extends SceneTree
## Reads the finished world and makes the land of the map: resources/map/land.res.
## Run it again whenever the terrain, the plants, the water, or the cities are built anew:
## godot --headless --path . --script res://tools/build_map_land.gd

const WORLD := "res://scenes/world/world.tscn"
## Metres of ground in one texel of its map.
const GROUND_CELL := 4
## Larger pictures would not fit into every video card.
const LARGEST_PICTURE := 4096
const CROWN := 2.7
## A thing this high and wide is a house and not a lamp.
const HOUSE := Vector2(3.0, 4.0)
## A top stands this far above everything around it, and this far above the land's low places.
const TOP_REACH := 120.0
const TOP_RISE := 34.0
const LOWEST_TOP := 25.0
const STEEPEST := 45.0
const LABEL_CELL := 16.0
const MOST_NAMES := 4
const NAME_GAP := 1000.0

var _data: Object
var _heights := PackedFloat32Array()
var _side: int
var _ground_side: int
## The corner of the land with the lowest x and z.
var _origin: Vector2
var _tile: int
var _first_tile: Vector2i
var _tracker: AreaTracker


func _initialize() -> void:
	_build.call_deferred()


func _build() -> void:
	var world := (load(WORLD) as PackedScene).instantiate() as Node3D
	root.add_child(world)
	current_scene = world
	paused = true
	for _frame in range(3):
		await process_frame
	var terrain := root.find_child("Terrain3D", true, false)
	var region := terrain.get_parent().get_parent() as Node3D
	_data = terrain.get("data") as Object
	_tracker = get_first_node_in_group(AreaTracker.GROUP) as AreaTracker
	_measure(int(terrain.get("region_size")))
	var land := MapLand.new()
	land.world = Rect2(_origin, Vector2.ONE * _side)
	land.limit = _limit_of(world.get_node_or_null(^"WorldBounds"), land.world)
	print("Land: ", land.world, ", walls at ", land.limit)
	var high := _join("height_map")
	var controls := _join("control_map").get_data().to_int32_array()
	_heights = high.get_data().to_float32_array()
	var trunks: PackedVector4Array = region.get_node(^"VegetationRoot/TreeColliders").get("trunks")
	land.height = _height_picture(high)
	_make_ground(land, controls, trunks, region)
	_make_cover(land, trunks, region)
	land.summits = _find_summits(land, (world.find_child("PlayerSpawnPoint", true, false) as Node3D).global_position)
	_place_names(land)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(MapLand.PATH.get_base_dir()))
	var error := ResourceSaver.save(land, MapLand.PATH, ResourceSaver.FLAG_COMPRESS)
	print("Map land: ", error_string(error), ", summits ", land.summits, ", areas ", land.area_names, land.area_places)
	world.queue_free()
	await process_frame
	quit(error)


## The square that holds every terrain tile.
func _measure(tile: int) -> void:
	_tile = tile
	var places: Array = _data.call("get_region_locations")
	var low: Vector2i = places[0]
	var high: Vector2i = places[0]
	for place: Vector2i in places:
		low = low.min(place)
		high = high.max(place)
	_first_tile = low
	_side = (maxi(high.x - low.x, high.y - low.y) + 1) * tile
	_ground_side = _side / GROUND_CELL
	_origin = Vector2(low * tile)


## How far the walls of the world let anyone go.
static func _limit_of(walls: Node, whole: Rect2) -> Rect2:
	var low := whole.position
	var high := whole.end
	var middle := whole.get_center()
	if walls != null:
		for wall: CollisionShape3D in walls.find_children("*", "CollisionShape3D", true, false):
			var box := wall.global_transform * wall.shape.get_debug_mesh().get_aabb()
			# A wall is long, so its thin side tells which way it stops.
			if box.size.x < box.size.z and box.end.x < middle.x:
				low.x = maxf(low.x, box.end.x)
			elif box.size.x < box.size.z:
				high.x = minf(high.x, box.position.x)
			elif box.end.z < middle.y:
				low.y = maxf(low.y, box.end.z)
			else:
				high.y = minf(high.y, box.position.z)
	return Rect2(low, high - low)


## One picture of all terrain tiles.
func _join(map: String) -> Image:
	var whole := Image.create_empty(_side, _side, false, Image.FORMAT_RF)
	for place: Vector2i in _data.call("get_region_locations"):
		var tile := (_data.call("get_region", place) as Object).get(map) as Image
		whole.blit_rect(tile, Rect2i(0, 0, _tile, _tile), (place - _first_tile) * _tile)
	return whole


## Half numbers are fine enough for heights, and they take half the room.
static func _height_picture(high: Image) -> ImageTexture:
	var half := high.duplicate() as Image
	half.shrink_x2()
	while half.get_width() > LARGEST_PICTURE / 2:
		half.shrink_x2()
	half.convert(Image.FORMAT_RH)
	half.generate_mipmaps()
	return ImageTexture.create_from_image(half)


## Two channels of a picture, packed.
static func _pair_picture(image: Image, first: int, second: int, shrink: int) -> ImageTexture:
	var bytes := image.get_data()
	var pair := PackedByteArray()
	var count := image.get_width() * image.get_height()
	pair.resize(count * 2)
	for index in range(count):
		pair[index * 2] = bytes[index * 4 + first]
		pair[index * 2 + 1] = bytes[index * 4 + second]
	var made := Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RG8, pair)
	if shrink > 1:
		made.shrink_x2()
	while made.get_width() > LARGEST_PICTURE:
		made.shrink_x2()
	var error := made.compress_from_channels(Image.COMPRESS_S3TC, Image.USED_CHANNELS_RG)
	if error != OK:
		push_error("The picture stays large: %s." % error_string(error))
	return ImageTexture.create_from_image(made)


## Packs a picture into a quarter of its size for the video card.
static func _packed_picture(image: Image) -> ImageTexture:
	image.generate_mipmaps()
	var error := image.compress(Image.COMPRESS_BPTC)
	if error != OK:
		push_error("The picture stays large: %s." % error_string(error))
	return ImageTexture.create_from_image(image)


func _height_at(place: Vector2) -> float:
	var spot := Vector2i((place - _origin).round()).clampi(0, _side - 1)
	return _heights[spot.y * _side + spot.x]


# --- Ground -------------------------------------------------------------------------


func _make_ground(land: MapLand, controls: PackedInt32Array, trunks: PackedVector4Array, region: Node) -> void:
	var step := GROUND_CELL
	var shares: Array[PackedFloat32Array] = []
	for _kind in range(8):
		var share := PackedFloat32Array()
		share.resize(_ground_side * _ground_side)
		shares.append(share)
	var weight := 1.0 / (step * step)
	for index in range(controls.size()):
		var bits := controls[index]
		var over := ((bits >> 14) & 255) / 255.0
		var cell := (index / _side / step) * _ground_side + (index % _side) / step
		var low := mini((bits >> 27) & 31, 5)
		var top := mini((bits >> 22) & 31, 5)
		shares[low][cell] += (1.0 - over) * weight
		shares[top][cell] += over * weight
	for trunk in trunks:
		_dab(shares[6], Vector2(trunk.x, trunk.z), 4, 0.05)
	for ice: Node3D in region.get_node(^"EnvironmentEffectsRoot").find_children("Ice*", "StaticBody3D", false, false):
		var reach := roundi(_reach_of(ice) / 4.0)
		var at := Vector2i((MapLand.place_of(ice.global_position) - _origin) / 4.0)
		for y in range(-reach, reach + 1):
			for x in range(-reach, reach + 1):
				if Vector2(x, y).length() <= reach:
					shares[7][(at.y + y) * _ground_side + at.x + x] = 1.0
	var first := Image.create_empty(_ground_side, _ground_side, false, Image.FORMAT_RGBA8)
	var second := first.duplicate() as Image
	for cell in range(_ground_side * _ground_side):
		var spot := Vector2i(cell % _ground_side, cell / _ground_side)
		first.set_pixelv(spot, Color(shares[1][cell], shares[2][cell], shares[3][cell], shares[4][cell]))
		second.set_pixelv(spot, Color(shares[5][cell], minf(shares[6][cell], 1.0), shares[7][cell]))
	land.ground = _packed_picture(first)
	land.ground_more = _packed_picture(second)


func _reach_of(body: Node3D) -> float:
	return _box_of(body).size.x * 0.5


## A soft round dab of paint on the map of the ground.
func _dab(map: PackedFloat32Array, place: Vector2, reach: int, strength: float) -> void:
	var at := (place - _origin) / 4.0
	for y in range(maxi(int(at.y) - reach, 0), mini(int(at.y) + reach + 1, _ground_side)):
		for x in range(maxi(int(at.x) - reach, 0), mini(int(at.x) + reach + 1, _ground_side)):
			var gap := Vector2(x + 0.5, y + 0.5).distance_to(at) / reach
			if gap < 1.0:
				map[y * _ground_side + x] += strength * (1.0 - gap * gap) * 2.0


# --- Edges --------------------------------------------------------------------------


func _make_cover(land: MapLand, trunks: PackedVector4Array, region: Node) -> void:
	var maps: Array[PackedFloat32Array] = []
	for _map in range(3):
		var map := PackedFloat32Array()
		map.resize(_side * _side)
		map.fill(-MapLand.REACH)
		maps.append(map)
	for trunk in trunks:
		_round_off(maps[0], Vector2(trunk.x, trunk.z), CROWN * trunk.w)
	var houses := 0
	for structure: Node3D in region.get_node(^"StructuresRoot").get_children():
		var is_city := structure.is_in_group(AreaTracker.CITY_GROUP)
		var things: Array = structure.get_children() if is_city else [structure]
		for thing: Node3D in things:
			var model := thing.scene_file_path.get_file()
			var is_way := not is_city or model.begins_with("street") or model.begins_with("crossing") or model.begins_with("plaza")
			var box := _box_of(thing)
			if not is_way and (box.size.y < HOUSE.x or minf(box.size.x, box.size.z) < HOUSE.y):
				continue
			houses += 0 if is_way else 1
			_square_off(maps[1 if is_way else 2], thing.global_transform, box)
	print("Houses on the map: ", houses)
	var water := _water(region)
	var bytes := PackedByteArray()
	bytes.resize(_side * _side * 4)
	for index in range(_side * _side):
		for map in range(3):
			bytes[index * 4 + map] = _packed(maps[map][index])
		bytes[index * 4 + 3] = _packed(water[index])
	# Four distances in one packed picture would spoil each other's edges; two do not. Shores
	# and streets are long and even, so in a large world half as many texels do for them.
	var whole := Image.create_from_data(_side, _side, false, Image.FORMAT_RGBA8, bytes)
	land.crowns_and_houses = _pair_picture(whole, 0, 2, 1)
	land.shores_and_streets = _pair_picture(whole, 3, 1, 2 if _side > 2048 else 1)


static func _packed(distance: float) -> int:
	return clampi(roundi((distance / MapLand.REACH * 0.5 + 0.5) * 255.0), 0, 255)


## The room that all meshes of a thing fill, in its own directions.
func _box_of(thing: Node3D) -> AABB:
	var whole := AABB()
	var meshes: Array[Node] = thing.find_children("*", "MeshInstance3D", true, false)
	if thing is MeshInstance3D:
		meshes.append(thing)
	for mesh: MeshInstance3D in meshes:
		var box := thing.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		whole = box if whole.size == Vector3.ZERO else whole.merge(box)
	return whole


func _round_off(map: PackedFloat32Array, place: Vector2, radius: float) -> void:
	var at := place - _origin
	var reach := ceili(radius + 5.0)
	for y in range(maxi(int(at.y) - reach, 0), mini(int(at.y) + reach + 1, _side)):
		for x in range(maxi(int(at.x) - reach, 0), mini(int(at.x) + reach + 1, _side)):
			var index := y * _side + x
			map[index] = maxf(map[index], radius - Vector2(x, y).distance_to(at))


func _square_off(map: PackedFloat32Array, turned: Transform3D, box: AABB) -> void:
	var size := turned.basis.get_scale()
	var half := Vector2(box.size.x * size.x, box.size.z * size.z) * 0.5
	var middle := MapLand.place_of(turned * box.get_center()) - _origin
	var along := MapLand.place_of(turned.basis.x).normalized()
	var reach := ceili(half.length() + 6.0)
	for y in range(maxi(int(middle.y) - reach, 0), mini(int(middle.y) + reach + 1, _side)):
		for x in range(maxi(int(middle.x) - reach, 0), mini(int(middle.x) + reach + 1, _side)):
			var gap := Vector2(x, y) - middle
			var off := Vector2(absf(gap.dot(along)), absf(gap.dot(along.orthogonal()))) - half
			var outside := off.max(Vector2.ZERO).length() + minf(maxf(off.x, off.y), 0.0)
			var index := y * _side + x
			map[index] = maxf(map[index], -outside)


## Distance to the nearest shore, more than zero in the water.
func _water(region: Node) -> PackedFloat32Array:
	var level := PackedFloat32Array()
	level.resize(_side * _side)
	level.fill(-INF)
	for surface: WaterSurface in region.find_children("*", "WaterSurface", true, false) + _surfaces(region):
		_flood(level, surface)
	var wet := PackedFloat32Array()
	wet.resize(_side * _side)
	var dry := wet.duplicate()
	for index in range(_side * _side):
		var is_wet := level[index] > _heights[index]
		wet[index] = 1000.0 if is_wet else 0.0
		dry[index] = 0.0 if is_wet else 1000.0
	_spread(wet)
	_spread(dry)
	for index in range(_side * _side):
		wet[index] -= dry[index]
	return wet


func _surfaces(region: Node) -> Array[Node]:
	var found: Array[Node] = []
	for node in get_nodes_in_group(WaterSurface.GROUP):
		if region.is_ancestor_of(node):
			found.append(node)
	return found


func _flood(level: PackedFloat32Array, surface: WaterSurface) -> void:
	var high := surface.global_position.y
	if surface.course.is_empty():
		var at := MapLand.place_of(surface.global_position) - _origin
		for index in range(_side * _side):
			if is_inf(surface.radius) or Vector2(index % _side, index / _side).distance_to(at) < surface.radius:
				level[index] = maxf(level[index], high)
		return
	for point in range(1, surface.course.size()):
		var from := surface.course[point - 1]
		var to := surface.course[point]
		var start := Vector2(from.x, from.z) - _origin
		var end := Vector2(to.x, to.z) - _origin
		var box := Rect2(start, Vector2.ZERO).expand(end).grow(maxf(from.w, to.w) + 1.0)
		for y in range(maxi(int(box.position.y), 0), mini(int(box.end.y) + 1, _side)):
			for x in range(maxi(int(box.position.x), 0), mini(int(box.end.x) + 1, _side)):
				var here := Vector2(x, y)
				var closest := Geometry2D.get_closest_point_to_segment(here, start, end)
				var share := start.distance_to(closest) / maxf(start.distance_to(end), 0.001)
				if closest.distance_to(here) < lerpf(from.w, to.w, share):
					# A fall hangs in front of its rock, which may stand a little higher.
					var rise := 3.0 if from.y - to.y > start.distance_to(end) * 0.5 else 0.0
					level[y * _side + x] = maxf(level[y * _side + x], lerpf(from.y, to.y, share) + rise)


## Distances to the nearest zero, in two sweeps across the map.
func _spread(map: PackedFloat32Array) -> void:
	const NEAR := 1.0
	const FAR := 1.41421
	for y in range(1, _side):
		for x in range(1, _side - 1):
			var index := y * _side + x
			if map[index] > 0.0:
				map[index] = minf(minf(map[index], minf(map[index - 1], map[index - _side]) + NEAR), minf(map[index - _side - 1], map[index - _side + 1]) + FAR)
	for y in range(_side - 2, -1, -1):
		for x in range(_side - 2, 0, -1):
			var index := y * _side + x
			if map[index] > 0.0:
				map[index] = minf(minf(map[index], minf(map[index + 1], map[index + _side]) + NEAR), minf(map[index + _side + 1], map[index + _side - 1]) + FAR)


# --- Tops and names -----------------------------------------------------------------


## The highest points around that a walker can reach from the start.
func _find_summits(land: MapLand, spawn: Vector3) -> PackedVector3Array:
	const CELL := 4
	var side := _side / CELL
	var walls := Rect2(land.limit.position - _origin, land.limit.size).grow(-CELL * 2.0)
	var is_reached := PackedByteArray()
	is_reached.resize(side * side)
	var start := Vector2i((MapLand.place_of(spawn) - _origin) / CELL)
	var open: Array[Vector2i] = [start]
	is_reached[start.y * side + start.x] = 1
	var steepest := tan(deg_to_rad(STEEPEST)) * CELL
	while not open.is_empty():
		var here: Vector2i = open.pop_back()
		var height := _heights[here.y * CELL * _side + here.x * CELL]
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := here + step
			if not walls.has_point(next * CELL) or is_reached[next.y * side + next.x] == 1:
				continue
			if _heights[next.y * CELL * _side + next.x * CELL] - height < steepest:
				is_reached[next.y * side + next.x] = 1
				open.append(next)
	var tops := PackedVector3Array()
	var reach := int(TOP_REACH / CELL)
	for y in range(side):
		for x in range(side):
			if is_reached[y * side + x] == 0:
				continue
			var height := _heights[y * CELL * _side + x * CELL]
			var is_top := true
			var lowest := height
			for down in range(-reach, reach + 1, 1):
				for right in range(-reach, reach + 1, 1):
					if not is_top or right * right + down * down > reach * reach:
						continue
					var spot := Vector2i(x + right, y + down)
					if spot.x < 0 or spot.y < 0 or spot.x >= side or spot.y >= side:
						continue
					var other := _heights[spot.y * CELL * _side + spot.x * CELL]
					is_top = other < height or other == height and (down > 0 or down == 0 and right >= 0)
					lowest = minf(lowest, other)
				if not is_top:
					break
			if is_top and height > LOWEST_TOP and height - lowest > TOP_RISE:
				tops.append(Vector3(x * CELL, height, y * CELL) + Vector3(_origin.x, 0.0, _origin.y))
	return tops


## Each area writes its name where it is widest, and again far away if it is wide there too.
func _place_names(land: MapLand) -> void:
	var side := int(_side / LABEL_CELL)
	var names: Array[String] = []
	names.resize(side * side)
	for index in range(side * side):
		var place := Vector2(index % side + 0.5, index / side + 0.5) * LABEL_CELL + _origin
		var point := Vector3(place.x, _height_at(place), place.y)
		if AreaTracker.city_at(self, point) != null or WaterSurface.highest_level_at(self, point) > point.y:
			continue
		names[index] = _tracker._area_at(point) if land.limit.has_point(place) else ""
	var known := {}
	for name in names:
		known[name] = true
	known.erase("")
	for name: String in known:
		var widths := PackedFloat32Array()
		widths.resize(side * side)
		for index in range(side * side):
			widths[index] = _share_around(names, name, Vector2i(index % side, index / side), side)
		var chosen := PackedVector2Array()
		var widest := 0.0
		while chosen.size() < MOST_NAMES:
			var best := -1
			for index in range(side * side):
				var place := Vector2(index % side + 0.5, index / side + 0.5) * LABEL_CELL + _origin
				var is_near := false
				for other in chosen:
					is_near = is_near or other.distance_to(place) < NAME_GAP
				if not is_near and (best < 0 or widths[index] > widths[best]):
					best = index
			if best < 0 or widths[best] < maxf(widest * 0.75, 0.08):
				break
			widest = maxf(widest, widths[best])
			chosen.append(Vector2(best % side + 0.5, best / side + 0.5) * LABEL_CELL + _origin)
		for place in chosen:
			land.area_names.append(name)
			land.area_places.append(place)


## How much of the land around a cell carries the name.
static func _share_around(names: Array[String], name: String, cell: Vector2i, side: int) -> float:
	const REACH := 9
	var count := 0
	var all := 0
	for y in range(-REACH, REACH + 1, 2):
		for x in range(-REACH, REACH + 1, 2):
			all += 1
			var spot := cell + Vector2i(x, y)
			if spot.x >= 0 and spot.y >= 0 and spot.x < side and spot.y < side and names[spot.y * side + spot.x] == name:
				count += 1
	return float(count) / all

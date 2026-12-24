class_name RuinedCityPlan
extends RefCounted
## Decides where everything in the two ruined cities stands. The plan is the same every time,
## so tools/build_ruined_cities.gd, the generator of the land, and the tests all see one city.
##
## Every solid thing takes the ground that its mesh really covers, on a grid of half metres.
## What comes later looks for another place, or stays away. The lane along the middle of each
## street is taken first, so every street can be walked.

## Streets run between crossings this far apart: one crossing and four tiles.
const PITCH := 44.2
const TILE := 8.0
const STREET_HALF := 6.1
const PLAZA_HALF := 14.1
const LOT := 16.0
const SLAB_HALF := 7.5
## Side of a cell of taken ground, in metres.
const CELL := 0.5
## Half of the lane that stays free along every street.
const LANE_HALF := 1.75
## Buildings keep out of this strip, so their rubble only reaches the pavement.
const ROAD_HALF := 4.4
## Two ruins may share this many cells: rubble that has run together.
const RUBBLE_CELLS := 12
const GRID := 3
## The raised track runs this far from the middle of its street.
const TRACK_ASIDE := 3.0
const Landscape = preload("res://scripts/world/landscape_builder.gd")
const MODELS := "res://assets/ruins/%s_mesh.res"
static var HALF_RUINED := {
	"name": "Sector 07", "center": Landscape.TOWN_CENTER, "radius": Landscape.TOWN_RADIUS,
	"height": Landscape.TOWN_HEIGHT, "style": "green", "seed": 7, "plaza": true, "inner": 96.0, "outer": 40.0,
}
static var DESTROYED := {
	"name": "Fallen District", "center": Landscape.WRECK_CENTER, "radius": Landscape.WRECK_RADIUS,
	"height": Landscape.WRECK_HEIGHT, "style": "dusty", "seed": 23, "plaza": false, "inner": 66.0, "outer": 36.0,
}
static var CITIES := [HALF_RUINED, DESTROYED]
## Models by how close to the middle they stand.
const TALL := ["tower_twist", "capsules_sky", "tower_lilac", "capsules_white"]
const SHOPS := ["shop_noodles", "shop_radio", "shop_arcade"]
const HOMES := ["pod_white", "pod_teal", "pod_rose", "capsules_white"]
const LOW := ["pod_white", "pod_teal", "pod_rose"]
const WRECKS := [
	"wreck_tower_a", "wreck_pod_a", "wreck_capsules", "wreck_shop", "wreck_tower_b", "wreck_pod_b",
]
const LOW_WRECKS := ["wreck_pod_a", "wreck_pod_b", "wreck_shop"]
const CARS := ["car_red", "car_blue", "car_yellow"]
## The leaning tower takes the middle of a whole block.
const TOWER := Vector2(22.1, -22.1)
## The block of Sector 07 that was a park, counted from the middle.
const PARK := Vector2i(1, 0)
const CHUNKS := ["chunk_a", "chunk_b", "chunk_c"]
## What lies flat and may be walked and built upon.
const FLAT := ["street_a", "street_b", "street_c", "street_end", "crossing", "plaza", "lot_a", "lot_b"]
## Pairs that touch on purpose: the carriage under its broken track.
const TOGETHER := [["tram", "maglev_broken"]]

## Every thing that stands in the city: model name -> transforms, from the city's middle.
var things := {}
## The ends of the outermost streets: x and z of the place, and the way out in z and w.
var ends: Array[Vector4] = []
## The lane through each street: from and to.
var lanes: Array[Array] = []

## Model -> the cells its mesh covers around its middle. Shared, since meshes are large.
static var _footprints := {}

var _city: Dictionary
var _rng := RandomNumberGenerator.new()
## Middle and size of each paved strip.
var _paved: Array[Rect2] = []
## Middles of the lots with a slab.
var _slabs: Array[Vector2] = []
## Cell -> the thing that takes it.
var _taken := {}
## Cells of the lanes, and of the whole road.
var _lane := {}
var _road := {}
var _crossings := {}
var _last_model := ""


func _init(city: Dictionary) -> void:
	_city = city
	_rng.seed = city.seed
	_lay_streets()
	if city.plaza:
		_furnish_plaza()
	else:
		_put("leaning_tower", TOWER.x, TOWER.y, 0.5)
		_add_track()
		_wreck_crater()
	_fill_blocks()
	_furnish_streets()


## True where a street, a slab, or a building covers the ground, at world coordinates.
func covers(x: float, z: float, margin := 0.0) -> bool:
	var here := Vector2(x, z) - (_city.center as Vector2)
	if here.length() > float(_city.radius) + 60.0:
		return false
	for strip in _paved:
		if strip.grow(margin).has_point(here):
			return true
	for slab in _slabs:
		if absf(here.x - slab.x) < SLAB_HALF + margin and absf(here.y - slab.y) < SLAB_HALF + margin:
			return true
	var reach := ceili(margin / CELL)
	var cell := _cell(here)
	for column in range(-reach, reach + 1):
		for row in range(-reach, reach + 1):
			if _taken.has(cell + Vector2i(column, row)):
				return true
	return false


## The ground that the city covers, one byte for each metre of a square around its middle.
func cover_map(half: int) -> PackedByteArray:
	var map := PackedByteArray()
	map.resize(half * half * 4)
	for strip in _paved:
		_fill_map(map, half, strip)
	for slab in _slabs:
		_fill_map(map, half, Rect2(slab - Vector2.ONE * SLAB_HALF, Vector2.ONE * SLAB_HALF * 2.0))
	for cell: Vector2i in _taken:
		_fill_map(map, half, Rect2(Vector2(cell) * CELL, Vector2.ONE * CELL))
	return map


static func _fill_map(map: PackedByteArray, half: int, area: Rect2) -> void:
	for row in range(maxi(floori(area.position.y) + half, 0), mini(ceili(area.end.y) + half, half * 2)):
		for column in range(maxi(floori(area.position.x) + half, 0), mini(ceili(area.end.x) + half, half * 2)):
			map[row * half * 2 + column] = 1


# --- Taken ground -------------------------------------------------------------


static func _cell(place: Vector2) -> Vector2i:
	return Vector2i((place / CELL).floor())


## The cells that a model covers. Props count up to a head's height; buildings lean out higher.
static func footprint(model: String) -> PackedVector2Array:
	if _footprints.has(model):
		return _footprints[model]
	var cells := {}
	var top := 40.0 if model in TALL + SHOPS + HOMES + WRECKS or model == "leaning_tower" else 2.2
	var faces := (load(MODELS % model) as Mesh).get_faces()
	for index in range(0, faces.size(), 3):
		var a := faces[index]
		var b := faces[index + 1]
		var c := faces[index + 2]
		if maxf(a.y, maxf(b.y, c.y)) < 0.3 or minf(a.y, minf(b.y, c.y)) > top:
			continue
		var steps := ceili(maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a))) / (CELL * 0.7))
		for i in range(steps + 1):
			for j in range(steps + 1 - i):
				var point := a + (b - a) * (float(i) / steps) + (c - a) * (float(j) / steps)
				if point.y >= 0.3 and point.y <= top:
					cells[_cell(Vector2(point.x, point.z))] = true
	var found := PackedVector2Array()
	for cell: Vector2i in _filled(cells):
		found.append((Vector2(cell) + Vector2.ONE * 0.5) * CELL)
	_footprints[model] = found
	return found


## Walls enclose rooms, which nothing else may stand in.
static func _filled(cells: Dictionary) -> Dictionary:
	var rows := {}
	var columns := {}
	for cell: Vector2i in cells:
		var row: Vector2i = rows.get(cell.y, Vector2i(cell.x, cell.x))
		rows[cell.y] = Vector2i(mini(row.x, cell.x), maxi(row.y, cell.x))
		var column: Vector2i = columns.get(cell.x, Vector2i(cell.y, cell.y))
		columns[cell.x] = Vector2i(mini(column.x, cell.y), maxi(column.y, cell.y))
	var full := cells.duplicate()
	for y: int in rows:
		for x in range(rows[y].x, rows[y].y + 1):
			if columns.has(x) and y >= columns[x].x and y <= columns[x].y:
				full[Vector2i(x, y)] = true
	return full


## The cells of the city that a model takes at a place.
static func cells_at(model: String, place: Transform3D) -> Dictionary:
	var found := {}
	for point in footprint(model):
		var at := place * Vector3(point.x, 0.0, point.y)
		found[_cell(Vector2(at.x, at.z))] = true
	return found


func _place(x: float, z: float, turn: float, size := Vector3.ONE, y := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, turn) * Basis.from_scale(size), Vector3(x, y, z))


## Puts something down whatever is there. Only for what comes first and what lies flat.
func _put(model: String, x: float, z: float, turn := 0.0, size := Vector3.ONE, y := 0.0) -> void:
	_add(model, _place(x, z, turn, size, y))


func _add(model: String, place: Transform3D) -> void:
	(things.get_or_add(model, []) as Array).append(place)
	if model in FLAT:
		return
	for cell: Vector2i in cells_at(model, place):
		_taken[cell] = model


## Puts something down if its ground is free, and says whether it did.
func _try(model: String, x: float, z: float, turn := 0.0, size := Vector3.ONE, y := 0.0) -> bool:
	var place := _place(x, z, turn, size, y)
	var cells := cells_at(model, place)
	var is_building := model in TALL + SHOPS + HOMES + WRECKS
	var hits := 0
	for cell: Vector2i in cells:
		if _lane.has(cell) or is_building and _road.has(cell):
			return false
		if _taken.has(cell):
			hits += 1
			if not is_building or not _taken[cell] in WRECKS + TALL + SHOPS + HOMES:
				return false
		elif not is_building:
			# Half a metre of air around what is not a ruin.
			for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if _taken.has(cell + side):
					return false
	if hits > RUBBLE_CELLS:
		return false
	_add(model, place)
	return true


## Looks around a place for free ground.
func _try_near(model: String, x: float, z: float, turn: float, size: Vector3, y: float, reach: float, tries := 8) -> bool:
	for index in range(tries):
		var off := Vector2.ZERO if index == 0 else Vector2(_rng.randf_range(-reach, reach), _rng.randf_range(-reach, reach))
		if _try(model, x + off.x, z + off.y, turn, size, y):
			return true
	return false


# --- Streets ------------------------------------------------------------------


func _pave(low: Vector2, high: Vector2) -> void:
	_paved.append(Rect2(low, high - low))


func _reserve(cells: Dictionary, low: Vector2, high: Vector2) -> void:
	var from := _cell(low)
	var to := _cell(high)
	for column in range(from.x, to.x + 1):
		for row in range(from.y, to.y + 1):
			cells[Vector2i(column, row)] = true


## The lane keeps to one side where the track stands on the other.
func _lane_offset(along_x: bool, line: float) -> float:
	return -2.8 if not _city.plaza and along_x and is_equal_approx(line, PITCH) else 0.0


## Tiles from one distance to another along a line; they stretch a little to fit.
func _lay_street(along_x: bool, line: float, from: float, to: float) -> void:
	var count := maxi(roundi((to - from) / TILE), 1)
	var step := (to - from) / count
	for index in range(count):
		var at := from + (index + 0.5) * step
		var broken := _rng.randf()
		var model := "street_b" if broken < 0.4 else "street_c"
		if _city.plaza:
			model = "street_a" if broken < 0.5 else "street_b" if broken < 0.88 else "street_c"
		var turn := PI * _rng.randi_range(0, 1) + (0.0 if along_x else PI * 0.5)
		_put(model, at if along_x else line, line if along_x else at, turn, Vector3(step / TILE, 1.0, 1.0))
	var low := Vector2(from, line - STREET_HALF)
	var high := Vector2(to, line + STREET_HALF)
	var lane := line + _lane_offset(along_x, line)
	_pave(low if along_x else Vector2(low.y, low.x), high if along_x else Vector2(high.y, high.x))
	# The lanes reach into the crossings at both ends.
	var start := Vector2(from - STREET_HALF, lane)
	var stop := Vector2(to + STREET_HALF, lane)
	if not along_x:
		start = Vector2(start.y, start.x)
		stop = Vector2(stop.y, stop.x)
	lanes.append([start, stop])
	var wide := Vector2(0.0, LANE_HALF) if along_x else Vector2(LANE_HALF, 0.0)
	_reserve(_lane, start - wide, stop + wide)
	wide = Vector2(0.0, ROAD_HALF) if along_x else Vector2(ROAD_HALF, 0.0)
	var middle := Vector2(0.0, line - lane) if along_x else Vector2(line - lane, 0.0)
	_reserve(_road, start - wide + middle, stop + wide + middle)


## The outline of the city bends in and out, so no side ends in a straight line.
func _outline(angle: float) -> float:
	var shift := float(_city.seed)
	var bend := 0.5 + 0.3 * sin(angle * 2.0 + shift) + 0.2 * sin(angle * 5.0 + shift * 1.7)
	return float(_city.inner) + float(_city.outer) * bend


func _lay_streets() -> void:
	for i in range(-GRID, GRID + 1):
		for j in range(-GRID, GRID + 1):
			var at := Vector2(i, j) * PITCH
			if at.length() < _outline(at.angle()) and not _is_in_crater(at.x, at.y, 4.0):
				_crossings[Vector2i(i, j)] = true
	for key: Vector2i in _crossings:
		var at := Vector2(key) * PITCH
		var half := STREET_HALF
		if key == Vector2i.ZERO and _city.plaza:
			half = PLAZA_HALF
			_put("plaza", 0.0, 0.0)
		else:
			_put("crossing", at.x, at.y, _rng.randi_range(0, 3) * PI * 0.5)
		_pave(at - Vector2.ONE * half, at + Vector2.ONE * half)
	for key: Vector2i in _crossings:
		for way: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
			var along_x := way.y == 0
			var line := (key.y if along_x else key.x) * PITCH
			var from := (key.x if along_x else key.y) * PITCH
			var side := float(way.x + way.y)
			from += side * (PLAZA_HALF if _city.plaza and key == Vector2i.ZERO else STREET_HALF)
			if _crossings.has(key + way):
				var gap := PLAZA_HALF if _city.plaza and key + way == Vector2i.ZERO else STREET_HALF
				var to := (key.x + way.x if along_x else key.y + way.y) * PITCH - side * gap
				var middle := (from + to) * 0.5
				if side > 0.0 and not _is_in_crater(middle if along_x else line, line if along_x else middle, 9.0):
					_lay_street(along_x, line, from, to)
			else:
				_end_street(along_x, line, from, side)


## An outer street runs on for a little and then breaks up.
func _end_street(along_x: bool, line: float, from: float, side: float) -> void:
	var out := Vector2(from, line) if along_x else Vector2(line, from)
	if _is_in_crater(out.x + side * 6.0 * float(along_x), out.y + side * 6.0 * float(not along_x), 9.0):
		return
	var room := sqrt(maxf(pow(float(_city.radius) - 3.0, 2.0) - line * line, 0.0)) - absf(from) - TILE
	var length := minf(_rng.randi_range(0, 3) * TILE, floorf(maxf(room, 0.0) / TILE) * TILE)
	if length > 0.0:
		_lay_street(along_x, line, minf(from, from + side * length), maxf(from, from + side * length))
	var end := from + side * (length + TILE * 0.5)
	var turn := (0.0 if side > 0.0 else PI) if along_x else (-PI * 0.5 if side > 0.0 else PI * 0.5)
	_put("street_end", end if along_x else line, line if along_x else end, turn)
	var low := Vector2(minf(end - side * 4.0, end + side * 1.0), line - STREET_HALF)
	var high := Vector2(maxf(end - side * 4.0, end + side * 1.0), line + STREET_HALF)
	_pave(low if along_x else Vector2(low.y, low.x), high if along_x else Vector2(high.y, high.x))
	var way := Vector2(side, 0.0) if along_x else Vector2(0.0, side)
	var last := (Vector2(end, line) if along_x else Vector2(line, end)) + way * 4.0
	ends.append(Vector4(last.x, last.y, way.x, way.y))
	var wide := Vector2(LANE_HALF, LANE_HALF)
	var lane := _lane_offset(along_x, line)
	var aside := Vector2(0.0, lane) if along_x else Vector2(lane, 0.0)
	var start := last - way * 14.0 + aside
	_reserve(_lane, start.min(last + aside) - wide, start.max(last + aside) + wide)
	_reserve(_road, start.min(last) - Vector2.ONE * ROAD_HALF, start.max(last) + Vector2.ONE * ROAD_HALF)


func _is_in_crater(x: float, z: float, margin: float) -> bool:
	if _city.plaza:
		return false
	return Vector2(x, z).distance_to(Landscape.CRATER_OFFSET) < Landscape.CRATER_RADIUS + margin


# --- Blocks -------------------------------------------------------------------


## Four lots to a block, tall houses in the middle. The further out, the more of them are empty.
func _fill_blocks() -> void:
	var lots: Array[Vector2] = []
	for i in range(-GRID - 1, GRID + 1):
		for j in range(-GRID - 1, GRID + 1):
			var middle := (Vector2(i, j) + Vector2.ONE * 0.5) * PITCH
			if _city.plaza and Vector2i(i, j) == PARK:
				_lay_park(middle)
				continue
			for off: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				lots.append(middle + off * LOT * 0.5)
	lots.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.length() < b.length())
	for lot in lots:
		var out := lot.length()
		var doors := _doors(lot)
		if doors.is_empty() or out > float(_city.radius) - 12.0 or _is_in_crater(lot.x, lot.y, 7.0):
			continue
		if _city.plaza and absf(lot.x) < 20.0 and absf(lot.y) < 20.0:
			continue
		if not _city.plaza and lot.distance_to(TOWER) < 14.0:
			continue
		var share := out / _outline(lot.angle())
		var is_built := _rng.randf() < lerpf(1.15, 0.42, smoothstep(0.35, 1.25, share))
		if not is_built or not _build_on(lot, doors, share):
			_leave_open(lot, share)


## The turns that point a front at a street beside the lot, the nearest first.
func _doors(lot: Vector2) -> Array[float]:
	var found: Array[float] = []
	for strip in _paved:
		if strip.get_area() < 60.0:
			continue
		var near := lot.clamp(strip.position, strip.end)
		var way := near - lot
		if way.length() > LOT * 0.5 + 1.0 or minf(absf(way.x), absf(way.y)) > 0.1:
			continue
		var turn := (PI * 0.5 if way.x > 0.0 else PI * 1.5) if absf(way.x) > absf(way.y) else (0.0 if way.y > 0.0 else PI)
		if not turn in found:
			found.append(turn)
	return found


func _build_on(lot: Vector2, doors: Array[float], share: float) -> bool:
	var first := _pick(share)
	var choice := [first]
	for other: String in (WRECKS if not _city.plaza else SHOPS + LOW) + (LOW_WRECKS if not _city.plaza else []):
		if not other in choice and other != _last_model:
			choice.append(other)
	for model: String in choice:
		for door in doors:
			for reach: float in [0.0, 1.0, 2.0, 3.0]:
				for step in range(1 if reach == 0.0 else 8):
					var at := lot + Vector2.from_angle(step * TAU / 8.0) * reach
					if _try(model, at.x, at.y, door):
						_last_model = model
						_lay_slab(lot)
						return true
	return false


func _lay_slab(lot: Vector2) -> void:
	_slabs.append(lot)
	var is_whole := _rng.randf() < (0.7 if _city.plaza else 0.25)
	_put("lot_a" if is_whole else "lot_b", lot.x, lot.y, _rng.randi_range(0, 3) * PI * 0.5)


func _pick(share: float) -> String:
	var kinds: Array = WRECKS if share < 0.8 else LOW_WRECKS
	if _city.plaza:
		kinds = TALL if share < 0.42 and _rng.randf() < 0.65 else SHOPS if _rng.randf() < 0.45 else HOMES
		if share > 0.85:
			kinds = LOW
	var model: String = kinds[_rng.randi_range(0, kinds.size() - 1)]
	if model == _last_model:
		model = kinds[(kinds.find(model) + 1) % kinds.size()]
	return model


## A lot without a house: a fallen one near the middle, a yard further out, and then only grass.
func _leave_open(lot: Vector2, share: float) -> void:
	var roll := _rng.randf()
	if share > 1.0 and roll < 0.45:
		return
	if share < 0.95 or roll > 0.8:
		_lay_slab(lot)
	var wall := "wall_white" if _rng.randf() < 0.5 else "wall_teal"
	if share < 0.8 or roll > 0.72:
		_try_near("heap_large" if _rng.randf() < 0.6 else "heap_small", lot.x, lot.y, _turn(), Vector3.ONE, 0.0, 3.0)
		_try_near(wall, lot.x, lot.y - 5.5, _rng.randf_range(-0.2, 0.2), Vector3.ONE, 0.0, 2.0)
	else:
		# The garden wall still stands around a yard.
		_try_near(wall, lot.x - 2.0, lot.y - 6.4, 0.0, Vector3.ONE, 0.0, 0.8)
		_try_near(wall, lot.x + 6.4, lot.y + 1.0, PI * 0.5, Vector3.ONE, 0.0, 0.8)
		_try_near("bench", lot.x - 1.0, lot.y + 2.0, _rng.randi_range(0, 3) * PI * 0.5, Vector3.ONE, 0.0, 4.0)
	for index in range(3):
		_try_near(CHUNKS[index], lot.x, lot.y, _turn(), _any_size(), 0.0, 6.5)


## A block that never had houses: a paved cross with benches, lamps, and room for trees.
func _lay_park(middle: Vector2) -> void:
	for off: Vector2 in [Vector2.ZERO, Vector2(0, -LOT * 0.94), Vector2(0, LOT * 0.94)]:
		_lay_slab(middle + off * 0.55)
	for index in range(4):
		var way := Vector2.from_angle(PI * 0.25 + index * PI * 0.5)
		_try("bench", middle.x + way.x * 6.6, middle.y + way.y * 6.6, -way.angle() + PI * 0.5, Vector3.ONE, 0.04)
		_try("lamp", middle.x + way.x * 9.4, middle.y + way.y * 9.4, -way.angle() + PI)
	_try("relay_pylon", middle.x, middle.y)
	_try("kiosk", middle.x + 10.5, middle.y, -PI * 0.5)
	_try("wall_white", middle.x - 12.0, middle.y + 11.0, 0.0)
	_try("wall_teal", middle.x + 11.0, middle.y - 13.0, PI)


# --- Furniture ----------------------------------------------------------------


func _furnish_plaza() -> void:
	_put("beacon", 0.0, 0.0, 0.4, Vector3.ONE, 0.15)
	for index in range(4):
		var angle := PI * 0.25 + index * PI * 0.5
		var out := Vector2(cos(angle), sin(angle))
		_try("bench", out.x * 12.6, out.y * 12.6, -angle + PI * 0.5, Vector3.ONE, 0.17)
		_try("kiosk", out.x * 19.5, out.y * 19.5, -angle - PI * 0.5)
		_try_near("heap_small" if index % 2 else "wall_white", out.x * 25.0, out.y * 25.0, _turn(), Vector3.ONE, 0.0, 1.5)
	_try_near("billboard", -17.6, -21.0, 0.75, Vector3.ONE, 0.0, 1.5)
	_try_near("car_blue", 8.5, 9.4, 0.9, Vector3.ONE, 0.17, 1.0)


## A raised line follows a street of the second city. Part of it is down, and so is its carriage.
## Both ends have broken off as well, above the stones that fell from them.
func _add_track() -> void:
	const LAST := 10
	var line := PITCH + TRACK_ASIDE
	# No house may reach under the track.
	_reserve(_road, Vector2(-96.0, line - 3.0), Vector2(90.0, line + 3.2))
	for index in range(LAST + 1):
		if index in [4, 8]:
			continue
		# A broken end points at the gap. The gaps lie beside the streets that cross below.
		var broken := index in [0, 3, 5, 7, 9, LAST]
		_put("maglev_broken" if broken else "maglev", -84.0 + index * 16.0, line, PI if index in [0, 5, 9] else 0.0)
	for x: float in [-99.0, 91.0]:
		_try_near("heap_small", x, line, _turn(), Vector3.ONE, 0.0, 2.0)
	# The carriage lies among the pieces of the track it fell with.
	_put("tram", -20.0, line - 0.6, 0.04, Vector3.ONE, 0.05)


func _wreck_crater() -> void:
	var crater: Vector2 = Landscape.CRATER_OFFSET
	for index in range(16):
		var angle := TAU * index / 16.0 + _rng.randf_range(-0.12, 0.12)
		var out := Landscape.CRATER_RADIUS * _rng.randf_range(0.95, 1.2)
		var model: String = ["heap_small", "chunk_c", "chunk_a", "heap_large"][index % 4]
		_try_near(model, crater.x + cos(angle) * out, crater.y + sin(angle) * out, _turn(), _any_size(), 0.0, 1.0)
	_put("car_yellow", crater.x - 4.0, crater.y + 3.0, 0.7, Vector3.ONE, -Landscape.CRATER_DEPTH * 0.86)


## Lamps, wrecks, and barriers along each street, with its lane left open to walk.
func _furnish_streets() -> void:
	var bent := 0.2 if _city.plaza else 0.75
	for strip: Rect2 in _paved.duplicate():
		if minf(strip.size.x, strip.size.y) > 12.5 or maxf(strip.size.x, strip.size.y) < 7.0 or is_equal_approx(strip.size.x, strip.size.y):
			continue
		var along_x := strip.size.x > strip.size.y if maxf(strip.size.x, strip.size.y) > 12.5 else strip.size.x < 12.0
		var length := strip.size.x if along_x else strip.size.y
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		var at := 4.0
		while at < length - 2.0:
			_put_beside(strip, along_x, at, side * 4.5, "lamp_bent" if _rng.randf() < bent else "lamp", side, 0.17)
			side = -side
			at += 12.0
		for index in range(maxi(int(length / 12.0), 1)):
			at = _rng.randf_range(2.5, length - 2.5)
			side = 1.0 if _rng.randf() < 0.5 else -1.0
			var roll := _rng.randf()
			if roll < 0.4:
				# Cars were left at the kerb, a few of them askew.
				for attempt in range(8):
					var turn := _rng.randf_range(-0.35, 0.35) + (0.0 if along_x else PI * 0.5) + (PI if side > 0.0 else 0.0)
					var place := _beside(strip, along_x, at, side * _rng.randf_range(3.0, 3.7))
					if _try(CARS[_rng.randi_range(0, 2)], place.x, place.y, turn, Vector3.ONE, 0.05):
						break
					at = _rng.randf_range(2.5, length - 2.5)
			elif roll < 0.6:
				_put_beside(strip, along_x, at, side * 3.1, "barrier", side, 0.05, PI * 0.5 + _rng.randf_range(-0.3, 0.3))
				_put_beside(strip, along_x, at + 1.6, side * 2.9, "cone", side, 0.05)
				_put_beside(strip, along_x, at - 1.4, side * 2.4, "cone", side, 0.05)
			elif roll < 0.72:
				_put_beside(strip, along_x, at, side * 5.4, "kiosk", side, 0.17, PI * 0.5)
			elif roll < 0.82:
				_put_beside(strip, along_x, at, side * 5.2, "bench", side, 0.17, PI * 0.5)
			elif roll < 0.9:
				_put_beside(strip, along_x, at, side * 4.8, "road_sign", side, 0.17, PI * 0.5)
			else:
				_put_beside(strip, along_x, at, side * 5.4, "relay_pylon", side, 0.17)
		for index in range(int(length / (9.0 if _city.plaza else 5.0))):
			var place := _beside(strip, along_x, _rng.randf_range(1.0, length - 1.0), _rng.randf_range(-5.5, 5.5))
			_try(CHUNKS[_rng.randi_range(0, 2)], place.x, place.y, _turn(), _any_size() * 0.8, 0.05)


func _beside(strip: Rect2, along_x: bool, at: float, off: float) -> Vector2:
	var middle := strip.get_center()
	return Vector2(strip.position.x + at, middle.y + off) if along_x else Vector2(middle.x + off, strip.position.y + at)


## Puts something beside a street, with its local X towards the road, turned by extra. If the
## place is taken it moves a few steps along the street.
func _put_beside(
	strip: Rect2, along_x: bool, at: float, off: float, model: String, side: float, y: float, extra := 0.0
) -> void:
	var turn := (PI * 0.5 if side > 0.0 else -PI * 0.5) if along_x else (PI if side > 0.0 else 0.0)
	for step: float in [0.0, 1.5, -1.5, 3.0, -3.0]:
		var place := _beside(strip, along_x, at + step, off)
		if strip.has_point(place) and _try(model, place.x, place.y, turn + extra, Vector3.ONE, y):
			return


func _turn() -> float:
	return _rng.randf_range(0.0, TAU)


func _any_size() -> Vector3:
	return Vector3.ONE * _rng.randf_range(0.7, 1.25)

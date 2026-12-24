class_name LandscapeBuilder
extends RefCounted
## Shapes the land around the starting meadow: a snowy north, an eastern desert, a
## western forest, a southern sea, and rivers that fall from the mountains to the coast.
## Deterministic, and only used while generating the world.

## World-space corner and side length of the square world, in metres (1 m per vertex).
const ORIGIN := -1024
const SIZE := 2048
const MEADOW_SIZE := 256
const MEADOW_BLEND := 110.0
const SEED := 20261224

const SEA_LEVEL := -6.0
const SHORE_Z := 780.0
const SEA_ISLAND := Vector2(-120.0, 915.0)

## Level ground for the half-ruined city, Sector 07.
const TOWN_CENTER := Vector2(60.0, 530.0)
const TOWN_RADIUS := 135.0
const TOWN_HEIGHT := 5.0
## Level ground for the destroyed city, the Fallen District, and the crater in it.
const WRECK_CENTER := Vector2(284.0, 530.0)
const WRECK_RADIUS := 84.0
const CRATER_CENTER := Vector2(260.0, 508.0)
const CRATER_RADIUS := 12.5
const CRATER_DEPTH := 4.2

## Lake centre x, z, radius, and water level.
const LAKES: Array[Vector4] = [
	Vector4(320, -330, 60, 12), Vector4(-400, -300, 55, 10),
	Vector4(-130, -185, 28, 6), Vector4(165, -400, 30, 22),
	Vector4(-640, 90, 30, 6), Vector4(-570, 430, 36, 5),
	Vector4(715, 190, 36, 3),
]
## Frozen over: solid ice in the snowfields, in the same format.
const FROZEN_LAKES: Array[Vector4] = [Vector4(170, -640, 46, 37)]
const LAKE_MAXIMUM_DEPTH := 9.0
## Water discs reach this many radii; the ground beyond the shore hides their edge.
const LAKE_REACH := 1.75

## River courses as x, water level, z. Two points with very different levels are a waterfall.
## A river meets a lake a hair below the lake's level, so the two surfaces look joined.
const RIVERS: Array[Array] = [
	[
		Vector3(425, 95, -760), Vector3(400, 92, -700), Vector3(385, 90, -660),
		Vector3(383, 50, -654), Vector3(355, 47, -590), Vector3(350, 45, -540),
		Vector3(349, 30, -535), Vector3(365, 28.5, -480), Vector3(330, 27, -420),
		Vector3(328, 11.985, -414), Vector3(322, 11.985, -360),
	],
	[
		Vector3(321, 11.985, -302), Vector3(328, 11.985, -250), Vector3(345, 11.985, -215),
		Vector3(347, 4, -210), Vector3(400, 3, -130), Vector3(415, 2, -20),
		Vector3(455, 1, 100), Vector3(410, 0, 230), Vector3(440, -1, 380),
		Vector3(400, -2, 500), Vector3(430, -4, 620), Vector3(415, -6.1, 800),
	],
	[
		Vector3(-430, 88, -750), Vector3(-445, 85, -690), Vector3(-450, 84, -650),
		Vector3(-452, 46, -644), Vector3(-470, 43, -580), Vector3(-440, 40, -520),
		Vector3(-430, 38, -480), Vector3(-428, 22, -475), Vector3(-435, 20, -430),
		Vector3(-420, 19, -390), Vector3(-418, 9.985, -384), Vector3(-405, 9.985, -335),
	],
	[
		Vector3(-400, 9.985, -272), Vector3(-405, 9.985, -230), Vector3(-425, 9.985, -198),
		Vector3(-427, 4, -194), Vector3(-460, 3, -80), Vector3(-410, 2, 60),
		Vector3(-450, 1, 200), Vector3(-390, 0, 340), Vector3(-400, -1, 480),
		Vector3(-340, -3, 620), Vector3(-360, -6.1, 800),
	],
]
const RIVER_HALF_WIDTH := 6.0
const POOL_EXTRA_WIDTH := 6.0
const RIVER_DEPTH := 2.2
const BANK_HEIGHT := 1.2
const VALLEY_WIDTH := 45.0
## Mountainsides within this distance of a river lean back from it.
const GORGE_REACH := 130.0
const WATERFALL_MINIMUM_DROP := 4.0
## Falling water lands this far beyond the foot of its cliff.
const WATERFALL_REACH := 2.0
const WATERFALL_ROWS := 36
## The curtain ends this far under the pool, out of sight below its foam.
const WATERFALL_SINK := 0.6
## Speed of the water at the lip, and a softened gravity that suits its size.
const LIP_SPEED := 3.0
const FALL_GRAVITY := 5.0
## Valley carving from coarse to fine: cell size in metres, and steps.
const VALLEY_PASSES: Array[Vector2i] = [Vector2i(16, 110), Vector2i(8, 10), Vector2i(4, 5)]
## Metres that the mountains rise per carving step.
const UPLIFT := 13.0
## Slope smoothing from coarse to fine: cell size in metres, and iterations.
const EROSION_PASSES: Array[Vector2i] = [
	Vector2i(8, 70), Vector2i(4, 36), Vector2i(2, 14), Vector2i(1, 5),
]
## Steepest lasting slopes, as rise over run. Strata steepen the desert afterwards.
const MOUNTAIN_TALUS := 0.88
const DESERT_TALUS := 0.75
const STRATA_HEIGHT := 13.0

## Mountain centre x, z, height, and radius.
const PEAKS: Array[Vector4] = [
	Vector4(440, -770, 62, 120), Vector4(-445, -770, 58, 120), Vector4(20, -800, 90, 170),
	Vector4(-840, -560, 60, 160), Vector4(800, -600, 70, 170), Vector4(620, -90, 32, 70),
]

var _hills := _noise(1, 0.006)
var _bumps := _noise(2, 0.025)
var _ridges := _noise(3, 0.0055)
var _relief := _noise(7, 0.0028)
var _coast := _noise(6, 0.0035)
var _shore := _noise(5, 0.013)
var _meadow: Image
## Eroded land before lakes and rivers are cut into it, in row order.
var _land: PackedFloat32Array
## Distance from the spring to each course point, per river.
var _starts: Array[PackedFloat32Array] = []
## RIVERS with smooth curves between the authored points.
var _courses: Array[PackedVector3Array] = []
var _course_bounds: Array[Rect2] = []
var _falls := waterfall_feet()
var _fall_directions := waterfall_directions()


func _init(meadow_heights: Image) -> void:
	_meadow = meadow_heights
	_relief.fractal_type = FastNoiseLite.FRACTAL_NONE
	_ridges.fractal_octaves = 2
	_bumps.fractal_octaves = 3
	_hills.fractal_octaves = 3
	_coast.fractal_octaves = 2
	for authored: Array in RIVERS:
		var course := _smooth_course(authored)
		_courses.append(course)
		var bounds := Rect2(_flat(course[0]), Vector2.ZERO)
		for point in course:
			bounds = bounds.expand(_flat(point))
		_course_bounds.append(bounds.grow(VALLEY_WIDTH + RIVER_HALF_WIDTH + POOL_EXTRA_WIDTH))
		var starts := PackedFloat32Array([0.0])
		for index in range(1, course.size()):
			starts.append(starts[-1] + _flat(course[index]).distance_to(_flat(course[index - 1])))
		_starts.append(starts)


## Curves the reaches between waterfalls and keeps the falls straight.
static func _smooth_course(points: Array) -> PackedVector3Array:
	const STEPS := 6
	var course := PackedVector3Array([points[0]])
	for index in range(1, points.size()):
		var from: Vector3 = points[index - 1]
		var to: Vector3 = points[index]
		if from.y - to.y < WATERFALL_MINIMUM_DROP:
			var before: Vector3 = points[maxi(index - 2, 0)]
			var after: Vector3 = points[mini(index + 1, points.size() - 1)]
			before = from if before.y - from.y >= WATERFALL_MINIMUM_DROP else before
			after = to if to.y - after.y >= WATERFALL_MINIMUM_DROP else after
			for step in range(1, STEPS):
				var weight := float(step) / STEPS
				var point := from.cubic_interpolate(to, before, after, weight)
				point.y = lerpf(from.y, to.y, weight)
				course.append(point)
		course.append(to)
	return course


func _noise(offset: int, frequency: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = SEED + offset
	noise.frequency = frequency
	return noise


static func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


## Returns SIZE x SIZE heights in row order.
func build_heights() -> PackedFloat32Array:
	_land = _carve_valleys(build_grid(_natural_height))
	_land = build_grid(func(x: float, z: float) -> float: return _with_gorges(_land_at(x, z), x, z))
	_land = _erode(_land)
	return _soften_desert(build_grid(height_at))


## Rounds the creases of the ledges, which would show the terrain grid as saw teeth.
func _soften_desert(heights: PackedFloat32Array) -> PackedFloat32Array:
	for iteration in range(2):
		var from := heights
		heights = _build_rows(SIZE, func(row: int) -> PackedFloat32Array:
			var values := from.slice(row * SIZE, (row + 1) * SIZE)
			if row == 0 or row == SIZE - 1:
				return values
			for column in range(SIZE / 2 + 400, SIZE - 1):
				var desert := desert_at(column + ORIGIN, row + ORIGIN)
				if desert > 0.0:
					var index := row * SIZE + column
					var sides := from[index - 1] + from[index + 1] + from[index - SIZE] + from[index + SIZE]
					var corners := (
						from[index - SIZE - 1] + from[index - SIZE + 1]
						+ from[index + SIZE - 1] + from[index + SIZE + 1]
					)
					values[column] = lerpf(values[column], (from[index] * 4.0 + sides * 2.0 + corners) / 16.0, desert)
			return values
		)
	return heights


## Returns SIZE x SIZE values in row order. Samples a function of world x and z at every vertex.
func build_grid(sample: Callable) -> PackedFloat32Array:
	return _build_rows(SIZE, func(row: int) -> PackedFloat32Array:
		var values := PackedFloat32Array()
		values.resize(SIZE)
		for column in range(SIZE):
			values[column] = sample.call(float(column + ORIGIN), float(row + ORIGIN))
		return values
	)


## Joins the rows returned by a function of the row number, which runs on worker threads.
static func _build_rows(count: int, build_row: Callable) -> PackedFloat32Array:
	var rows: Array[PackedFloat32Array] = []
	rows.resize(count)
	var fill := func(row: int) -> void: rows[row] = build_row.call(row)
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(fill, count))
	var values := PackedFloat32Array()
	for row in rows:
		values.append_array(row)
	return values


func _carve_valleys(heights: PackedFloat32Array) -> PackedFloat32Array:
	for valley_pass in VALLEY_PASSES:
		var cell := valley_pass.x
		var size := SIZE / cell
		var uplift := _build_rows(size, func(row: int) -> PackedFloat32Array:
			var values := PackedFloat32Array()
			for column in range(size):
				values.append(_uplift_at(column * cell + ORIGIN, row * cell + ORIGIN))
			return values
		)
		var floors := _build_rows(size, func(row: int) -> PackedFloat32Array:
			var values := PackedFloat32Array()
			for column in range(size):
				values.append(_shape(column * cell + ORIGIN, row * cell + ORIGIN, false) - 1.0)
			return values
		)
		var before := _shrink(heights, cell)
		var after := FluvialErosion.carve(before, uplift, floors, size, cell, valley_pass.y)
		heights = _add_change(heights, before, after, size)
	return heights


## Uneven uplift keeps the ridges from lining up.
func _uplift_at(x: float, z: float) -> float:
	var mountain := _mountain_at(x, z, desert_at(x, z))
	if mountain < 0.5:
		return 0.0
	return UPLIFT * smoothstep(0.0, 80.0, mountain) * (0.45 + _eroded_relief(x, z))


static func _shrink(heights: PackedFloat32Array, cell: int) -> PackedFloat32Array:
	var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RF, heights.to_byte_array())
	while image.get_width() > SIZE / cell:
		image.shrink_x2()
	return image.get_data().to_float32_array()


## Adds the smoothly enlarged difference between two coarse grids to the full grid.
static func _add_change(
	heights: PackedFloat32Array, before: PackedFloat32Array, after: PackedFloat32Array, size: int
) -> PackedFloat32Array:
	for index in range(after.size()):
		after[index] -= before[index]
	var change := Image.create_from_data(size, size, false, Image.FORMAT_RF, after.to_byte_array())
	change.resize(SIZE, SIZE, Image.INTERPOLATE_CUBIC)
	var moved := change.get_data().to_float32_array()
	return _build_rows(SIZE, func(row: int) -> PackedFloat32Array:
		var values := heights.slice(row * SIZE, (row + 1) * SIZE)
		for column in range(SIZE):
			values[column] += moved[row * SIZE + column]
		return values
	)


## Lets ground that is steeper than it can hold slide downhill. Coarse grids move whole
## mountainsides, and finer ones then smooth what is left.
func _erode(heights: PackedFloat32Array) -> PackedFloat32Array:
	for erosion in EROSION_PASSES:
		var cell := erosion.x
		var size := SIZE / cell
		var before := _shrink(heights, cell)
		var limits := _build_rows(size, func(row: int) -> PackedFloat32Array:
			var values := PackedFloat32Array()
			for column in range(size):
				var desert := desert_at(column * cell + ORIGIN, row * cell + ORIGIN)
				values.append(lerpf(MOUNTAIN_TALUS, DESERT_TALUS, desert) * cell)
			return values
		)
		var after := before
		for iteration in range(erosion.y):
			after = _slide(after, limits, size)
		heights = _add_change(heights, before, after, size)
	return heights


static func _slide(from: PackedFloat32Array, limits: PackedFloat32Array, size: int) -> PackedFloat32Array:
	return _build_rows(size, func(row: int) -> PackedFloat32Array:
		var values := from.slice(row * size, (row + 1) * size)
		if row == 0 or row == size - 1:
			return values
		for column in range(1, size - 1):
			var index := row * size + column
			var here := from[index]
			var limit := limits[index]
			var change := 0.0
			for other: float in [from[index - 1], from[index + 1], from[index - size], from[index + size]]:
				var drop := other - here
				if drop > limit:
					change += drop - limit
				elif drop < -limit:
					change += drop + limit
			# Diagonals count too; without them, peaks wear down into pyramids.
			limit *= 1.4142
			for other: float in [
				from[index - size - 1], from[index - size + 1], from[index + size - 1], from[index + size + 1]
			]:
				var drop := other - here
				if drop > limit:
					change += (drop - limit) * 0.7
				elif drop < -limit:
					change += (drop + limit) * 0.7
			values[column] = here + change * 0.125
		return values
	)


func height_at(x: float, z: float) -> float:
	var outside := Vector2(
		maxf(maxf(-x, x - float(MEADOW_SIZE - 1)), 0.0),
		maxf(maxf(-z, z - float(MEADOW_SIZE - 1)), 0.0)
	).length()
	var meadow := 0.0
	if outside < MEADOW_BLEND:
		meadow = _meadow.get_pixel(
			clampi(roundi(x), 0, MEADOW_SIZE - 1), clampi(roundi(z), 0, MEADOW_SIZE - 1)
		).r
		if outside == 0.0:
			return meadow
	var land := _land_at(x, z)
	# Buttresses and gullies on slopes the erosion left smooth.
	var slope := 0.25 * Vector2(
		_land_at(x + 2.0, z) - _land_at(x - 2.0, z), _land_at(x, z + 2.0) - _land_at(x, z - 2.0)
	).length()
	if slope > 0.4:
		var gully := absf(_relief.get_noise_2d(x * 7.0, z * 7.0)) * 6.0
		gully += absf(_relief.get_noise_2d(x * 17.0 + 90.0, z * 17.0)) * 3.5
		land -= gully * smoothstep(0.4, 0.8, slope)
	var desert := desert_at(x, z)
	if desert > 0.0 and land > 12.0:
		# The beds rise and dip, so their ledges are not level lines.
		var dip := _hills.get_noise_2d(x * 1.5, z * 1.5 - 800.0) * 9.0
		land = lerpf(land, _strata(land + dip) - dip, desert * smoothstep(12.0, 18.0, land))
	var height := _with_rivers(_with_lakes(land, x, z), x, z)
	return lerpf(meadow, height, smoothstep(0.0, MEADOW_BLEND, outside))


func _land_at(x: float, z: float) -> float:
	var column := clampi(roundi(x) - ORIGIN, 0, SIZE - 1)
	return _land[clampi(roundi(z) - ORIGIN, 0, SIZE - 1) * SIZE + column]


## 0 to 1 weights of the special areas; where all are 0 the land is green meadow.
func snow_at(x: float, z: float) -> float:
	return smoothstep(-420.0, -500.0, z + _hills.get_noise_2d(x, z) * 110.0)


func desert_at(x: float, z: float) -> float:
	return smoothstep(560.0, 650.0, x + _hills.get_noise_2d(x, z) * 130.0) * (1.0 - snow_at(x, z))


func forest_at(x: float, z: float) -> float:
	return smoothstep(-190.0, -290.0, x + _hills.get_noise_2d(x, z) * 110.0) * (1.0 - snow_at(x, z))


## Metres south of the shoreline; negative on land.
func seaward_at(x: float, z: float) -> float:
	return z - SHORE_Z - _coast.get_noise_2d(x, z) * 130.0


func _natural_height(x: float, z: float) -> float:
	return _shape(x, z, true)


func _shape(x: float, z: float, has_mountains: bool) -> float:
	var desert := desert_at(x, z)
	var hills := _hills.get_noise_2d(x, z)
	var height := 5.0 + 10.0 * hills + 1.6 * _bumps.get_noise_2d(x, z)
	if desert > 0.0:
		var mesa := 46.0 * smoothstep(0.24, 0.44, _ridges.get_noise_2d(x * 1.3 + 500.0, z * 1.3))
		var sand := 4.0 + 4.0 * hills + _dunes(x, z) * smoothstep(12.0, 0.0, mesa) + mesa
		height = lerpf(height, sand, desert)

	# The land climbs in the north, towards the snow.
	height += 24.0 * smoothstep(-90.0, -400.0, z) + 10.0 * snow_at(x, z)

	var mountain := _mountain_at(x, z, desert)
	if mountain > 0.5 and has_mountains:
		# Low, rolling ground; the branching valleys grow as it rises.
		height += 40.0 * smoothstep(0.0, 60.0, mountain) * _eroded_relief(x, z)
	height = _with_sea(maxf(height, -2.0), x, z)
	return _with_cities(height, x, z)


## Levels the ground of both cities and the road between them, and sinks the crater.
func _with_cities(height: float, x: float, z: float) -> float:
	var here := Vector2(x, z)
	var natural := smoothstep(TOWN_RADIUS, TOWN_RADIUS + 70.0, here.distance_to(TOWN_CENTER))
	natural = minf(natural, smoothstep(WRECK_RADIUS, WRECK_RADIUS + 45.0, here.distance_to(WRECK_CENTER)))
	if x > TOWN_CENTER.x and x < WRECK_CENTER.x:
		natural = minf(natural, smoothstep(9.0, 45.0, absf(z - TOWN_CENTER.y)))
	var ground := lerpf(TOWN_HEIGHT, height, natural)
	var out := here.distance_to(CRATER_CENTER) / CRATER_RADIUS
	if out < 1.6:
		# A bowl with a raised rim.
		ground += -CRATER_DEPTH * (1.0 - smoothstep(0.0, 0.95, out)) + 0.7 * exp(-pow((out - 1.08) / 0.2, 2.0))
	return ground


## Mountains ring the land on three sides behind a rounded, wandering outline.
func _mountain_at(x: float, z: float, desert: float) -> float:
	var half := float(SIZE) * 0.5
	var from_center := Vector2(x, z) - Vector2.ONE * (ORIGIN + half)
	from_center.y = minf(from_center.y + 250.0, 0.0) * half / (half - 250.0)
	var squared := from_center * from_center
	var edge := half - sqrt(sqrt(squared.x * squared.x + squared.y * squared.y))
	# The desert stays open for longer before its mountains rise.
	edge += _hills.get_noise_2d(x + 900.0, z) * 110.0 + desert * 110.0
	var mountain := smoothstep(260.0, 60.0, edge) * 95.0
	for peak in PEAKS:
		var distance := Vector2(x - peak.x, z - peak.y).length() / peak.w
		mountain += peak.z * exp(-distance * distance)
	# The sea keeps the southern ends of the ring low.
	return mountain * smoothstep(-20.0, -160.0, seaward_at(x, z))


## 0 to 1. Detail fades where the larger shapes are already steep, as on worn mountains:
## slopes stay smooth, while ridges and valley floors keep their roughness.
func _eroded_relief(x: float, z: float) -> float:
	var total := 0.0
	var strength := 1.0
	var scale := 1.0
	var slope := Vector2.ZERO
	for octave in range(5):
		var here := Vector2(x, z) * scale + Vector2.ONE * (octave * 317.0)
		var value := _relief.get_noise_2dv(here)
		slope += Vector2(
			_relief.get_noise_2d(here.x + 4.0, here.y) - value,
			_relief.get_noise_2d(here.x, here.y + 4.0) - value
		) * 30.0
		total += strength * value / (1.0 + slope.length_squared())
		strength *= 0.5
		scale *= 2.03
	return clampf(0.5 + total * 0.95, 0.0, 1.0)


## Long wind-blown dunes: a gentle rise on one side, and a slip face on the other.
func _dunes(x: float, z: float) -> float:
	var wind := (x * 0.8 + z * 0.6 + _hills.get_noise_2d(x * 1.7, z * 1.7 + 300.0) * 90.0) / 74.0
	var phase := wind - floorf(wind)
	var profile := smoothstep(0.0, 0.72, phase) if phase < 0.72 else smoothstep(1.0, 0.72, phase)
	return 9.5 * profile * smoothstep(-0.45, 0.35, _hills.get_noise_2d(x + 400.0, z - 700.0))


## Cuts slopes into ledges and short cliffs.
static func _strata(height: float) -> float:
	var step := height / STRATA_HEIGHT
	return (floorf(step) + smoothstep(0.25, 1.0, step - floorf(step))) * STRATA_HEIGHT


## Lowers mountains near a river into a valley, and raises low ground into a shoulder that
## carries the river, instead of a slot or a dam.
func _with_gorges(height: float, x: float, z: float) -> float:
	for river in range(RIVERS.size()):
		if not _course_bounds[river].grow(GORGE_REACH - VALLEY_WIDTH).has_point(Vector2(x, z)):
			continue
		var nearest := river_at(river, x, z)
		if nearest.x > GORGE_REACH:
			continue
		var limit := river_level(river, nearest.y) + BANK_HEIGHT + maxf(nearest.x - 14.0, 0.0) * 0.5
		height = maxf(height, limit - maxf(nearest.x - 14.0, 0.0) * (0.6 + 0.7 * _eroded_relief(x * 1.6, z * 1.6)) - 1.0)
		if height > limit:
			var kept := lerpf(0.12, 1.0, smoothstep(GORGE_REACH * 0.45, GORGE_REACH, nearest.x))
			height = limit + (height - limit) * kept
	return height


## Eases the land down to a beach and a sloping sea bed.
func _with_sea(height: float, x: float, z: float) -> float:
	var seaward := seaward_at(x, z)
	if seaward < -190.0:
		return height
	var beach := maxf(SEA_LEVEL - 0.065 * seaward, SEA_LEVEL - 24.0)
	height = lerpf(beach, height, smoothstep(-25.0, -190.0, seaward))
	var island := Vector2(x, z).distance_to(SEA_ISLAND) / 42.0
	return height + 24.0 * exp(-island * island) * smoothstep(1.9, 1.3, island)


func _with_lakes(height: float, x: float, z: float) -> float:
	for lake: Vector4 in LAKES + FROZEN_LAKES:
		var distance := Vector2(x, z).distance_to(Vector2(lake.x, lake.y))
		if distance > lake.z * 2.0 + 60.0:
			continue
		var past_rim := maxf(distance - lake.z * LAKE_REACH, 0.0)
		distance += _shore.get_noise_2d(x, z) * lake.z * 0.29
		height = lerpf(lake.w - 0.3, height, smoothstep(lake.z, lake.z * 1.9, distance))
		# A low rim holds the water in where the land around it is lower.
		var rim := 2.8 * smoothstep(lake.z, lake.z * 1.3, distance) - past_rim * 0.35
		height = maxf(height, lake.w - 0.3 + rim)
		var depth := minf(LAKE_MAXIMUM_DEPTH, 1.5 + lake.z * 0.13)
		height -= depth * smoothstep(lake.z, lake.z * 0.36, distance)
	return height


func _with_rivers(height: float, x: float, z: float) -> float:
	for river in range(RIVERS.size()):
		height = _with_river(height, river, x, z)
	for index in range(_falls.size()):
		height = _with_basin(height, index, Vector2(x, z))
	return height


## Water digs a round basin where it lands, across the whole width of the fall.
func _with_basin(height: float, index: int, point: Vector2) -> float:
	var foot := _falls[index]
	var from := point - Vector2(foot.x, foot.z)
	if from.length_squared() > 900.0:
		return height
	var ahead := _fall_directions[index]
	# The foot lies WATERFALL_REACH beyond the cliff.
	var away := Vector2((from.dot(ahead) - 2.0) / 6.0, from.dot(ahead.orthogonal()) / 11.0).length()
	away += _bumps.get_noise_2d(point.x * 4.0, point.y * 4.0) * 0.12
	if away < 1.0:
		return minf(height, foot.y - 0.1 - RIVER_DEPTH * (1.0 - away * away))
	return minf(height, foot.y - 0.1 + (away - 1.0) * maxf(foot.w * 3.0, 20.0))


func _with_river(height: float, river: int, x: float, z: float) -> float:
	if not _course_bounds[river].has_point(Vector2(x, z)):
		return height
	var nearest := river_at(river, x, z)
	if nearest.x > VALLEY_WIDTH + RIVER_HALF_WIDTH + POOL_EXTRA_WIDTH:
		return height
	# The shoreline wanders a little, always inside the water ribbon.
	var half_width := river_half_width(river, nearest.y) - 0.9 + _bumps.get_noise_2d(x * 4.0, z * 4.0) * 1.3
	# Where the river ends or begins inside a lake, the lake keeps its own shore and bed.
	var mouth := _starts[river][-6]
	# Far before the spring where there is no lake. Infinity would count as inside one below.
	var outlet := _starts[river][5] if _starts_in_lake(river) else -1000.0
	if nearest.x < half_width:
		var across := nearest.x / half_width
		var bed := river_level(river, nearest.y) - RIVER_DEPTH * pow(1.0 - across * across, 2.0) - 0.1
		return bed if nearest.y < mouth and nearest.y > outlet else minf(bed, height)
	# Beside a waterfall, the cliff fans out into a slope with distance from the water.
	var spread := (nearest.x - half_width) * 0.8
	var level := 0.0
	for sample in range(-3, 4):
		level += river_level(river, nearest.y + spread * sample / 3.0) / 7.0
	var bank := level + lerpf(-0.1, BANK_HEIGHT, smoothstep(half_width, half_width + 4.0, nearest.x))
	var in_lake := maxf(smoothstep(mouth - 4.0, mouth, nearest.y), smoothstep(outlet + 4.0, outlet, nearest.y))
	bank = lerpf(bank, minf(bank, height), in_lake)
	return lerpf(bank, height, smoothstep(half_width + 4.0, half_width + VALLEY_WIDTH, nearest.x))


func _starts_in_lake(river: int) -> bool:
	var spring := _courses[river][0]
	for lake in LAKES:
		if _flat(spring).distance_to(Vector2(lake.x, lake.y)) < lake.z:
			return true
	return false


## Distance to a river's centre line, and distance along it.
func river_at(river: int, x: float, z: float) -> Vector2:
	var course := _courses[river]
	var point := Vector2(x, z)
	var best := Vector2(INF, 0.0)
	for index in range(course.size() - 1):
		var from := _flat(course[index])
		var closest := Geometry2D.get_closest_point_to_segment(point, from, _flat(course[index + 1]))
		var distance := closest.distance_to(point)
		if distance < best.x:
			best = Vector2(distance, _starts[river][index] + from.distance_to(closest))
	return best


func river_level(river: int, along: float) -> float:
	return _course_point(river, clampf(along, 0.0, _starts[river][-1])).y


## The river widens into a pool below each waterfall and at its spring.
func river_half_width(river: int, along: float) -> float:
	var extra := 0.4 if _starts_in_lake(river) else 1.0
	extra *= exp(-pow(along / 14.0, 2.0))
	for index in range(1, _courses[river].size()):
		if is_waterfall(river, index):
			var past := along - _starts[river][index]
			if past > -1.0:
				extra = maxf(extra, exp(-pow(maxf(absf(past - 4.0) - 4.0, 0.0) / 8.0, 2.0)))
	return RIVER_HALF_WIDTH + POOL_EXTRA_WIDTH * extra


## True when the river drops between this course point and the one before it.
func is_waterfall(river: int, index: int) -> bool:
	return _courses[river][index - 1].y - _courses[river][index].y >= WATERFALL_MINIMUM_DROP


## Water surface height at a position, which is the sea level away from lakes and rivers.
func water_level_at(x: float, z: float) -> float:
	for river in range(RIVERS.size()):
		if not _course_bounds[river].has_point(Vector2(x, z)):
			continue
		var nearest := river_at(river, x, z)
		if nearest.x < river_half_width(river, nearest.y) + 1.0:
			return river_level(river, nearest.y)
	for lake: Vector4 in LAKES + FROZEN_LAKES:
		if Vector2(x, z).distance_to(Vector2(lake.x, lake.y)) < lake.z * LAKE_REACH:
			return lake.w
	return SEA_LEVEL


func _course_point(river: int, along: float) -> Vector3:
	var course := _courses[river]
	var starts := _starts[river]
	for index in range(1, course.size()):
		if along <= starts[index] or index == course.size() - 1:
			return course[index - 1].lerp(
				course[index], inverse_lerp(starts[index - 1], starts[index], along)
			)
	return course[0]


## Point on a river at a world z; the basis Z axis points downstream.
func river_crossing(river: int, z: float) -> Transform3D:
	var course := _courses[river]
	for index in range(1, course.size()):
		if course[index].z >= z:
			var from := course[index - 1]
			var to := course[index]
			var downstream := Vector3(to.x - from.x, 0.0, to.z - from.z).normalized()
			return Transform3D(
				Basis(Vector3.UP.cross(downstream), Vector3.UP, downstream),
				from.lerp(to, inverse_lerp(from.z, to.z, z))
			)
	return Transform3D(Basis.IDENTITY, course[-1])


## One river from its spring to its mouth. Each reach is one ribbon that starts behind the
## waterfall above it, runs to the next lip, and bends over it down into the pool below.
## UV.x runs across and UV.y along the water in metres. UV2 is described at _add_ribbon.
## COLOR.r is 0 on level water and 1 on falling water; COLOR.g fades the ripple lines in once
## the river has left its lake.
func build_river_mesh(river: int) -> ArrayMesh:
	var course := _courses[river]
	var starts := _starts[river]
	var mesh := ArrayMesh.new()
	var first := 0
	for index in range(1, course.size() + 1):
		var is_last := index == course.size()
		if not is_last and not is_waterfall(river, index):
			continue
		var points: Array[Vector4] = []
		var widths := PackedFloat32Array()
		var colors := PackedColorArray()
		var along := starts[first]
		var end := starts[-1] if is_last else starts[index - 1]
		if first == 0:
			# The first reach begins inside its lake or spring.
			along = -10.0
		else:
			# Still water closes the pool behind the curtain.
			var upstream := (course[first - 1] - course[first]).slide(Vector3.UP).normalized()
			for back: float in [6.0, 4.0, 2.0]:
				var behind := course[first] + upstream * back
				points.append(Vector4(behind.x, behind.y, behind.z, 0.0))
				widths.append(river_half_width(river, along) + 1.6)
				colors.append(Color(0.0, 1.0, 0.0))
		var reach := maxi(ceili((end - along) / 1.5), 1)
		for step in range(reach + (1 if is_last else 0)):
			var here := lerpf(along, end, float(step) / reach)
			var point := _course_point(river, here)
			points.append(Vector4(point.x, point.y, point.z, 0.0 if is_last else (here - end) / LIP_SPEED))
			# Banks hide the edges until the lip, where the water narrows to its channel.
			var spare := 1.6 if is_last else lerpf(0.5, 1.6, smoothstep(1.0, 7.0, end - here))
			widths.append(river_half_width(river, here) + spare)
			# Streaks gather before the lip.
			var gather := 0.0 if is_last else smoothstep(9.0, 0.0, end - here) * 0.5
			colors.append(Color(gather, smoothstep(60.0, 90.0, here), 0.0))
		if not is_last:
			var fall := waterfall_path(course[index - 1], course[index])
			for step in range(fall.size()):
				var t := minf(float(step) / WATERFALL_ROWS, 1.0)
				points.append(fall[step])
				widths.append(RIVER_HALF_WIDTH + 0.5 + t)
				colors.append(Color(lerpf(0.5, 1.0, smoothstep(0.0, 0.25, t)), 1.0, 0.0))
			first = index
		_add_ribbon(mesh, points, widths, colors, -INF if is_last else course[index].y)
	return mesh


## The arc of falling water from the lip to just under the pool, with the seconds since the
## lip in w. Patterns drawn against that time stretch as the water gathers speed.
static func waterfall_path(top: Vector3, foot: Vector3) -> Array[Vector4]:
	var forward := (foot - top).slide(Vector3.UP)
	forward += forward.normalized() * WATERFALL_REACH
	var path: Array[Vector4] = []
	var seconds := 0.0
	var before := top
	for step in range(WATERFALL_ROWS + 2):
		var t := float(step) / WATERFALL_ROWS
		var point := top + forward * t + Vector3.DOWN * (top.y - foot.y) * pow(t, 1.8)
		if step > WATERFALL_ROWS:
			point = before + Vector3.DOWN * WATERFALL_SINK
		var speed := sqrt(LIP_SPEED * LIP_SPEED + FALL_GRAVITY * 2.0 * (top.y - (point.y + before.y) * 0.5))
		seconds += point.distance_to(before) / speed
		path.append(Vector4(point.x, point.y, point.z, seconds))
		before = point
	return path


## A river's centre line for WaterSurface: surface position, and half width in w.
func river_course(river: int) -> PackedVector4Array:
	var course := PackedVector4Array()
	for index in range(_courses[river].size()):
		var point := _courses[river][index]
		course.append(Vector4(point.x, point.y, point.z, river_half_width(river, _starts[river][index])))
	return course


## The solid body of each waterfall behind the river ribbon, which gives it depth. It dives
## into the pool as a plume of bubbles. UV2 is described at _add_ribbon.
func build_waterfall_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for course: Array in RIVERS:
		for index in range(1, course.size()):
			var top: Vector3 = course[index - 1]
			var bottom: Vector3 = course[index]
			if top.y - bottom.y < WATERFALL_MINIMUM_DROP:
				continue
			var downstream := (bottom - top).slide(Vector3.UP).normalized()
			# The river ribbon alone bends over the lip; the body thickens once it is well below.
			var points := waterfall_path(top, bottom).filter(
				func(point: Vector4) -> bool: return point.y < top.y - 1.6
			)
			for sunk in range(3):
				points.append(points[-1] + Vector4(0.0, -0.5, 0.0, 0.12))
			_add_column(mesh, points, downstream, bottom.y)
	return mesh


func _add_column(mesh: ArrayMesh, points: Array[Vector4], downstream: Vector3, foot: float) -> void:
	const SIDES := 24
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(0)
	var side := Vector3.UP.cross(downstream)
	var travelled := 0.0
	for row in range(points.size()):
		if row > 0:
			travelled += _at(points[row]).distance_to(_at(points[row - 1]))
		var t := float(row) / float(points.size() - 1)
		var along := (
			_at(points[mini(row + 1, points.size() - 1)]) - _at(points[maxi(row - 1, 0)])
		).normalized()
		var outward := along.cross(side)
		var half_width := RIVER_HALF_WIDTH + 0.3 + t
		var half_depth := 0.55 + t * 0.9
		# The outer face lies just behind the ribbon, and starts well below the lip.
		var inset := 0.35 + smoothstep(0.12, 0.0, t) * 0.7
		var center := _at(points[row]) - outward * (half_depth + inset)
		for column in range(SIDES + 1):
			var angle := TAU * column / SIDES
			# A squared-off oval, as wide water falls in a thick band.
			var across := signf(cos(angle)) * pow(absf(cos(angle)), 0.6)
			var out := signf(sin(angle)) * pow(absf(sin(angle)), 0.75)
			tool.set_normal((side * across / half_width + outward * out / half_depth).normalized())
			tool.set_uv(Vector2(float(column) / SIDES * half_width * 4.4, travelled))
			tool.set_uv2(Vector2(points[row].y - foot, points[row].w))
			tool.add_vertex(center + side * across * half_width + outward * out * half_depth)
	_add_grid_indices(tool, points.size(), SIDES)
	tool.commit(mesh)


static func _at(point: Vector4) -> Vector3:
	return Vector3(point.x, point.y, point.z)


## Level direction in which each waterfall leaves its foot, as x and z in waterfall_feet() order.
static func waterfall_directions() -> PackedVector2Array:
	var directions := PackedVector2Array()
	for course: Array in RIVERS:
		for index in range(1, course.size()):
			if course[index - 1].y - course[index].y >= WATERFALL_MINIMUM_DROP:
				directions.append((_flat(course[index]) - _flat(course[index - 1])).normalized())
	return directions


## Foot of every waterfall, with its height in w.
static func waterfall_feet() -> Array[Vector4]:
	var feet: Array[Vector4] = []
	for course: Array in RIVERS:
		for index in range(1, course.size()):
			var drop: float = course[index - 1].y - course[index].y
			if drop >= WATERFALL_MINIMUM_DROP:
				var foot: Vector3 = course[index]
				var forward := Vector3(foot.x - course[index - 1].x, 0.0, foot.z - course[index - 1].z)
				foot += forward.normalized() * WATERFALL_REACH
				feet.append(Vector4(foot.x, foot.y, foot.z, drop))
	return feet


## Points carry seconds since the lip in w. UV2.x is the height above the pool below and UV2.y
## those seconds.
func _add_ribbon(
	mesh: ArrayMesh, points: Array[Vector4], widths: PackedFloat32Array, colors: PackedColorArray,
	foot: float
) -> void:
	const COLUMNS := 16
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var travelled := 0.0
	var side := Vector3.RIGHT
	for row in range(points.size()):
		if row > 0:
			travelled += _at(points[row]).distance_to(_at(points[row - 1]))
		var direction := _at(points[mini(row + 1, points.size() - 1)]) - _at(points[maxi(row - 1, 0)])
		if direction.slide(Vector3.UP).length() > 0.05:
			side = Vector3(-direction.z, 0.0, direction.x).normalized()
		for column in range(COLUMNS + 1):
			var across := float(column) / COLUMNS * 2.0 - 1.0
			tool.set_color(colors[row])
			tool.set_uv(Vector2(across * widths[row], travelled))
			tool.set_uv2(Vector2(minf(points[row].y - foot, 100.0), points[row].w))
			tool.add_vertex(_at(points[row]) + side * across * widths[row])
	_add_grid_indices(tool, points.size(), COLUMNS)
	tool.generate_normals()
	tool.commit(mesh)


static func _add_grid_indices(tool: SurfaceTool, rows: int, columns: int) -> void:
	for row in range(rows - 1):
		for column in range(columns):
			var a := row * (columns + 1) + column
			var b := a + columns + 1
			for corner in [a, b, a + 1, a + 1, b, b + 1]:
				tool.add_index(corner)

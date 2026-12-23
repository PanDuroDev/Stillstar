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

## Level, open ground kept free of trees and rocks for a future town.
const TOWN_CENTER := Vector2(60.0, 530.0)
const TOWN_RADIUS := 135.0
const TOWN_HEIGHT := 5.0

## Lake centre x, z, radius, and water level.
const LAKES: Array[Vector4] = [
	Vector4(320, -330, 60, 12), Vector4(-400, -300, 55, 10),
	Vector4(-130, -185, 28, 6), Vector4(165, -400, 30, 22),
	Vector4(-640, 90, 30, 6), Vector4(-570, 430, 36, 5),
	Vector4(715, 190, 36, 3),
]
const LAKE_MAXIMUM_DEPTH := 9.0
## Water discs reach this many radii; the ground beyond the shore hides their edge.
const LAKE_REACH := 1.75

## River courses as x, water level, z. Two points with very different levels are a waterfall.
## A river leaves a lake just below the lake's level, so the two surfaces do not flicker.
const RIVERS: Array[Array] = [
	[
		Vector3(425, 95, -760), Vector3(400, 92, -700), Vector3(385, 90, -660),
		Vector3(383, 50, -654), Vector3(355, 47, -590), Vector3(350, 45, -540),
		Vector3(349, 30, -535), Vector3(365, 28.5, -480), Vector3(330, 27, -420),
		Vector3(328, 12, -414), Vector3(322, 12, -360),
	],
	[
		Vector3(322, 11.9, -285), Vector3(328, 11.9, -250), Vector3(345, 11.9, -215),
		Vector3(347, 4, -210), Vector3(400, 3, -130), Vector3(415, 2, -20),
		Vector3(455, 1, 100), Vector3(410, 0, 230), Vector3(440, -1, 380),
		Vector3(400, -2, 500), Vector3(430, -4, 620), Vector3(415, -6.1, 800),
	],
	[
		Vector3(-430, 88, -750), Vector3(-445, 85, -690), Vector3(-450, 84, -650),
		Vector3(-452, 46, -644), Vector3(-470, 43, -580), Vector3(-440, 40, -520),
		Vector3(-430, 38, -480), Vector3(-428, 22, -475), Vector3(-435, 20, -430),
		Vector3(-420, 19, -390), Vector3(-418, 10, -384), Vector3(-405, 10, -335),
	],
	[
		Vector3(-400, 9.9, -260), Vector3(-405, 9.9, -230), Vector3(-425, 9.9, -198),
		Vector3(-427, 4, -194), Vector3(-460, 3, -80), Vector3(-410, 2, 60),
		Vector3(-450, 1, 200), Vector3(-390, 0, 340), Vector3(-400, -1, 480),
		Vector3(-340, -3, 620), Vector3(-360, -6.1, 800),
	],
]
const RIVER_HALF_WIDTH := 5.0
const POOL_EXTRA_WIDTH := 6.0
const RIVER_DEPTH := 0.9
const BANK_HEIGHT := 1.2
const VALLEY_WIDTH := 45.0
const WATERFALL_MINIMUM_DROP := 4.0

## Mountain centre x, z, height, and radius.
const PEAKS: Array[Vector4] = [
	Vector4(440, -770, 62, 120), Vector4(-445, -770, 58, 120), Vector4(20, -800, 90, 170),
	Vector4(-840, -560, 60, 160), Vector4(800, -600, 70, 170), Vector4(620, -90, 32, 70),
]

var _hills := _noise(1, 0.006)
var _bumps := _noise(2, 0.025)
var _ridges := _noise(3, 0.0055)
var _crags := _noise(4, 0.013)
var _coast := _noise(6, 0.0035)
var _shore := _noise(5, 0.013)
var _meadow: Image
## Distance from the spring to each course point, per river.
var _starts: Array[PackedFloat32Array] = []
## RIVERS with smooth curves between the authored points.
var _courses: Array[PackedVector3Array] = []
var _course_bounds: Array[Rect2] = []


func _init(meadow_heights: Image) -> void:
	_meadow = meadow_heights
	_crags.fractal_octaves = 2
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
	return build_grid(height_at)


## Returns SIZE x SIZE values in row order. Samples a function of world x and z at every vertex on worker threads.
func build_grid(sample: Callable) -> PackedFloat32Array:
	var rows: Array[PackedFloat32Array] = []
	rows.resize(SIZE)
	var fill_row := func(row: int) -> void:
		var values := PackedFloat32Array()
		values.resize(SIZE)
		for column in range(SIZE):
			values[column] = sample.call(float(column + ORIGIN), float(row + ORIGIN))
		rows[row] = values
	WorkerThreadPool.wait_for_group_task_completion(
		WorkerThreadPool.add_group_task(fill_row, SIZE)
	)
	var heights := PackedFloat32Array()
	for row in rows:
		heights.append_array(row)
	return heights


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
	var height := _with_rivers(_with_lakes(_natural_height(x, z), x, z), x, z)
	return lerpf(meadow, height, smoothstep(0.0, MEADOW_BLEND, outside))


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
	var ridge := 1.0 - absf(_ridges.get_noise_2d(x, z)) * 1.8
	ridge = maxf(ridge, 0.0) * maxf(ridge, 0.0)
	var bumps := _bumps.get_noise_2d(x, z)
	var height := 5.0 + 10.0 * _hills.get_noise_2d(x, z) + 1.6 * bumps
	var desert := desert_at(x, z)
	if desert > 0.0:
		# Long dunes, and flat-topped mesas with steep sides.
		var dune := 1.0 - absf(_crags.get_noise_2d(x * 0.5 + z * 0.5, (z - x) * 1.1))
		var sand := 4.0 + 4.0 * _hills.get_noise_2d(x, z) + 9.0 * dune * dune * dune
		var mesa := _ridges.get_noise_2d(x * 1.3 + 500.0, z * 1.3)
		sand += 22.0 * smoothstep(0.24, 0.29, mesa) + 14.0 * smoothstep(0.36, 0.40, mesa)
		height = lerpf(height, sand, desert)

	# The land climbs in the north, towards the snow.
	height += 24.0 * smoothstep(-90.0, -400.0, z) + 10.0 * snow_at(x, z)

	# Mountains ring the land on three sides behind a rounded, wandering outline.
	var half := float(SIZE) * 0.5
	var from_center := Vector2(x, z) - Vector2.ONE * (ORIGIN + half)
	from_center.y = minf(from_center.y + 250.0, 0.0) * half / (half - 250.0)
	var squared := from_center * from_center
	var edge := half - sqrt(sqrt(squared.x * squared.x + squared.y * squared.y))
	# The desert stays open for longer before its mountains rise.
	edge += _hills.get_noise_2d(x + 900.0, z) * 110.0 + desert * 110.0
	var mountain := smoothstep(230.0, 70.0, edge) * (35.0 + 75.0 * ridge)
	for peak in PEAKS:
		var distance := Vector2(x - peak.x, z - peak.y).length() / peak.w
		mountain += peak.z * exp(-distance * distance) * (0.65 + 0.35 * ridge)
	height += mountain + _crags.get_noise_2d(x, z) * 14.0 * smoothstep(20.0, 70.0, mountain)

	height = _with_sea(maxf(height, -2.0), x, z)
	var town := Vector2(x, z).distance_to(TOWN_CENTER)
	return lerpf(TOWN_HEIGHT, height, smoothstep(TOWN_RADIUS, TOWN_RADIUS + 70.0, town))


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
	for lake in LAKES:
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
	return height


func _with_river(height: float, river: int, x: float, z: float) -> float:
	if not _course_bounds[river].has_point(Vector2(x, z)):
		return height
	var nearest := river_at(river, x, z)
	if nearest.x > VALLEY_WIDTH + RIVER_HALF_WIDTH + POOL_EXTRA_WIDTH:
		return height
	var half_width := river_half_width(river, nearest.y)
	# The river ends inside a lake, which keeps its own shore and bed.
	var mouth := _starts[river][-6]
	if nearest.x < half_width:
		var across := nearest.x / half_width
		var bed := river_level(river, nearest.y) - RIVER_DEPTH * (1.0 - across * across) - 0.1
		return bed if nearest.y < mouth else minf(bed, height)
	# Ragged cliffs: away from the water, the waterfall steps wander.
	var wander := smoothstep(9.0, 30.0, nearest.x) * _bumps.get_noise_2d(x, z) * 22.0
	var level := river_level(river, nearest.y + wander)
	var bank := level + lerpf(-0.1, BANK_HEIGHT, smoothstep(half_width, half_width + 4.0, nearest.x))
	bank = lerpf(bank, minf(bank, height), smoothstep(mouth - 4.0, mouth, nearest.y))
	return lerpf(bank, height, smoothstep(half_width + 4.0, half_width + VALLEY_WIDTH, nearest.x))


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
	var extra := exp(-pow(along / 14.0, 2.0))
	for index in range(1, _courses[river].size()):
		if is_waterfall(river, index):
			var past := along - _starts[river][index]
			if past > -1.0:
				extra = maxf(extra, exp(-pow((past - 7.0) / 9.0, 2.0)))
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
	for lake in LAKES:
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


## Flat river reaches as ribbons; UV.x runs across and UV.y along the stream in metres.
func build_river_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for river in range(RIVERS.size()):
		var reach_start := 0
		for index in range(1, _courses[river].size()):
			if is_waterfall(river, index):
				_add_reach(mesh, river, reach_start, index - 1)
				reach_start = index
		_add_reach(mesh, river, reach_start, _courses[river].size() - 1)
	return mesh


func _add_reach(mesh: ArrayMesh, river: int, first: int, last: int) -> void:
	if is_equal_approx(_courses[river][first].y, _courses[river][last].y):
		return # The lake surface covers this one.
	var start := _starts[river][first] - (10.0 if first == 0 else 0.0)
	var end := _starts[river][last]
	var points: Array[Vector3] = []
	var widths := PackedFloat32Array()
	var steps := maxi(ceili((end - start) / 2.0), 1)
	for step in range(steps + 1):
		var along := lerpf(start, end, float(step) / float(steps))
		points.append(_course_point(river, along))
		widths.append(river_half_width(river, along) + 1.6)
	_add_ribbon(mesh, points, widths, start)


## Falling sheets of water that leave the lip and arc away from the cliff.
func build_waterfall_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for course: Array in RIVERS:
		for index in range(1, course.size()):
			var top: Vector3 = course[index - 1]
			var bottom: Vector3 = course[index]
			if top.y - bottom.y < WATERFALL_MINIMUM_DROP:
				continue
			var forward := Vector3(bottom.x - top.x, 0.0, bottom.z - top.z)
			forward += forward.normalized() * 2.0
			var points: Array[Vector3] = []
			var widths := PackedFloat32Array()
			for step in range(21):
				var t := float(step) / 20.0
				points.append(top + forward * t + Vector3.DOWN * (top.y - bottom.y) * pow(t, 1.8))
				widths.append(RIVER_HALF_WIDTH + 0.6 + t * 1.2)
			_add_ribbon(mesh, points, widths, 0.0)
	return mesh


## Foot of every waterfall, with its height in w.
static func waterfall_feet() -> Array[Vector4]:
	var feet: Array[Vector4] = []
	for course: Array in RIVERS:
		for index in range(1, course.size()):
			var drop: float = course[index - 1].y - course[index].y
			if drop >= WATERFALL_MINIMUM_DROP:
				var foot: Vector3 = course[index]
				var forward := Vector3(foot.x - course[index - 1].x, 0.0, foot.z - course[index - 1].z)
				foot += forward.normalized() * 2.0
				feet.append(Vector4(foot.x, foot.y, foot.z, drop))
	return feet


func _add_ribbon(
	mesh: ArrayMesh, points: Array[Vector3], widths: PackedFloat32Array, uv_start: float
) -> void:
	const COLUMNS := 8
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var travelled := uv_start
	for row in range(points.size()):
		if row > 0:
			travelled += points[row].distance_to(points[row - 1])
		var direction := points[mini(row + 1, points.size() - 1)] - points[maxi(row - 1, 0)]
		var side := Vector3(-direction.z, 0.0, direction.x).normalized()
		for column in range(COLUMNS + 1):
			var across := float(column) / COLUMNS * 2.0 - 1.0
			tool.set_uv(Vector2(across * widths[row], travelled))
			tool.set_uv2(Vector2(float(column) / COLUMNS, float(row) / float(points.size() - 1)))
			tool.add_vertex(points[row] + side * across * widths[row])
	for row in range(points.size() - 1):
		for column in range(COLUMNS):
			var a := row * (COLUMNS + 1) + column
			var b := a + COLUMNS + 1
			for corner in [a, b, a + 1, a + 1, b, b + 1]:
				tool.add_index(corner)
	tool.generate_normals()
	tool.commit(mesh)

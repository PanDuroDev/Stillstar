class_name LandscapeBuilder
extends RefCounted
## The planned world: its size, waters, cities, and places, read from the plan that
## tools/plan_world.py and tools/shape_land.py write, and the meshes of its rivers and falls.
## See docs/world_generation.md.

const PLAN_PATH := "res://resources/world/land_plan.json"
## World-space corner and side length of the square world, in metres (1 m per vertex).
const ORIGIN := -2048
const SIZE := 4096
const SEA_LEVEL := -6.0
const CRATER_RADIUS := 12.5
const CRATER_DEPTH := 4.2
## The crater from the middle of the Fallen District.
const CRATER_OFFSET := Vector2(-24.0, -22.0)
## Water discs reach this many radii; the ground beyond the shore hides their edge.
const LAKE_REACH := 1.75
const RIVER_HALF_WIDTH := 6.0
const POOL_EXTRA_WIDTH := 6.0
## Away from falls the ribbon is this much wider, and the banks that tools/shape_land.py lays
## decide where the water really ends.
const RIVER_SPREAD := 2.6
const WATERFALL_MINIMUM_DROP := 4.0
## Falling water lands this far beyond the foot of its cliff.
const WATERFALL_REACH := 2.0
const WATERFALL_ROWS := 36
const SPRING_ROWS := 12
## The curtain ends this far under the pool, out of sight below its foam.
const WATERFALL_SINK := 0.6
## Speed of the water at the lip, and a softened gravity that suits its size.
const LIP_SPEED := 3.0
const FALL_GRAVITY := 5.0

static var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PLAN_PATH))
## Lake centre x, z, radius, and water level.
static var LAKES: Array[Vector4] = _vectors(plan["lakes"])
## Frozen over: solid ice in the snowfields, in the same format.
static var FROZEN_LAKES: Array[Vector4] = _vectors(plan["frozen_lakes"])
## River courses as x, water level, z. Two points with very different levels are a waterfall.
## A river meets a lake a hair below the lake's level, so the two surfaces look joined.
static var RIVERS: Array[Array] = _courses_of(plan["rivers"])
## The end of the walkable land, as x and z.
static var BORDER: PackedVector2Array = _outline(plan["border"])
static var TOWN: Dictionary = place_named("Sector 07")
static var WRECK: Dictionary = place_named("Fallen District")
static var TOWN_CENTER := Vector2(TOWN["x"], TOWN["z"])
static var TOWN_RADIUS: float = TOWN["radius"]
static var TOWN_HEIGHT: float = TOWN["ground"]
static var WRECK_CENTER := Vector2(WRECK["x"], WRECK["z"])
static var WRECK_RADIUS: float = WRECK["radius"]
static var WRECK_HEIGHT: float = WRECK["ground"]
static var CRATER_CENTER := WRECK_CENTER + CRATER_OFFSET

## Distance from the spring to each course point, per river.
var _starts: Array[PackedFloat32Array] = []
## RIVERS with smooth curves between the authored points.
var _courses: Array[PackedVector3Array] = []


static func _vectors(rows: Array) -> Array[Vector4]:
	var found: Array[Vector4] = []
	for row: Array in rows:
		found.append(Vector4(row[0], row[1], row[2], row[3]))
	return found


static func _courses_of(rows: Array) -> Array[Array]:
	var found: Array[Array] = []
	for row: Array in rows:
		found.append(row.map(func(point: Array) -> Vector3: return Vector3(point[0], point[1], point[2])))
	return found


static func _outline(rows: Array) -> PackedVector2Array:
	var found := PackedVector2Array()
	for row: Array in rows:
		found.append(Vector2(row[0], row[1]))
	return found


static func place_named(title: String) -> Dictionary:
	for place: Dictionary in plan["places"]:
		if place["title"] == title:
			return place
	return {}


## The entry of the district around a point: its looks in each climate, and `main`, the climate
## that rules it.
static func district_at(x: float, z: float) -> Dictionary:
	var best := INF
	var found := {}
	for district: Dictionary in plan["districts"]:
		var away := Vector2(x - float(district["x"]), z - float(district["z"])).length_squared()
		if away < best:
			best = away
			found = district
	return found


func _init() -> void:
	for authored: Array in RIVERS:
		var course := _smooth_course(authored)
		_courses.append(course)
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


static func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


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


func river_length(river: int) -> float:
	return _starts[river][-1]


func river_level(river: int, along: float) -> float:
	return _course_point(river, clampf(along, 0.0, _starts[river][-1])).y


## The river widens into a pool below each waterfall and at its spring.
func river_half_width(river: int, along: float) -> float:
	var extra := 0.4 if _starts_in_lake(river) else 1.0
	extra *= exp(-pow(along / 14.0, 2.0))
	var free := 1.0
	for index in range(1, _courses[river].size()):
		if is_waterfall(river, index):
			var past := along - _starts[river][index]
			free = minf(free, smoothstep(12.0, 32.0, absf(past)))
			if past > -1.0:
				extra = maxf(extra, exp(-pow(maxf(absf(past - 4.0) - 4.0, 0.0) / 8.0, 2.0)))
	return RIVER_HALF_WIDTH + POOL_EXTRA_WIDTH * extra + RIVER_SPREAD * free


## True when the river drops between this course point and the one before it.
func is_waterfall(river: int, index: int) -> bool:
	return _courses[river][index - 1].y - _courses[river][index].y >= WATERFALL_MINIMUM_DROP


func _course_point(river: int, along: float) -> Vector3:
	var course := _courses[river]
	var starts := _starts[river]
	for index in range(1, course.size()):
		if along <= starts[index] or index == course.size() - 1:
			return course[index - 1].lerp(
				course[index], inverse_lerp(starts[index - 1], starts[index], along)
			)
	return course[0]


## Point on a river at a share of its length; the basis Z axis points downstream.
func river_crossing(river: int, share: float) -> Transform3D:
	var along := _starts[river][-1] * share
	var here := _course_point(river, along)
	var ahead := _course_point(river, minf(along + 3.0, _starts[river][-1]))
	var downstream := (ahead - _course_point(river, maxf(along - 3.0, 0.0))).slide(Vector3.UP).normalized()
	return Transform3D(Basis(Vector3.UP.cross(downstream), Vector3.UP, downstream), here)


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
		if first == 0 and _starts_in_lake(river):
			along = -10.0
		elif first == 0:
			# A spring rises in a round pool, and its water closes the circle.
			var back := (course[0] - course[1]).slide(Vector3.UP).normalized()
			var radius := river_half_width(river, 0.0) + 1.6
			for step in range(SPRING_ROWS):
				var turn := PI * 0.5 * (step + 0.5) / SPRING_ROWS
				var behind := course[0] + back * radius * cos(turn)
				points.append(Vector4(behind.x, behind.y, behind.z, 0.0 if is_last else -end / LIP_SPEED))
				widths.append(radius * sin(turn))
				colors.append(Color(0.0, 0.0, 0.0))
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

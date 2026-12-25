class_name CoatCloth
extends SkeletonModifier3D
## Moves the coat tail as cloth. A grid of points hangs from the belt; it swings with the
## body's motion, keeps its size, and slides over round guards that follow the legs, so the
## legs push the coat instead of passing through it. Every point below the belt is a bone.
##
## The points live in the skeleton's space. Running and turning reach them as wind and lag,
## which keeps the coat steady at any speed and after any jump in position.

const HIPS := "J_Bip_C_Hips"
const STEP := 1.0 / 60.0
const MAXIMUM_STEPS := 3
const PASSES := 3
const GRAVITY := 9.0
## Share of speed that air takes away per second.
const AIR := 5.0
const MAXIMUM_WIND := 5.0
## Share of a turn that the cloth lags behind.
const TURN_LAG := 0.5
## Pull towards the sewn shape per step, from the first row under the belt to the hem.
const SHAPE_TOP := 0.12
const SHAPE_HEM := 0.006
## The cloth keeps this far off the guards, which also covers the flat parts between points.
const CLEARANCE := 0.016
const MAXIMUM_SPEED := 6.0
## No run or dodge goes this far in one frame, in metres.
const FARTHEST_STEP := 2.0
## A stair lifts the body at once while the hips stay behind. What they go beyond this many metres
## a second is such a jump, and the cloth goes along with it.
const QUICKEST_HIPS := 3.0

@export var columns: int = 13
## The sewn shape in the space of the hips, row by row; the first row is the belt line.
@export var rest_points: PackedVector3Array
## Guards from the hips to the shin, the left leg first: bone, and position and radius on it.
@export var guard_bones: PackedStringArray
@export var guards: PackedVector4Array

var _rows: int = 0
var _hips: int = -1
var _bones := PackedInt32Array()
var _guard_indices := PackedInt32Array()
var _points := PackedVector3Array()
var _before := PackedVector3Array()
## Pairs of points and the distance between them.
var _threads := PackedInt32Array()
var _lengths := PackedFloat32Array()
var _rest_frames: Array[Basis] = []
## Level direction from the hips to each point as sewn.
var _outward := PackedVector3Array()
var _spheres := PackedVector4Array()
var _old_spheres := PackedVector4Array()
var _last_place := Transform3D.IDENTITY
var _left_over: float = 0.0
var _last_hips: float = 0.0


static func bone_name(row: int, column: int) -> String:
	return "Coat_%d_%d" % [row, column]


func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or rest_points.is_empty():
		return
	if _bones.is_empty() and not _prepare(skeleton):
		return
	var hips := skeleton.get_bone_global_pose(_hips)
	var place := skeleton.global_transform.orthonormalized()
	_old_spheres = _spheres
	_spheres = _find_spheres(skeleton)
	# Put somewhere else, she wears it as sewn; the pose also changes at once and could fold it.
	if _points.is_empty() or place.origin.distance_to(_last_place.origin) > FARTHEST_STEP:
		_points = hips * rest_points
		_before = _points.duplicate()
		_old_spheres = _spheres
		_last_place = place
		_last_hips = hips.origin.y
	var sunk := hips.origin.y - _last_hips
	var jump := sunk - clampf(sunk, -QUICKEST_HIPS * delta, QUICKEST_HIPS * delta)
	_last_hips = hips.origin.y
	if delta > 0.0 and not is_zero_approx(jump):
		for index in range(columns, _points.size()):
			_points[index].y += jump
			_before[index].y += jump
	_left_over = minf(_left_over + delta, STEP * MAXIMUM_STEPS)
	# At high frame rates a frame may need no step; the first of two frames then shows the
	# points where they are, carried along by the hips.
	var steps := floori(_left_over / STEP + 0.001)
	if steps > 0:
		_left_over = maxf(_left_over - steps * STEP, 0.0)
		var turned := place.basis.inverse() * _last_place.basis
		var wind := place.basis.inverse() * (_last_place.origin - place.origin) / (steps * STEP)
		wind = wind.limit_length(MAXIMUM_WIND)
		var down := place.basis.inverse() * Vector3.DOWN
		_last_place = place
		var lag := Basis.IDENTITY.slerp(turned.orthonormalized(), TURN_LAG)
		for index in range(columns, _points.size()):
			_points[index] = lag * _points[index]
			_before[index] = lag * _before[index]
		for step in range(steps):
			_simulate(hips, wind, down, float(step + 1) / steps)
	else:
		_push_out(1.0)
	_write(skeleton, hips)


func _prepare(skeleton: Skeleton3D) -> bool:
	@warning_ignore("integer_division")
	_rows = rest_points.size() / columns
	_hips = skeleton.find_bone(HIPS)
	for bone in guard_bones:
		_guard_indices.append(skeleton.find_bone(bone))
	for index in range(columns, rest_points.size()):
		@warning_ignore("integer_division")
		_bones.append(skeleton.find_bone(bone_name(index / columns, index % columns)))
	if _hips < 0 or _bones.has(-1) or _guard_indices.has(-1):
		push_warning("The coat's bones are missing.")
		rest_points = PackedVector3Array()
		return false
	for row in range(1, _rows):
		for column in range(columns):
			var here := row * columns + column
			_add_thread(here, here - columns)
			if column > 0:
				_add_thread(here, here - 1)
				_add_thread(here, here - columns - 1)
				_add_thread(here - 1, here - columns)
	for index in range(columns, rest_points.size()):
		_rest_frames.append(_frame_at(rest_points, index).inverse())
	for point in rest_points:
		_outward.append(Vector3(point.x, 0.0, point.z).normalized())
	return true


func _add_thread(a: int, b: int) -> void:
	_threads.append(a)
	_threads.append(b)
	_lengths.append(rest_points[a].distance_to(rest_points[b]))


func _find_spheres(skeleton: Skeleton3D) -> PackedVector4Array:
	var found := PackedVector4Array()
	for index in range(guards.size()):
		var guard := guards[index]
		var at := skeleton.get_bone_global_pose(_guard_indices[index]) * Vector3(guard.x, guard.y, guard.z)
		found.append(Vector4(at.x, at.y, at.z, guard.w + CLEARANCE))
	# A third row between the legs keeps the cloth from sinking into the gap.
	@warning_ignore("integer_division")
	var half := guards.size() / 2
	for index in range(half - 2):
		found.append((found[index] + found[index + half]) * 0.5)
	return found


func _simulate(hips: Transform3D, wind: Vector3, down: Vector3, progress: float) -> void:
	var rest := hips * rest_points
	for column in range(columns):
		_points[column] = rest[column]
	var keep := exp(-AIR * STEP)
	var push := down * GRAVITY * STEP * STEP + wind * STEP * (1.0 - keep)
	for index in range(columns, _points.size()):
		var here := _points[index]
		var moved := ((here - _before[index]) * keep + push).limit_length(MAXIMUM_SPEED * STEP)
		_before[index] = here
		@warning_ignore("integer_division")
		var depth := float(index / columns - 1) / (_rows - 2)
		here += moved
		_points[index] = here.lerp(rest[index], lerpf(SHAPE_TOP, SHAPE_HEM, sqrt(depth)))
	for _pass in range(PASSES):
		for thread in range(_lengths.size()):
			var a := _threads[thread * 2]
			var b := _threads[thread * 2 + 1]
			var between := _points[b] - _points[a]
			var length := between.length()
			var fix := between * ((length - _lengths[thread]) / maxf(length, 0.0001))
			if b < columns:
				_points[a] += fix
			else:
				_points[a] += fix * 0.5
				_points[b] -= fix * 0.5
		# The first pass only spreads the stretch; the legs push after the others.
		if _pass > 0:
			_push_out(progress)


## Moves every point out of the guards. progress runs from the last frame's pose to this one's.
func _push_out(progress: float) -> void:
	@warning_ignore("integer_division")
	var chain := guards.size() / 2
	var starts := PackedVector3Array()
	var alongs := PackedVector3Array()
	var radii := PackedVector2Array()
	var scales := PackedFloat32Array()
	# Segments of the left leg, the right leg, and the row between them, with an end mark each.
	var limits := PackedInt32Array([0])
	for part in range(3):
		var first := part * chain
		for index in range(first, mini(first + chain, _spheres.size()) - 1):
			var a := _old_spheres[index].lerp(_spheres[index], progress)
			var b := _old_spheres[index + 1].lerp(_spheres[index + 1], progress)
			var along := Vector3(b.x - a.x, b.y - a.y, b.z - a.z)
			starts.append(Vector3(a.x, a.y, a.z))
			alongs.append(along)
			radii.append(Vector2(a.w, b.w - a.w))
			scales.append(1.0 / maxf(along.length_squared(), 0.00001))
		limits.append(starts.size())
	for index in range(columns, _points.size()):
		var point := _points[index]
		# Each half of the coat only meets its own leg and the row between the legs.
		var column := index % columns
		var first_part := 1 if column * 2 > columns + 3 else 0
		for part in range(first_part, 3):
			if part == 1 and column * 2 < columns - 5:
				continue
			for segment in range(limits[part], limits[part + 1]):
				var from := point - starts[segment]
				var along := alongs[segment]
				var t := clampf(from.dot(along) * scales[segment], 0.0, 1.0)
				var away := from - along * t
				var size := radii[segment]
				var radius := size.x + size.y * t
				if away.length_squared() >= radius * radius:
					continue
				# A point beyond the middle still leaves on its own side.
				var outward := _outward[index]
				var wrong := away.dot(outward)
				if wrong < 0.0:
					away -= outward * wrong * 2.0
				if away.length_squared() < 0.000001:
					away = outward
				point += away.normalized() * radius - (from - along * t)
		_points[index] = point


func _frame_at(points: PackedVector3Array, index: int) -> Basis:
	var column := index % columns
	var right := index + 1 if column < columns - 1 else index
	var left := index - 1 if column > 0 else index
	var below := index + columns if index + columns < points.size() else index
	var down := (points[below] - points[index - columns]).normalized()
	var out := down.cross(points[right] - points[left]).normalized()
	return Basis(out.cross(down), down, out).orthonormalized()


func _write(skeleton: Skeleton3D, hips: Transform3D) -> void:
	var rest := hips * rest_points
	for column in range(columns):
		_points[column] = rest[column]
	for index in range(columns, _points.size()):
		var turn := _frame_at(_points, index) * _rest_frames[index - columns]
		skeleton.set_bone_global_pose(_bones[index - columns], Transform3D(turn, _points[index]))

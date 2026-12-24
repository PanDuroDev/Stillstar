class_name WaterRoom
extends RefCounted
## The shape of the water around a school of fish: how high the surface and the bed are on a
## grid. It is measured once, a few rows per frame, and then costs a fish next to nothing.

const CELL := 1.0
const ROWS_PER_CALL := 2
## Land counts as a bed this far above the water.
const DRY := 1.0

var center: Vector3
var size: int
## Cells with water at least as deep as was asked for.
var wet: PackedInt32Array

var _surface := PackedFloat32Array()
var _bed := PackedFloat32Array()
var _corner: Vector2
var _least_depth: float


func _init(middle: Vector3, radius: float, least_depth: float) -> void:
	center = middle
	size = ceili(radius * 2.0 / CELL) + 1
	_corner = Vector2(middle.x, middle.z) - Vector2.ONE * (size - 1) * CELL * 0.5
	_least_depth = least_depth


## Measures some more rows. Returns true when the whole room is known.
func measure(from: Node3D) -> bool:
	var terrain := GroundKind.find_terrain(from.get_tree())
	for _row in range(ROWS_PER_CALL):
		var row := _bed.size() / size
		if row >= size:
			return true
		for column in range(size):
			var place := Vector3(_corner.x + column * CELL, center.y, _corner.y + row * CELL)
			var level := WaterSurface.highest_level_at(from.get_tree(), place)
			var bed := center.y + DRY
			# A river that falls away nearby is another water.
			if absf(level - center.y) < 1.5:
				place.y = level
				# From above the surface, so a boulder that breaks it counts as land.
				var hit := Habitat._cast(from, place + Vector3.UP * 1.2, place + Vector3.DOWN * 12.0)
				bed = (hit["position"] as Vector3).y if not hit.is_empty() else level - 12.0
				# Under a high bank the ray starts inside the ground and misses it.
				var ground := Habitat.terrain_height(terrain, place) if terrain != null else NAN
				if not is_nan(ground):
					bed = maxf(bed, ground)
			else:
				level = center.y
			_surface.append(level)
			_bed.append(bed)
			if level - bed >= _least_depth:
				wet.append(_bed.size() - 1)
	return _bed.size() >= size * size


## The surface in x and the bed in y at a place; outside the room is land.
func at(x: float, z: float) -> Vector2:
	var u := (x - _corner.x) / CELL
	var v := (z - _corner.y) / CELL
	if u < 0.0 or v < 0.0 or u >= size - 1 or v >= size - 1:
		return Vector2(center.y, center.y + DRY)
	var column := int(u)
	var row := int(v)
	u -= column
	v -= row
	var index := row * size + column
	var below := index + size
	return Vector2(
		lerpf(lerpf(_surface[index], _surface[index + 1], u), lerpf(_surface[below], _surface[below + 1], u), v),
		lerpf(lerpf(_bed[index], _bed[index + 1], u), lerpf(_bed[below], _bed[below + 1], u), v)
	)


func depth_at(x: float, z: float) -> float:
	var here := at(x, z)
	return here.x - here.y


## A random place that is deep enough, at the height of the surface; INF without any.
func random_place(random: RandomNumberGenerator) -> Vector3:
	if wet.is_empty():
		return Vector3.INF
	var index := wet[random.randi() % wet.size()]
	return Vector3(_corner.x + (index % size) * CELL, _surface[index], _corner.y + (index / size) * CELL)


## Whether a straight swim stays in deep water.
func is_open(from: Vector3, to: Vector3) -> bool:
	var steps := ceili(from.distance_to(to) / CELL)
	for step in range(1, steps + 1):
		var place := from.lerp(to, float(step) / steps)
		if depth_at(place.x, place.z) < _least_depth:
			return false
	return true


## The direction in which a frightened swimmer at the bank finds deep water, on the side away
## from the threat and without too sharp a turn.
func way_out(spot: Vector3, yaw: float, threat: Vector3, depth: float) -> Vector3:
	var best := center - spot
	var most := -INF
	for step in range(8):
		var angle := step * TAU / 8.0
		var along := Vector3.FORWARD.rotated(Vector3.UP, angle)
		var goal := spot + along * 1.4
		if depth_at(goal.x, goal.z) < depth:
			continue
		var gain := goal.distance_to(threat) - absf(wrapf(angle - yaw, -PI, PI)) * 0.15
		if gain > most:
			most = gain
			best = along
	best.y = 0.0
	return best


## A step that would end in shallow water goes along the bank instead, whichever way is open.
func slide(spot: Vector3, next: Vector3, depth: float) -> Vector3:
	if depth_at(next.x, next.z) >= depth:
		return next
	var by_x := Vector3(next.x, spot.y, spot.z)
	var by_z := Vector3(spot.x, spot.y, next.z)
	if absf(next.z - spot.z) > absf(next.x - spot.x):
		return by_z if depth_at(by_z.x, by_z.z) >= depth else by_x
	return by_x if depth_at(by_x.x, by_x.z) >= depth else by_z

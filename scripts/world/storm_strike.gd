class_name StormStrike
extends RefCounted
## One stroke of lightning: where it is, how far away, when its thunder arrives, and the
## crooked line that it draws. StormBolt shows it.

## Metres from the eye, across the ground.
const NEAREST := 80.0
const NEAR := 260.0
const FARTHEST := 1500.0
const NEAR_SHARE := 0.3
## Of the far strokes, those that never leave the clouds.
const HIDDEN_SHARE := 0.35
## Most strokes fall where the player looks, within this angle to either side.
const SEEN_SHARE := 0.7
const SEEN_ANGLE := 0.7
## Seconds until the thunder, near and far. The sound of the world takes three times as long.
## Short enough that eye and ear take the stroke and its thunder for one thing.
const SHORTEST_DELAY := 0.05
const LONGEST_DELAY := 1.4
const CLOUD_HEIGHT := 340.0
## Far strokes come from higher clouds, or they would drown in the haze above the hills.
const HEIGHT_PER_METRE := 0.3
const ATTEMPTS := 14
## Metres kept free around a place beyond its own reach, and around anybody who stands there.
const PLACE_GAP := 40.0
const PERSON_GAP := 45.0

## The line is always the same number of points, so that one mesh can draw every stroke.
const TRUNK := 33
const BRANCHES := 9
const BRANCH := 9
const SPLINTERS := 6
const SPLINTER := 4
const POINTS := TRUNK + BRANCHES * BRANCH + SPLINTERS * SPLINTER

## Where it meets the ground or the water; for a hidden one, the end inside the clouds.
var foot: Vector3
var top: Vector3
var distance: float
var delay: float
## True when it stays inside the clouds.
var is_hidden: bool = false
## x, y, z from `foot`, and the share of the full width.
var points := PackedVector4Array()


## Picks a place. `ground` gives the height of the land or the water at a point, or -INF beyond
## the world; `closed` holds circles as x, z, and radius. Without a free spot it stays hidden.
static func choose(
	chance: RandomNumberGenerator, eye: Vector3, ahead: Vector3, ground: Callable, closed: Array[Vector3]
) -> StormStrike:
	var strike := StormStrike.new()
	var is_near := chance.randf() < NEAR_SHARE
	strike.is_hidden = not is_near and chance.randf() < HIDDEN_SHARE
	var place := Vector3.ZERO
	var height := -INF
	for _attempt in range(ATTEMPTS):
		strike.distance = chance.randf_range(NEAREST, NEAR) if is_near else chance.randf_range(NEAR, FARTHEST)
		place = eye + _way(chance, ahead) * strike.distance
		if strike.is_hidden:
			break
		height = ground.call(place) if is_free(place, closed) else -INF
		if is_finite(height):
			break
	strike.is_hidden = strike.is_hidden or not is_finite(height)
	var ceiling := maxf(eye.y, height if is_finite(height) else eye.y) + (CLOUD_HEIGHT + strike.distance * HEIGHT_PER_METRE) * chance.randf_range(0.9, 1.2)
	var aside := Vector3.RIGHT.rotated(Vector3.UP, chance.randf() * TAU)
	strike.top = Vector3(place.x, ceiling, place.z) + aside * chance.randf_range(20.0, 90.0)
	if strike.is_hidden:
		# It runs across the view, where its length can be seen.
		var across := (place - eye).cross(Vector3.UP).normalized() * (1.0 if chance.randf() < 0.5 else -1.0)
		strike.foot = strike.top + across * chance.randf_range(350.0, 620.0) + Vector3.DOWN * chance.randf_range(10.0, 60.0)
	else:
		strike.foot = Vector3(place.x, height, place.z)
	strike.delay = delay_at(strike.distance)
	strike._draw(chance)
	return strike


static func delay_at(metres: float) -> float:
	return remap(clampf(metres, NEAREST, FARTHEST), NEAREST, FARTHEST, SHORTEST_DELAY, LONGEST_DELAY)


static func is_free(place: Vector3, closed: Array[Vector3]) -> bool:
	for circle in closed:
		if Vector2(place.x - circle.x, place.z - circle.y).length() < circle.z:
			return false
	return true


## 1 right beside the player and 0 for everything that is not near.
func nearness() -> float:
	return 0.0 if is_hidden else 1.0 - smoothstep(NEAREST, NEAR, distance)


## Where the clouds glow around it.
func heart() -> Vector3:
	return (top + foot) * 0.5 if is_hidden else top


static func _way(chance: RandomNumberGenerator, ahead: Vector3) -> Vector3:
	var flat := Vector3(ahead.x, 0.0, ahead.z)
	flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD
	var angle := chance.randf_range(-SEEN_ANGLE, SEEN_ANGLE) if chance.randf() < SEEN_SHARE else chance.randf() * TAU
	return flat.rotated(Vector3.UP, angle)


func _draw(chance: RandomNumberGenerator) -> void:
	points.resize(POINTS)
	var start := top - foot
	var length := start.length()
	var trunk := _crooked(chance, start, Vector3.ZERO, TRUNK, length * 0.1)
	for index in range(TRUNK):
		points[index] = _point(trunk[index], lerpf(1.0, 0.75, index / float(TRUNK - 1)))
	for number in range(BRANCHES):
		var from := trunk[root_of(number)]
		var along := (trunk[TRUNK - 1] - trunk[0]).normalized()
		var side := along.cross(Vector3.RIGHT.rotated(Vector3.UP, chance.randf() * TAU))
		side = side.normalized() if side.length_squared() > 0.01 else Vector3.RIGHT
		var way := along.rotated(side, chance.randf_range(0.45, 0.95))
		# A few stay away, so that no two strokes are alike; lower ones are shorter.
		var is_there := chance.randf() < 0.75
		var reach := length * chance.randf_range(0.12, 0.34) * (1.0 - number / float(BRANCHES) * 0.5)
		var twig := _crooked(chance, from, from + way * reach, BRANCH, reach * 0.12)
		for index in range(BRANCH):
			var share := 0.5 * (1.0 - index / float(BRANCH - 1)) if is_there else 0.0
			points[TRUNK + number * BRANCH + index] = _point(twig[index], share)
	# Sparks that spring from the ground.
	for number in range(SPLINTERS):
		var way := Vector3.RIGHT.rotated(Vector3.UP, TAU * (number + chance.randf()) / SPLINTERS)
		var spark := way * chance.randf_range(4.0, 9.0) + Vector3.UP * chance.randf_range(3.0, 9.0)
		for index in range(SPLINTER):
			var share := index / float(SPLINTER - 1)
			var at := spark * share + Vector3.UP * sin(share * PI) * 1.5
			points[TRUNK + BRANCHES * BRANCH + number * SPLINTER + index] = _point(at, 0.0 if is_hidden else 0.45 * (1.0 - share))


## The point of the trunk at which a branch begins; the mesh relies on it.
static func root_of(branch: int) -> int:
	return 3 + branch * 3


static func _point(at: Vector3, share: float) -> Vector4:
	return Vector4(at.x, at.y, at.z, share)


## Halves the line again and again and pushes each middle aside: long bends with small ones in them.
static func _crooked(chance: RandomNumberGenerator, from: Vector3, to: Vector3, count: int, bend: float) -> PackedVector3Array:
	var line := PackedVector3Array()
	line.resize(count)
	line[0] = from
	line[count - 1] = to
	var step := count - 1
	while step > 1:
		@warning_ignore("integer_division")
		var half := step / 2
		for index in range(half, count - 1, step):
			var push := Vector3(chance.randf_range(-1, 1), chance.randf_range(-0.5, 0.5), chance.randf_range(-1, 1))
			line[index] = (line[index - half] + line[index + half]) * 0.5 + push * bend
		step = half
		bend *= 0.6
	return line

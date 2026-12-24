class_name CameraMotion
extends Node
## Everything that moves the view without the player asking: shakes, pushes, and changes of
## the field of view. It is laid over the finished camera each frame, so the orbit, the
## collision, and the line of aim never feel it.
##
## Three tools, each with its own meaning:
## - shake: the world trembles. For heavy blows, blasts, and being hurt; not for light hits.
## - kick: one push along a direction that springs back. For contact, gunfire, and landings.
## - punch: the field of view narrows (force) or widens (speed) for an instant.

## Scales all of it. Some players feel sick from a moving view; 0 turns it off.
@export_range(0.0, 1.0, 0.05) var amount: float = 1.0

## The largest shake, reached at full trauma. Rolling reads as force, sliding only adds to it.
const SHAKE_ANGLES := Vector3(1.6, 1.4, 2.6)
const SHAKE_SLIDE := 0.05
const SHAKE_PACE := 17.0
const TRAUMA_FADE := 1.7
## Part of a new shake that is added to one still running.
const TRAUMA_ADDED := 0.3
## A shake from elsewhere is whole up to the first distance and gone at the second.
const FELT_WHOLE := 4.0
const FELT_AT_ALL := 22.0
const SPRING := 17.0
const SPRING_DAMPING := 0.5
## Peak travel of this spring for a starting speed of 1.
const SPRING_PEAK := 0.0322
const LONGEST_KICK := 0.22
## The camera keeps this far from anything a push would drive it into.
const WALL_GAP := 0.15
const PUNCH_RETURN := 9.0
const WIDEN_SPEED := 4.0

## Falls below 1 in a scope, which would magnify every shake as well.
var calm: float = 1.0

var _camera: Camera3D
var _noise := FastNoiseLite.new()
var _clock: float = 0.0
var _trauma: float = 0.0
var _rumble: float = 0.0
var _offset := Vector3.ZERO
var _speed := Vector3.ZERO
var _punch: float = 0.0
var _widening: float = 0.0
var _wanted_widening: float = 0.0
var _steady := Transform3D.IDENTITY
var _shown := Transform3D.IDENTITY


func _init(camera: Camera3D = null) -> void:
	_camera = camera
	# After PhantomCameraHost (300) has placed the camera.
	process_priority = 310
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	_noise.frequency = 1.0


## The size of the shake is the square of the strength: 0.3 is barely felt and 1 is violent.
func shake(strength: float) -> void:
	var wanted := clampf(strength, 0.0, 1.0)
	_trauma = minf(maxf(_trauma, wanted) + minf(_trauma, wanted) * TRAUMA_ADDED, 1.0)


## A shake that starts somewhere in the world and weakens on its way to the player.
func shake_from(point: Vector3, listener: Vector3, strength: float) -> void:
	shake(strength * felt_at(point.distance_to(listener)))


static func felt_at(distance: float) -> float:
	return 1.0 - smoothstep(FELT_WHOLE, FELT_AT_ALL, distance)


## A tremor that lasts while it is asked for, every frame.
func rumble(strength: float) -> void:
	_rumble = maxf(_rumble, strength)


## Pushes the view this many metres along a direction in the world.
func kick(direction: Vector3, metres: float) -> void:
	if direction.length_squared() > 0.0001:
		_speed += direction.normalized() * metres / SPRING_PEAK


## Narrows the view by some degrees; negative widens it.
func punch(degrees: float) -> void:
	if absf(degrees) >= absf(_punch):
		_punch = degrees


## Holds the view wider while something is fast.
func widen(degrees: float) -> void:
	_wanted_widening = maxf(_wanted_widening, degrees)


func fov_offset() -> float:
	return (_widening - _punch) * amount * calm


## Where the camera is without any of this; aiming reads it.
func steady_transform() -> Transform3D:
	return _steady if _camera.global_transform == _shown else _camera.global_transform


func _process(delta: float) -> void:
	_steady = steady_transform()
	_clock += delta * SHAKE_PACE
	_punch = lerpf(_punch, 0.0, 1.0 - exp(-PUNCH_RETURN * delta))
	_widening = lerpf(_widening, _wanted_widening, 1.0 - exp(-WIDEN_SPEED * delta))
	_wanted_widening = 0.0
	_spring(delta)
	var strength := maxf(_trauma, _rumble)
	var size := strength * strength * amount * calm
	_trauma = move_toward(_trauma, 0.0, TRAUMA_FADE * delta)
	_rumble = 0.0
	if size < 0.0001 and _offset.length_squared() < 0.000001:
		if _camera.global_transform != _steady:
			_camera.global_transform = _steady
		_shown = _steady
		return
	var turn := Vector3(_wave(0), _wave(1), _wave(2)) * SHAKE_ANGLES * size * PI / 180.0
	var slide := _steady.basis * Vector3(_wave(3), _wave(4), 0.0) * SHAKE_SLIDE * size
	slide += _offset.limit_length(LONGEST_KICK) * amount * calm
	_camera.global_transform = Transform3D(
		_steady.basis * Basis.from_euler(turn), _steady.origin + _free_slide(slide)
	)
	_shown = _camera.global_transform


func _wave(lane: int) -> float:
	return clampf(_noise.get_noise_2d(_clock * 0.5, lane * 37.0) * 1.4, -1.0, 1.0)


func _spring(delta: float) -> void:
	# Small steps keep the spring calm when a frame is late.
	var steps := ceili(minf(delta, 0.1) / 0.008)
	for _step in range(steps):
		var step := minf(delta, 0.1) / steps
		_speed -= (_offset * SPRING * SPRING + _speed * 2.0 * SPRING_DAMPING * SPRING) * step
		_offset += _speed * step


## The camera may already be near a wall or the ground; a push stops short of it.
func _free_slide(slide: Vector3) -> Vector3:
	if slide.length_squared() < 0.0001:
		return slide
	var query := PhysicsRayQueryParameters3D.create(
		_steady.origin, _steady.origin + slide + slide.normalized() * WALL_GAP, 1
	)
	var space := _camera.get_world_3d().direct_space_state
	var found := space.intersect_ray(query)
	if found.is_empty():
		return slide
	return slide.limit_length(maxf(_steady.origin.distance_to(found["position"]) - WALL_GAP, 0.0))

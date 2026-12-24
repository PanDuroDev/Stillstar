class_name DialogueCamera
extends Camera3D
## Frames two people who talk. It stays on one side of the line between them, so each always
## looks the same way across the screen, and it only takes places from which nothing stands in
## the way. A writer may name a shot; without one the camera chooses.

const SHOTS: Array[StringName] = [&"auto", &"close", &"shoulder", &"two", &"wide", &"low", &"listener"]
## Tried in this order when a shot has no free place.
const FALLBACKS: Array[StringName] = [&"shoulder", &"close", &"two", &"wide"]
const ROOM := 0.22
const LOWEST := 0.4
const WORLD_MASK := 1
const BLUR := 0.07
const BLUR_BEHIND := 1.1
## The picture closes in by this share of the distance, very slowly.
const PUSH := 0.05
const PUSH_TIME := 14.0
const ANSWER_ROOM := 0.3
const DAY_LIGHT := 0.22
const NIGHT_LIGHT := 1.5

var people: Array[DialogueActor] = []
## Bodies that do not count as obstacles.
var ignored: Array[RID] = []

var shot: StringName
var speaker: DialogueActor
var _side: float = 1.0
var _from := Vector3.ZERO
var _aim := Vector3.ZERO
var _clock: float = 0.0
var _said_here: int = 0
## The first line shows where both stand, unless it asks for another shot.
var _is_opening: bool = true
var _lens := CameraAttributesPractical.new()
var _light := SpotLight3D.new()


func _init() -> void:
	near = 0.08
	_lens.dof_blur_far_enabled = true
	_lens.dof_blur_far_transition = 7.0
	_lens.dof_blur_amount = BLUR
	attributes = _lens
	# A soft light on the face of the one who is seen, so that it is read at night as well.
	_light.top_level = true
	_light.spot_range = 5.0
	_light.spot_angle = 30.0
	_light.spot_angle_attenuation = 0.6
	_light.light_color = Color(0.95, 0.96, 1.0)
	_light.shadow_enabled = false
	add_child(_light)


## Where a shot stands, what it looks at, and its field of view.
static func framing(wanted: StringName, one: Vector3, other: Vector3, side: float) -> Array:
	# `one` is seen, and `other` stands across.
	var gap := Vector3(other.x - one.x, 0.0, other.z - one.z)
	var way := gap.normalized()
	var beside := way.cross(Vector3.UP) * side
	var middle := (one + other) * 0.5
	# On a slope the picture opens and leans to the lower one, whom the words would cover.
	var drop := absf(one.y - other.y)
	match wanted:
		&"close":
			return [one + way.rotated(Vector3.UP, -side * deg_to_rad(27.0)) * 1.5 + Vector3.UP * 0.02, one + Vector3.DOWN * 0.17 + way * 0.1, 30.0]
		&"low":
			return [one + way.rotated(Vector3.UP, -side * deg_to_rad(33.0)) * 1.75 + Vector3.DOWN * 0.62, one + Vector3.DOWN * 0.16 + way * 0.1, 34.0]
		&"shoulder":
			return [other + way * 0.95 + beside * 0.86 + Vector3.UP * 0.1, one + Vector3.DOWN * 0.27 + way * 0.38, 31.0 * clampf(2.4 / (gap.length() + 0.95), 0.6, 1.0)]
		&"wide":
			return [middle + beside * (2.9 + gap.length() * 0.75) + way * 0.7 + Vector3.UP * 0.35, middle + Vector3.DOWN * 0.78, 42.0]
	# Both, from the side.
	return [middle + beside * (1.6 + gap.length() * 0.6 + drop * 1.6) - way * 0.35 + Vector3.UP * 0.03, middle + Vector3.DOWN * (0.42 + drop * 0.35), 36.0]


## How many of the plain shots are free with two people at these places; the side is chosen by it.
static func free_shots(space: PhysicsDirectSpaceState3D, one: Vector3, other: Vector3, side: float, ignoring: Array[RID]) -> int:
	var count := 0
	for wanted in FALLBACKS:
		for pair: Array in [[one, other, side], [other, one, -side]]:
			if is_free(space, framing(wanted, pair[0], pair[1], pair[2]), wanted, pair[0], pair[1], ignoring):
				count += 1
	return count


static func is_free(space: PhysicsDirectSpaceState3D, frame: Array, wanted: StringName, one: Vector3, other: Vector3, ignoring: Array[RID]) -> bool:
	var place: Vector3 = frame[0]
	var ball := SphereShape3D.new()
	ball.radius = ROOM
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = ball
	room.transform.origin = place
	room.exclude = ignoring
	if not space.intersect_shape(room, 1).is_empty():
		return false
	var seen: Array[Vector3] = [one, one + Vector3.DOWN * 0.35]
	if wanted in [&"two", &"wide"]:
		seen.append_array([other, other + Vector3.DOWN * 0.35])
	for point in seen:
		var ray := PhysicsRayQueryParameters3D.create(point, place, 0xFFFFFFFF, ignoring)
		if not space.intersect_ray(ray).is_empty():
			return false
	# Above the ground, and not under a hill.
	var down := PhysicsRayQueryParameters3D.create(place, place + Vector3.DOWN * LOWEST, WORLD_MASK, ignoring)
	return space.intersect_ray(down).is_empty()


func begin(first: DialogueActor, second: DialogueActor, ignoring: Array[RID]) -> void:
	people = [first, second]
	ignored = ignoring
	var space := get_world_3d().direct_space_state
	var right := free_shots(space, first.eyes(), second.eyes(), 1.0, ignored)
	var left := free_shots(space, first.eyes(), second.eyes(), -1.0, ignored)
	_side = -1.0 if left > right else 1.0
	var clock := DayClock.of(self)
	_light.light_energy = lerpf(DAY_LIGHT, NIGHT_LIGHT, clock.night() if clock != null else 0.0)
	shot = &""
	take(&"two", first)
	_is_opening = true
	make_current()


func other_than(person: DialogueActor) -> DialogueActor:
	return people[1] if person == people[0] else people[0]


## The next line begins. An unnamed shot goes to the speaker, and closes in when she goes on.
func show_line(wanted: StringName, person: DialogueActor) -> void:
	var is_new := person != speaker or shot in [&"two", &"wide", &"listener"]
	if wanted == &"auto":
		if _is_opening:
			_is_opening = false
		elif is_new:
			_said_here = 0
			take(&"shoulder", person)
		else:
			_said_here += 1
			if _said_here == 2:
				take(&"close", person)
		return
	_is_opening = false
	_said_here = 0
	take(&"close" if wanted == &"listener" else wanted, other_than(person) if wanted == &"listener" else person)


## Cuts to a shot of a person, or to the next best that has a free place.
func take(wanted: StringName, person: DialogueActor) -> void:
	if wanted == shot and person == speaker:
		return
	var other := other_than(person)
	# The same side of the line, seen from the other end of it.
	var side := _side if person == people[0] else -_side
	var space := get_world_3d().direct_space_state
	var chosen := wanted
	var frame := framing(wanted, person.eyes(), other.eyes(), side)
	if not is_free(space, frame, wanted, person.eyes(), other.eyes(), ignored):
		for trial in FALLBACKS:
			var next := framing(trial, person.eyes(), other.eyes(), side)
			if is_free(space, next, trial, person.eyes(), other.eyes(), ignored):
				chosen = trial
				frame = next
				break
	shot = chosen
	speaker = person
	_from = frame[0]
	_aim = frame[1]
	fov = frame[2]
	_clock = 0.0
	_place()
	reset_physics_interpolation()
	h_offset = 0.0


func _process(delta: float) -> void:
	if current and speaker != null:
		_clock += delta
		_place()


## Moves the person aside, to make room for the answers. `way` is 1 for room on the right.
func make_room(way: float) -> void:
	h_offset = ANSWER_ROOM * way


func _place() -> void:
	var push := smoothstep(0.0, 1.0, minf(_clock / PUSH_TIME, 1.0)) * PUSH
	var drift := Vector3(sin(_clock * 0.31), sin(_clock * 0.23 + 1.0), cos(_clock * 0.27)) * 0.012
	look_at_from_position(_from.lerp(_aim, push) + drift, _aim)
	_lens.dof_blur_far_distance = _from.distance_to(speaker.eyes()) + BLUR_BEHIND
	# The light comes from where the face points. From the side or from above it would draw a
	# second hard edge across the face, because the shading has only two steps.
	var eyes := speaker.eyes()
	_light.position = eyes + speaker.face_way() * 1.4 + (_from - eyes).normalized() * 0.5
	_light.look_at(eyes + Vector3.DOWN * 0.12)

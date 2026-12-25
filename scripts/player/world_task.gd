class_name WorldTask
extends RefCounted
## Something she does with the world around her that moves the whole body: over a ledge, or onto a
## seat. The controller hands its ticks to the task until it is done.

enum Kind { CLIMB, SIT }
enum Phase { WALK, TURN, DOWN, REST, UP, AWAY }

## Edges from the ground and in the air, in metres above the feet. Below the first a jump does.
const CLIMB_LOW := 0.6
const CLIMB_HIGH := 2.2
const CATCH_LOW := 0.5
const CATCH_HIGH := 1.5
const CLIMB_REACH := 0.8
## Edges below this are vaulted; higher ones are hung from.
const VAULT_LIMIT := 1.5
## Where the wall stands in both clips, and the first part of each that a leap has already done.
const VAULT_WALL := 0.55
const HANG_WALL := 0.44
const VAULT_START := 4.0 / 60.0
## An edge higher or lower than the clip's own is made up for between these frames, before the hands
## or the foot meet it.
const MEET_FROM := 4.0
const HANDS_MEET := 15.0
const FOOT_MEETS := 18.0
## In this time she comes to the place where the clip begins.
const REACH_TIME := 0.16

const SEAT_LOW := 0.36
const SEAT_HIGH := 0.6
const SEAT_REACH := 1.4
## The seat of the clip, and how far in front of it she stands to sit down.
const SEAT_HEIGHT := 0.45
const SEAT_GAP := 0.12
const WALK_PACE := 1.2
const TURN_PACE := 3.8
const PATIENCE := 2.5

var kind: Kind
## Empty while she only walks.
var clip: StringName
var is_done: bool = false

var _body: PlayerController
var _animator: PlayerAnimator
var _mask: int
var _time: float = 0.0
var _from: Vector3
var _begin: Vector3
var _to: Vector3
var _yaw: float
var _length: float
var _road: Dictionary
var _phase: Phase
var _spot: Vector3
var _is_on_seat: bool = false
var _waited: float = 0.0


## Over the edge ahead, or null if there is none that she can climb.
static func climb(body: PlayerController, way: Vector3, is_in_air: bool) -> WorldTask:
	var ledge := Ledge.find(body, way, CATCH_LOW if is_in_air else CLIMB_LOW, CATCH_HIGH if is_in_air else CLIMB_HIGH, CLIMB_REACH)
	if ledge == null:
		return null
	var task := WorldTask.new(body, Kind.CLIMB)
	var is_vault := is_in_air or ledge.height < VAULT_LIMIT
	task.clip = &"Climb_Low" if is_vault else &"Climb_High"
	task._road = task._animator.clip(task.clip).get_meta(&"road")
	task._begin = ledge.edge + ledge.out * (VAULT_WALL if is_vault else HANG_WALL)
	task._begin.y = body.global_position.y
	task._to = task._begin - ledge.out * float(task._road["ahead"])
	task._to.y = ledge.edge.y
	var tall := body.movement_config.standing_height
	if not ledge.has_floor(body, task._to) or not Ledge.has_room(body, task._to, tall, 0.3):
		return null
	# The way up along the wall must be free too.
	if not Ledge.has_room(body, Vector3(body.global_position.x, ledge.edge.y, body.global_position.z), tall - 0.3, 0.25):
		return null
	task._yaw = atan2(ledge.out.x, ledge.out.z)
	task._time = VAULT_START if is_vault else 0.0
	task._hold()
	return task


## Onto the nearest seat, or onto the ground where there is none. Null where the ground is too steep.
static func sit(body: PlayerController) -> WorldTask:
	var task := WorldTask.new(body, Kind.SIT)
	var ahead := body.facing_direction()
	for degrees: float in [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]:
		var ledge := Ledge.find(body, ahead.rotated(Vector3.UP, deg_to_rad(degrees)), SEAT_LOW, SEAT_HIGH, SEAT_REACH)
		if ledge == null:
			continue
		var spot := ledge.edge + ledge.out * SEAT_GAP
		spot.y = body.global_position.y
		if not Ledge.has_room(body, ledge.edge - ledge.out * 0.1, 0.9, 0.15):
			continue
		task._is_on_seat = true
		task._spot = spot
		task._yaw = atan2(-ledge.out.x, -ledge.out.z)
		task._begin = spot + ledge.out * 0.3
		return task
	if body.get_floor_normal().y < 0.94:
		return null
	task._begin_down()
	return task


func _init(body: PlayerController, what: Kind) -> void:
	_body = body
	_animator = body.get_node(^"PlayerAnimator") as PlayerAnimator
	kind = what
	_mask = body.collision_mask
	_from = body.global_position


func is_climbing() -> bool:
	return kind == Kind.CLIMB


func is_resting() -> bool:
	return _phase == Phase.REST


## A blow, a journey, or a wish to do something else ends it at once.
func stop() -> void:
	_body.collision_mask = _mask
	_body.velocity = Vector3.ZERO
	is_done = true


## Asks her to stand up.
func rise() -> void:
	if kind == Kind.CLIMB:
		return
	if _phase == Phase.REST:
		_show(Phase.UP, &"Seat_Up" if _is_on_seat else &"Ground_Up")
	elif _phase < Phase.DOWN:
		stop()


## One physics tick.
func advance(delta: float) -> void:
	_time += delta
	if kind == Kind.CLIMB:
		_advance_climb(delta)
	else:
		_advance_seat(delta)


## The clip leads the body, so nothing in the world may stop it.
func _hold() -> void:
	_from = _body.global_position
	_body.collision_mask = 0
	_length = _animator.clip(clip).length


func _carry(place: Vector3, delta: float) -> void:
	_body.velocity = (place - _body.global_position) / delta
	_body.move_and_slide()


static func share_at(shares: Array, frame: float) -> float:
	var at := clampf(frame * 0.5, 0.0, shares.size() - 1.0)
	var before := int(at)
	return lerpf(shares[before], shares[mini(before + 1, shares.size() - 1)], at - before)


func _advance_climb(delta: float) -> void:
	var up := share_at(_road["up"], _time * 60.0)
	var on := share_at(_road["on"], _time * 60.0)
	var came := smoothstep(0.0, REACH_TIME, _time)
	var place := _from.lerp(_begin, came).lerp(_to, on)
	var own := float(_road["height"])
	place.y = _from.y + up * own + (_to.y - _from.y - own) * smoothstep(MEET_FROM, HANDS_MEET if clip == &"Climb_High" else FOOT_MEETS, _time * 60.0)
	_carry(place, delta)
	_body.turn_to(_yaw, delta * 14.0)
	var is_up := up > 0.999 and on > 0.95
	if _time >= _length - 0.02 or is_up and _body.wish_direction().length() > 0.5:
		stop()


func _advance_seat(delta: float) -> void:
	match _phase:
		Phase.WALK:
			_walk_to(_begin, delta)
			if _flat_gap(_begin) < 0.06:
				_phase = Phase.TURN
			elif _time > PATIENCE or _body.wish_direction().length_squared() > 0.1:
				stop()
		Phase.TURN:
			_carry(_body.global_position, delta)
			if _body.turn_to(_yaw, delta * TURN_PACE):
				_begin_down()
		Phase.DOWN:
			if _is_on_seat:
				_carry(_from.lerp(_spot, smoothstep(0.0, 0.5, _time)), delta)
			else:
				_carry(_from, delta)
			if _time >= _length - 0.02:
				_show(Phase.REST, &"Seat_Idle" if _is_on_seat else &"Ground_Idle")
		Phase.REST:
			_carry(_body.global_position, delta)
			if _wants_up():
				rise()
		Phase.UP:
			_carry(_body.global_position, delta)
			if _time >= _length - 0.02:
				_leave()
		Phase.AWAY:
			_walk_to(_begin, delta)
			if _flat_gap(_begin) < 0.06 or _time > 0.6:
				stop()


func _begin_down() -> void:
	clip = &"Seat_Down" if _is_on_seat else &"Ground_Down"
	_hold()
	_show(Phase.DOWN, clip)


func _show(phase: Phase, name: StringName) -> void:
	_phase = phase
	clip = name
	_time = 0.0
	_length = _animator.clip(name).length


## From a seat she steps away, since the body does not fit where she stood up.
func _leave() -> void:
	if not _is_on_seat:
		stop()
		return
	_phase = Phase.AWAY
	_time = 0.0
	clip = &""


func _wants_up() -> bool:
	if _body.wish_direction().length_squared() > 0.1:
		return true
	for action: StringName in [&"jump", &"rest", &"sprint", &"crouch", &"primary_action", &"interact"]:
		if Input.is_action_just_pressed(action):
			return true
	return false


func _flat_gap(place: Vector3) -> float:
	var gap := place - _body.global_position
	return Vector2(gap.x, gap.z).length()


func _walk_to(place: Vector3, delta: float) -> void:
	var gap := place - _body.global_position
	gap.y = 0.0
	var way := gap.limit_length(1.0).normalized() * minf(WALK_PACE, gap.length() / delta)
	_body.velocity = Vector3(way.x, _body.velocity.y - 9.8 * delta if _phase == Phase.WALK else 0.0, way.z)
	_body.move_and_slide()
	if _phase == Phase.WALK and gap.length() > 0.1:
		_body.face_direction(gap, delta)

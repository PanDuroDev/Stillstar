class_name PlayerController
extends CharacterBody3D
## Baseline third-person movement. Input is camera-relative and uses project actions.

## The feet met the ground after a fall, at this many metres per second.
signal landed(speed: float)

@export var movement_config: PlayerMovementConfig
@export var camera_rig_path: NodePath = ^"CameraRig"
@export var terrain_path: NodePath = ^"../../Regions/ValidationMeadow/TerrainRoot/Terrain3D"
@export var spawn_point_path: NodePath = ^"../PlayerSpawnPoint"

@onready var _collision_shape: CollisionShape3D = $CollisionShape3D
@onready var _visual_root: Node3D = $VisualRoot
@onready var _camera_rig: ThirdPersonCameraRig = get_node_or_null(camera_rig_path) as ThirdPersonCameraRig

## The swim stroke lies flat, so the body is raised to keep the back at the surface.
const SWIM_STROKE_LIFT := 0.3
## How fast attacks and dodges turn the character.
const ACTION_TURN_SPEED := 26.0
## Standing, the head follows the view by itself this far, in degrees. Beyond it the whole
## body turns the same way. A gun turns the body sooner, because it must point ahead.
const TURN_FROM := 75.0
const TURN_FROM_WITH_GUN := 50.0
## The view stays there this long first, so a short glance turns only the head.
const TURN_DELAY := 0.12
## Degrees per second, at most and at the end of a turn.
const TURN_SPEED := 230.0
const LAST_TURN_SPEED := 35.0
## A player who only stops after running towards the camera has not looked around yet.
const LOOKED_AROUND := 8.0

## A runner who is asked to go back brakes over one foot and turns: tools/character_motion/travel.py
## plans the same path for the feet. Metres per second, degrees, metres per second squared.
const ABOUT_SPEED := 3.6
const ABOUT_ANGLE := 135.0
const ABOUT_RATE := 26.0
const ABOUT_RUN := 4.5
## Of the clip, in seconds: the body turns between the first two.
const ABOUT_FROM := 3.0 / 60.0
const ABOUT_UNTIL := 21.0 / 60.0
const ABOUT_END := 28.5 / 60.0
## Knees alone do not take a landing this fast. A runner rolls over the shoulder, and whoever falls
## straight down needs a moment.
const HARD_FALL := 11.0
const ROLL_TIME := 44.0 / 60.0
const ROLL_SPEED := 4.8
const BRACE_TIME := 0.42
## Near the top of a jump and on the way down she catches an edge.
const CATCH_SPEED := 1.0

## Where the turn on the run is in its clip, in seconds; below 0 there is none.
var about_time: float = -1.0
## 1 for a turn to her left.
var about_side: float = 1.0
## The foot that lands next, as the animator sees it: -1 for the left one.
var next_foot: float = 1.0

## While set, the character faces this way instead of where it walks.
var facing := Vector3.ZERO
## Where she stood a moment ago, while a dodge out of reach still counts as one from the blow. INF
## at any other time.
var struck_place := Vector3.INF
## Slows walking, for example while aiming.
var speed_scale: float = 1.0
## Off for scenes that place the character themselves.
var turns_with_view: bool = true

## Set while she climbs or sits. It moves the body then.
var task: WorldTask

var _is_driven: bool = false
var _drive_velocity := Vector3.ZERO
var _drive_facing := Vector3.ZERO
var _drive_vertical: float = NAN
var _capsule_shape: CapsuleShape3D
var _current_height: float = 1.8
var _is_crouched: bool = false
var _is_swimming: bool = false
var _ring_strength: float = 0.0
var _ring_level: float = 0.0
var _coyote_time_left: float = 0.0
var _jump_buffer_left: float = 0.0
var _is_turning: bool = false
var _turn_way: float = 1.0
var _turn_wait: float = 0.0
var _looked_around: float = 0.0
var _last_view_yaw: float = 0.0
var _about_yaw: float = 0.0
var _about_sweep: float = 0.0
var _about_to := Vector3.ZERO
var _about_pace: float = 1.0
var _roll_left: float = 0.0
var _roll_way := Vector3.ZERO
var _brace_left: float = 0.0


static func calculate_horizontal_velocity(
	current_velocity: Vector3,
	wish_direction: Vector3,
	target_speed: float,
	acceleration_rate: float,
	deceleration_rate: float,
	delta: float,
	control_multiplier: float = 1.0
) -> Vector3:
	var flat_direction := Vector3(wish_direction.x, 0.0, wish_direction.z)
	var input_strength := minf(flat_direction.length(), 1.0)
	var target_velocity := Vector3.ZERO
	if input_strength > 0.0001:
		target_velocity = flat_direction.normalized() * target_speed * input_strength
	var rate := acceleration_rate if input_strength > 0.0001 else deceleration_rate
	rate *= maxf(control_multiplier, 0.0)
	var flat_velocity := Vector3(current_velocity.x, 0.0, current_velocity.z)
	return flat_velocity.move_toward(
		target_velocity,
		maxf(rate, 0.0) * maxf(delta, 0.0)
	)


static func calculate_vertical_velocity(
	current_vertical_velocity: float,
	is_grounded: bool,
	is_crouching: bool,
	jump_pressed: bool,
	gravity: float,
	jump_velocity: float,
	delta: float,
	fall_gravity_multiplier: float = 1.0,
	jump_released: bool = false,
	jump_cut_multiplier: float = 1.0
) -> float:
	if is_grounded:
		if current_vertical_velocity < 0.0:
			current_vertical_velocity = 0.0
		if jump_pressed and not is_crouching:
			return jump_velocity
		return current_vertical_velocity
	var vertical_velocity := current_vertical_velocity
	if jump_released and vertical_velocity > 0.0:
		vertical_velocity *= clampf(jump_cut_multiplier, 0.0, 1.0)
	var effective_gravity := gravity
	if vertical_velocity < 0.0:
		effective_gravity *= maxf(fall_gravity_multiplier, 1.0)
	return vertical_velocity - maxf(effective_gravity, 0.0) * maxf(delta, 0.0)


## Floating starts once the water carries the player and ends when wading depth returns.
static func resolve_swimming(
	was_swimming: bool, water_depth: float, float_depth: float, is_grounded: bool
) -> bool:
	if water_depth > float_depth:
		return true
	return was_swimming and not is_grounded and water_depth > float_depth - 0.3


## Eases the player up or down to the floating depth, or downwards while diving.
static func calculate_buoyancy(
	vertical_velocity: float, water_depth: float, float_depth: float, delta: float,
	is_diving: bool = false
) -> float:
	var target := -2.5 if is_diving else clampf((water_depth - float_depth) * 4.0, -2.5, 2.5)
	return move_toward(vertical_velocity, target, 24.0 * maxf(delta, 0.0))


static func should_respawn(height: float, respawn_height: float) -> bool:
	return height < respawn_height


static func decay_timer(value: float, delta: float) -> float:
	return maxf(value - maxf(delta, 0.0), 0.0)


static func resolve_jump_requested(
	buffer_left: float,
	coyote_left: float,
	is_grounded: bool,
	is_crouching: bool
) -> bool:
	return not is_crouching and buffer_left > 0.0 and (is_grounded or coyote_left > 0.0)


func _ready() -> void:
	if movement_config == null:
		movement_config = PlayerMovementConfig.new()
	if not movement_config.is_valid():
		push_error("PlayerMovementConfig contains invalid movement or collision values.")
		set_physics_process(false)
		return

	var source_shape := _collision_shape.shape as CapsuleShape3D
	if source_shape == null:
		push_error("Player CollisionShape3D must use a CapsuleShape3D.")
		set_physics_process(false)
		return
	_capsule_shape = source_shape.duplicate() as CapsuleShape3D
	_collision_shape.shape = _capsule_shape

	_current_height = movement_config.standing_height
	_apply_body_height()
	floor_snap_length = movement_config.floor_snap_length
	floor_max_angle = deg_to_rad(movement_config.maximum_slope_degrees)
	floor_constant_speed = true

	call_deferred("_place_at_spawn")


func is_crouching() -> bool:
	return _is_crouched


func is_swimming() -> bool:
	return _is_swimming


func is_rolling() -> bool:
	return _roll_left > 0.0


## Deep in the knees after a fall.
func is_bracing() -> bool:
	return _brace_left > 0.0


## An action such as an attack or a dodge moves the body for the next physics tick.
## Walking and jumping wait until nothing drives it. A direction turns the character fast.
## Without a vertical speed, gravity stays in charge.
func drive(
	horizontal_velocity: Vector3, direction := Vector3.ZERO, vertical_speed: float = NAN
) -> void:
	if task != null and task.is_climbing():
		return
	stop_task()
	_drive_vertical = vertical_speed
	_is_driven = true
	_drive_velocity = Vector3(horizontal_velocity.x, 0.0, horizontal_velocity.z)
	_drive_facing = direction


## The hands are needed for something else than a weapon.
func is_busy() -> bool:
	return task != null


func is_climbing() -> bool:
	return task != null and task.is_climbing()


func stop_task() -> void:
	if task != null:
		task.stop()
		task = null


## Turns the visible body at most this far; true once it faces that way.
func turn_to(yaw: float, most: float) -> bool:
	_visual_root.rotation.y = rotate_toward(_visual_root.rotation.y, yaw, most)
	return absf(angle_difference(_visual_root.rotation.y, yaw)) < 0.01


func _begin_task(chosen: WorldTask) -> bool:
	task = chosen
	if task == null:
		return false
	about_time = -1.0
	_roll_left = 0.0
	_brace_left = 0.0
	_jump_buffer_left = 0.0
	velocity = Vector3.ZERO
	return true


## An edge that she moves towards: a jump at its foot climbs it, and in the air she catches it.
func _try_climb(wish: Vector3) -> bool:
	if _is_crouched or _is_driven or facing != Vector3.ZERO or _roll_left > 0.0 or wish.length() < 0.5:
		return false
	if _is_swimming:
		# Her feet hang deep, so a bank just above the water is as high for her as a wall on land.
		return Input.is_action_just_pressed("jump") and _begin_task(WorldTask.climb(self, wish, false))
	if is_on_floor():
		return Input.is_action_just_pressed("jump") and _begin_task(WorldTask.climb(self, wish, false))
	return velocity.y < CATCH_SPEED and _begin_task(WorldTask.climb(self, wish, true))


func _try_sit(wish: Vector3) -> bool:
	if not Input.is_action_just_pressed("rest") or not is_on_floor() or _is_swimming or _is_crouched or _is_driven or facing != Vector3.ZERO:
		return false
	return wish.length_squared() < 0.01 and _begin_task(WorldTask.sit(self))


## The movement the player asks for, relative to the camera; at most one metre long.
func wish_direction() -> Vector3:
	var move_input := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var movement_basis := (
		_camera_rig.get_movement_basis()
		if _camera_rig != null
		else Basis(Vector3.UP, global_rotation.y)
	)
	return movement_basis * Vector3(move_input.x, 0.0, move_input.y)


## Where the player looks, up and down included.
func view_direction() -> Vector3:
	return -_camera_rig.get_view_basis().z if _camera_rig != null else facing_direction()


## The view's pitch, in degrees, when the player looks neither up nor down.
func resting_view_pitch() -> float:
	return _camera_rig.default_pitch_degrees if _camera_rig != null else 0.0


## Where the visible body faces, level with the ground.
func facing_direction() -> Vector3:
	return -_visual_root.global_basis.z


## A jump was pressed a moment ago and has not happened yet.
func is_jump_waiting() -> bool:
	return _jump_buffer_left > 0.0


func respawn() -> void:
	_place_at_spawn()


## Depth of the player's feet below the highest water surface here; negative when dry.
func _water_depth() -> float:
	return WaterSurface.highest_level_at(get_tree(), global_position) - global_position.y


func _physics_process(delta: float) -> void:
	var water_depth := _water_depth()
	_is_swimming = resolve_swimming(
		_is_swimming, water_depth, movement_config.float_depth, is_on_floor()
	)
	if task != null:
		task.advance(delta)
		if task != null and task.is_done:
			task = null
		return
	_update_crouch_state()
	_update_capsule_height(delta)
	if _try_climb(wish_direction()) or _try_sit(wish_direction()):
		return

	var is_driven := _is_driven
	_is_driven = false
	var wish := Vector3.ZERO if is_driven else wish_direction()
	if is_driven or _is_swimming:
		_roll_left = 0.0
		_brace_left = 0.0
	_roll_left = decay_timer(_roll_left, delta)
	_brace_left = decay_timer(_brace_left, delta)
	if _roll_left > 0.0:
		wish = _roll_way
	elif _brace_left > 0.0:
		wish = Vector3.ZERO
	var is_sprinting := Input.is_action_pressed("sprint") and not _is_crouched
	var target_speed := movement_config.speed_for(_is_crouched, is_sprinting) * speed_scale
	if _is_swimming:
		target_speed = movement_config.swim_speed
	if _roll_left > 0.0:
		target_speed = ROLL_SPEED
	_update_about(wish, target_speed, is_driven, delta)
	var horizontal_velocity := calculate_horizontal_velocity(
		velocity,
		wish,
		target_speed,
		movement_config.acceleration if about_time < 0.0 else ABOUT_RATE,
		movement_config.deceleration,
		delta,
		1.0 if is_on_floor() else movement_config.air_control
	)
	if is_driven:
		horizontal_velocity = _drive_velocity

	_coyote_time_left = decay_timer(_coyote_time_left, delta)
	if is_on_floor():
		_coyote_time_left = movement_config.coyote_time
	_jump_buffer_left = decay_timer(_jump_buffer_left, delta)
	if Input.is_action_just_pressed("jump"):
		_jump_buffer_left = movement_config.jump_buffer_time
	var jump_requested := resolve_jump_requested(
		_jump_buffer_left, _coyote_time_left, is_on_floor(), _is_crouched or _is_swimming or is_driven or _roll_left > 0.0 or _brace_left > 0.0
	)
	if jump_requested:
		_jump_buffer_left = 0.0
		_coyote_time_left = 0.0

	var previous_vertical_velocity := velocity.y
	velocity.x = horizontal_velocity.x
	velocity.z = horizontal_velocity.z
	velocity.y = calculate_vertical_velocity(
		velocity.y,
		is_on_floor() or jump_requested,
		_is_crouched,
		jump_requested,
		movement_config.gravity,
		movement_config.jump_velocity,
		delta,
		movement_config.fall_gravity_multiplier,
		Input.is_action_just_released("jump"),
		movement_config.jump_cut_multiplier
	)
	if is_driven and is_finite(_drive_vertical):
		velocity.y = _drive_vertical
	if _is_swimming:
		velocity.y = calculate_buoyancy(
			previous_vertical_velocity, water_depth, movement_config.float_depth, delta,
			Input.is_action_pressed("crouch")
		)

	if is_on_floor() and velocity.y <= 0.0:
		_try_step_up(horizontal_velocity * delta)
	var was_in_air := not is_on_floor()
	var fall_speed := -velocity.y
	move_and_slide()
	if was_in_air and is_on_floor() and not _is_swimming:
		if fall_speed >= HARD_FALL and not is_driven:
			_meet_ground(wish)
		landed.emit(fall_speed)

	if should_respawn(global_position.y, movement_config.respawn_height):
		_place_at_spawn()
		return

	_update_water_rings(water_depth)
	var is_stroking := _is_swimming and wish.length_squared() > 0.001
	_visual_root.position.y = move_toward(
		_visual_root.position.y, SWIM_STROKE_LIFT if is_stroking else 0.0, delta
	)
	var stands_free := not is_driven and facing == Vector3.ZERO and wish.length_squared() <= 0.001
	_turn_with_view(delta, stands_free and (is_on_floor() or _is_swimming))
	if is_driven:
		if _drive_facing.length_squared() > 0.001:
			face_direction(_drive_facing, delta, ACTION_TURN_SPEED)
	elif facing.length_squared() > 0.001:
		face_direction(facing, delta)
	elif about_time >= 0.0:
		_visual_root.rotation.y = _about_yaw + _about_sweep * smoothstep(ABOUT_FROM, ABOUT_UNTIL, about_time)
	elif wish.length_squared() > 0.001:
		face_direction(wish, delta)


## Starts, carries on, or ends a turn on the run.
func _update_about(wish: Vector3, target_speed: float, is_driven: bool, delta: float) -> void:
	var run := Vector3(velocity.x, 0.0, velocity.z)
	var can_turn := is_on_floor() and not (is_driven or _is_swimming or _is_crouched or _roll_left > 0.0) and facing == Vector3.ZERO and wish.length() > 0.7
	if about_time >= 0.0:
		about_time += delta * _about_pace
		if not can_turn or about_time >= ABOUT_END or wish.angle_to(_about_to) > PI / 3.0:
			about_time = -1.0
		return
	if not can_turn or run.length() < ABOUT_SPEED or target_speed < ABOUT_SPEED or run.angle_to(wish) < deg_to_rad(ABOUT_ANGLE):
		return
	about_time = 0.0
	_about_to = wish
	_about_pace = 2.0 * ABOUT_RUN / (run.length() + ABOUT_RUN)
	_about_yaw = _visual_root.rotation.y
	# She turns over the foot that comes down next.
	about_side = 1.0 if next_foot > 0.0 else -1.0
	_about_sweep = fposmod((atan2(-wish.x, -wish.z) - _about_yaw) * about_side, TAU) * about_side


func _meet_ground(wish: Vector3) -> void:
	var run := Vector3(velocity.x, 0.0, velocity.z)
	if wish.length() > 0.5 and run.length() > 2.0:
		_roll_left = ROLL_TIME
		_roll_way = run.normalized()
	else:
		_brace_left = BRACE_TIME


## A character who stands turns round when the player looks behind her.
func _turn_with_view(delta: float, can_turn: bool) -> void:
	var view := view_direction()
	var view_yaw := atan2(-view.x, -view.z)
	_looked_around += absf(rad_to_deg(angle_difference(_last_view_yaw, view_yaw)))
	_last_view_yaw = view_yaw
	if not can_turn or not turns_with_view or _camera_rig == null:
		_is_turning = false
		_turn_wait = 0.0
		_looked_around = 0.0
		return
	var gap := rad_to_deg(angle_difference(_visual_root.rotation.y, view_yaw))
	if not _is_turning:
		var has_gun := _camera_rig.is_gun_out
		var is_behind := absf(gap) > (TURN_FROM_WITH_GUN if has_gun else TURN_FROM)
		_turn_wait = _turn_wait + delta if is_behind and (has_gun or _looked_around > LOOKED_AROUND) else 0.0
		if _turn_wait < TURN_DELAY:
			return
		_is_turning = true
		_turn_way = signf(gap)
	# Near the half circle either way is as short; she keeps the one that she began.
	if absf(gap) < 150.0:
		_turn_way = signf(gap)
	var speed := clampf(absf(gap) * 5.0, LAST_TURN_SPEED, TURN_SPEED)
	_visual_root.rotation.y += deg_to_rad(_turn_way * minf(speed * delta, absf(gap)))
	if absf(gap) <= speed * delta:
		_is_turning = false
		_turn_wait = 0.0


## Tells the water shader where to draw rings: around a body that crosses the surface.
func _update_water_rings(water_depth: float) -> void:
	var is_crossing := water_depth > 0.05 and water_depth < _current_height + 0.2
	var speed := Vector2(velocity.x, velocity.z).length()
	var strength := clampf(0.35 + speed * 0.2, 0.0, 1.0) if is_crossing else 0.0
	_ring_strength = move_toward(_ring_strength, strength, get_physics_process_delta_time() * 2.0)
	RenderingServer.global_shader_parameter_set(&"water_swimmer", Vector4(
		global_position.x, global_position.y + water_depth if is_crossing else _ring_level,
		global_position.z, _ring_strength
	))
	if is_crossing:
		_ring_level = global_position.y + water_depth


## Turns the visible character towards a direction without rotating the body.
func face_direction(direction: Vector3, delta: float, turn_speed: float = 0.0) -> void:
	_visual_root.rotation.y = lerp_angle(
		_visual_root.rotation.y,
		atan2(-direction.x, -direction.z),
		1.0 - exp(-(turn_speed if turn_speed > 0.0 else movement_config.rotation_speed) * delta)
	)


## Terrain height below a position, or -INF outside the terrain.
func ground_height_at(point: Vector3) -> float:
	var terrain := get_node_or_null(terrain_path)
	var terrain_data: Object = terrain.get("data") as Object if terrain != null else null
	if terrain_data == null:
		return -INF
	var height: float = terrain_data.call("get_surface_height", point)
	return height if is_finite(height) else -INF


func _try_step_up(horizontal_motion: Vector3) -> bool:
	if movement_config.step_height <= 0.0 or horizontal_motion.length_squared() < 0.000001:
		return false

	var obstacle_collision := KinematicCollision3D.new()
	if not test_move(global_transform, horizontal_motion, obstacle_collision):
		return false

	# The capsule's rounded lower edge can contact the vertical face above floor level.
	var impact_height := obstacle_collision.get_position().y - global_position.y
	if impact_height <= 0.08 or impact_height > movement_config.step_height + safe_margin:
		return false

	var upward_motion := Vector3.UP * movement_config.step_height
	if test_move(global_transform, upward_motion):
		return false

	# The farthest probe reaches well beyond the face, to confirm that a real landing surface exists.
	# Nearer ones come first, since on narrow stairs the farthest already finds the stair after next.
	# The actual CharacterBody3D movement still uses this frame's unmodified velocity.
	var farthest := maxf(
		horizontal_motion.length(),
		movement_config.step_height + safe_margin * 2.0
	)
	for share: float in [0.4, 0.6, 0.8, 1.0]:
		var rise := _rise_at(horizontal_motion.normalized() * farthest * share, upward_motion)
		if rise > 0.0:
			global_position.y += rise
			return true
	return false


## How much higher the ground is at a place ahead, or 0 if she cannot step up to it.
func _rise_at(horizontal_probe: Vector3, upward_motion: Vector3) -> float:
	var raised_transform := global_transform.translated(upward_motion)
	if test_move(raised_transform, horizontal_probe):
		return 0.0

	var landing_collision := KinematicCollision3D.new()
	var downward_motion := Vector3.DOWN * (
		movement_config.step_height + floor_snap_length + safe_margin * 2.0
	)
	var landing_transform := raised_transform.translated(horizontal_probe)
	if not test_move(landing_transform, downward_motion, landing_collision):
		return 0.0
	if landing_collision.get_normal().dot(Vector3.UP) < cos(floor_max_angle):
		return 0.0

	var rise_height := landing_collision.get_position().y - global_position.y
	return rise_height if rise_height > 0.05 and rise_height <= movement_config.step_height + safe_margin else 0.0


func _update_crouch_state() -> void:
	if Input.is_action_pressed("crouch") and not _is_swimming:
		_is_crouched = true
	elif _is_crouched and _can_stand_up():
		_is_crouched = false


func _update_capsule_height(delta: float) -> void:
	var target_height := (
		movement_config.crouching_height
		if _is_crouched
		else movement_config.standing_height
	)
	_current_height = move_toward(
		_current_height,
		target_height,
		movement_config.crouch_transition_speed * delta
	)
	_apply_body_height()


func _apply_body_height() -> void:
	if _capsule_shape == null:
		return
	_capsule_shape.height = _current_height
	_collision_shape.position.y = _current_height * 0.5


func _can_stand_up() -> bool:
	if get_world_3d() == null or _capsule_shape == null:
		return true

	var standing_shape := CapsuleShape3D.new()
	standing_shape.radius = _capsule_shape.radius
	standing_shape.height = movement_config.standing_height

	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = standing_shape
	query.transform = global_transform * Transform3D(
		Basis.IDENTITY,
		Vector3.UP * (movement_config.standing_height * 0.5 + movement_config.stand_clearance)
	)
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _place_at_spawn() -> void:
	stop_task()
	var spawn_point := get_node_or_null(spawn_point_path) as Marker3D
	var terrain := get_node_or_null(terrain_path)
	if spawn_point == null:
		push_error("PlayerSpawnPoint could not be found. Check spawn_point_path.")
		return
	if terrain == null:
		push_error("Terrain3D could not be found. Check terrain_path.")
		return

	var terrain_data: Object = terrain.get("data") as Object
	if terrain_data == null:
		push_error("Terrain3D data is not ready; player spawn placement was skipped.")
		return

	var spawn_position := spawn_point.global_position
	var surface_height: float = terrain_data.call("get_surface_height", spawn_position)
	if not is_finite(surface_height):
		push_error("PlayerSpawnPoint is outside valid Terrain3D height data.")
		return

	global_position = Vector3(
		spawn_position.x,
		surface_height + movement_config.spawn_clearance,
		spawn_position.z
	)
	velocity = Vector3.ZERO
	_coyote_time_left = 0.0
	_jump_buffer_left = 0.0

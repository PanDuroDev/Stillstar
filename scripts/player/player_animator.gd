class_name PlayerAnimator
extends Node
## Picks and blends the character's animations from the controller's motion.
## Combat can take over the whole body for an action, or give the arms a weapon to hold.

## A foot touches the ground: -1 for the left one, 1 for the right one.
signal stepped(side: float)

@export var animation_player_path: NodePath = ^"../VisualRoot/Character/AnimationPlayer"
@export_range(0.0, 1.0, 0.01) var blend_time: float = 0.2
## Time off the floor before the airborne pose starts, so bumps do not trigger it.
@export_range(0.0, 0.5, 0.01) var airborne_delay: float = 0.1

## Ground speed in m/s at which each gait's planted foot does not slide.
const GAIT_SPEEDS := {&"Walk": 1.05, &"Jog_Fwd": 4.5, &"Sprint": 7.0, &"Crouch_Fwd": 0.63}
## Where in each gait the left and the right foot land, as parts of the clip. Every weapon's run
## has the jog's legs.
const LANDINGS := {
	&"Walk": Vector2(0.04, 0.54), &"Jog_Fwd": Vector2(0.04, 0.54),
	&"Sprint": Vector2(0.04, 0.54), &"Crouch_Fwd": Vector2(0.04, 0.54),
}
const WALK_LIMIT := 2.4
const JOG_LIMIT := 5.8
const IDLE_LIMIT := 0.15
## A spring with this part of a blend's time as its half-life is nearly at rest when the blend would end.
const BLEND_HALF_LIFE := 0.35
const MAXIMUM_PLAYBACK_SPEED := 3.6
## The stroke's own speed, and the time from treading water to it, since the body lies down.
const SWIM_SPEED := 3.4
const SWIM_BLEND := 0.45

## "Jump" is played by the speed of the body, not by the clock. Its parts, in seconds: up to the
## highest point, down until the legs reach for the ground, and a sway that repeats from there.
const JUMP_TOP := 31.0 / 60.0
const JUMP_FALL := 66.0 / 60.0
const JUMP_SWAY := 1.0
const JUMP_CATCH_UP := 0.05
const JUMP_SPEED := 5.0
const RISING_GRAVITY := 9.8
const FALLING_GRAVITY := 13.72
## Leaving the ground faster than this is a jump and not a bump.
const LEAP_SPEED := 2.0
const NUDGE_SPEED := 1.5
## A landing from higher than this bends the knees all the way.
const HARD_LANDING := 8.0
## Leaving the ground at this pace is a stride and not a hop.
const STRIDE_SPEED := 3.2
## A runner who lets go of the stick at this pace brakes over a foot.
const BRAKE_SPEED := 3.6
## The hips come down by this many metres for each metre per second of a landing on the run.
const LANDING_DIP := 0.012
## Clips that lead from one state to another, and when their feet land: frame, and side.
const PASSAGES: Dictionary[StringName, Array] = {
	&"Jog_Start": [Vector2(17, 1)],
	&"Jog_Stop_L": [Vector2(3, -1), Vector2(17, 1), Vector2(32, -1)],
	&"Jog_Stop_R": [Vector2(3, 1), Vector2(17, -1), Vector2(32, 1)],
	&"Sprint_Stop_L": [Vector2(3, -1), Vector2(17, 1), Vector2(46, -1)],
	&"Sprint_Stop_R": [Vector2(3, 1), Vector2(17, -1), Vector2(46, 1)],
	&"Jog_Turn_L": [Vector2(3, 1), Vector2(10, -1), Vector2(25, 1)],
	&"Jog_Turn_R": [Vector2(3, -1), Vector2(10, 1), Vector2(25, -1)],
	&"Land_Roll": [Vector2(33, 1)],
	&"Land_Hard": [],
}
## What she does while nobody asks anything of her: the first after some seconds, the next at random.
const WAITS: Array[StringName] = [&"Wait_Look", &"Wait_Stretch", &"Wait_Fold"]
## Half of the waits belong to the weather, where there is any.
const COLD_WAIT := &"Wait_Cold"
const RAIN_WAIT := &"talk/Palm_Up"
const WET_WEATHER := 0.2
const ROOF_HEIGHT := 12.0
## The stance of somebody with little life left. With a weapon only the breath tells.
const WORN_CLIP := &"Idle_Hurt"
## A door sends its signal when the player opens or shuts it; new doors are looked for this often.
const DOORS := &"world_door"
const DOOR_INTERVAL := 1.0
const FIRST_WAIT := 8.0
const NEXT_WAIT := Vector2(6.0, 20.0)
## Falling into the water faster than this is a plunge. She may swim off after a moment.
const PLUNGE_SPEED := 2.0
const PLUNGE_HOLD := 0.45
## A dodge has lost its speed this long after it.
const SETTLE_TIME := 0.25
## No weapon was in the hand when these were made.
const ACTIONS_WITHOUT_WEAPON: Array[StringName] = [
	&"Dodge", &"Dodge_Back", &"Dodge_Left", &"Dodge_Right", &"Knockdown", &"Get_Up", &"Arrive",
]
## The clips bring most of their own lean.
const PASSAGE_FREEDOM := 0.35
const LANDING_CLIPS: Array[StringName] = [&"Jump_Land", &"Jump_Land_Soft"]

var _airborne_time: float = 0.0
var _was_airborne: bool = false
var _was_swimming: bool = false
var _wait_left: float = FIRST_WAIT
var _last_wait: int = -1
var _stance: WeaponData
var _action: StringName
var _gait: StringName
var _phase: float = 0.0
var _action_speed: float = 1.0
var _hold_time: float = 0.0
var _sway: float = 0.0
var _landing_speed: float = 0.0
## A clip that leads back to standing, shown until it ends or the player moves.
var _rest: StringName
## The start, stop, turn, or landing that is on its way, and its last frame shown.
var _passage: StringName
var _passage_frame: float = 0.0
## The clip of this time in the air.
var _flight: StringName = &"Jump"
## Until here a rest may still have speed left over from what came before it, in seconds of its clip.
var _rest_start: float = 0.1
## A clip that the upper body shows once over whatever the legs do, such as drawing a weapon.
var _gesture: StringName
var _gesture_time: float = 0.0
## Set while a gun is raised, fired, or reloaded: the upper body belongs to it.
var is_upper_body_busy: bool = false

var is_worn: bool = false
var _door_wait: float = 0.0

## Carries movement over from clip to clip, in place of cross-fades.
var inertia: PoseInertia
## Fits the pose to the ground, the walls, and the forces on the body.
var body_motion: BodyMotion

## Plays over the skeleton's own pose; made here so the character scene stays plain.
var overlay: PoseOverlay
## Turns the head, and a gun that is not raised, towards the player's view.
var look_pose: LookPose
## Lets the feet step when a standing character turns.
var turn_steps: TurnSteps

@onready var _controller: PlayerController = get_parent() as PlayerController
@onready var _animation_player: AnimationPlayer = (
	get_node_or_null(animation_player_path) as AnimationPlayer
)


static func select_animation(
	ground_speed: float, is_crouching: bool, is_airborne: bool, is_swimming: bool = false
) -> StringName:
	if is_swimming:
		return &"Swim_Fwd" if ground_speed > IDLE_LIMIT else &"Swim_Idle"
	if is_airborne:
		return &"Jump"
	if is_crouching:
		return &"Crouch_Fwd" if ground_speed > IDLE_LIMIT else &"Crouch_Idle"
	if ground_speed <= IDLE_LIMIT:
		return &"Idle"
	if ground_speed < WALK_LIMIT:
		return &"Walk"
	return &"Jog_Fwd" if ground_speed < JOG_LIMIT else &"Sprint"


static func playback_speed(animation: StringName, ground_speed: float) -> float:
	if not GAIT_SPEEDS.has(animation):
		return 1.0
	return clampf(ground_speed / float(GAIT_SPEEDS[animation]), 0.5, MAXIMUM_PLAYBACK_SPEED)


func _ready() -> void:
	if _controller == null or _animation_player == null:
		push_error("PlayerAnimator needs a PlayerController parent and an AnimationPlayer.")
		set_physics_process(false)
		return
	var skeleton := _animation_player.get_parent().get_node(^"Skeleton3D") as Skeleton3D
	inertia = PoseInertia.new()
	inertia.name = "PoseInertia"
	skeleton.add_child(inertia)
	skeleton.move_child(inertia, 0)
	inertia.setup(_animation_player)
	overlay = PoseOverlay.new()
	overlay.name = "PoseOverlay"
	skeleton.add_child(overlay)
	# The overlay runs before the hair springs, which must see the final pose.
	skeleton.move_child(overlay, 1)
	look_pose = LookPose.new()
	look_pose.name = "LookPose"
	skeleton.add_child(look_pose)
	skeleton.move_child(look_pose, 2)
	turn_steps = TurnSteps.new()
	turn_steps.name = "TurnSteps"
	skeleton.add_child(turn_steps)
	skeleton.move_child(turn_steps, 3)
	turn_steps.stepped.connect(stepped.emit)
	body_motion = BodyMotion.new()
	body_motion.name = "BodyMotion"
	body_motion.body = _controller
	skeleton.add_child(body_motion)
	skeleton.move_child(body_motion, 4)
	_controller.landed.connect(_on_landed)
	# The armed walks and the hand in the rain were made for enemies and for talks.
	EnemyWeapon.teach(_animation_player)
	if not _animation_player.has_animation_library(DialogueActor.LIBRARY):
		_animation_player.add_animation_library(DialogueActor.LIBRARY, load(DialogueActor.CLIPS) as AnimationLibrary)
	_animation_player.play(&"Idle")


func clip(name: StringName) -> Animation:
	return _animation_player.get_animation(name)


## The weapon whose stance replaces standing and running; null for empty hands.
func set_stance(weapon: WeaponData) -> void:
	_stance = weapon
	if weapon == null:
		is_upper_body_busy = false
		overlay.hide_clip()


## Plays a clip on the whole body from a time until end_action.
func play_action(name: StringName, time: float, speed: float, blend: float = 0.1) -> void:
	var is_running_on := (
		_action == name and _animation_player.current_animation == name
		and absf(_animation_player.current_animation_position - time) < 0.1
	)
	_action = name
	_action_speed = speed
	_rest = &""
	if is_running_on:
		return
	_play(name, blend)
	_animation_player.seek(time)


## Shows a clip at once, and lets the movement of the last one die out over about this time.
func _play(name: StringName, blend: float) -> void:
	_animation_player.play(name, 0.0)
	inertia.begin(blend * BLEND_HALF_LIFE)


## Shows a clip once from the waist up. An action or a raised gun ends it.
func gesture(name: StringName) -> void:
	_gesture = name
	_gesture_time = 0.0


func is_showing(name: StringName) -> bool:
	return _animation_player.current_animation == name


func is_gesturing(name: StringName) -> bool:
	return _gesture == name


func is_acting() -> bool:
	return not _action.is_empty()


## Holds the picture at 0, for hit stops and charging, and resumes at 1.
func set_action_pace(pace: float) -> void:
	_animation_player.speed_scale = _action_speed * pace


## Keeps the picture on the action's own clock.
func sync_action(time: float) -> void:
	if (
		_animation_player.current_animation == _action
		and absf(_animation_player.current_animation_position - time) > 0.05
	):
		_animation_player.seek(time)


func end_action() -> void:
	_action = &""


## Goes back to standing by way of a clip, unless the player moves before it ends.
func settle(clip_name: StringName) -> void:
	_rest = clip_name
	_rest_start = 0.1
	if not _rest.is_empty():
		_play(_rest, 0.1)
		_animation_player.speed_scale = 1.0


## Lets the clip that is playing come to its own end.
func settle_on() -> void:
	if _animation_player.is_playing():
		_rest = _animation_player.current_animation
		_rest_start = _animation_player.current_animation_position + SETTLE_TIME
		_animation_player.speed_scale = 1.0


## Where "Jump" is at a vertical speed; `sway` is the time spent falling since the legs are ready.
static func jump_time(vertical_speed: float, sway: float = 0.0) -> float:
	if vertical_speed > 0.0:
		return clampf((JUMP_SPEED - vertical_speed) / RISING_GRAVITY, 0.0, JUMP_TOP)
	var fallen := JUMP_TOP - vertical_speed / FALLING_GRAVITY
	return fallen if fallen < JUMP_FALL else JUMP_FALL + fmod(sway, JUMP_SWAY)


func _physics_process(delta: float) -> void:
	_update_look()
	_door_wait -= delta
	if _door_wait <= 0.0:
		_door_wait = DOOR_INTERVAL
		_meet_doors()
	_hold_time += delta
	var pace := Vector2(_controller.velocity.x, _controller.velocity.z).length()
	_update_body()
	turn_steps.is_standing = (
		pace <= IDLE_LIMIT and _passage.is_empty() and _controller.is_on_floor() and not is_acting()
		and not _controller.is_swimming() and _controller.is_physics_processing()
	)
	if is_acting():
		_gait = &""
		_passage = &""
		# What ends in the air goes on with the fall, and not with standing.
		_was_airborne = not _controller.is_on_floor() and _controller.is_physics_processing()
		_airborne_time = airborne_delay + delta if _was_airborne else 0.0
		_update_arms(_action)
		return
	if _controller.task != null and not _controller.task.clip.is_empty():
		_show_task(_controller.task.clip)
		return
	var is_swimming := _controller.is_swimming()
	_airborne_time = 0.0 if _controller.is_on_floor() or is_swimming or _controller.is_busy() else _airborne_time + delta
	# The controller is paused while something else moves the player.
	var has_leapt := _airborne_time > 0.0 and _controller.velocity.y > LEAP_SPEED
	var is_airborne := _airborne_time > airborne_delay or has_leapt or not _controller.is_physics_processing()
	if is_airborne and _controller.is_physics_processing():
		_landing_speed = maxf(-_controller.velocity.y, 0.0)
	# Real velocity stops the legs when a wall stops the body.
	var motion := _controller.get_real_velocity()
	var ground_speed := Vector2(motion.x, motion.z).length()
	var animation := select_animation(
		ground_speed, _controller.is_crouching(), is_airborne, is_swimming
	)

	if animation == &"Idle":
		if _was_airborne:
			animation = LANDING_CLIPS[0 if _landing_speed > HARD_LANDING else 1]
		elif StringName(_animation_player.current_animation) in LANDING_CLIPS:
			# Let the landing finish unless the player moves again.
			animation = _animation_player.current_animation
	# Somebody who bumps into her does not end a rest; her own next step does.
	# What is left of a blow's own speed in the first moment is neither.
	var is_fresh := _animation_player.current_animation == _rest and _animation_player.current_animation_position < _rest_start
	var is_led := _controller.wish_direction().length_squared() > 0.01 or (ground_speed > NUDGE_SPEED and not is_fresh)
	if _is_wait(_rest) and _stance != null:
		_rest = &""
	if not _rest.is_empty() and not is_led and not is_airborne and not is_swimming and _animation_player.current_animation == _rest:
		animation = _rest
	else:
		_rest = &""
	if animation != &"Idle" or _stance != null or is_led or not _gesture.is_empty() or not _controller.turns_with_view or is_worn:
		_wait_left = FIRST_WAIT
	else:
		_wait_left -= delta
		if _wait_left <= 0.0:
			animation = _next_wait()
	animation = _through_water(animation, is_swimming, is_led)
	_was_airborne = is_airborne
	if animation == &"Jump":
		if not _is_flying():
			_flight = _leap_for(ground_speed)
		animation = _flight
	_passage = _next_passage(animation, ground_speed)
	if not _passage.is_empty():
		_show_passage(ground_speed)
		return

	var speed := playback_speed(animation, ground_speed)
	if _stance != null:
		if animation == &"Idle":
			animation = _stance.idle_clip
		elif animation == &"Jog_Fwd":
			animation = _stance.run_clip
		elif animation == &"Walk" and not _stance.walk_clip.is_empty():
			animation = _stance.walk_clip
	elif is_worn and animation == &"Idle":
		animation = WORN_CLIP
	if _has_landings(animation) and ground_speed > IDLE_LIMIT:
		# A raised gun keeps facing its target, so walking away from it runs the legs backwards.
		body_motion.set_way(_controller.facing_direction(), Vector3(motion.x, 0.0, motion.z), _controller.facing != Vector3.ZERO)
		if body_motion.is_backing:
			speed = -speed
	if animation == &"Swim_Fwd":
		speed = clampf(ground_speed / SWIM_SPEED, 0.6, 1.4)
	if _animation_player.current_animation != animation:
		_begin(animation)
	if animation == _flight:
		_follow_flight(delta)
	var is_running := _bare_gait(animation) != &"Walk" and animation != &"Crouch_Fwd"
	body_motion.is_walking = _has_landings(animation)
	body_motion.stride = BodyMotion.stride_for(absf(speed), is_running)
	_animation_player.speed_scale = speed / body_motion.stride if body_motion.is_walking else speed
	_update_arms(animation)
	_feel_steps(animation)


## She climbs or sits: the clip has the whole body, and the task moves it.
func _show_task(name: StringName) -> void:
	_gait = &""
	_passage = &""
	_rest = &""
	_airborne_time = 0.0
	_was_airborne = false
	if _animation_player.current_animation != name:
		_play(name, 0.15)
	_animation_player.speed_scale = 1.0
	body_motion.is_walking = false
	body_motion.freedom = 0.0
	body_motion.is_grounded = false
	_update_arms(name)


## Counts from the start again until she looks around or stretches.
func wait_anew() -> void:
	_wait_left = FIRST_WAIT


func _next_wait() -> StringName:
	_last_wait = (_last_wait + randi_range(1, WAITS.size() - 1)) % WAITS.size() if _last_wait >= 0 else randi() % WAITS.size()
	_wait_left = randf_range(NEXT_WAIT.x, NEXT_WAIT.y)
	var weather := _weather_wait()
	settle(WAITS[_last_wait] if weather.is_empty() or randf() < 0.5 else weather)
	return _rest


static func _is_wait(name: StringName) -> bool:
	return name in WAITS or name == COLD_WAIT or name == RAIN_WAIT


## What the weather makes her do while she waits; empty where it leaves her alone.
func _weather_wait() -> StringName:
	var weather := DialogueFacts.weather_of(self)
	if weather == null:
		return &""
	var here := _controller.global_position
	if ClimateField.temperature(here) < ClimateField.FREEZING:
		return COLD_WAIT
	if maxf(weather.rain, weather.snowfall) < WET_WEATHER:
		return &""
	var above := PhysicsRayQueryParameters3D.create(here + Vector3.UP * 1.8, here + Vector3.UP * ROOF_HEIGHT, 1, [_controller.get_rid()])
	return RAIN_WAIT if _controller.get_world_3d().direct_space_state.intersect_ray(above).is_empty() else &""


func _meet_doors() -> void:
	for door in get_tree().get_nodes_in_group(DOORS):
		if door.has_signal(&"used") and not door.is_connected(&"used", _on_door_used):
			door.connect(&"used", _on_door_used)


func _on_door_used(by: Node3D, _is_opening: bool, handle: Vector3) -> void:
	if by == _controller and not is_acting() and not is_upper_body_busy:
		body_motion.reach_for(handle, _stance != null)


## A fall into the water ends in a stroke that brings her up, and out of it she straightens up. On the
## way she only does so with the arms.
func _through_water(animation: StringName, is_swimming: bool, is_led: bool) -> StringName:
	var is_fresh := is_swimming != _was_swimming
	_was_swimming = is_swimming
	if is_swimming:
		var is_plunging := _animation_player.current_animation == &"Water_In"
		if is_fresh and _controller.velocity.y < -PLUNGE_SPEED:
			return &"Water_In"
		if is_plunging and not (is_led and _animation_player.current_animation_position > PLUNGE_HOLD):
			return &"Water_In"
	elif is_fresh and _controller.is_on_floor():
		if is_led:
			gesture(&"Water_Out")
		else:
			settle(&"Water_Out")
			return _rest
	return animation


func _is_flying() -> bool:
	return StringName(_animation_player.current_animation) == _flight


## A jump on the run is one long stride from the foot that landed last.
func _leap_for(ground_speed: float) -> StringName:
	if ground_speed < STRIDE_SPEED or _controller.facing != Vector3.ZERO or not LANDINGS.has(_gait):
		return &"Jump"
	return &"Leap_R" if _next_foot() > 0.0 else &"Leap_L"


## The foot that lands next in the gait that is playing: -1 for the left one.
func _next_foot() -> float:
	if not LANDINGS.has(_gait):
		return 1.0
	var landings: Vector2 = LANDINGS[_gait]
	return -1.0 if fposmod(landings.x - _phase, 1.0) < fposmod(landings.y - _phase, 1.0) else 1.0


## Which start, stop, turn, or landing the body goes through now; empty for none.
func _next_passage(animation: StringName, ground_speed: float) -> StringName:
	_controller.next_foot = _next_foot()
	if animation == _flight or _controller.is_swimming() or _controller.is_crouching():
		return &""
	if _controller.about_time >= 0.0:
		return &"Jog_Turn_L" if _controller.about_side > 0.0 else &"Jog_Turn_R"
	if _controller.is_rolling():
		return &"Land_Roll"
	if _controller.is_bracing():
		return &"Land_Hard"
	var wish := _controller.wish_direction()
	var is_led := wish.length() > 0.5
	# The next clip takes over in the last frame, or the body would move on without its legs.
	var is_playing := _animation_player.current_animation == _passage and _animation_player.current_animation_position < _animation_player.current_animation_length - 0.02
	if _passage == &"Jog_Start":
		if is_playing and is_led and ground_speed > IDLE_LIMIT:
			return _passage
	elif _passage == &"Land_Hard" or _passage.contains("_Stop_"):
		if is_playing and wish.length_squared() < 0.01 and _controller.facing == Vector3.ZERO:
			return _passage
	if _controller.facing != Vector3.ZERO or ground_speed <= IDLE_LIMIT:
		return &""
	var now := StringName(_animation_player.current_animation)
	if is_led and wish.length() > 0.7 and _controller.speed_scale >= 1.0 and _is_standing_clip(now):
		return &"Jog_Start"
	if wish.length_squared() < 0.01 and ground_speed > BRAKE_SPEED and LANDINGS.has(_gait):
		var stop := "Sprint_Stop_" if ground_speed > JOG_LIMIT else "Jog_Stop_"
		return StringName(stop + ("L" if _next_foot() < 0.0 else "R"))
	return &""


func _show_passage(ground_speed: float) -> void:
	if _animation_player.current_animation != _passage:
		_play(_passage, 0.12)
		_passage_frame = 0.0
	if _controller.about_time >= 0.0:
		if absf(_animation_player.current_animation_position - _controller.about_time) > 0.03:
			_animation_player.seek(_controller.about_time)
	_animation_player.speed_scale = 1.0
	body_motion.is_walking = _passage != &"Land_Roll" and _passage != &"Land_Hard"
	body_motion.side_way = 0.0
	body_motion.is_backing = false
	body_motion.stride = 1.0
	body_motion.freedom = minf(body_motion.freedom, PASSAGE_FREEDOM)
	_update_arms(_passage)
	var frame := _animation_player.current_animation_position * 60.0
	for landing: Vector2 in PASSAGES[_passage]:
		if _passage_frame < landing.x and frame >= landing.x - 0.5:
			stepped.emit(landing.y)
			_passage_frame = landing.x
	# Each of them that leads into a run ends as the right foot lands, or the left one in a turn right.
	_gait = &"Jog_Fwd"
	_phase = 0.04 if _passage == &"Jog_Turn_R" else 0.54
	if ground_speed < BRAKE_SPEED and _passage.contains("_Stop_"):
		_gait = &""


func _on_landed(speed: float) -> void:
	var is_moving := _controller.wish_direction().length_squared() > 0.01
	if is_moving and not is_acting() and not _controller.is_rolling():
		body_motion.land(minf(speed * LANDING_DIP, 0.16))


## A gait goes on with the step of the one before it, so no foot changes its mind in the air.
func _begin(animation: StringName) -> void:
	var is_swimming := animation.begins_with("Swim")
	var phase := -1.0
	if _has_landings(animation) and LANDINGS.has(_gait):
		phase = _phase
	elif _has_landings(animation) and _is_flying() and _flight != &"Jump":
		phase = 0.54 if _flight == &"Leap_R" else 0.04
	_play(animation, SWIM_BLEND if is_swimming else blend_time)
	if phase >= 0.0:
		_animation_player.seek(phase * _animation_player.current_animation_length, true)
	elif animation == _flight:
		_sway = 0.0
		_animation_player.seek(jump_time(_controller.velocity.y))


func _has_landings(animation: StringName) -> bool:
	return LANDINGS.has(_bare_gait(animation))


func _is_standing_clip(animation: StringName) -> bool:
	return animation == &"Idle" or animation == WORN_CLIP or _stance != null and animation == _stance.idle_clip


## The gait whose legs a weapon's own run or walk has.
func _bare_gait(animation: StringName) -> StringName:
	if _stance != null and animation == _stance.run_clip:
		return &"Jog_Fwd"
	if _stance != null and animation == _stance.walk_clip:
		return &"Walk"
	return animation


## Holds the picture of a jump to the flight itself, however high it goes or wherever it began.
func _follow_flight(delta: float) -> void:
	var fall := _controller.velocity.y if _controller.is_physics_processing() else -INF
	if fall > -INF and jump_time(fall) < JUMP_FALL:
		_sway = 0.0
	else:
		_sway += delta
		fall = -FALLING_GRAVITY
	var wanted := jump_time(fall, _sway)
	# The clip runs by itself between two corrections, so that a blend into it can go on.
	if absf(_animation_player.current_animation_position - wanted) > 0.04:
		_animation_player.seek(wanted)
		inertia.begin(JUMP_CATCH_UP)


## Tells when a foot lands, so that its sound and dust come with the picture.
func _feel_steps(animation: StringName) -> void:
	var gait := _bare_gait(animation)
	var length := _animation_player.current_animation_length
	var phase := _animation_player.current_animation_position / length if length > 0.0 else 0.0
	var before := _phase
	var is_same := gait == _gait
	_gait = gait
	_phase = phase
	if not is_same or not LANDINGS.has(gait):
		return
	# The shorter way around the loop, since a weapon's run can also play backwards.
	var moved := wrapf(phase - before, -0.5, 0.5)
	var landings: Vector2 = LANDINGS[gait]
	for foot in range(2):
		var ahead := fposmod((landings[foot] - before) * signf(moved), 1.0)
		if ahead > 0.0 and ahead <= absf(moved):
			stepped.emit(-1.0 if foot == 0 else 1.0)


## True while the legs play a gait whose landings are known.
func has_steps() -> bool:
	return LANDINGS.has(_gait)


## Tells the body where it is and how hard it works.
func _update_body() -> void:
	var is_free := _controller.is_physics_processing() and not _controller.is_swimming()
	var motion := _controller.get_real_velocity()
	var pace := Vector2(motion.x, motion.z).length()
	body_motion.velocity = motion
	body_motion.is_grounded = is_free and _controller.is_on_floor()
	body_motion.freedom = 0.0 if is_acting() or is_upper_body_busy or not is_free else 1.0
	body_motion.effort = 1.0 if is_acting() or is_worn else clampf((pace - WALK_LIMIT) / (float(GAIT_SPEEDS[&"Sprint"]) - WALK_LIMIT), 0.0, 1.0)
	body_motion.may_touch_walls = _stance == null and not is_acting() and pace < WALK_LIMIT
	if is_acting():
		body_motion.is_walking = false


## The head follows the view while nothing else owns the body. A gun that is not raised
## follows too; a raised one is pointed by the overlay.
func _update_look() -> void:
	var is_free := (
		not is_acting() and not _controller.is_swimming() and _controller.is_physics_processing()
	)
	var is_raised := overlay.aim_target > 0.0
	var has_gun := _stance != null and _stance.is_gun()
	look_pose.look = _controller.view_direction()
	look_pose.level_pitch = 0.0 if is_raised else _controller.resting_view_pitch()
	look_pose.ahead = _controller.facing_direction()
	# Head over heels there is no looking around.
	look_pose.head_target = 1.0 if is_free and not _controller.is_rolling() and not _controller.is_climbing() and _rest != &"Wait_Look" and _rest != RAIN_WAIT else 0.0
	look_pose.chest_target = 0.0 if is_raised else 1.0
	look_pose.gun_target = 1.0 if is_free and has_gun and not is_raised else 0.0


## Clips made for the weapon already hold it; in every other clip the arms copy its stance.
func _update_arms(animation: StringName) -> void:
	if not _gesture.is_empty():
		_gesture_time += get_physics_process_delta_time()
		if is_acting() or is_upper_body_busy or _gesture_time >= clip(_gesture).length:
			_gesture = &""
			if _stance == null:
				overlay.hide_clip(0.15)
		else:
			overlay.show_clip(clip(_gesture), PoseOverlay.Part.UPPER, 0.1)
			overlay.time = _gesture_time
			return
	if _stance == null or is_upper_body_busy:
		return
	var holds_weapon := (
		animation == _stance.idle_clip or animation == _stance.run_clip or animation == _stance.walk_clip
		or (_action == animation and not animation in ACTIONS_WITHOUT_WEAPON and not HitReaction.is_reaction(animation))
		or animation == _rest and not animation in ACTIONS_WITHOUT_WEAPON and not HitReaction.is_reaction(animation)
	)
	if holds_weapon:
		overlay.hide_clip(0.12)
	elif animation == &"Sprint":
		# The arms run too: the same step of the weapon's own run.
		var run := clip(_stance.run_clip)
		overlay.show_clip(run, PoseOverlay.Part.ARMS, 0.12)
		overlay.time = run.length * _animation_player.current_animation_position / clip(animation).length
	else:
		var hold := clip(_stance.idle_clip)
		overlay.show_clip(hold, PoseOverlay.Part.ARMS, 0.12)
		# The arms go on breathing while the legs walk.
		overlay.time = fmod(_hold_time, hold.length)

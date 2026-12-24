class_name PlayerAnimator
extends Node
## Picks and blends the character's animations from the controller's motion.
## Combat can take over the whole body for an action, or give the arms a weapon to hold.

@export var animation_player_path: NodePath = ^"../VisualRoot/Character/AnimationPlayer"
@export_range(0.0, 1.0, 0.01) var blend_time: float = 0.2
## Time off the floor before the airborne pose starts, so bumps do not trigger it.
@export_range(0.0, 0.5, 0.01) var airborne_delay: float = 0.1

## Ground speed in m/s at which each gait's planted foot does not slide.
const GAIT_SPEEDS := {&"Walk": 1.05, &"Jog_Fwd": 5.87, &"Sprint": 7.94, &"Crouch_Fwd": 0.9}
const WALK_LIMIT := 2.4
const JOG_LIMIT := 5.8
const IDLE_LIMIT := 0.15
const MAXIMUM_PLAYBACK_SPEED := 2.0

var _airborne_time: float = 0.0
var _was_airborne: bool = false
var _stance: WeaponData
var _action: StringName
var _action_speed: float = 1.0
## Set while a gun is raised, fired, or reloaded: the upper body belongs to it.
var is_upper_body_busy: bool = false

## Plays over the skeleton's own pose; made here so the character scene stays plain.
var overlay: PoseOverlay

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
	overlay = PoseOverlay.new()
	overlay.name = "PoseOverlay"
	skeleton.add_child(overlay)
	# The overlay runs before the hair springs, which must see the final pose.
	skeleton.move_child(overlay, 0)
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
	if is_running_on:
		return
	_animation_player.play(name, blend)
	_animation_player.seek(time)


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


func _physics_process(delta: float) -> void:
	if is_acting():
		_airborne_time = 0.0
		_was_airborne = false
		_update_arms(_action)
		return
	var is_swimming := _controller.is_swimming()
	_airborne_time = 0.0 if _controller.is_on_floor() or is_swimming else _airborne_time + delta
	# The controller is paused while the developer fly mode moves the player.
	var is_airborne := _airborne_time > airborne_delay or not _controller.is_physics_processing()
	# Real velocity stops the legs when a wall stops the body.
	var motion := _controller.get_real_velocity()
	var ground_speed := Vector2(motion.x, motion.z).length()
	var animation := select_animation(
		ground_speed, _controller.is_crouching(), is_airborne, is_swimming
	)

	if animation == &"Idle":
		if _was_airborne:
			animation = &"Jump_Land"
		elif _animation_player.current_animation == "Jump_Land":
			# Let the landing finish unless the player moves again.
			animation = &"Jump_Land"
	_was_airborne = is_airborne

	var speed := playback_speed(animation, ground_speed)
	if _stance != null:
		if animation == &"Idle":
			animation = _stance.idle_clip
		elif animation == &"Jog_Fwd" or animation == &"Sprint":
			animation = _stance.run_clip
			speed = playback_speed(&"Jog_Fwd", ground_speed)
		# A raised gun keeps facing its target, so walking away from it runs the legs backwards.
		if ground_speed > IDLE_LIMIT and motion.dot(_controller.facing_direction()) < -0.2 * ground_speed:
			speed = -speed
	if _animation_player.current_animation != animation:
		_animation_player.play(animation, blend_time)
	_animation_player.speed_scale = speed
	_update_arms(animation)


## Clips made for the weapon already hold it; in every other clip the arms copy its stance.
func _update_arms(animation: StringName) -> void:
	if _stance == null or is_upper_body_busy:
		return
	var holds_weapon := (
		animation == _stance.idle_clip or animation == _stance.run_clip
		or (_action == animation and not animation in [&"Dodge", &"Hit"])
	)
	if holds_weapon:
		overlay.hide_clip(0.12)
	else:
		overlay.show_clip(clip(_stance.idle_clip), PoseOverlay.Part.ARMS, 0.12)
		overlay.time = 0.0

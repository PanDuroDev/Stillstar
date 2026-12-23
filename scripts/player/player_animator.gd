class_name PlayerAnimator
extends Node
## Picks and blends the character's animations from the controller's motion.
## It only reads state, so the character model stays replaceable.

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
	_animation_player.play(&"Idle")


func _physics_process(delta: float) -> void:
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

	if _animation_player.current_animation != animation:
		_animation_player.play(animation, blend_time)
	_animation_player.speed_scale = playback_speed(animation, ground_speed)

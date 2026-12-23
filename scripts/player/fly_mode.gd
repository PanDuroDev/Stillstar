class_name FlyMode
extends Node
## Developer flight for crossing the world quickly while reviewing it. It pauses
## the player controller, ignores collisions, and only works in debug builds.

@export_range(1.0, 200.0, 1.0) var fly_speed: float = 35.0
@export_range(1.0, 400.0, 1.0) var fast_fly_speed: float = 120.0
@export var controller_path: NodePath = ^".."
@export var camera_rig_path: NodePath = ^"../CameraRig"
@export_range(10.0, 5000.0, 1.0) var world_half_size: float = 1015.0
@export_range(50.0, 2000.0, 10.0) var ceiling: float = 500.0

var _is_flying: bool = false

@onready var _controller: PlayerController = get_node_or_null(controller_path) as PlayerController
@onready var _camera_rig: ThirdPersonCameraRig = get_node_or_null(camera_rig_path) as ThirdPersonCameraRig


## Combines the camera's view direction with separate climb and descend input.
static func calculate_fly_direction(view: Basis, move: Vector2, climb: float) -> Vector3:
	return (view * Vector3(move.x, 0.0, move.y) + Vector3.UP * climb).limit_length(1.0)


func is_flying() -> bool:
	return _is_flying


func toggle() -> void:
	if _controller == null or _camera_rig == null:
		return
	_is_flying = not _is_flying
	_controller.velocity = Vector3.ZERO
	_controller.set_physics_process(not _is_flying)


func _unhandled_input(event: InputEvent) -> void:
	if OS.is_debug_build() and event.is_action_pressed("toggle_fly_mode", false, true):
		toggle()
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if not _is_flying:
		return
	var move := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var climb := Input.get_axis("crouch", "jump")
	var direction := calculate_fly_direction(_camera_rig.get_view_basis(), move, climb)
	var speed := fast_fly_speed if Input.is_action_pressed("sprint") else fly_speed
	var target := _controller.global_position + direction * speed * delta
	target.x = clampf(target.x, -world_half_size, world_half_size)
	target.z = clampf(target.z, -world_half_size, world_half_size)
	target.y = clampf(target.y, _controller.ground_height_at(target) + 0.1, ceiling)
	_controller.global_position = target
	if Vector2(direction.x, direction.z).length_squared() > 0.001:
		_controller.face_direction(direction, delta)

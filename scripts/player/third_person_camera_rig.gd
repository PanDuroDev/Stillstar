class_name ThirdPersonCameraRig
extends Node3D
## Orbit input for the Phantom Camera third-person rig. The camera node itself is
## driven by PhantomCamera3D; this script only feeds rotation, spring length and
## the movement basis used by the player controller.

@export var target_path: NodePath = ^".."
@export_range(0.0, 0.02, 0.0005) var mouse_sensitivity: float = 0.003
@export_range(-85.0, -1.0, 1.0) var minimum_pitch_degrees: float = -55.0
@export_range(1.0, 85.0, 1.0) var maximum_pitch_degrees: float = 35.0
@export_range(-45.0, 10.0, 1.0) var default_pitch_degrees: float = -12.0
@export_range(1.5, 10.0, 0.1) var default_distance: float = 4.5
@export_range(1.0, 3.0, 0.1) var minimum_distance: float = 2.0
@export_range(3.0, 12.0, 0.1) var maximum_distance: float = 8.0
@export_range(0.1, 2.0, 0.05) var zoom_step: float = 0.75
@export_range(0.5, 12.0, 0.5) var zoom_speed: float = 7.0

@onready var _phantom_camera: Node3D = $PhantomCamera3D

var _yaw: float = 0.0
var _pitch: float = -12.0
var _target_distance: float = 4.5
var _applied_distance: float = 4.5
var _follow_target: Node3D


static func clamp_pitch_degrees(pitch: float, minimum: float, maximum: float) -> float:
	return clampf(pitch, minimum, maximum)


## Mouse-wheel zoom actions arrive as one-frame press events, so each event
## moves the target distance by a whole step instead of a per-frame amount.
static func step_zoom_distance(
	distance: float,
	direction: float,
	step: float,
	minimum: float,
	maximum: float
) -> float:
	return clampf(distance + signf(direction) * step, minimum, maximum)


func _ready() -> void:
	_follow_target = get_node_or_null(target_path) as Node3D
	if _follow_target != null:
		_yaw = rad_to_deg(_follow_target.global_rotation.y)
	_pitch = clamp_pitch_degrees(default_pitch_degrees, minimum_pitch_degrees, maximum_pitch_degrees)
	_target_distance = clampf(default_distance, minimum_distance, maximum_distance)
	_applied_distance = _target_distance
	_apply_follow_target()
	_apply_orbit_rotation()
	_apply_spring()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _process(delta: float) -> void:
	if Input.is_action_just_pressed("camera_reset"):
		if _follow_target != null:
			_yaw = rad_to_deg(_follow_target.global_rotation.y)
		_pitch = clamp_pitch_degrees(default_pitch_degrees, minimum_pitch_degrees, maximum_pitch_degrees)
		_target_distance = clampf(default_distance, minimum_distance, maximum_distance)
		_apply_orbit_rotation()
	_applied_distance = move_toward(_applied_distance, _target_distance, zoom_speed * delta)
	_apply_follow_target()
	_apply_spring()
	_apply_orbit_rotation()


## Phantom Camera reparents itself under its third-person shape cast, so a scene
## NodePath can resolve to nothing; bind the follow target directly instead.
func _apply_follow_target() -> void:
	if _phantom_camera == null or _follow_target == null:
		return
	if _phantom_camera.get("follow_target") != _follow_target:
		_phantom_camera.call("set_follow_target", _follow_target)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("camera_zoom_in") or event.is_action_pressed("camera_zoom_out"):
		var direction := -1.0 if event.is_action_pressed("camera_zoom_in") else 1.0
		_target_distance = step_zoom_distance(
			_target_distance, direction, zoom_step, minimum_distance, maximum_distance
		)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if (
			button.button_index == MOUSE_BUTTON_LEFT
			and button.pressed
			and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
		):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_yaw -= rad_to_deg(motion.relative.x * mouse_sensitivity)
		_pitch = clamp_pitch_degrees(
			_pitch - rad_to_deg(motion.relative.y * mouse_sensitivity),
			minimum_pitch_degrees,
			maximum_pitch_degrees
		)
		_apply_orbit_rotation()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func get_movement_basis() -> Basis:
	return Basis(Vector3.UP, deg_to_rad(_yaw))


## Phantom Camera creates its third-person shape cast one frame after entering
## the tree, so the first applications may be skipped until it exists.
func _apply_orbit_rotation() -> void:
	if _phantom_camera == null or _phantom_camera.get("_follow_third_person_shape_cast") == null:
		return
	_phantom_camera.call("set_third_person_rotation_degrees", Vector3(_pitch, _yaw, 0.0))


func _apply_spring() -> void:
	if _phantom_camera == null or _phantom_camera.get("_follow_third_person_shape_cast") == null:
		return
	_phantom_camera.call("set_spring_length", _applied_distance)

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
## Right-stick orbit speed at full deflection, in degrees per second.
@export_range(30.0, 360.0, 5.0) var stick_look_speed_degrees: float = 150.0

@export_group("Combat view")
## Shoulder offset, distance, and field of view while aiming a gun.
@export var aim_shoulder: Vector3 = Vector3(0.55, 0.12, 0.0)
@export_range(1.0, 5.0, 0.1) var aim_distance: float = 2.2
@export_range(20.0, 90.0, 1.0) var aim_fov: float = 52.0
@export_range(0.1, 1.0, 0.05) var aim_sensitivity: float = 0.6

const AIM_BLEND_SPEED := 7.0
const LOCK_TURN_SPEED := 7.0
const LOCK_PITCH := -14.0
const SHAKE_SIZE := 0.09
const SHAKE_FADE := 3.2

@onready var _phantom_camera: Node3D = $PhantomCamera3D
@onready var _camera: Camera3D = $Camera3D

var is_aiming: bool = false
## With a gun out the view moves aside, so the crosshair does not sit on the character.
var is_gun_out: bool = false
## The camera keeps this target ahead of the player until it is cleared.
var lock_target: Node3D

var _aim_blend: float = 0.0
var _side_blend: float = 0.0
var _shake: float = 0.0
var _recoil_left: float = 0.0
var _base_offset := Vector3(0.0, 1.4, 0.0)
var _base_fov: float = 70.0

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
	_base_offset = _phantom_camera.get("follow_offset")
	_base_fov = _camera.fov
	_yaw = _behind_target_yaw()
	_pitch = clamp_pitch_degrees(default_pitch_degrees, minimum_pitch_degrees, maximum_pitch_degrees)
	_target_distance = clampf(default_distance, minimum_distance, maximum_distance)
	_applied_distance = _target_distance
	_apply_follow_target()
	_apply_orbit_rotation()
	_apply_spring()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Returns the new (yaw, pitch) in degrees after applying analog look input.
## Pushing the stick up raises the view, matching upward mouse motion.
static func apply_stick_look(
	yaw: float,
	pitch: float,
	look: Vector2,
	speed_degrees: float,
	delta: float,
	minimum_pitch: float,
	maximum_pitch: float
) -> Vector2:
	var step := maxf(speed_degrees, 0.0) * maxf(delta, 0.0)
	return Vector2(
		yaw - look.x * step,
		clamp_pitch_degrees(pitch - look.y * step, minimum_pitch, maximum_pitch)
	)


func _process(delta: float) -> void:
	var look := Input.get_vector(
		"camera_look_left", "camera_look_right", "camera_look_up", "camera_look_down"
	)
	if look != Vector2.ZERO:
		var orbit := apply_stick_look(
			_yaw, _pitch, look, stick_look_speed_degrees, delta,
			minimum_pitch_degrees, maximum_pitch_degrees
		)
		_yaw = orbit.x
		_pitch = orbit.y
	if Input.is_action_just_pressed("camera_reset"):
		_yaw = _behind_target_yaw()
		_pitch = clamp_pitch_degrees(default_pitch_degrees, minimum_pitch_degrees, maximum_pitch_degrees)
		_target_distance = clampf(default_distance, minimum_distance, maximum_distance)
		_apply_orbit_rotation()
	_applied_distance = move_toward(_applied_distance, _target_distance, zoom_speed * delta)
	_update_lock(delta)
	_update_combat_view(delta)
	_apply_follow_target()
	_apply_spring()
	_apply_orbit_rotation()


## Lifts the view like a gun's kick; the player pulls it back down.
func add_recoil(degrees: float) -> void:
	_recoil_left += degrees


func shake(strength: float) -> void:
	_shake = maxf(_shake, clampf(strength, 0.0, 1.0))


## The line through the middle of the screen: origin and direction.
func aim_ray() -> Array[Vector3]:
	return [_camera.global_position, -_camera.global_basis.z]


func _update_lock(delta: float) -> void:
	if not is_instance_valid(lock_target) or _follow_target == null:
		lock_target = null
		return
	var towards := lock_target.global_position - _follow_target.global_position
	if Vector2(towards.x, towards.z).length() < 0.5:
		return
	var weight := 1.0 - exp(-LOCK_TURN_SPEED * delta)
	var wanted := rad_to_deg(atan2(-towards.x, -towards.z))
	_yaw += wrapf(wanted - _yaw, -180.0, 180.0) * weight
	_pitch = lerpf(_pitch, LOCK_PITCH, weight * 0.5)


func _update_combat_view(delta: float) -> void:
	_aim_blend = move_toward(_aim_blend, 1.0 if is_aiming else 0.0, AIM_BLEND_SPEED * delta)
	_side_blend = move_toward(_side_blend, 1.0 if is_gun_out else 0.0, AIM_BLEND_SPEED * 0.5 * delta)
	var weight := smoothstep(0.0, 1.0, _aim_blend)
	var side := smoothstep(0.0, 1.0, _side_blend)
	_phantom_camera.set("follow_offset", _base_offset + get_movement_basis() * aim_shoulder * side)
	_phantom_camera.set("fov", lerpf(_base_fov, aim_fov, weight))
	var kick := minf(_recoil_left, maxf(_recoil_left, 0.4) * 18.0 * delta)
	_recoil_left -= kick
	_pitch = clamp_pitch_degrees(_pitch + kick, minimum_pitch_degrees, maximum_pitch_degrees)
	_shake = move_toward(_shake, 0.0, SHAKE_FADE * delta)
	var size := _shake * _shake * SHAKE_SIZE * 4.0
	_camera.h_offset = randf_range(-size, size)
	_camera.v_offset = randf_range(-size, size)


## The player body never rotates; its VisualRoot turns to face movement, so
## the camera resets behind that facing when it exists.
func _behind_target_yaw() -> float:
	if _follow_target == null:
		return _yaw
	var facing := _follow_target.get_node_or_null(^"VisualRoot") as Node3D
	if facing == null:
		facing = _follow_target
	return rad_to_deg(facing.global_rotation.y)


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
		var sensitivity := mouse_sensitivity * (aim_sensitivity if is_aiming else 1.0)
		_yaw -= rad_to_deg(motion.relative.x * sensitivity)
		_pitch = clamp_pitch_degrees(
			_pitch - rad_to_deg(motion.relative.y * sensitivity),
			minimum_pitch_degrees,
			maximum_pitch_degrees
		)
		_apply_orbit_rotation()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func get_movement_basis() -> Basis:
	return Basis(Vector3.UP, deg_to_rad(_yaw))


## Full view orientation, including pitch, for free flight.
func get_view_basis() -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(_pitch), deg_to_rad(_yaw), 0.0))


## Phantom Camera creates its third-person shape cast one frame after entering
## the tree, so the first applications may be skipped until it exists.
func _apply_orbit_rotation() -> void:
	if _phantom_camera == null or _phantom_camera.get("_follow_third_person_shape_cast") == null:
		return
	_phantom_camera.call("set_third_person_rotation_degrees", Vector3(_pitch, _yaw, 0.0))


func _apply_spring() -> void:
	if _phantom_camera == null or _phantom_camera.get("_follow_third_person_shape_cast") == null:
		return
	var distance := lerpf(_applied_distance, aim_distance, smoothstep(0.0, 1.0, _aim_blend))
	_phantom_camera.call("set_spring_length", distance)

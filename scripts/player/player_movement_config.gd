class_name PlayerMovementConfig
extends Resource
## Editable movement and collision tuning for the baseline player controller.

@export_group("Movement")
@export_range(0.1, 20.0, 0.1) var walk_speed: float = 4.5
@export_range(0.1, 25.0, 0.1) var sprint_speed: float = 7.0
@export_range(0.1, 10.0, 0.1) var crouch_speed: float = 2.2
@export_range(0.1, 60.0, 0.1) var acceleration: float = 18.0
@export_range(0.1, 80.0, 0.1) var deceleration: float = 24.0
@export_range(0.1, 15.0, 0.1) var rotation_speed: float = 12.0

@export_group("Vertical Movement")
@export_range(0.1, 20.0, 0.1) var jump_velocity: float = 5.0
@export_range(0.1, 30.0, 0.1) var gravity: float = 9.8
@export_range(1.0, 3.0, 0.05) var fall_gravity_multiplier: float = 1.4
@export_range(0.0, 1.0, 0.05) var jump_cut_multiplier: float = 0.55
@export_range(0.0, 0.5, 0.01) var coyote_time: float = 0.12
@export_range(0.0, 0.5, 0.01) var jump_buffer_time: float = 0.12
@export_range(0.0, 1.0, 0.05) var air_control: float = 0.7

@export_group("Swimming")
@export_range(0.1, 15.0, 0.1) var swim_speed: float = 3.4
## Water above the feet at which the player floats instead of wading.
@export_range(0.5, 2.0, 0.05) var float_depth: float = 1.35

@export_group("Collision")
@export_range(0.7, 3.0, 0.05) var standing_height: float = 1.8
@export_range(0.7, 2.0, 0.05) var crouching_height: float = 1.15
@export_range(0.1, 30.0, 0.1) var crouch_transition_speed: float = 8.0
@export_range(0.0, 0.75, 0.025) var step_height: float = 0.35
@export_range(0.0, 80.0, 0.5) var maximum_slope_degrees: float = 48.0
@export_range(0.0, 1.0, 0.01) var floor_snap_length: float = 0.35
@export_range(0.0, 0.5, 0.01) var spawn_clearance: float = 0.08
@export_range(0.0, 0.2, 0.005) var stand_clearance: float = 0.04
## Falling below this world height (for example past a region edge) returns
## the player to the spawn point.
@export_range(-500.0, -1.0, 1.0) var respawn_height: float = -40.0

func speed_for(is_crouching: bool, is_sprinting: bool) -> float:
	if is_crouching:
		return crouch_speed
	if is_sprinting:
		return sprint_speed
	return walk_speed


func is_valid() -> bool:
	return (
		walk_speed > 0.0
		and sprint_speed >= walk_speed
		and crouch_speed > 0.0
		and acceleration > 0.0
		and deceleration > 0.0
		and rotation_speed > 0.0
		and jump_velocity > 0.0
		and gravity > 0.0
		and fall_gravity_multiplier >= 1.0
		and jump_cut_multiplier >= 0.0 and jump_cut_multiplier <= 1.0
		and coyote_time >= 0.0 and coyote_time <= 0.5
		and jump_buffer_time >= 0.0 and jump_buffer_time <= 0.5
		and air_control >= 0.0 and air_control <= 1.0
		and swim_speed > 0.0
		and float_depth > 0.0
		and respawn_height < 0.0
		and standing_height >= 0.7
		and crouching_height >= 0.7
		and crouching_height < standing_height
		and crouch_transition_speed > 0.0
		and step_height >= 0.0
		and maximum_slope_degrees > 0.0
		and maximum_slope_degrees < 89.0
		and floor_snap_length >= 0.0
		and spawn_clearance >= 0.0
		and stand_clearance >= 0.0
	)

class_name StepDust
extends Node
## The sound of every footfall and swimming stroke, splashes, and the dust that running feet
## raise. Wading raises none. Steps come from the animation, at the moment a foot lands; a body
## that a combat action carries along steps by distance.

## Slower than this is a walk.
const RUN_SPEED := 3.2
const SPRINT_SPEED := 6.0
## Metres between two footfalls of a body that no gait moves.
const RUN_STRIDE := 1.25
const SPRINT_STRIDE := 1.7
const WALK_STRIDE := 0.78
## Slower than this the feet shuffle in place.
const SHUFFLE_SPEED := 0.5
const STEP_SOUNDS: Dictionary[GroundKind.Kind, StringName] = {
	GroundKind.Kind.GRASS: &"step_grass", GroundKind.Kind.SOIL: &"step_soil",
	GroundKind.Kind.ROCK: &"step_rock", GroundKind.Kind.SNOW: &"step_snow",
	GroundKind.Kind.SAND: &"step_sand", GroundKind.Kind.RED_ROCK: &"step_rock",
	GroundKind.Kind.CONCRETE: &"step_concrete",
}
## Against the level of a running step.
const WALK_LEVEL := -6.0
const CROUCH_LEVEL := -12.0
const SPRINT_LEVEL := 2.5
## Metres between two strokes of a swimmer.
const STROKE := 1.7
## Falling into water faster than this splashes.
const SPLASH_SPEED := 2.5
const FOOT_WIDTH := 0.12
## Leaving the ground faster than this is a jump.
const JUMP_SPEED := 2.0

var _travelled: float = 0.0
var _side: float = 1.0
var _was_wet: bool = false
var _was_swimming: bool = false
var _fall_speed: float = 0.0
var _was_on_floor: bool = false

@onready var _body: PlayerController = get_parent() as PlayerController
@onready var _animator: PlayerAnimator = get_node_or_null(^"../PlayerAnimator") as PlayerAnimator


func _ready() -> void:
	_body.landed.connect(_on_landed)
	if _animator != null:
		_animator.stepped.connect(_on_stepped)


func _physics_process(delta: float) -> void:
	var motion := _body.get_real_velocity()
	_hear_water(motion.y)
	if _was_on_floor and not _body.is_on_floor() and _body.velocity.y > JUMP_SPEED:
		CombatEffects.of(self).play_sound(&"jump", _body.global_position)
	_was_on_floor = _body.is_on_floor()
	motion.y = 0.0
	var speed := motion.length()
	if _body.is_swimming():
		_travelled += speed * delta
		if _travelled >= STROKE:
			_travelled = 0.0
			CombatEffects.of(self).play_sound(&"swim", _body.global_position)
		return
	if speed < SHUFFLE_SPEED or not _body.is_on_floor() or (_animator != null and _animator.has_steps()):
		_travelled = 0.0
		return
	_travelled += speed * delta
	if _travelled >= (SPRINT_STRIDE if speed > SPRINT_SPEED else WALK_STRIDE if speed < RUN_SPEED else RUN_STRIDE):
		_travelled = 0.0
		_side = -_side
		_step(motion, _side)


func _on_stepped(side: float) -> void:
	var motion := _body.get_real_velocity()
	motion.y = 0.0
	if motion.length() >= SHUFFLE_SPEED and _body.is_on_floor() and not _body.is_swimming():
		_side = side
		_step(motion, side)
	elif _animator.turn_steps.is_turning():
		_sound_step(_body.global_position, CROUCH_LEVEL)


func _step(motion: Vector3, side: float) -> void:
	var speed := motion.length()
	var is_sprinting := speed > SPRINT_SPEED
	var is_walking := speed < RUN_SPEED
	var way := motion / speed
	var foot := _body.global_position + way.cross(Vector3.UP) * FOOT_WIDTH * side - way * 0.15
	_sound_step(foot, SPRINT_LEVEL if is_sprinting else _quiet_level() if is_walking else 0.0)
	if is_walking:
		return
	# A foot throws dust up and back.
	GroundDust.of(self).stir_below(
		foot + Vector3.UP * 0.4, (Vector3.UP - way * 0.7).normalized(),
		0.38 if is_sprinting else 0.24, 4 if is_sprinting else 2, 0.9
	)


## Splashes where the body breaks the surface, going in or coming out.
func _hear_water(vertical_speed: float) -> void:
	var is_wet := GroundKind.is_under_water(get_tree(), _body.global_position + Vector3.UP * 0.1)
	var is_swimming := _body.is_swimming()
	if is_wet and not _was_wet and -minf(vertical_speed, _fall_speed) > SPLASH_SPEED:
		var fall := -minf(vertical_speed, _fall_speed)
		CombatEffects.of(self).play_sound(&"splash_in", _body.global_position, clampf(fall - 9.0, -7.0, 4.0))
		_splash(clampf(fall / 14.0, 0.2, 1.0))
	elif is_swimming and not _was_swimming:
		CombatEffects.of(self).play_sound(&"splash_in", _body.global_position, -10.0)
		_splash(0.15)
	elif _was_swimming and not is_swimming:
		CombatEffects.of(self).play_sound(&"splash_out", _body.global_position)
		_splash(0.3)
	_was_wet = is_wet
	_was_swimming = is_swimming
	_fall_speed = vertical_speed


func _splash(force: float) -> void:
	var surface := _body.global_position
	var level := WaterSurface.highest_level_at(get_tree(), surface)
	if is_finite(level) and absf(level - surface.y) < 3.0:
		surface.y = level
		BodyEffects.splash(CombatEffects.of(self), surface, force)


func _quiet_level() -> float:
	return CROUCH_LEVEL if _body.is_crouching() else WALK_LEVEL


func _on_landed(speed: float) -> void:
	_travelled = 0.0
	_sound_step(_body.global_position, clampf(speed * 0.8, 2.0, 11.0))


func _sound_step(foot: Vector3, level: float) -> void:
	var ground := GroundKind.below(_body, foot + Vector3.UP * 0.4, 0.9)
	if ground.is_empty():
		return
	if GroundKind.is_under_water(get_tree(), ground["position"]):
		CombatEffects.of(self).play_sound(&"step_water", foot, level)
		return
	var kind := GroundKind.of_surface(get_tree(), ground["collider"], ground["position"])
	CombatEffects.of(self).play_sound(STEP_SOUNDS[kind], foot, level)

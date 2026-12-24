class_name StepDust
extends Node
## The sound of every footfall, and the dust that running feet raise. Wading leaves neither.

## Slower than this is a walk.
const RUN_SPEED := 3.2
const SPRINT_SPEED := 6.0
## Metres between two footfalls.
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
const FOOT_WIDTH := 0.12

var _travelled: float = 0.0
var _side: float = 1.0

@onready var _body: PlayerController = get_parent() as PlayerController


func _ready() -> void:
	_body.landed.connect(_on_landed)


func _physics_process(delta: float) -> void:
	var motion := _body.get_real_velocity()
	motion.y = 0.0
	var speed := motion.length()
	if speed < SHUFFLE_SPEED or not _body.is_on_floor() or _body.is_swimming():
		_travelled = 0.0
		return
	var is_sprinting := speed > SPRINT_SPEED
	_travelled += speed * delta
	var is_walking := speed < RUN_SPEED
	if _travelled < (SPRINT_STRIDE if is_sprinting else WALK_STRIDE if is_walking else RUN_STRIDE):
		return
	_travelled = 0.0
	_side = -_side
	var way := motion / speed
	var foot := _body.global_position + way.cross(Vector3.UP) * FOOT_WIDTH * _side - way * 0.15
	_sound_step(foot, SPRINT_LEVEL if is_sprinting else _quiet_level() if is_walking else 0.0)
	if is_walking:
		return
	# A foot throws dust up and back.
	GroundDust.of(self).stir_below(
		foot + Vector3.UP * 0.4, (Vector3.UP - way * 0.7).normalized(),
		0.38 if is_sprinting else 0.24, 4 if is_sprinting else 2, 0.9
	)


func _quiet_level() -> float:
	return CROUCH_LEVEL if _body.is_crouching() else WALK_LEVEL


func _on_landed(speed: float) -> void:
	_travelled = 0.0
	_sound_step(_body.global_position, clampf(speed * 0.8, 2.0, 11.0))


func _sound_step(foot: Vector3, level: float) -> void:
	var ground := GroundKind.below(_body, foot + Vector3.UP * 0.4, 0.9)
	if ground.is_empty() or GroundKind.is_under_water(get_tree(), ground["position"]):
		return
	var kind := GroundKind.of_surface(get_tree(), ground["collider"], ground["position"])
	CombatEffects.of(self).play_sound(STEP_SOUNDS[kind], foot, level)

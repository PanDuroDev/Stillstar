class_name StepDust
extends Node
## Raises dust under the feet while the player runs. Walking and wading leave none.

## Slower than this is a walk.
const RUN_SPEED := 3.2
const SPRINT_SPEED := 6.0
## Metres between two footfalls.
const RUN_STRIDE := 1.25
const SPRINT_STRIDE := 1.7
const FOOT_WIDTH := 0.12

var _travelled: float = 0.0
var _side: float = 1.0

@onready var _body: PlayerController = get_parent() as PlayerController


func _physics_process(delta: float) -> void:
	var motion := _body.get_real_velocity()
	motion.y = 0.0
	var speed := motion.length()
	if speed < RUN_SPEED or not _body.is_on_floor() or _body.is_swimming():
		_travelled = 0.0
		return
	var is_sprinting := speed > SPRINT_SPEED
	_travelled += speed * delta
	if _travelled < (SPRINT_STRIDE if is_sprinting else RUN_STRIDE):
		return
	_travelled = 0.0
	_side = -_side
	var way := motion / speed
	var foot := _body.global_position + way.cross(Vector3.UP) * FOOT_WIDTH * _side - way * 0.15
	# A foot throws dust up and back.
	GroundDust.of(self).stir_below(
		foot + Vector3.UP * 0.4, (Vector3.UP - way * 0.7).normalized(),
		0.38 if is_sprinting else 0.24, 4 if is_sprinting else 2, 0.9
	)

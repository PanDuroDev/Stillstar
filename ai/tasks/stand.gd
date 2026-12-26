extends EnemyAction
## Minds its post for a while, sometimes with a small gesture.

const TIME := Vector2(3.0, 7.0)
const GESTURES: Array[StringName] = [&"look_about", &"stretch", &"guard"]
const GESTURE_CHANCE := 0.6
const GESTURE_TIME := 2.4

var _left: float = 0.0


func _enter() -> void:
	_left = randf_range(TIME.x, TIME.y)
	enemy.show_state(Enemy.State.RESTING)
	enemy.stand()
	if randf() < GESTURE_CHANCE:
		enemy.gesticulate(GESTURES.pick_random(), GESTURE_TIME)


func _tick(delta: float) -> Status:
	_left -= delta
	return RUNNING if _left > 0.0 else SUCCESS

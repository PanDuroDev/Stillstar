extends EnemyAction
## Mocks the player from a safe distance, one at a time and not often.

const TIME := Vector2(1.2, 2.0)
const NEAREST := 3.5

var _left: float = 0.0


func _enter() -> void:
	_left = 0.0
	if enemy.distance() < NEAREST or not enemy.director.may_taunt():
		return
	_left = randf_range(TIME.x, TIME.y)
	enemy.show_state(Enemy.State.TAUNTING)
	enemy.stand()
	enemy.gesticulate(&"taunt", _left)


func _tick(delta: float) -> Status:
	if _left <= 0.0:
		return FAILURE
	enemy.face_player()
	_left -= delta
	return RUNNING if _left > 0.0 else SUCCESS

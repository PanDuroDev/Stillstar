extends EnemyAction
## Turns to a companion who rests nearby, and both talk for a moment.

const REACH := 5.0
const TIME := Vector2(4.0, 7.0)

var _left: float = 0.0


func _enter() -> void:
	_left = 0.0
	var friend := enemy.director.idle_companion(enemy, REACH)
	if friend == null:
		return
	_left = randf_range(TIME.x, TIME.y)
	enemy.show_state(Enemy.State.RESTING)
	enemy.stand()
	for pair: Array in [[enemy, friend], [friend, enemy]]:
		pair[0].turn_to(pair[1].global_position)
		pair[0].gesticulate(&"chat", _left)


func _tick(delta: float) -> Status:
	if _left <= 0.0:
		return FAILURE
	_left -= delta
	return RUNNING if _left > 0.0 else SUCCESS

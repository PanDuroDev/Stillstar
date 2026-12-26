extends EnemyAction
## Goes to its place in the ring and stands on guard there with its eyes on the player.

const TIME := Vector2(1.0, 2.2)

var _left: float = 0.0


func _enter() -> void:
	_left = randf_range(TIME.x, TIME.y)


func _tick(delta: float) -> Status:
	enemy.show_state(Enemy.State.CIRCLING)
	if enemy.keep_ring():
		enemy.gesticulate(&"guard", _left)
		_left -= delta
	elif not enemy.gesture.is_empty():
		enemy.gesticulate(&"", 0.0)
	return RUNNING if _left > 0.0 else SUCCESS

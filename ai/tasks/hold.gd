extends EnemyAction
## Stands on guard with its eyes on the player, unless a companion stands too close.

const TIME := Vector2(1.0, 2.2)

var _left: float = 0.0


func _enter() -> void:
	_left = 0.0
	if enemy.director.room_around(enemy) != Vector3.ZERO:
		return
	_left = randf_range(TIME.x, TIME.y)
	enemy.show_state(Enemy.State.CIRCLING)
	enemy.stand()
	enemy.gesticulate(&"guard", _left)


func _tick(delta: float) -> Status:
	if _left <= 0.0:
		return FAILURE
	enemy.face_player()
	_left -= delta
	return RUNNING if _left > 0.0 else SUCCESS

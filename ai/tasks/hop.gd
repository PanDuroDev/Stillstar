extends EnemyAction
## One quick step out of the way of a heavy blow.

const TIME := 0.35
const SPEED := 8.0


func _enter() -> void:
	enemy.show_state(Enemy.State.DODGING)
	enemy.face_player()
	var back := enemy.away_from_player()
	enemy.push((back + back.cross(Vector3.UP) * enemy.director.open_side(enemy)).normalized() * SPEED)


func _tick(_delta: float) -> Status:
	return RUNNING if elapsed_time < TIME else SUCCESS


func _exit() -> void:
	enemy.forget_blow()

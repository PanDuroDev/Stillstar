extends EnemyAction
## Goes round the player at the edge of its waiting ring, away from its companions.

const TIME := Vector2(1.6, 3.4)
## One that waits makes room for those who have the turn.
const ROOM := 1.0

var _left: float = 0.0


func _enter() -> void:
	_left = randf_range(TIME.x, TIME.y)


func _tick(delta: float) -> Status:
	enemy.show_state(Enemy.State.CIRCLING)
	enemy.face_player()
	var way := enemy.sideways()
	if enemy.distance() < enemy.waiting_room() - ROOM:
		way -= enemy.aim()
	enemy.push(way * enemy.data.run_speed * enemy.data.manner.circle_pace)
	_left -= delta
	return RUNNING if _left > 0.0 else SUCCESS

extends EnemyAction
## Comes to the ring where those without a turn wait, or backs away to the distance that its
## role keeps. Fails once it is there.

const SLACK := 0.8


func _tick(_delta: float) -> Status:
	enemy.face_player()
	var distance := enemy.distance()
	if distance < enemy.data.role.keeps_away:
		enemy.show_state(Enemy.State.KEEPING_AWAY)
		enemy.push(-enemy.aim() * enemy.data.run_speed)
		return RUNNING
	if distance > maxf(enemy.waiting_room(), enemy.ring() + SLACK):
		enemy.show_state(Enemy.State.CHASING)
		enemy.push(enemy.weave(enemy.aim()) * enemy.data.run_speed)
		return RUNNING
	return FAILURE

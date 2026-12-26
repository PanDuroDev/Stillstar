extends EnemyAction
## A quick step in that is no attack, and out again. No warning shows, so it teaches the
## player to watch the ring and not the feet.

const IN_TIME := 0.4
const OUT_TIME := 0.55
const PACE := 0.8


func _tick(_delta: float) -> Status:
	enemy.show_state(Enemy.State.CIRCLING)
	enemy.face_player()
	enemy.push(enemy.aim() * enemy.data.run_speed * (PACE if elapsed_time < IN_TIME else -PACE))
	return RUNNING if elapsed_time < IN_TIME + OUT_TIME else SUCCESS

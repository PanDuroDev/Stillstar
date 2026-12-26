extends EnemyAction
## Runs to where it last saw the player.

const NEAR := 1.0


func _tick(_delta: float) -> Status:
	enemy.show_state(Enemy.State.CHASING)
	enemy.walk_to(enemy.senses.last_place, NEAR, enemy.data.run_speed)
	return RUNNING

extends EnemyAction
## Runs from the player until it is far enough away, once in its life.

const TIME := 6.0
const HASTE := 1.1


func _enter() -> void:
	enemy.show_state(Enemy.State.FLEEING)


func _tick(_delta: float) -> Status:
	if enemy.state_time > TIME or enemy.distance() > enemy.data.lose_range * 0.8 or not enemy.is_within_leash(enemy.global_position):
		enemy.go_back()
	else:
		enemy.go(enemy.away_from_player(), enemy.data.run_speed * HASTE)
	return RUNNING

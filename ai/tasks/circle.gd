extends EnemyAction
## Goes on to the next free place of the ring, and round the player on the way.

const LONGEST := 3.4


func _enter() -> void:
	enemy.director.move_in_ring(enemy, 1 if randf() < 0.5 else -1)


func _tick(_delta: float) -> Status:
	enemy.show_state(Enemy.State.CIRCLING)
	return SUCCESS if enemy.keep_ring() or elapsed_time > LONGEST else RUNNING

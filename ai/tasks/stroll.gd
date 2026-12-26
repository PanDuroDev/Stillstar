extends EnemyAction
## Walks to another place near its home, or a few legs of the camp's round, and stays there.

const NEAR := 0.6
const STUCK := 1.0


func _enter() -> void:
	if enemy.may_stroll():
		enemy.show_state(Enemy.State.PATROLLING)
		enemy.choose_post()


func _tick(_delta: float) -> Status:
	if enemy.state != Enemy.State.PATROLLING:
		return FAILURE
	if enemy.walk_to(enemy.post(), NEAR, enemy.data.walk_speed):
		return SUCCESS
	if enemy.mover.stuck_for > STUCK:
		enemy.settle_here()
		return SUCCESS
	return RUNNING

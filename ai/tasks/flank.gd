extends EnemyAction
## Runs in an arc behind those who wait to where the player does not look. Only a few may at once.

const LONGEST := 3.0
## It is there once it stands this near to the middle of the player's back.
const BEHIND := deg_to_rad(50.0)


func _enter() -> void:
	if enemy.director.may_flank(enemy):
		enemy.show_state(Enemy.State.FLANKING)


func _tick(_delta: float) -> Status:
	if enemy.state != Enemy.State.FLANKING:
		return FAILURE
	var mine := enemy.away_from_player()
	var turn := mine.signed_angle_to(enemy.director.blind_side(), Vector3.UP)
	if absf(turn) < BEHIND or elapsed_time > LONGEST:
		# From here on its place is the one beside it.
		enemy.director.leave_ring(enemy)
		return SUCCESS
	var goal := enemy.senses.last_place + mine.rotated(Vector3.UP, clampf(turn, -0.6, 0.6)) * (enemy.ring() + EnemyDirector.ROW_GAP)
	enemy.walk_to(goal, 0.3, enemy.data.run_speed)
	return RUNNING

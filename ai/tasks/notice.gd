extends EnemyAction
## Turns to what it saw or heard. The longer and the nearer it sees somebody, the surer it
## gets; when it is sure, it calls its companions and the fight begins.

## A look towards a sound or a shape that is gone again.
const LOOK_TIME := 0.9


func _enter() -> void:
	enemy.show_state(Enemy.State.NOTICING)
	enemy.stand()


func _tick(_delta: float) -> Status:
	var senses := enemy.senses
	enemy.turn_to(senses.last_place)
	if senses.sees:
		# So that it goes on looking when the shape is gone.
		senses.has_heard = true
		if senses.certainty >= 1.0:
			enemy.raise_alarm()
		return RUNNING
	if enemy.state_time < LOOK_TIME:
		return RUNNING
	senses.has_heard = false
	# A crowd does not run after one stone: the first few go, the others only look.
	senses.has_trace = enemy.director.may_search(enemy)
	return SUCCESS

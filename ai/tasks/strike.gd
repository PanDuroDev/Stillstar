extends EnemyAction
## Plans an attack, and with a turn from the director brings it to the player. Fails without a
## turn, so that the enemy waits instead.

## It stops this far inside the range of its attack.
const CLOSE_IN := 0.8


func _tick(delta: float) -> Status:
	enemy.plan_attack(delta)
	var blow := enemy.next_attack
	if blow == null or not enemy.director.has_turn(enemy):
		return FAILURE
	enemy.face_player()
	var distance := enemy.distance()
	if blow.suits(distance):
		enemy.begin_attack()
		return RUNNING
	var speed := enemy.data.run_speed
	if distance < maxf(enemy.data.role.keeps_away, blow.from_range):
		enemy.show_state(Enemy.State.KEEPING_AWAY)
		enemy.push(-enemy.aim() * speed)
	elif distance > maxf(blow.to_range * CLOSE_IN, enemy.data.role.keeps_away):
		enemy.show_state(Enemy.State.CHASING)
		enemy.push(enemy.weave(enemy.aim()) * speed)
	else:
		enemy.show_state(Enemy.State.CIRCLING)
		enemy.push(enemy.sideways() * speed * enemy.data.manner.circle_pace)
	return RUNNING

extends EnemyAction
## Stands between its leader and the player while others attack.

const AHEAD := 2.6
const BESIDE := 1.4
const NEAR := 0.8


func _tick(_delta: float) -> Status:
	var leader := enemy.director.guarded_by(enemy)
	if leader == null:
		return FAILURE
	enemy.show_state(Enemy.State.CIRCLING)
	enemy.face_player()
	var ahead := enemy.senses.last_place - leader.global_position
	ahead.y = 0.0
	ahead = ahead.normalized()
	var side := ahead.cross(Vector3.UP) * (BESIDE if enemy.get_instance_id() % 2 == 0 else -BESIDE)
	var gap := leader.global_position + ahead * AHEAD + side - enemy.global_position
	gap.y = 0.0
	if gap.length() > NEAR:
		enemy.push(gap.normalized() * enemy.data.run_speed * clampf(gap.length() / 3.0, 0.35, 1.0))
	else:
		enemy.stand()
		enemy.gesticulate(&"guard", 0.5)
	return RUNNING

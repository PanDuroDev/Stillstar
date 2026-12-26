extends EnemyAction
## Walks back to its post. Hopelessly stuck, it is put there, if possible while nobody looks.

const NEAR := 0.6
const STUCK := 3.0
const STUCK_IN_VIEW := 12.0


func _enter() -> void:
	enemy.show_state(Enemy.State.RETURNING)


func _tick(_delta: float) -> Status:
	if enemy.walk_to(enemy.post(), NEAR, enemy.data.walk_speed):
		enemy.arrive_home()
		return SUCCESS
	if enemy.mover.stuck_for > STUCK:
		var tall := enemy.data.size.height
		var is_hidden := not enemy.director.is_in_view(enemy.global_position, tall) and not enemy.director.is_in_view(enemy.home(), tall)
		if is_hidden or enemy.mover.stuck_for > STUCK_IN_VIEW:
			enemy.go_home_at_once()
	return RUNNING

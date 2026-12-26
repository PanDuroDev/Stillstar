extends EnemyAction
## Ends a fight that is lost from sight or too far from home; fails while it goes on.


func _tick(_delta: float) -> Status:
	return RUNNING if enemy.gives_up() else FAILURE

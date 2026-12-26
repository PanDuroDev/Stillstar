extends EnemyAction
## Runs behind something that hides it from the one who shoots, and ducks there. Without any
## cover it runs from side to side.

const REACH := 11.0
const NEAR := 0.7
const STUCK := 0.8
const WEAVE_TIME := Vector2(0.5, 0.9)
const DUCK_TIME := 10.0

@export var shows: Enemy.State = Enemy.State.TAKING_COVER

var _place := Vector3.INF
var _way := Vector3.ZERO
var _weave_left: float = 0.0
var _is_hidden: bool = false


func _enter() -> void:
	enemy.show_state(shows)
	_is_hidden = false
	_weave_left = 0.0
	_way = enemy.away_from_threat().cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
	_place = enemy.mover.cover_from(enemy.threat(), REACH)


func _tick(delta: float) -> Status:
	if _is_hidden:
		return RUNNING
	if _place.is_finite():
		if enemy.walk_to(_place, NEAR, enemy.data.run_speed):
			_is_hidden = true
			enemy.stand()
			enemy.turn_to(enemy.threat())
			enemy.gesticulate(&"duck", DUCK_TIME)
		elif enemy.mover.stuck_for > STUCK:
			_place = Vector3.INF
		return RUNNING
	_weave_left -= delta
	if _weave_left <= 0.0:
		_weave_left = randf_range(WEAVE_TIME.x, WEAVE_TIME.y)
		_way = -_way
	enemy.go(_way, enemy.data.run_speed)
	return RUNNING

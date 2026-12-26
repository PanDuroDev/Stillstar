extends EnemyAction
## Goes to where somebody was last seen or heard, looks about, and tries a few places round it.

const PLACES := 3
const SPREAD := Vector2(3.0, 7.0)
const LOOK_TIME := 1.3
const NEAR := 1.2
const STUCK := 1.0
## Of the walk; one that searches does not stroll.
const HASTE := 1.4
const LONGEST := 18.0
## For the way to one place; what lies behind a long wall is not worth it.
const LONGEST_WAY := 7.0

var _place := Vector3.ZERO
var _tried: int = 0
var _look_left: float = 0.0
var _way_left: float = 0.0


func _enter() -> void:
	enemy.show_state(Enemy.State.SEARCHING)
	_place = enemy.senses.last_place
	_tried = 0
	_way_left = LONGEST
	_look_left = 0.0


func _exit() -> void:
	enemy.senses.has_trace = false


func _tick(delta: float) -> Status:
	if _look_left > 0.0:
		_look_left -= delta
		if _look_left > 0.0:
			return RUNNING
		_tried += 1
		if _tried >= PLACES or enemy.state_time > LONGEST:
			return SUCCESS
		var way := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
		_way_left = LONGEST_WAY
		_place = enemy.senses.last_place + way * randf_range(SPREAD.x, SPREAD.y)
	_way_left -= delta
	# What lies beyond the leash is only looked at from its edge.
	var is_at_edge := not enemy.is_within_leash(_place) and not enemy.is_within_leash(enemy.global_position + enemy.aim())
	if is_at_edge or _way_left <= 0.0 or enemy.walk_to(_place, NEAR, enemy.data.walk_speed * HASTE) or enemy.mover.stuck_for > STUCK:
		enemy.mover.stuck_for = 0.0
		enemy.stand()
		enemy.gesticulate(&"look_about", LOOK_TIME)
		_look_left = LOOK_TIME
	return RUNNING

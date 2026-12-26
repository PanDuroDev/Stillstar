extends EnemyAction
## A quick step in that is no attack, and out again. No warning shows, so it teaches the
## player to watch the ring and not the feet.

const IN_TIME := 0.4
const OUT_TIME := 0.55
const PACE := 0.8
const NEAREST := 2.5

var _is_ready: bool = false
var _since: float = 0.0


func _enter() -> void:
	_is_ready = false
	_since = 0.0


func _tick(delta: float) -> Status:
	enemy.show_state(Enemy.State.CIRCLING)
	enemy.face_player()
	_is_ready = _is_ready or enemy.keep_ring()
	if not _is_ready:
		return RUNNING
	_since += delta
	var is_in := _since < IN_TIME and enemy.distance() > NEAREST
	enemy.push(enemy.aim() * enemy.data.run_speed * (PACE if is_in else -PACE))
	return RUNNING if _since < IN_TIME + OUT_TIME else SUCCESS

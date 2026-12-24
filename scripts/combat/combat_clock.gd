class_name CombatClock
## The pace of everything except the player: a perfect dodge slows the enemies for a moment.

static var _slow_until: int = 0
static var _slow_scale: float = 1.0


static func slow_enemies(scale: float, seconds: float) -> void:
	_slow_scale = clampf(scale, 0.01, 1.0)
	_slow_until = Engine.get_physics_frames() + roundi(seconds * Engine.physics_ticks_per_second)


static func enemy_scale() -> float:
	return _slow_scale if Engine.get_physics_frames() < _slow_until else 1.0


static func reset() -> void:
	_slow_until = 0

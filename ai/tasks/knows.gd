extends BTCondition
## What an enemy knows, sees, or feels now.

enum What { SOMEBODY, TRACE, AWAY_FROM_POST, NEEDS_COVER, AFRAID, BLOW_COMES, NO_SIGHT, GUARDS_LEADER }

@export var what: What = What.SOMEBODY

var _enemy: Enemy


func _setup() -> void:
	_enemy = agent as Enemy


func _tick(_delta: float) -> Status:
	return SUCCESS if _holds() else FAILURE


func _holds() -> bool:
	match what:
		What.SOMEBODY:
			return _enemy.senses_somebody()
		What.TRACE:
			return _enemy.senses.has_trace
		What.AWAY_FROM_POST:
			return _enemy.is_away_from_post()
		What.NEEDS_COVER:
			return _enemy.needs_cover()
		What.AFRAID:
			return _enemy.is_afraid()
		What.BLOW_COMES:
			return _enemy.expects_blow()
		What.NO_SIGHT:
			return not _enemy.senses.sees and not _enemy.data.sees_through_cover
		What.GUARDS_LEADER:
			return _enemy.director.guarded_by(_enemy) != null
	return false

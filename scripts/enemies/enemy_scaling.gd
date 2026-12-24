class_name EnemyScaling
## The one place where rank and level become numbers:
##
##     value = the data's own value x the rank's scale x (1 + growth x (level - 1))
##
## Level 1 is the value in the file. The daze bar does not grow with the level, because the
## player fills it by fighting well and not by strength.

const HIGHEST_LEVEL := 30
const HEALTH_GROWTH := 0.12
const DAMAGE_GROWTH := 0.05


static func health(data: EnemyData, level: int) -> float:
	return data.health * data.rank.health_scale * _growth(HEALTH_GROWTH, level)


static func damage(data: EnemyData, attack: EnemyAttack, level: int) -> float:
	return attack.damage * data.rank.damage_scale * _growth(DAMAGE_GROWTH, level)


static func daze_limit(data: EnemyData) -> float:
	return data.daze_limit * data.rank.daze_scale


static func _growth(per_level: float, level: int) -> float:
	return 1.0 + per_level * (clampi(level, 1, HIGHEST_LEVEL) - 1)

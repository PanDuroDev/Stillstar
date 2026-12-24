class_name EnemyPatch
extends Node3D
## Ground that goes on hurting after a blow. It bites every half second for as long as the
## player stands in it, and a dodge passes through unharmed. EnemyDirector runs and reuses it.

const BITE_TIME := 0.5
const RINGS := 3

var enemy: Enemy
var attack: EnemyAttack

var _left: float = 0.0
var _bite_left: float = 0.0
var _paint := ShaderMaterial.new()
var _sheets: Array[MeshInstance3D] = []


func _init() -> void:
	_paint.shader = CombatEffects.GLOW
	_paint.set_shader_parameter(&"shape", CombatEffects.Shape.RING)
	_paint.set_shader_parameter(&"billboard", false)
	for _ring in range(RINGS):
		var sheet := MeshInstance3D.new()
		sheet.mesh = PlaneMesh.new()
		sheet.material_override = _paint
		sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(sheet)
		_sheets.append(sheet)


func begin(by_enemy: Enemy, by_attack: EnemyAttack, place: Vector3) -> void:
	enemy = by_enemy
	attack = by_attack
	global_position = place + Vector3.UP * 0.1
	_left = attack.lingers
	# The blow itself comes first.
	_bite_left = BITE_TIME
	_paint.set_shader_parameter(&"color", enemy.data.color())
	visible = true


func advance(delta: float, director: EnemyDirector) -> bool:
	_left -= delta
	_bite_left -= delta
	for index in range(RINGS):
		var share := fposmod(_left * 0.5 + float(index) / RINGS, 1.0)
		_sheets[index].scale = Vector3.ONE * attack.reach * (1.0 - share * 0.75)
		_sheets[index].set_instance_shader_parameter(&"fade", minf(_left, 1.0) * (0.9 - share * 0.6))
	if _bite_left <= 0.0:
		_bite_left += BITE_TIME
		# No perfect dodge can be won from ground that bites all the time.
		var is_safe := director.fighter != null and director.fighter.is_safe()
		if is_instance_valid(enemy) and director.player != null and not is_safe:
			var gap := director.player.global_position - global_position
			if absf(gap.y) < attack.height and Vector2(gap.x, gap.z).length() <= attack.reach:
				enemy.singe(attack.linger_damage, director.player.global_position + Vector3.UP * 0.3)
	return _left > 0.0

class_name EnemyPatch
extends Node3D
## Ground that goes on hurting after a blow. It bites every half second for as long as the
## player stands in it, and a dodge passes through unharmed. EnemyDirector runs and reuses it.

const BITE_TIME := 0.5
const QUIET := -60.0
## Flames rise from it this often.
const FLAME_GAP := 0.28

var enemy: Enemy
var attack: EnemyAttack

var _left: float = 0.0
var _bite_left: float = 0.0
var _voice := AudioStreamPlayer3D.new()
var _flame_left: float = 0.0
var _seed: float = 0.0
var _tone: EffectTone
var _sheet := MeshInstance3D.new()


func _init() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 2.0
	_sheet.mesh = box
	_sheet.material_override = EffectStage.ground_material(EffectStage.Ground.PATCH)
	_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sheet)
	_voice.bus = SoundBank.BUSES[SoundBank.Rank.ENEMY]
	_voice.unit_size = SoundBank.FULL_DISTANCE
	_voice.max_db = 0.0
	_voice.max_distance = 45.0
	add_child(_voice)


func begin(by_enemy: Enemy, by_attack: EnemyAttack, place: Vector3) -> void:
	enemy = by_enemy
	attack = by_attack
	global_position = place + Vector3.UP * 0.1
	_left = attack.lingers
	# The blow itself comes first.
	_bite_left = BITE_TIME
	_flame_left = FLAME_GAP
	_seed = randf() * 20.0
	_tone = enemy.data.tone()
	_tone.give(_sheet)
	var ground := GroundKind.below(self, place + Vector3.UP * 0.6, 3.0)
	var normal: Vector3 = ground["normal"] if not ground.is_empty() else Vector3.UP
	_sheet.global_transform = EffectStage.ground_place(place, normal, Vector3.FORWARD, attack.reach, 0.45 + attack.reach * 0.1)
	_show()
	visible = true
	var swing := enemy.data.swing_of(attack)
	if swing != null and not swing.linger_sound.is_empty():
		_voice.stream = AreaSound.load_loop(swing.linger_sound)
		_voice.volume_db = QUIET
		_voice.play(randf() * _voice.stream.get_length())


func advance(delta: float, director: EnemyDirector) -> bool:
	_left -= delta
	_bite_left -= delta
	# It comes up under the blast and dies away with its light.
	_voice.volume_db = maxf(linear_to_db(clampf(minf(_left, (attack.lingers - _left) * 4.0), 0.0001, 1.0)), QUIET)
	if _left <= 0.0:
		_voice.stop()
	_flame_left -= delta
	_show()
	if _flame_left <= 0.0 and _left > 0.6:
		_flame_left = FLAME_GAP
		var turn := randf() * TAU
		var place := Vector3(cos(turn), 0.0, sin(turn)) * sqrt(randf()) * attack.reach * 0.8
		CombatEffects.of(self).stage.puffs(global_position + place, Vector3.UP, _tone, 3, 1.6, 0.26, 0.6, 0.25)
	if _bite_left <= 0.0:
		_bite_left += BITE_TIME
		# No perfect dodge can be won from ground that bites all the time.
		var is_safe := director.fighter != null and director.fighter.is_safe()
		if is_instance_valid(enemy) and director.player != null and not is_safe:
			var gap := director.player.global_position - global_position
			if absf(gap.y) < attack.height and Vector2(gap.x, gap.z).length() <= attack.reach:
				enemy.singe(attack.linger_damage, director.player.global_position + Vector3.UP * 0.3)
	return _left > 0.0


func _show() -> void:
	_sheet.set_instance_shader_parameter(&"play", Vector4(attack.lingers - _left, _seed, 0.0, 0.0))
	_sheet.set_instance_shader_parameter(&"form", Vector4(clampf(_left / 0.8, 0.0, 1.0), 0.0, 0.0, 0.0))

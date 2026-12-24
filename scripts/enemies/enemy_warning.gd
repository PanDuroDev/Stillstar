class_name EnemyWarning
extends Node3D
## The sign that a blow is coming, the same for every enemy. Around its body a whole golden
## ring closes when the blow can be parried, and four broken red blades when it can only be
## dodged. The ground shows exactly the place that a blow from above, or one that can only be
## dodged, will strike.

const SIGN := preload("res://resources/shaders/effect_sign.gdshader")

static var _sign_paint: ShaderMaterial

var _ring: MeshInstance3D
var _area: MeshInstance3D
var _ring_size: float
## The measures drawn now: the kind, half the angle or width, the length, and the reach.
var _kind := EffectStage.Ground.CIRCLE


func _init(body_height: float) -> void:
	if _sign_paint == null:
		_sign_paint = ShaderMaterial.new()
		_sign_paint.shader = SIGN
		_sign_paint.render_priority = 6
	_ring_size = body_height / Damageable.USUAL_HEIGHT
	_ring = _sheet(QuadMesh.new(), _sign_paint)
	_ring.position = Vector3.UP * 1.1 * _ring_size
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 2.0
	_area = _sheet(box, EffectStage.ground_material(_kind))
	_area.top_level = true
	stop()


## `travel` is how far a lunge carries it in all, and `body` how much sooner a blow meets the
## player's body than its middle. `travelled` metres of the lunge lie behind it already.
func show_at(
	attack: EnemyAttack, time: float, from: Vector3, aim: Vector3, spot: Vector3,
	travel: float = 0.0, travelled: float = 0.0, body: float = 0.0
) -> void:
	var progress := clampf(time / maxf(attack.warning, 0.01), 0.0, 1.0)
	var is_parry := attack.parry_time > 0.0
	# Bright from the moment a parry works, or the aim is fixed.
	var is_near := time > attack.warning - (attack.parry_time if is_parry else attack.aim_fixed)
	var play := Vector4(progress, 0.0, 0.0, 1.0 if is_near else 0.0)
	var tone := EffectPalette.tone(&"parry" if is_parry else &"dodge")
	_ring.visible = not attack.is_help()
	_ring.scale = Vector3.ONE * 3.0 * _ring_size
	tone.give(_ring)
	_ring.set_instance_shader_parameter(&"play", play)
	_ring.set_instance_shader_parameter(&"form", Vector4(0.0 if is_parry else 1.0, 0.0, 0.0, 0.0))
	_area.visible = has_area(attack)
	if not _area.visible:
		return
	var kind := kind_of(attack)
	if kind != _kind:
		_kind = kind
		_area.material_override = EffectStage.ground_material(kind)
	var measures := measures_of(attack, travel, body)
	var middle := spot if attack.shape == EnemyAttack.Shape.SPOT else from - aim * travelled
	var normal := Vector3.UP
	var floor_ := GroundKind.below(self, middle + Vector3.UP * 0.6, 3.0)
	if not floor_.is_empty():
		middle.y = (floor_["position"] as Vector3).y
		normal = floor_["normal"]
	_area.global_transform = EffectStage.ground_place(middle, normal, aim, measures.z, 0.45 + measures.z * 0.1)
	tone.give(_area)
	_area.set_instance_shader_parameter(&"play", play)
	_area.set_instance_shader_parameter(&"form", measures)


func stop() -> void:
	_ring.visible = false
	_area.visible = false


## A blow that can be parried is answered at the body, so it needs no place on the ground.
static func has_area(attack: EnemyAttack) -> bool:
	match attack.shape:
		EnemyAttack.Shape.SPOT:
			return true
		EnemyAttack.Shape.FAN, EnemyAttack.Shape.LINE:
			return attack.parry_time <= 0.0
	return false


static func kind_of(attack: EnemyAttack) -> EffectStage.Ground:
	match attack.shape:
		EnemyAttack.Shape.LINE:
			return EffectStage.Ground.LANE
		EnemyAttack.Shape.FAN when attack.angle < 360.0:
			return EffectStage.Ground.SLICE
	return EffectStage.Ground.CIRCLE


## What effect_ground.gdshader draws: half the angle or half the width, the length, the
## reach, and the widest distance to a border.
static func measures_of(attack: EnemyAttack, travel: float, body: float) -> Vector4:
	match kind_of(attack):
		EffectStage.Ground.LANE:
			var length := attack.reach + travel + body
			return Vector4(attack.width * 0.5, length, maxf(length, attack.width * 0.5), minf(attack.width, length) * 0.5)
		EffectStage.Ground.SLICE:
			var half := deg_to_rad(attack.angle * 0.5)
			var reach := attack.reach + body
			var bend := sin(minf(half, PI * 0.5))
			return Vector4(half, 0.0, reach, reach * bend / (1.0 + bend))
	var wide := attack.reach + (body if attack.shape == EnemyAttack.Shape.FAN else 0.0)
	return Vector4(PI, 0.0, wide, wide)


## Metres from a place to the border of the drawn area, positive within it. `ahead` and
## `beside` are measured along the aim and across it. The shader holds the same rule.
static func inside(kind: EffectStage.Ground, measures: Vector4, beside: float, ahead: float) -> float:
	var away := Vector2(beside, ahead).length()
	match kind:
		EffectStage.Ground.LANE:
			return minf(measures.x - absf(beside), minf(ahead, measures.y - ahead))
		EffectStage.Ground.SLICE:
			var side := absf(atan2(beside, ahead))
			var gap := away
			if side > measures.x + PI * 0.5:
				gap = -away
			elif side > measures.x - PI * 0.5:
				gap = sin(measures.x - side) * away
			return minf(measures.z - away, gap)
	return measures.z - away


func _sheet(mesh: Mesh, paint: ShaderMaterial) -> MeshInstance3D:
	var sheet := MeshInstance3D.new()
	sheet.mesh = mesh
	sheet.material_override = paint
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sheet)
	return sheet

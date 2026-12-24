class_name EnemyWarning
extends Node3D
## The sign that a blow is coming, the same for every enemy: a ring that closes on its body,
## golden when the blow can be parried and red when it can only be dodged, and a circle on
## the ground that a blow will strike.

const PARRY_COLOR := Color(1.0, 0.5, 0.08)
const DODGE_COLOR := Color(1.0, 0.08, 0.06)

var _ring: MeshInstance3D
var _spot: MeshInstance3D


func _init(body_height: float) -> void:
	_ring = _sheet(QuadMesh.new(), true)
	_ring.position = Vector3.UP * 1.1 * body_height / Damageable.USUAL_HEIGHT
	_ring.set_meta(&"size", body_height / Damageable.USUAL_HEIGHT)
	_spot = _sheet(PlaneMesh.new(), false)
	_spot.top_level = true
	stop()


func show_at(attack: EnemyAttack, time: float, spot: Vector3) -> void:
	var progress := clampf(time / maxf(attack.warning, 0.01), 0.0, 1.0)
	var is_parry := attack.parry_time > 0.0
	_ring.visible = attack.shape != EnemyAttack.Shape.AID
	_ring.scale = Vector3.ONE * lerpf(3.0, 1.7, progress) * float(_ring.get_meta(&"size"))
	(_ring.material_override as ShaderMaterial).set_shader_parameter(&"color", PARRY_COLOR if is_parry else DODGE_COLOR)
	# Bright from the moment a parry works, or the aim is fixed.
	var is_near := time > attack.warning - (attack.parry_time if is_parry else attack.aim_fixed)
	_ring.set_instance_shader_parameter(&"fade", 1.0 if is_near else 0.35)
	_spot.visible = attack.shape == EnemyAttack.Shape.SPOT
	if _spot.visible:
		_spot.global_position = spot + Vector3.UP * 0.12
		_spot.scale = Vector3.ONE * attack.reach
		_spot.set_instance_shader_parameter(&"fade", 1.0 if is_near else 0.5)


func stop() -> void:
	_ring.visible = false
	_spot.visible = false


func _sheet(mesh: Mesh, is_billboard: bool) -> MeshInstance3D:
	var sheet := MeshInstance3D.new()
	sheet.mesh = mesh
	var glow := ShaderMaterial.new()
	glow.shader = CombatEffects.GLOW
	glow.set_shader_parameter(&"shape", CombatEffects.Shape.RING)
	glow.set_shader_parameter(&"color", DODGE_COLOR)
	glow.set_shader_parameter(&"billboard", is_billboard)
	sheet.material_override = glow
	add_child(sheet)
	return sheet

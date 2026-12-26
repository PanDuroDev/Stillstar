class_name TrainingSentinel
extends Enemy
## A hovering training machine to test weapons on. It minds its post until the player draws
## a weapon nearby or strikes it, then closes in and slams with a clear warning. Its numbers
## are in resources/enemies/training_sentinel.tres; here are its look and its repair.

## Struck, the white body turns violet, so that the bright marks of the blow stand out on it.
const HURT_TINT := Color(0.42, 0.2, 0.95)
const TOON := preload("res://resources/shaders/weapon_toon.gdshader")
const OUTLINE := preload("res://resources/shaders/anime_outline.gdshader")
const SHELL := Color(0.86, 0.87, 0.92)
const FRAME := Color(0.13, 0.12, 0.18)
## As in the data of its slam, for those who time themselves by it.
const WARNING_TIME := 0.85
const REPAIR_TIME := 6.0

var _sway: float = 0.0
var _parts: Array[MeshInstance3D] = []
var _eye: MeshInstance3D
var _halo: MeshInstance3D
var _fists: Array[Node3D] = []

@onready var _look: Node3D = $Look


func _ready() -> void:
	super()
	_build_look()


## A broken machine lies unseen for a while and then stands at its post again.
func lie_dead(_delta: float) -> void:
	if state_time >= REPAIR_TIME:
		start(_home)


# --- Look ---------------------------------------------------------------------


func _process(delta: float) -> void:
	_sway += delta * CombatClock.enemy_scale()
	var is_broken := state == State.BROKEN
	_look.visible = not is_broken
	if is_broken:
		return
	var turn := atan2(-_aim.x, -_aim.z)
	_look.rotation.y = lerp_angle(_look.rotation.y, turn, 1.0 - exp(-10.0 * delta))
	var is_open := state == State.OPEN
	var bob := sin(_sway * 2.2) * 0.05
	_look.position.y = lerpf(_look.position.y, -0.35 if is_open else bob, 1.0 - exp(-8.0 * delta))
	var lean := 0.0
	var lift := 0.0
	var reach := 0.0
	match state:
		State.WARNING:
			var wind := smoothstep(0.0, 0.7, state_time / attack.warning)
			lean = 0.22 * wind
			lift = 0.75 * wind
			reach = -0.25 * wind
		State.STRIKING, State.RECOVERING:
			var settle := smoothstep(0.5, attack.recovery, state_time) if state == State.RECOVERING else 0.0
			lean = lerpf(-0.45, 0.0, settle)
			lift = lerpf(-0.45, 0.0, settle)
			reach = lerpf(0.95, 0.0, settle)
		State.STAGGERED:
			lean = 0.35 * (1.0 - state_time / data.stagger_time)
		State.OPEN:
			lean = -0.3 + sin(_sway * 3.0) * 0.06
			lift = -0.3
	var weight := 1.0 - exp(-24.0 * delta)
	_look.rotation.x = lerpf(_look.rotation.x, lean, weight)
	for index in range(_fists.size()):
		var side := -1.0 if index == 0 else 1.0
		var rest := Vector3(side * 0.62, 0.85 + sin(_sway * 2.2 + side) * 0.04 + lift, -0.12 - reach)
		_fists[index].position = _fists[index].position.lerp(rest, weight)
	_halo.rotation.y += delta * (0.6 if not is_open else 4.0)
	_halo.rotation.z = 0.35 if is_open else 0.0
	var is_hostile := is_engaged()
	var machine := EffectPalette.tone(&"machine")
	var tone := EffectPalette.tone(&"daze").edge if is_open else machine.core if is_hostile else machine.edge
	var glow := _eye.material_override as ShaderMaterial
	glow.set_shader_parameter(&"tint", tone)
	(_halo.material_override as ShaderMaterial).set_shader_parameter(&"tint", tone)
	for part in _parts:
		part.set_instance_shader_parameter(&"flash", HURT_TINT * Color(1.0, 1.0, 1.0, hurt_glow * 0.75))


func _build_look() -> void:
	var body := SphereMesh.new()
	body.radius = 0.42
	body.height = 0.92
	_add_part(body, SHELL, Vector3(0.0, 0.95, 0.0))
	var belt := TorusMesh.new()
	belt.inner_radius = 0.36
	belt.outer_radius = 0.47
	_add_part(belt, FRAME, Vector3(0.0, 0.86, 0.0))
	var skirt := CylinderMesh.new()
	skirt.top_radius = 0.26
	skirt.bottom_radius = 0.05
	skirt.height = 0.42
	_add_part(skirt, FRAME, Vector3(0.0, 0.38, 0.0))
	var head := BoxMesh.new()
	head.size = Vector3(0.5, 0.3, 0.42)
	_add_part(head, SHELL, Vector3(0.0, 1.52, 0.0))
	var mask := BoxMesh.new()
	mask.size = Vector3(0.44, 0.2, 0.06)
	_add_part(mask, FRAME, Vector3(0.0, 1.52, -0.2))
	var eye := BoxMesh.new()
	eye.size = Vector3(0.32, 0.06, 0.05)
	_eye = _add_part(eye, Color.WHITE, Vector3(0.0, 1.53, -0.225), 1.8)
	for side: float in [-1.0, 1.0]:
		var ear := PrismMesh.new()
		ear.size = Vector3(0.12, 0.3, 0.08)
		_add_part(ear, FRAME, Vector3(side * 0.24, 1.78, 0.04))
		var fist := Node3D.new()
		_look.add_child(fist)
		fist.position = Vector3(side * 0.62, 0.85, -0.12)
		_fists.append(fist)
		var knuckles := BoxMesh.new()
		knuckles.size = Vector3(0.3, 0.3, 0.34)
		_add_part(knuckles, SHELL, Vector3.ZERO, 0.0, fist)
		var cuff := CylinderMesh.new()
		cuff.top_radius = 0.12
		cuff.bottom_radius = 0.17
		cuff.height = 0.16
		_add_part(cuff, FRAME, Vector3(0.0, 0.0, 0.24), 0.0, fist).rotation.x = PI / 2.0
	var ring := TorusMesh.new()
	ring.inner_radius = 0.4
	ring.outer_radius = 0.44
	ring.rings = 40
	ring.ring_segments = 6
	_halo = _add_part(ring, Color.WHITE, Vector3(0.0, 2.08, 0.0), 1.6)


func _add_part(
	mesh: PrimitiveMesh, color: Color, place: Vector3, glow: float = 0.0, parent: Node3D = null
) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = TOON
	material.set_shader_parameter(&"tint", color)
	material.set_shader_parameter(&"glow", glow)
	if glow <= 0.0:
		var outline := ShaderMaterial.new()
		outline.shader = OUTLINE
		outline.set_shader_parameter(&"outline_color", Color(0.05, 0.03, 0.08))
		material.next_pass = outline
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.position = place
	(parent if parent != null else _look).add_child(part)
	_parts.append(part)
	return part

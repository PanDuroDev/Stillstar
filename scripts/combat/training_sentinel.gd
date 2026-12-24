class_name TrainingSentinel
extends CharacterBody3D
## A hovering training machine to test weapons on. It minds its post until the player draws
## a weapon nearby or strikes it, then closes in and slams with a clear warning: a golden
## ring closes before the blow lands, and a melee hit during it turns the blow aside.

enum State { RESTING, CHASING, WARNING, SLAMMING, RECOVERING, STAGGERED, OPEN, BROKEN }

## Struck, the white body turns violet, so that the bright marks of the blow stand out on it.
const HURT_TINT := Color(0.42, 0.2, 0.95)
const TOON := preload("res://resources/shaders/weapon_toon.gdshader")
const OUTLINE := preload("res://resources/shaders/anime_outline.gdshader")
const PLAYER_GROUP := &"player"
const SHELL := Color(0.86, 0.87, 0.92)
const FRAME := Color(0.13, 0.12, 0.18)
const CALM := Color(0.25, 0.85, 1.0)
const ANGRY := Color(1.0, 0.24, 0.2)
const GOLD := Color(1.0, 0.8, 0.25)

const WARNING_TIME := 0.85
## The last part of the warning, when a melee hit turns the blow aside.
const PARRY_TIME := 0.38
const SLAM_TIME := 0.16
const RECOVERY_TIME := 1.3
const STAGGER_TIME := 0.4
const REPAIR_TIME := 6.0
const PARRY_DAZE := 45.0

@export var is_passive: bool = false
@export var notice_range: float = 13.0
@export var give_up_range: float = 26.0
@export var speed: float = 3.6
@export var attack_range: float = 2.1
@export var attack_reach: float = 2.7
@export var attack_damage: float = 14.0

## Only one machine attacks at a time, so a crowd stays readable.
static var _attacker: TrainingSentinel

var state := State.RESTING
var state_time: float = 0.0

var _home: Vector3
var _player: PlayerController
var _aim := Vector3.FORWARD
var _has_struck: bool = false
var _has_shaken: bool = false
var _stop_left: float = 0.0
var _flash: float = 0.0
var _rest_left: float = 0.0
var _clock: float = 0.0
var _parts: Array[MeshInstance3D] = []
var _eye: MeshInstance3D
var _halo: MeshInstance3D
var _fists: Array[Node3D] = []
var _warning_ring: MeshInstance3D
var _shape: CollisionShape3D

@onready var damageable: Damageable = $Damageable
@onready var _look: Node3D = $Look


func _ready() -> void:
	add_to_group(PlayerCombat.TARGET_GROUP)
	collision_layer = 4
	collision_mask = 1 | 4
	_shape = $CollisionShape3D
	_home = global_position
	_build_look()
	damageable.guard = _guard
	damageable.damaged.connect(_on_damaged)
	damageable.dazed.connect(_on_dazed)
	damageable.daze_ended.connect(func() -> void: _enter(State.CHASING))
	damageable.died.connect(_on_died)
	call_deferred("_settle")


## Stands on the ground below its marker, wherever the terrain is.
func _settle() -> void:
	var query := PhysicsRayQueryParameters3D.create(
		_home + Vector3.UP * 60.0, _home + Vector3.DOWN * 200.0, 1
	)
	var found := get_world_3d().direct_space_state.intersect_ray(query)
	if not found.is_empty():
		global_position = found["position"] + Vector3.UP * 0.1
	_home = global_position


func is_weak_point(point: Vector3) -> bool:
	return point.y - global_position.y > 1.28


func can_be_parried() -> bool:
	return state == State.WARNING and state_time > WARNING_TIME - PARRY_TIME


func _guard(hit: CombatHit) -> bool:
	if not hit.is_melee or not can_be_parried():
		return false
	_flash = 1.0
	velocity = hit.knockback * 3.0
	_enter(State.STAGGERED)
	damageable.add_daze(PARRY_DAZE)
	var fighter := hit.source.get_node_or_null(^"Combat") as PlayerCombat
	if fighter != null:
		fighter.reward_parry(hit.point)
	return true


func _on_damaged(hit: CombatHit, amount: float) -> void:
	_flash = 1.0
	_stop_left = maxf(_stop_left, hit.hit_stop)
	_rest_left = 0.0
	var is_big := hit.is_weak_point or damageable.is_dazed() or hit.impact > 1
	var tone := GOLD if hit.is_weak_point else Color.WHITE
	CombatEffects.of(self).number(global_position + Vector3.UP * 1.7, amount, tone, is_big)
	velocity += hit.knockback * 2.0
	if state == State.OPEN or not damageable.is_alive():
		return
	var is_attacking := state == State.WARNING or state == State.SLAMMING
	if hit.impact >= 2 or (hit.impact >= 1 and not is_attacking):
		_enter(State.STAGGERED)
	elif state == State.RESTING:
		_enter(State.CHASING)


func _on_dazed() -> void:
	_enter(State.OPEN)
	var point := global_position + Vector3.UP * 1.2
	CombatEffects.of(self).flash(CombatEffects.Shape.RING, point, GOLD, 0.5, 4.2, 0.4)
	CombatEffects.of(self).play_sound(&"daze", point)


func _on_died() -> void:
	_enter(State.BROKEN)
	_shape.set_deferred(&"disabled", true)
	var point := global_position + Vector3.UP
	var effects := CombatEffects.of(self)
	effects.impact(point, Vector3.UP, CALM, 2.2)
	effects.play_sound(&"break", point)


func _enter(next: State) -> void:
	if _attacker == self and next != State.WARNING and next != State.SLAMMING:
		_attacker = null
	if _warning_ring != null:
		_warning_ring.visible = next == State.WARNING
	state = next
	state_time = 0.0


func _exit_tree() -> void:
	if _attacker == self:
		_attacker = null


func _find_player() -> PlayerController:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(PLAYER_GROUP) as PlayerController
	return _player


func _physics_process(delta: float) -> void:
	delta *= CombatClock.enemy_scale()
	_flash = move_toward(_flash, 0.0, delta * 7.0)
	if _stop_left > 0.0:
		_stop_left -= delta
		return
	state_time += delta
	_clock += delta
	var push := Vector3.ZERO
	match state:
		State.RESTING:
			push = _rest(delta)
		State.CHASING:
			push = _chase()
		State.WARNING:
			if state_time >= WARNING_TIME:
				_has_struck = false
				_has_shaken = false
				_enter(State.SLAMMING)
			elif state_time < WARNING_TIME - 0.2:
				_turn_to_player()
		State.SLAMMING:
			push = _aim * 7.0
			_slam()
			if state_time >= SLAM_TIME:
				_enter(State.RECOVERING)
		State.RECOVERING:
			if state_time >= RECOVERY_TIME:
				_enter(State.CHASING)
		State.STAGGERED:
			if state_time >= STAGGER_TIME:
				_enter(State.CHASING)
		State.BROKEN:
			if state_time >= REPAIR_TIME:
				_repair()
	_move(push, delta)


func _rest(_delta: float) -> Vector3:
	var back := _home - global_position
	back.y = 0.0
	var player := _find_player()
	if player != null and not is_passive:
		var fighter := player.get_node_or_null(^"Combat") as PlayerCombat
		var is_armed := fighter != null and fighter.weapon != null
		if is_armed and player.global_position.distance_to(global_position) < notice_range:
			_enter(State.CHASING)
	if back.length() < 0.4:
		return Vector3.ZERO
	_aim = back.normalized()
	return _aim * speed * 0.6


func _chase() -> Vector3:
	var player := _find_player()
	var life := Damageable.of(player) if player != null else null
	if is_passive or life == null or not life.is_alive():
		_enter(State.RESTING)
		return Vector3.ZERO
	var gap := player.global_position - global_position
	if gap.length() > give_up_range or global_position.distance_to(_home) > give_up_range * 1.5:
		_enter(State.RESTING)
		damageable.restore()
		return Vector3.ZERO
	_turn_to_player()
	gap.y = 0.0
	var is_turn_free := not is_instance_valid(_attacker)
	if gap.length() <= attack_range and is_turn_free:
		_attacker = self
		_enter(State.WARNING)
		CombatEffects.of(self).play_sound(&"warning", global_position + Vector3.UP)
		return Vector3.ZERO
	# Those who wait keep a step away and circle.
	var room := attack_range * 0.8 if is_turn_free else attack_range + 2.0
	if gap.length() > room:
		return _aim * speed
	return _aim.cross(Vector3.UP) * speed * 0.35


func _turn_to_player() -> void:
	var player := _find_player()
	if player == null:
		return
	var gap := player.global_position - global_position
	gap.y = 0.0
	if gap.length_squared() > 0.01:
		_aim = gap.normalized()


func _slam() -> void:
	var player := _find_player()
	if _has_struck or player == null:
		return
	var gap := player.global_position - global_position
	if not _has_shaken:
		_has_shaken = true
		# The ground carries the blow even to a player it misses.
		var rig := player.get_node_or_null(^"CameraRig") as ThirdPersonCameraRig
		if rig != null:
			rig.motion.shake_from(global_position, player.global_position, 0.4)
	var height := absf(gap.y)
	gap.y = 0.0
	if gap.length() > attack_reach or height > 1.4 or _aim.dot(gap.normalized()) < 0.35:
		return
	_has_struck = true
	var hit := CombatHit.new()
	hit.damage = attack_damage
	hit.source = self
	hit.knockback = _aim * 6.0
	hit.point = player.global_position + Vector3.UP
	hit.sweep = _aim
	var life := Damageable.of(player)
	if life != null and life.take(hit) == Damageable.Result.LANDED:
		CombatEffects.of(self).impact(hit.point, _aim, ANGRY, 0.9)


func _move(push: Vector3, delta: float) -> void:
	if state == State.BROKEN:
		return
	var level := Vector3(velocity.x, 0.0, velocity.z).move_toward(push, 24.0 * delta)
	velocity = Vector3(level.x, velocity.y - 18.0 * delta, level.z)
	if is_on_floor():
		velocity.y = maxf(velocity.y, -1.0)
	# move_and_slide always uses the full tick, so a slowed machine moves with less speed.
	var scale := CombatClock.enemy_scale()
	velocity *= scale
	move_and_slide()
	velocity /= scale


func _repair() -> void:
	global_position = _home
	velocity = Vector3.ZERO
	damageable.restore()
	_shape.set_deferred(&"disabled", false)
	_enter(State.RESTING)


# --- Look ---------------------------------------------------------------------


func _process(delta: float) -> void:
	var is_broken := state == State.BROKEN
	_look.visible = not is_broken
	if is_broken:
		return
	var turn := atan2(-_aim.x, -_aim.z)
	_look.rotation.y = lerp_angle(_look.rotation.y, turn, 1.0 - exp(-10.0 * delta))
	var is_open := state == State.OPEN
	var bob := sin(_clock * 2.2) * 0.05
	_look.position.y = lerpf(_look.position.y, -0.35 if is_open else bob, 1.0 - exp(-8.0 * delta))
	var lean := 0.0
	var lift := 0.0
	var reach := 0.0
	match state:
		State.WARNING:
			var wind := smoothstep(0.0, 0.7, state_time / WARNING_TIME)
			lean = 0.22 * wind
			lift = 0.75 * wind
			reach = -0.25 * wind
		State.SLAMMING, State.RECOVERING:
			var settle := smoothstep(0.5, RECOVERY_TIME, state_time) if state == State.RECOVERING else 0.0
			lean = lerpf(-0.45, 0.0, settle)
			lift = lerpf(-0.45, 0.0, settle)
			reach = lerpf(0.95, 0.0, settle)
		State.STAGGERED:
			lean = 0.35 * (1.0 - state_time / STAGGER_TIME)
		State.OPEN:
			lean = -0.3 + sin(_clock * 3.0) * 0.06
			lift = -0.3
	var weight := 1.0 - exp(-24.0 * delta)
	_look.rotation.x = lerpf(_look.rotation.x, lean, weight)
	for index in range(_fists.size()):
		var side := -1.0 if index == 0 else 1.0
		var rest := Vector3(side * 0.62, 0.85 + sin(_clock * 2.2 + side) * 0.04 + lift, -0.12 - reach)
		_fists[index].position = _fists[index].position.lerp(rest, weight)
	_halo.rotation.y += delta * (0.6 if not is_open else 4.0)
	_halo.rotation.z = 0.35 if is_open else 0.0
	var is_hostile := state != State.RESTING
	var tone := GOLD if is_open else (ANGRY if is_hostile else CALM)
	var glow := _eye.material_override as ShaderMaterial
	glow.set_shader_parameter(&"tint", tone)
	(_halo.material_override as ShaderMaterial).set_shader_parameter(&"tint", tone)
	for part in _parts:
		part.set_instance_shader_parameter(&"flash", HURT_TINT * Color(1.0, 1.0, 1.0, _flash * 0.75))
	if state == State.WARNING:
		_show_warning()


## A golden ring closes on the machine; it is bright while the blow can be turned aside.
func _show_warning() -> void:
	var progress := clampf(state_time / WARNING_TIME, 0.0, 1.0)
	_warning_ring.scale = Vector3.ONE * lerpf(3.0, 1.7, progress)
	_warning_ring.set_instance_shader_parameter(&"fade", 1.0 if can_be_parried() else 0.35)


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

	_warning_ring = MeshInstance3D.new()
	_warning_ring.mesh = QuadMesh.new()
	var glow := ShaderMaterial.new()
	glow.shader = CombatEffects.GLOW
	glow.set_shader_parameter(&"shape", CombatEffects.Shape.RING)
	glow.set_shader_parameter(&"color", Color(1.0, 0.5, 0.08))
	_warning_ring.material_override = glow
	_warning_ring.position = Vector3(0.0, 1.1, 0.0)
	_warning_ring.visible = false
	add_child(_warning_ring)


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

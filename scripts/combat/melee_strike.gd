class_name MeleeStrike
extends Node
## Performs one melee attack at a time: moves the body along the clip's own path, bends that
## path to reach the target, and cuts whatever the blade passes through.

signal landed(hit: CombatHit, result: Damageable.Result)

const TARGET_MASK := 4
## Blade positions checked in each physics tick.
const SUBSTEPS := 4
const FRAME_RATE := AttackData.FRAME_RATE
const MAXIMUM_CHARGE_TIME := 0.9
const CHARGED_DAMAGE := 1.8
const KEEP_AWAY := 0.55

var attack: AttackData
var weapon: WeaponData
var frame: float = 0.0
var charge: float = 0.0
## Set by the caller while the attack button stays down.
var is_held: bool = false

var _body: PlayerController
var _animator: PlayerAnimator
var _skeleton: Skeleton3D
var _animation: Animation
var _blade: ClipSampler
var _trail: SlashTrail
var _shape := CapsuleShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _direction := Vector3.FORWARD
var _target: Node3D
var _damage_scale: float = 1.0
var _stop_left: float = 0.0
var _cut: int = -1
var _already_cut: Array[Object] = []
var _last_tip := Vector3.INF
var _assist: float = 0.0


func setup(body: PlayerController, animator: PlayerAnimator, skeleton: Skeleton3D) -> void:
	_body = body
	_animator = animator
	_skeleton = skeleton
	_query.collision_mask = TARGET_MASK
	_query.shape = _shape


func is_active() -> bool:
	return attack != null


func is_cutting() -> bool:
	return attack != null and attack.cut_index_at(frame) >= 0


func can_chain() -> bool:
	return attack != null and frame >= attack.chain_frame


func begin(
	new_weapon: WeaponData, new_attack: AttackData, direction: Vector3, target: Node3D,
	damage_scale: float = 1.0
) -> void:
	# The next part of a combo simply lets the same clip run on.
	var runs_on := (
		attack != null and attack.clip == new_attack.clip and frame <= new_attack.start_frame + 1.0
		and new_attack.start_frame > attack.start_frame
	)
	if not runs_on:
		frame = new_attack.start_frame
	_close_trail()
	attack = new_attack
	weapon = new_weapon
	_animation = _animator.clip(attack.clip)
	_blade = ClipSampler.new(_animation, _skeleton, PoseOverlay.WEAPON)
	_direction = direction.normalized() if direction.length_squared() > 0.001 else _body.facing_direction()
	_target = target
	_damage_scale = damage_scale
	charge = 0.0
	_cut = -1
	_stop_left = 0.0
	_last_tip = Vector3.INF
	_plan_reach()
	_animator.play_action(attack.clip, frame / FRAME_RATE, attack.speed)
	_animator.set_action_pace(1.0)


func cancel() -> void:
	_close_trail()
	attack = null


## Extra speed towards the target, so the blade meets it instead of the air before it.
func _plan_reach() -> void:
	_assist = 0.0
	if not is_instance_valid(_target):
		return
	var gap := _target.global_position - _body.global_position
	gap.y = 0.0
	if gap.length() > 0.05:
		_direction = gap.normalized()
	var strike := attack.cuts[0].x
	var travelled := (_travel(strike) - _travel(frame)).z
	var wanted := gap.length() - weapon.blade_end * 0.8 - KEEP_AWAY
	_assist = clampf(wanted - travelled, -travelled, attack.reach_assist)
	_assist /= maxf(strike - frame, 1.0)


func _travel(at_frame: float) -> Vector3:
	return ClipSampler.travel_at(_animation, at_frame / FRAME_RATE)


## Runs the attack for one physics tick. Returns false once it is over.
func advance(delta: float) -> bool:
	if attack == null:
		return false
	if _stop_left > 0.0:
		_stop_left -= delta
		_animator.set_action_pace(0.02)
		_body.drive(Vector3.ZERO, _direction)
		return true
	var is_charging := (
		is_held and attack.charge_frame >= 0.0 and frame >= attack.charge_frame
		and frame < attack.cuts[0].x and charge < 1.0
	)
	if is_charging:
		charge = minf(charge + delta / MAXIMUM_CHARGE_TIME, 1.0)
		_animator.set_action_pace(0.02)
		_body.drive(Vector3.ZERO, _direction)
		return true
	_animator.set_action_pace(1.0)
	var before := frame
	frame = minf(frame + delta * FRAME_RATE * attack.speed, attack.end_frame)
	_animator.sync_action(frame / FRAME_RATE)

	var step := _travel(frame) - _travel(before)
	if before < attack.cuts[0].x:
		step.z += _assist * (minf(frame, attack.cuts[0].x) - before)
	var turned := Basis(Vector3.UP, atan2(_direction.x, _direction.z))
	_body.drive(turned * step / delta, _direction)

	_swing(before, delta)
	if frame >= attack.end_frame:
		cancel()
		return false
	return true


func _swing(before: float, delta: float) -> void:
	for substep in range(1, SUBSTEPS + 1):
		var at := lerpf(before, frame, float(substep) / SUBSTEPS)
		var cut := attack.cut_index_at(at)
		if cut != _cut:
			_cut = cut
			_already_cut.clear()
			_last_tip = Vector3.INF
			_close_trail()
			if cut >= 0:
				_open_trail()
		if cut < 0:
			continue
		var held := _skeleton.global_transform * _blade.at(at / FRAME_RATE)
		var inner := held * Vector3(0.0, weapon.blade_start, 0.0)
		var tip := held * Vector3(0.0, weapon.blade_end, 0.0)
		if _trail != null:
			_trail.add_blade(inner, tip, delta * (1.0 - float(substep) / SUBSTEPS))
		if _stop_left <= 0.0:
			_cut_through(inner, tip, cut)
		_last_tip = tip
	if _trail != null:
		_trail.advance(delta)


func _cut_through(inner: Vector3, tip: Vector3, cut: int) -> void:
	var along := inner.direction_to(tip)
	_shape.radius = weapon.blade_radius
	_shape.height = inner.distance_to(tip) + weapon.blade_radius * 2.0
	_query.transform = Transform3D(Basis(Quaternion(Vector3.UP, along)), (inner + tip) * 0.5)
	for found in _body.get_world_3d().direct_space_state.intersect_shape(_query, 8):
		var struck := found["collider"] as Node3D
		var damageable := Damageable.of(struck)
		if damageable == null or not damageable.is_alive() or struck in _already_cut:
			continue
		_already_cut.append(struck)
		_strike(struck, damageable, cut, inner, tip)


func _strike(struck: Node3D, damageable: Damageable, cut: int, inner: Vector3, tip: Vector3) -> void:
	var hit := CombatHit.new()
	hit.source = _body
	hit.is_melee = true
	hit.damage = attack.damage[cut] * _damage_scale * lerpf(1.0, CHARGED_DAMAGE, charge)
	hit.daze = attack.daze[cut] * _damage_scale * lerpf(1.0, CHARGED_DAMAGE, charge)
	hit.impact = attack.impact
	hit.hit_stop = attack.hit_stop
	var middle := struck.global_position + Vector3.UP
	hit.point = Geometry3D.get_closest_point_to_segment(middle, inner, tip).lerp(middle, 0.4)
	var sweep := tip - _last_tip if _last_tip.is_finite() else _direction
	hit.sweep = sweep.normalized() if sweep.length_squared() > 1e-6 else _direction
	# Only the last cut throws the target, or the cuts after the first would miss it.
	var is_last := cut == attack.cuts.size() - 1
	hit.knockback = _direction * (attack.knockback if is_last else 0.3)
	var result := damageable.take(hit)
	if result == Damageable.Result.LANDED:
		_stop_left = maxf(_stop_left, attack.hit_stop)
	landed.emit(hit, result)


func _open_trail() -> void:
	_trail = SlashTrail.new(weapon.trail_color)
	add_child(_trail)
	_trail.global_transform = Transform3D.IDENTITY


func _close_trail() -> void:
	if _trail != null:
		_trail.close()
		_trail = null

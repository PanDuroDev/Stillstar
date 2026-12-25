class_name MeleeStrike
extends Node
## Performs one melee attack at a time: moves the body along the clip's own path, bends that
## path to reach the target, and cuts whatever the blade passes through.

signal landed(hit: CombatHit, result: Damageable.Result)
signal cut_began(cut: int)
## The blade shook the ground; power is 0 to 1.
signal slammed(point: Vector3, power: float)
## The blade met a breakable stone; `sweep` is the way it moved.
signal stone_struck(stone: Node3D, point: Vector3, normal: Vector3, sweep: Vector3, damage: float)
## `shape` tells which trunk of the body was cut.
signal tree_struck(
	body: CollisionObject3D, shape: int, point: Vector3, normal: Vector3, sweep: Vector3, damage: float
)

const TARGET_MASK := 4
const WORLD_MASK := 1
## A cut also sweeps low stones: this wide around the ground below the blade's end.
const LOW_SWEEP := 0.5
const STONE_STOP := 0.04
## The small cuts before the last one stop the picture only for this share of the time.
const EARLY_STOP := 0.3
## Blade positions checked in each physics tick.
const SUBSTEPS := 4
const FRAME_RATE := AttackData.FRAME_RATE
const MAXIMUM_CHARGE_TIME := 0.9
const CHARGED_DAMAGE := 1.8
const KEEP_AWAY := 0.55
const FALL_SPEED := 30.0
const FALL_ACCELERATION := 110.0
const FALL_REACH := 7.0
## A fall from this height or more strikes hardest.
const HIGHEST_FALL := 10.0
const FALL_DAMAGE := 1.8
## Attacks in the air stay this far above the feet of their target.
const AIR_CLEARANCE := 0.45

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
var _cut_trees: Array[Vector3] = []
var _last_tip := Vector3.INF
var _assist: float = 0.0
## How much longer or shorter a lunge is than its clip.
var _stretch: float = 1.0
var _is_in_air: bool = false
var _is_charging: bool = false
var _fall_speed: float = 0.0
var _fall_from: float = 0.0
var _has_slammed: bool = false
var _sphere := SphereShape3D.new()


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


func is_charging() -> bool:
	return attack != null and _is_charging


## A hit stop holds the picture.
func is_stopped() -> bool:
	return attack != null and _stop_left > 0.0


## Where the blade is now, a little beyond its middle.
func blade_middle() -> Vector3:
	var held := _skeleton.global_transform * _blade.at(frame / FRAME_RATE)
	return held * Vector3(0.0, lerpf(weapon.blade_start, weapon.blade_end, 0.6), 0.0)


## The blade's grips and tips over one cut in world space, without the slow ends of the swing.
func cut_path(cut: int) -> Array[PackedVector3Array]:
	var grips := PackedVector3Array()
	var tips := PackedVector3Array()
	var turned := Basis(Vector3.UP, atan2(_direction.x, _direction.z))
	for at in range(floori(attack.cuts[cut].x), ceili(attack.cuts[cut].y) + 1):
		var held := _blade.at(at / FRAME_RATE)
		var place := Transform3D(turned, _skeleton.global_position + turned * (_travel(at) - _travel(frame)))
		grips.append(place * held.origin)
		tips.append(place * (held * Vector3(0.0, weapon.blade_end, 0.0)))
	var fastest := 0.0
	for index in range(1, tips.size()):
		fastest = maxf(fastest, tips[index].distance_to(tips[index - 1]))
	while tips.size() > 4 and tips[1].distance_to(tips[0]) < fastest * 0.4:
		tips.remove_at(0)
		grips.remove_at(0)
	while tips.size() > 4 and tips[-1].distance_to(tips[-2]) < fastest * 0.25:
		tips.remove_at(tips.size() - 1)
		grips.remove_at(grips.size() - 1)
	return [grips, tips]


func can_chain() -> bool:
	return attack != null and frame >= attack.chain_frame


func begin(
	new_weapon: WeaponData, new_attack: AttackData, direction: Vector3, target: Node3D,
	damage_scale: float = 1.0, is_in_air: bool = false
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
	_blade = ClipSampler.new(_animation, _skeleton, attack.limb if weapon.is_bare else PoseOverlay.WEAPON)
	_direction = direction.normalized() if direction.length_squared() > 0.001 else _body.facing_direction()
	_target = target
	_damage_scale = damage_scale
	charge = 0.0
	_cut = -1
	_stop_left = 0.0
	_last_tip = Vector3.INF
	_is_in_air = is_in_air
	_is_charging = false
	_has_slammed = false
	_fall_speed = 0.0
	_fall_from = _body.global_position.y
	_plan_reach()
	_animator.play_action(attack.clip, frame / FRAME_RATE, attack.speed)
	_animator.set_action_pace(1.0)


func cancel() -> void:
	_close_trail()
	attack = null


## Extra speed towards the target, so the blade meets it instead of the air before it.
func _plan_reach() -> void:
	_assist = 0.0
	_stretch = 1.0
	if not is_instance_valid(_target):
		return
	var gap := _target.global_position - _body.global_position
	gap.y = 0.0
	if gap.length() > 0.05:
		_direction = gap.normalized()
	# A lunge arrives while the blade passes the front, a common step before it does.
	var strike := (attack.cuts[0].x + attack.cuts[0].y) * 0.5 if attack.lunges else attack.cuts[0].x
	var travelled := (_travel(strike) - _travel(frame)).z
	var wanted := gap.length() - weapon.reach() - KEEP_AWAY
	if attack.lunges:
		if travelled > 0.1:
			_stretch = clampf(wanted, 0.0, travelled + attack.reach_assist) / travelled
		return
	_assist = clampf(wanted - travelled, -travelled, attack.reach_assist)
	_assist /= maxf(strike - frame, 1.0)


## What a lunge travels after its first cut must not carry it through the target.
func _is_near_target() -> bool:
	if not is_instance_valid(_target):
		return false
	var gap := _target.global_position - _body.global_position
	return Vector2(gap.x, gap.z).length() < weapon.reach() + KEEP_AWAY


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
	if _is_in_air and _body.is_on_floor():
		_is_in_air = false
	if _is_in_air and attack.fall_frame >= 0.0 and frame >= attack.fall_frame:
		_fall(delta)
		return true
	_is_charging = (
		is_held and attack.charge_frame >= 0.0 and frame >= attack.charge_frame
		and frame < attack.cuts[0].x and charge < 1.0
	)
	if _is_charging:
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
	if attack.lunges:
		if before < attack.cuts[0].y:
			step.z *= _stretch
		elif step.z > 0.0 and _is_near_target():
			step.z = 0.0
	var turned := Basis(Vector3.UP, atan2(_direction.x, _direction.z))
	_body.drive(turned * step / delta, _direction, _hover() if _is_in_air else NAN)

	_swing(before, delta)
	if attack != null and not _has_slammed and attack.slam_frame >= 0.0 and frame >= attack.slam_frame:
		_slam()
	if frame >= attack.end_frame:
		cancel()
		return false
	return true


## Vertical speed of an attack in the air: level with the target by the time of the cut.
func _hover() -> float:
	if attack.fall_frame >= 0.0:
		return 1.5
	var left := (attack.cuts[0].x - frame) / FRAME_RATE / attack.speed
	if left <= 0.0:
		return -0.4 if frame <= attack.chain_frame else -2.5
	if not is_instance_valid(_target):
		return 0.5
	var wanted := _target.global_position.y + AIR_CLEARANCE - _body.global_position.y
	return clampf(wanted / maxf(left, 0.05), -9.0, 3.0)


func _fall(delta: float) -> void:
	_fall_speed = minf(_fall_speed + FALL_ACCELERATION * delta, FALL_SPEED)
	_animator.set_action_pace(0.02)
	var drift := Vector3.ZERO
	if is_instance_valid(_target):
		var gap := _target.global_position - _body.global_position
		gap.y = 0.0
		if gap.length() > weapon.blade_end:
			_direction = gap.normalized()
			drift = _direction * FALL_REACH
	_body.drive(drift, _direction, -_fall_speed)


## The ground around the blade's end carries the blow to everyone near it.
func _slam() -> void:
	_has_slammed = true
	var cut := maxi(attack.cut_index_at(attack.slam_frame), 0)
	var power := 0.35 * attack.power + 0.3 * charge
	if attack.fall_frame >= 0.0:
		power = lerpf(0.5, 1.0, _fallen())
	var point := _body.global_position + _direction * weapon.blade_end * 0.95
	slammed.emit(point, clampf(power, 0.0, 1.0))
	if attack.slam_radius <= 0.0:
		return
	_sphere.radius = attack.slam_radius
	_query.shape = _sphere
	_query.transform = Transform3D(Basis.IDENTITY, point + Vector3.UP * 0.6)
	var struck_ones := _body.get_world_3d().direct_space_state.intersect_shape(_query, 16)
	_query.shape = _shape
	for found in struck_ones:
		var struck := found["collider"] as Node3D
		var damageable := Damageable.of(struck)
		if damageable == null or not damageable.is_alive() or struck in _already_cut:
			continue
		_already_cut.append(struck)
		_strike(struck, damageable, cut, point, struck.global_position + Vector3.UP)
	_strike_stones(_sphere, _query.transform, cut, Vector3.DOWN)


func _fallen() -> float:
	return clampf((_fall_from - _body.global_position.y) / HIGHEST_FALL, 0.0, 1.0)


func _swing(before: float, delta: float) -> void:
	for substep in range(1, SUBSTEPS + 1):
		var at := lerpf(before, frame, float(substep) / SUBSTEPS)
		var cut := attack.cut_index_at(at)
		if cut != _cut:
			_cut = cut
			_already_cut.clear()
			_cut_trees.clear()
			_last_tip = Vector3.INF
			_close_trail()
			if cut >= 0:
				_open_trail()
				cut_began.emit(cut)
		if cut < 0:
			continue
		var held := _skeleton.global_transform * _blade.at(at / FRAME_RATE)
		var inner := held * Vector3(0.0, weapon.blade_start, 0.0)
		var tip := held * Vector3(0.0, weapon.blade_end, 0.0)
		if _trail != null and substep == SUBSTEPS:
			_trail.add_blade(inner, tip)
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
	var sweep := (tip - _last_tip).normalized() if _last_tip.is_finite() else _direction
	_strike_stones(_shape, _query.transform, cut, sweep)
	var low := Vector3(tip.x, _body.global_position.y + LOW_SWEEP * 0.6, tip.z)
	if tip.y - low.y < 1.6:
		_sphere.radius = LOW_SWEEP
		_strike_stones(_sphere, Transform3D(Basis.IDENTITY, low), cut, sweep)


## Stones stand in the world's own layer, among the ground and the trees.
func _strike_stones(shape: Shape3D, place: Transform3D, cut: int, sweep: Vector3) -> void:
	if weapon.is_bare:
		return
	_query.shape = shape
	_query.transform = place
	_query.collision_mask = WORLD_MASK
	var space := _body.get_world_3d().direct_space_state
	var found := space.intersect_shape(_query, 16)
	_query.shape = _shape
	_query.collision_mask = TARGET_MASK
	for one in found:
		var stone := one["collider"] as Node3D
		if TreeFeller.is_tree(stone):
			_strike_tree(stone as CollisionObject3D, one["shape"], place.origin, cut, sweep)
			continue
		if stone in _already_cut or not StoneBreaker.is_stone(stone):
			continue
		_already_cut.append(stone)
		var chest := _body.global_position + Vector3.UP
		var point := place.origin
		var normal := (chest - point).normalized()
		# The face towards the player is where the blow is seen.
		for end: Vector3 in [place.origin, stone.global_position]:
			var ray := PhysicsRayQueryParameters3D.create(
				chest, chest + (end - chest) * 1.3, WORLD_MASK, [_body.get_rid()]
			)
			var met := space.intersect_ray(ray)
			if not met.is_empty() and met["collider"] == stone:
				point = met["position"]
				normal = met["normal"]
				break
		_stop_left = maxf(_stop_left, STONE_STOP)
		stone_struck.emit(stone, point, normal, sweep, _damage_of(cut))


func _strike_tree(body: CollisionObject3D, shape: int, blade: Vector3, cut: int, sweep: Vector3) -> void:
	var foot := TreeFeller.foot_of(body, shape)
	if foot in _cut_trees:
		return
	_cut_trees.append(foot)
	var normal := _body.global_position - foot
	normal.y = 0.0
	normal = normal.normalized() if normal.length_squared() > 0.001 else -_direction
	var height := clampf(blade.y - foot.y, 0.4, 1.7)
	_stop_left = maxf(_stop_left, STONE_STOP)
	tree_struck.emit(body, shape, foot + Vector3.UP * height + normal * 0.3, normal, sweep, _damage_of(cut))


func _damage_of(cut: int) -> float:
	return attack.damage[cut] * _damage_scale * lerpf(1.0, CHARGED_DAMAGE, charge)


func _strike(struck: Node3D, damageable: Damageable, cut: int, inner: Vector3, tip: Vector3) -> void:
	var hit := CombatHit.new()
	hit.source = _body
	hit.is_melee = true
	hit.kind = weapon.damage_kind
	hit.damage = attack.damage[cut] * _damage_scale * lerpf(1.0, CHARGED_DAMAGE, charge)
	hit.daze = attack.daze[cut] * _damage_scale * lerpf(1.0, CHARGED_DAMAGE, charge)
	if attack.fall_frame >= 0.0:
		hit.damage *= lerpf(1.0, FALL_DAMAGE, _fallen())
	hit.impact = attack.impact
	var middle := struck.global_position + Vector3.UP
	hit.point = Geometry3D.get_closest_point_to_segment(middle, inner, tip).lerp(middle, 0.4)
	var sweep := tip - _last_tip if _last_tip.is_finite() else _direction
	hit.sweep = sweep.normalized() if sweep.length_squared() > 1e-6 else _direction
	# Only the last cut throws the target, or the cuts after the first would miss it.
	var is_last := cut == attack.cuts.size() - 1
	hit.knockback = _direction * (attack.knockback if is_last else 0.3)
	hit.hit_stop = attack.hit_stop if is_last else attack.hit_stop * EARLY_STOP
	var result := damageable.take(hit)
	if result == Damageable.Result.LANDED:
		_stop_left = maxf(_stop_left, hit.hit_stop)
	landed.emit(hit, result)


func _open_trail() -> void:
	_trail = SlashTrail.new(weapon.tone())
	add_child(_trail)
	_trail.global_transform = Transform3D.IDENTITY


func _close_trail() -> void:
	if _trail != null:
		_trail.close()
		_trail = null

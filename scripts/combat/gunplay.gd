class_name Gunplay
extends Node
## Raises, fires, and reloads a gun with the upper body while the legs stay free.
## The camera decides where the player aims; the bullet still leaves from the muzzle, so
## nothing standing between the gun and the target is skipped.

signal fired(from: Vector3, to: Vector3)
signal landed(hit: CombatHit, result: Damageable.Result)
## A bullet ended on something that cannot be hurt; `found` is the ray's result.
signal struck_world(found: Dictionary, along: Vector3, damage: float)
signal reloaded
## Standing still in the scope has paid off: the next shot is stronger and goes through.
signal focused
signal magazine_changed(rounds: int, size: int)

const WORLD_AND_TARGETS := 1 | 4
const FRAME_RATE := 60.0
const RAISE_TIME := 0.12
## The gun stays up this long after the last shot.
const LOWER_DELAY := 0.9
const SPREAD_RECOVERY := 7.0
## Walking faster than this, in metres per second, loses the focus.
const FOCUS_PACE := 0.6
## Nothing nearer than this turns the gun, or it would point sideways.
const NEAREST_AIM := 2.5
const LEFT_HAND := &"J_Bip_L_Hand"
const HOLDING := PoseOverlay.Part.UPPER

var weapon: WeaponData
var is_aiming: bool = false
## The enemy that unaimed shots lean towards; null shoots straight ahead.
var target: Node3D
var added_spread: float = 0.0
## The crosshair rests on a living target.
var is_on_target: bool = false
## What the crosshair rests on, and how far away the aimed place is.
var aimed_at: Damageable
var aim_distance: float = 0.0
## 0 to 1, gained by standing still in the scope.
var focus: float = 0.0

var _rounds: Dictionary[StringName, int] = {}
var _body: PlayerController
var _animator: PlayerAnimator
var _camera_rig: ThirdPersonCameraRig
var _skeleton: Skeleton3D
var _model: WeaponModel
var _raised_time: float = 0.0
var _lower_left: float = 0.0
var _shot_left: float = 0.0
var _shot_index: int = 0
var _since_shot: float = 10.0
var _reload_frame: float = -1.0
var _did_drop: bool = false
var _hand_grip: Transform3D
var _burst_left: int = 0
var _burst_targets: Array[Node3D] = []


## Half the crosshair's gap, in degrees.
static func spread_for(data: WeaponData, aiming: bool, added: float) -> float:
	return (data.aim_spread if aiming else data.hip_spread) + added


## A direction inside a cone; the two numbers are 0..1 and pick the spot.
static func scatter(direction: Vector3, degrees: float, turn: float, reach: float) -> Vector3:
	var side := direction.cross(Vector3.UP)
	if side.length_squared() < 1e-4:
		side = direction.cross(Vector3.RIGHT)
	var tilted := direction.rotated(side.normalized(), deg_to_rad(degrees) * sqrt(reach))
	return tilted.rotated(direction.normalized(), TAU * turn).normalized()


func setup(
	body: PlayerController, animator: PlayerAnimator, rig: ThirdPersonCameraRig,
	skeleton: Skeleton3D
) -> void:
	_body = body
	_animator = animator
	_camera_rig = rig
	_skeleton = skeleton
	# Only here does the skeleton show its final pose, with the upper body laid over the legs.
	_skeleton.skeleton_updated.connect(_carry_magazine)


func equip(data: WeaponData, model: WeaponModel) -> void:
	holster()
	weapon = data
	_model = model
	if not _rounds.has(data.id):
		_rounds[data.id] = data.magazine_size
	var clip := _animator.clip(data.reload_clip)
	var seated := data.magazine_seated / FRAME_RATE
	var hand := ClipSampler.new(clip, _skeleton, LEFT_HAND).at(seated)
	var gun := ClipSampler.new(clip, _skeleton, PoseOverlay.WEAPON).at(seated)
	# Where the magazine's own frame sits in the palm when the hand seats it.
	_hand_grip = hand.affine_inverse() * gun
	magazine_changed.emit(_rounds[data.id], data.magazine_size)


func holster() -> void:
	cancel_reload()
	weapon = null
	_model = null
	is_aiming = false
	focus = 0.0
	aimed_at = null
	_burst_left = 0
	_raised_time = 0.0
	_lower_left = 0.0
	added_spread = 0.0
	if _animator != null:
		_animator.is_upper_body_busy = false
		_animator.overlay.aim_target = 0.0
	if _body != null:
		_body.facing = Vector3.ZERO
		_body.speed_scale = 1.0


func rounds() -> int:
	return _rounds.get(weapon.id, 0) if weapon != null else 0


func is_reloading() -> bool:
	return _reload_frame >= 0.0


## How far a reload has come, 0 to 1; 0 without one.
func reload_share() -> float:
	if not is_reloading() or weapon == null:
		return 0.0
	return clampf(_reload_frame / maxf(weapon.magazine_seated, 1.0), 0.0, 1.0)


func is_shooting() -> bool:
	return _since_shot < 0.12


func is_raised() -> bool:
	return _raised_time > 0.0


## The player looks through the scope right now.
func is_scoped() -> bool:
	return weapon != null and is_aiming and _camera_rig.is_in_scope()


func is_bursting() -> bool:
	return _burst_left > 0


func reload() -> bool:
	if weapon == null or is_reloading() or is_bursting() or rounds() >= weapon.magazine_size:
		return false
	_reload_frame = 0.0
	_did_drop = false
	return true


func cancel_reload() -> void:
	if is_reloading() and _model != null:
		_model.seat_magazine()
	_reload_frame = -1.0


func burst(targets: Array[Node3D]) -> void:
	cancel_reload()
	_burst_targets = targets
	_burst_left = weapon.ultimate_shots
	_shot_left = 0.0


## Lowers the gun at once, for example to dodge.
func interrupt() -> void:
	cancel_reload()
	_burst_left = 0
	_lower_left = 0.0


## One physics tick. `trigger` is held; `just_pulled` is this tick's fresh press.
func advance(delta: float, trigger: bool, just_pulled: bool, can_act: bool) -> void:
	if weapon == null:
		return
	added_spread = maxf(added_spread - SPREAD_RECOVERY * delta, 0.0)
	_shot_left = maxf(_shot_left - delta, 0.0)
	_since_shot += delta
	_lower_left = maxf(_lower_left - delta, 0.0)
	_gather_focus(delta)
	if not can_act:
		_raised_time = 0.0
		_release_body()
		return

	var wants_shot := is_bursting() or just_pulled or (trigger and weapon.is_automatic)
	if wants_shot and not is_reloading():
		if rounds() <= 0 and not is_bursting():
			reload()
		else:
			_lower_left = LOWER_DELAY
	if is_reloading():
		_advance_reload(delta)
		return
	if not (is_aiming or _lower_left > 0.0):
		_raised_time = 0.0
		_release_body()
		return

	_raised_time += delta
	var aim := aim_point()
	_hold_up(aim)
	if _raised_time >= RAISE_TIME and _shot_left <= 0.0 and (wants_shot or _is_queued):
		_is_queued = false
		_shoot(aim)
	elif just_pulled:
		_is_queued = true


## A press while the gun is still coming up counts once it is there.
var _is_queued: bool = false


func _release_body() -> void:
	_is_queued = false
	_animator.is_upper_body_busy = false
	_animator.overlay.aim_target = 0.0
	_body.facing = Vector3.ZERO
	_body.speed_scale = 1.0


## Where the shot should end before spread.
func aim_point() -> Vector3:
	if is_bursting() and not _burst_targets.is_empty():
		var chosen := _burst_targets[_burst_left % _burst_targets.size()]
		if is_instance_valid(chosen):
			return _middle(chosen)
	if not is_aiming and is_instance_valid(target):
		is_on_target = true
		return _middle(target)
	aimed_at = null
	var ray := _camera_rig.aim_ray()
	# Start beyond the player, or the camera's own line could end on something behind them.
	var start := ray[0] + ray[1] * ray[0].distance_to(_body.global_position + Vector3.UP * 1.4)
	var end := start + ray[1] * weapon.shot_range
	var found := _trace(start, end)
	if not found.is_empty():
		aimed_at = Damageable.of(found["collider"])
	is_on_target = aimed_at != null
	aim_distance = _body.global_position.distance_to(found.get("position", end))
	if is_on_target:
		return found["position"]
	if is_aiming:
		var near := _nearly_hit(ray[0], ray[1])
		if near.is_finite():
			is_on_target = true
			return near
	if found.is_empty():
		return end
	return start + ray[1] * maxf(start.distance_to(found["position"]), NEAREST_AIM)


## The point on a target that the line passes within the weapon's magnet angle of.
func _nearly_hit(origin: Vector3, direction: Vector3) -> Vector3:
	for candidate: Node3D in _body.get_tree().get_nodes_in_group(PlayerCombat.TARGET_GROUP):
		var life := Damageable.of(candidate)
		if life == null or not life.is_alive():
			continue
		var tall := life.body_height / Damageable.USUAL_HEIGHT
		var low := candidate.global_position + Vector3.UP * 0.4 * tall
		var ends := Geometry3D.get_closest_points_between_segments(
			origin, origin + direction * weapon.shot_range, low, low + Vector3.UP * 0.95 * tall
		)
		var gap := ends[0].distance_to(ends[1]) - 0.4
		if gap < origin.distance_to(ends[0]) * tan(deg_to_rad(weapon.magnet_angle)):
			var past_player := origin.distance_to(_body.global_position + Vector3.UP * 1.4)
			var found := _trace(origin + direction * past_player, ends[1])
			if found.is_empty() or found["collider"] == candidate:
				return ends[1]
	return Vector3.INF


func _middle(node: Node3D) -> Vector3:
	return Damageable.middle_of(node)


func _gather_focus(delta: float) -> void:
	if weapon.focus_time <= 0.0 or not is_scoped() or is_reloading():
		focus = 0.0
		return
	var pace := Vector2(_body.velocity.x, _body.velocity.z).length()
	if pace > FOCUS_PACE or _shot_left > 0.0:
		focus = move_toward(focus, 0.0, delta * 2.0 / weapon.focus_time)
	elif focus < 1.0:
		focus = minf(focus + delta / weapon.focus_time, 1.0)
		if focus >= 1.0:
			focused.emit()


func _trace(from: Vector3, to: Vector3, passed: Array[RID] = []) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(
		from, to, WORLD_AND_TARGETS, passed + [_body.get_rid()] as Array[RID]
	)
	var found := _body.get_world_3d().direct_space_state.intersect_ray(query)
	# Far off the hills have no body that a ray could meet.
	var enemies := EnemyDirector.of(_body)
	var ground := enemies.far_ground(from, found.get("position", to))
	if ground.is_finite():
		return {"position": ground, "normal": enemies.far_ground_normal(ground), "collider": GroundKind.find_terrain(_body.get_tree()), "rid": RID(), "shape": 0}
	return found


func _hold_up(aim: Vector3) -> void:
	_animator.is_upper_body_busy = true
	var overlay := _animator.overlay
	overlay.aim_point = _lift(aim) + _sway(aim)
	overlay.aim_target = 1.0
	var pace := weapon.shot_interval * FRAME_RATE
	if _since_shot * FRAME_RATE < maxf(pace, weapon.fire_length) and _shot_index > 0:
		var first := weapon.fire_frames[(_shot_index - 1) % weapon.fire_frames.size()]
		overlay.show_clip(_animator.clip(weapon.fire_clip), HOLDING, 0.05)
		overlay.time = (first + minf(_since_shot * FRAME_RATE, weapon.fire_length)) / FRAME_RATE
	else:
		overlay.show_clip(_animator.clip(weapon.aim_clip), HOLDING, 0.1)
		overlay.time = weapon.aim_frame / FRAME_RATE

	var towards := aim - _body.global_position
	towards.y = 0.0
	if towards.length_squared() < 0.01:
		return
	towards = towards.normalized()
	_body.facing = _leg_direction(towards, _body.wish_direction())
	_body.speed_scale = weapon.aim_move_scale


## The overlay turns the gun back onto its aim, and with it the climb that the clip holds. The
## climb is given to the aim instead.
func _lift(aim: Vector3) -> Vector3:
	if weapon.barrel_climb <= 0.0 or _shot_index == 0:
		return aim
	var climb := weapon.barrel_climb * minf(_since_shot / 0.045, 1.0) * exp(-_since_shot / 0.17)
	return aim + Vector3.UP * tan(deg_to_rad(climb)) * _body.global_position.distance_to(aim)


## Breath, and the steps of a walk, move the held gun a little. Shots do not follow it.
func _sway(aim: Vector3) -> Vector3:
	if is_scoped():
		return Vector3.ZERO
	var pace := minf(Vector2(_body.velocity.x, _body.velocity.z).length() / 3.0, 1.0)
	var breath := Vector2(sin(_raised_time * 1.1), sin(_raised_time * 2.2 + 0.7)) * 0.35
	var step := Vector2(sin(_raised_time * 7.0), absf(cos(_raised_time * 7.0))) * 0.6 * pace
	var degrees := breath + step
	var away := aim - _body.global_position
	var side := away.cross(Vector3.UP).normalized()
	return (side * degrees.x + Vector3.UP * degrees.y) * deg_to_rad(1.0) * away.length()


## Hips turn part of the way to where the legs walk; the spine keeps the gun on target.
static func _leg_direction(aim: Vector3, wish: Vector3) -> Vector3:
	if wish.length_squared() < 0.01:
		return aim
	var angle := aim.signed_angle_to(wish.normalized(), Vector3.UP)
	if absf(angle) > deg_to_rad(100.0):
		angle = wrapf(angle + PI, -PI, PI)
	return aim.rotated(Vector3.UP, clampf(angle, -deg_to_rad(50.0), deg_to_rad(50.0)))


func _shoot(aim: Vector3) -> void:
	var is_burst := is_bursting()
	var muzzle := _model.muzzle_position()
	var towards := muzzle.direction_to(aim)
	# The muzzle can poke through a wall the player hugs; then the chest decides.
	var chest := _body.global_position + Vector3.UP * 1.25
	if not _trace(chest, muzzle).is_empty():
		muzzle = chest
		towards = chest.direction_to(aim)
	# The muzzle is lower than the eye, so a rise in the ground could stop a shot whose target
	# stands free in the scope. A scoped shot flies along the line of sight.
	var origin := muzzle
	if is_scoped() and not is_burst:
		origin = _camera_rig.aim_ray()[0]
		towards = origin.direction_to(aim)
	var cone := 0.2 if is_burst else spread_for(weapon, is_aiming, added_spread)
	var end := origin + scatter(towards, cone, randf(), randf()) * weapon.shot_range
	var is_focused := focus >= 1.0
	focus = 0.0
	var passed: Array[RID] = []
	for target_index in range(1 + (weapon.focus_pierce if is_focused else 0)):
		var found := _trace(origin, end, passed)
		if found.is_empty():
			break
		_hit(found, origin.direction_to(end), is_burst, is_focused)
		if Damageable.of(found["collider"]) == null or target_index == (weapon.focus_pierce if is_focused else 0):
			end = found["position"]
			break
		passed.append(found["rid"])
	if is_burst:
		_burst_left -= 1
		_shot_left = weapon.ultimate_interval
	else:
		_rounds[weapon.id] = rounds() - 1
		_shot_left = weapon.shot_interval
		added_spread = minf(added_spread + weapon.spread_per_shot, weapon.maximum_added_spread)
	_since_shot = 0.0
	_shot_index += 1
	_lower_left = LOWER_DELAY
	_camera_rig.add_recoil(weapon.recoil * (0.4 if is_burst else 1.0))
	magazine_changed.emit(rounds(), weapon.magazine_size)
	fired.emit(muzzle, end)


func _hit(found: Dictionary, along: Vector3, is_burst: bool, is_focused: bool) -> void:
	var struck := found["collider"] as Node3D
	var damageable := Damageable.of(struck)
	var force := weapon.ultimate_damage_multiplier if is_burst else 1.0
	force *= weapon.focus_multiplier if is_focused else 1.0
	if damageable == null:
		struck_world.emit(found, along, weapon.shot_damage * force)
		return
	var hit := CombatHit.new()
	hit.source = _body
	hit.kind = weapon.damage_kind
	hit.point = found["position"]
	hit.sweep = along
	hit.knockback = along * 0.15
	hit.is_weak_point = struck.has_method(&"is_weak_point") and struck.call(&"is_weak_point", hit.point)
	hit.damage = weapon.shot_damage * force
	hit.damage *= weapon.weak_point_multiplier if hit.is_weak_point else 1.0
	hit.daze = weapon.shot_daze
	hit.impact = 2 if is_focused else 1 if hit.is_weak_point or is_burst else 0
	hit.hit_stop = 0.02
	landed.emit(hit, damageable.take(hit))


func _advance_reload(delta: float) -> void:
	_reload_frame += delta * FRAME_RATE * weapon.reload_speed
	var clip := _animator.clip(weapon.reload_clip)
	_animator.is_upper_body_busy = true
	_animator.overlay.show_clip(clip, HOLDING, 0.12)
	_animator.overlay.time = _reload_frame / FRAME_RATE
	_animator.overlay.aim_target = 0.0
	_body.facing = Vector3.ZERO
	_body.speed_scale = weapon.aim_move_scale
	_move_magazine()
	if _reload_frame >= clip.length * FRAME_RATE:
		_reload_frame = -1.0
		_animator.is_upper_body_busy = false


func _move_magazine() -> void:
	if _reload_frame >= weapon.magazine_seated:
		if rounds() < weapon.magazine_size:
			_rounds[weapon.id] = weapon.magazine_size
			_model.seat_magazine()
			magazine_changed.emit(rounds(), weapon.magazine_size)
			reloaded.emit()
		return
	if _reload_frame < weapon.magazine_out:
		return
	var is_in_hand := is_magazine_in_hand()
	_model.set_magazine_visible(is_in_hand)
	if not is_in_hand and not _did_drop and _model.magazine() != null:
		_did_drop = true
		CombatEffects.of(_body).drop(_model.magazine())


func is_magazine_in_hand() -> bool:
	if weapon == null or _reload_frame < weapon.magazine_out or _reload_frame >= weapon.magazine_seated:
		return false
	return _reload_frame < weapon.magazine_dropped or _reload_frame >= weapon.magazine_taken


func _carry_magazine() -> void:
	if not is_magazine_in_hand():
		return
	var hand := _skeleton.get_bone_global_pose(_skeleton.find_bone(LEFT_HAND))
	_model.place_magazine(
		_skeleton.global_transform * hand * _hand_grip * _model.magazine_seat()
	)

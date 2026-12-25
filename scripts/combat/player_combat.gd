class_name PlayerCombat
extends Node
## The player's fighting state: which weapon is out, what the player is doing with it, and
## which command waits its turn. MeleeStrike and Gunplay perform the attacks themselves.

signal weapon_changed(weapon: WeaponData)
signal energy_changed(energy: float)
signal dodged_perfectly
signal parried
signal fell

enum Action { FREE, STRIKING, DODGING, HURT, DOWN }

const TARGET_GROUP := &"combat_target"
const HAND_BONE := "Weapon"
## A press this long before it can act still counts.
const BUFFER_TIME := 0.3
## The next combo hit stays available this long after the last one ends.
const COMBO_MEMORY := 0.7
const MAXIMUM_ENERGY := 100.0
const ENERGY_PER_DAZE := 0.55

const DODGE_TIME := 0.42
const DODGE_START_SPEED := 14.0
const DODGE_END_SPEED := 5.0
const DODGE_SAFE_TIME := 0.32
## A blow that arrives this soon after the press counts as a perfect dodge.
const PERFECT_TIME := 0.24
const DODGES_IN_A_ROW := 2
const DODGE_COOLDOWN := 0.9
const SLOW_SCALE := 0.15
const SLOW_TIME := 1.1
const COUNTER_DAMAGE := 1.8
## Light hits in one jump; the next press becomes the falling attack.
const AIR_HITS := 3
const AIR_DAMAGE := 0.9

const MELEE_RANGE := 6.0
const MELEE_ANGLE := 100.0
const GUN_ANGLE := 18.0
## Raising a gun may turn the view this far to a target.
const RAISE_ANGLE := 32.0
## Unaimed shots lean towards nothing further than this.
const FAR_GUN_RANGE := 55.0
const NEAR_GUN_RANGE := 5.0
const NEAR_GUN_ANGLE := 50.0
const LOCK_RANGE := 30.0
const HURT_TIME := 0.32
const HEAVY_HURT_TIME := 0.45
const DOWN_TIME := 2.8
const REST_BEFORE_HEALING := 5.0
const HEALING := 12.0
## Without a blow the fists come down again after this long.
const FISTS_TIME := 5.0
const WEAPON_KEYS := 5

@export var weapons: Array[WeaponData]
## What she fights with when nothing is drawn. Not one of the weapons, so it has no key.
@export var fists: WeaponData
@export var skeleton_path: NodePath = ^"../VisualRoot/Character/Skeleton3D"

var action := Action.FREE
var weapon: WeaponData
var energy: float = 0.0
var target: Node3D
var lock_target: Node3D

var _model: WeaponModel
var _command: StringName
var _command_left: float = 0.0
var _is_trigger_held: bool = false
var _was_trigger_pulled: bool = false
var _is_second_held: bool = false
var _combo_index: int = 0
var _combo_left: float = 0.0
var _action_left: float = 0.0
var _dodge_direction := Vector3.FORWARD
var _dodge_count: int = 0
var _dodge_rest: float = 0.0
var _counter_left: float = 0.0
var _is_countering: bool = false
var _is_ultimate: bool = false
var _since_hurt: float = 100.0
var _air_hits: int = 0
var _fists_left: float = 0.0
var _has_air_dodged: bool = false
var _was_aiming: bool = false
var _effects := StrikeEffects.new()
var _scope := ScopeView.new()

@onready var body: PlayerController = get_parent() as PlayerController
@onready var animator: PlayerAnimator = $"../PlayerAnimator"
@onready var camera_rig: ThirdPersonCameraRig = $"../CameraRig"
@onready var damageable: Damageable = $"../Damageable"
@onready var strike: MeleeStrike = $MeleeStrike
@onready var gunplay: Gunplay = $Gunplay
@onready var _skeleton: Skeleton3D = get_node(skeleton_path) as Skeleton3D
@onready var _attachment: BoneAttachment3D = BoneAttachment3D.new()


func _ready() -> void:
	# Decides before the controller moves the body in the same tick.
	process_physics_priority = -1
	for data: WeaponData in weapons + ([fists] as Array[WeaponData] if fists != null else [] as Array[WeaponData]):
		if data == null or not data.is_valid():
			push_error("PlayerCombat has an invalid weapon resource.")
			set_physics_process(false)
			set_process_unhandled_input(false)
			return
	_attachment.name = "HeldWeapon"
	_skeleton.add_child(_attachment)
	_attachment.bone_name = HAND_BONE
	strike.setup(body, animator, _skeleton)
	gunplay.setup(body, animator, camera_rig, _skeleton)
	_effects.name = "StrikeEffects"
	add_child(_effects)
	_effects.setup(body, strike, camera_rig, _skeleton)
	_scope.name = "ScopeView"
	add_child(_scope)
	_scope.setup(self)
	gunplay.focused.connect(func() -> void: _play(&"charged", Vector3.INF, -4.0))
	strike.landed.connect(_on_landed)
	gunplay.landed.connect(_on_landed)
	strike.stone_struck.connect(_on_stone_struck)
	strike.tree_struck.connect(_on_tree_struck)
	gunplay.struck_world.connect(_on_world_shot)
	gunplay.fired.connect(_on_fired)
	gunplay.reloaded.connect(func() -> void: _play(&"reload_seat", _attachment.global_position))
	damageable.guard = _guard
	damageable.damaged.connect(_on_hurt)
	damageable.died.connect(_on_fell)


# --- Commands -----------------------------------------------------------------


func _unhandled_input(event: InputEvent) -> void:
	# Letting go always counts, so nothing sticks when the pointer is released mid-press.
	if event.is_action_released("primary_action"):
		_is_trigger_held = false
	if event.is_action_released("secondary_action"):
		_is_second_held = false
	if event is InputEventMouseButton and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed("primary_action"):
		_is_trigger_held = true
		_was_trigger_pulled = true
		request(&"attack")
	elif event.is_action_pressed("secondary_action"):
		_is_second_held = true
		request(&"heavy")
	elif event.is_action_pressed("ultimate"):
		request(&"ultimate")
	elif event.is_action_pressed("reload"):
		request(&"reload")
	elif event.is_action_pressed("sprint"):
		request(&"dodge")
	elif event.is_action_pressed("lock_on"):
		toggle_lock()
	elif event.is_action_pressed("next_weapon"):
		equip((weapons.find(weapon) + 1) % weapons.size())
	else:
		for index in range(mini(weapons.size(), WEAPON_KEYS)):
			if event.is_action_pressed("weapon_%d" % (index + 1)):
				equip(-1 if weapons[index] == weapon else index)


## A button let go in the pause menu is never seen here, so a pause lets go of everything.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_is_trigger_held = false
		_is_second_held = false
		_command = &""


## Remembers a command until the current action lets it through.
func request(command: StringName) -> void:
	_command = command
	_command_left = BUFFER_TIME


func _take_command(command: StringName) -> bool:
	if _command != command or _command_left <= 0.0:
		return false
	_command = &""
	return true


## Draws a weapon by its place in the list; -1 puts the current one away.
func equip(index: int) -> void:
	if action == Action.STRIKING and strike.can_chain() and not _is_ultimate:
		_stop_action()
	if action == Action.STRIKING or action == Action.DOWN or body.is_swimming() and index >= 0:
		return
	_take_up(weapons[index] if index >= 0 else null)


func _take_up(chosen: WeaponData) -> void:
	if chosen == weapon:
		return
	gunplay.holster()
	if chosen == null and not weapon.is_bare:
		_play(&"stow")
	if _model != null:
		_model.leave()
		_model = null
	weapon = chosen
	_combo_index = 0
	_command = &""
	camera_rig.is_aiming = false
	camera_rig.is_gun_out = weapon != null and weapon.is_gun()
	camera_rig.scope_zooms = weapon.scope_zooms if weapon != null else PackedFloat32Array()
	animator.set_stance(weapon)
	if weapon != null and weapon.is_bare:
		_fists_left = FISTS_TIME
	elif weapon != null:
		_model = WeaponModel.new(weapon)
		_attachment.add_child(_model)
		_play(weapon.draw_sound, _attachment.global_position)
		if weapon.is_gun():
			gunplay.equip(weapon, _model)
	else:
		lock_target = null
	weapon_changed.emit(weapon)


# --- Each tick ----------------------------------------------------------------


func _physics_process(delta: float) -> void:
	_advance_timers(delta)
	# Swimming, and a body that something else moves, need empty hands.
	if weapon != null and (body.is_swimming() or not body.is_physics_processing()):
		_stop_action()
		equip(-1)
	_update_targets()
	match action:
		Action.STRIKING:
			_update_strike(delta)
		Action.DODGING:
			_update_dodge(delta)
		Action.HURT:
			body.drive(body.velocity.move_toward(Vector3.ZERO, 20.0 * delta))
			if _action_left <= 0.0:
				_stop_action()
				# Whoever does not move sees the reaction to its end.
				animator.settle_on()
		Action.DOWN:
			body.drive(Vector3.ZERO)
			if _action_left <= 0.0:
				_stand_again()
	if action == Action.FREE and body.is_physics_processing() and not body.is_swimming():
		_start_next()
	_update_gun(delta)
	_was_trigger_pulled = false


func _advance_timers(delta: float) -> void:
	_command_left = maxf(_command_left - delta, 0.0)
	if body.is_on_floor():
		_air_hits = 0
		_has_air_dodged = false
	_action_left = maxf(_action_left - delta, 0.0)
	_fists_left = FISTS_TIME if action != Action.FREE else maxf(_fists_left - delta, 0.0)
	_combo_left = maxf(_combo_left - delta, 0.0)
	_counter_left = maxf(_counter_left - delta, 0.0)
	_dodge_rest = maxf(_dodge_rest - delta, 0.0)
	if _dodge_rest <= 0.0:
		_dodge_count = 0
	if _combo_left <= 0.0 and action != Action.STRIKING:
		_combo_index = 0
	_since_hurt += delta
	if _since_hurt > REST_BEFORE_HEALING:
		_effects.show_healing(damageable, delta)
		damageable.heal(HEALING * delta)


func _start_next() -> void:
	if _take_command(&"dodge"):
		_begin_dodge()
	elif weapon == null:
		if fists != null and body.is_on_floor() and _command_left > 0.0 and _command in [&"attack", &"heavy"]:
			var first := _command
			_take_up(fists)
			# Without a weapon she had no target until now.
			_update_targets()
			_begin_strike(fists.heavy if first == &"heavy" else fists.combo[0])
			_combo_index = 1
	elif weapon.is_bare:
		_update_fists()
	elif weapon.is_gun():
		if _take_command(&"ultimate"):
			_begin_ultimate()
		elif _take_command(&"reload") and gunplay.reload():
			_play(&"reload_out", _attachment.global_position)
	elif not body.is_on_floor():
		if _take_command(&"heavy"):
			_begin_plunge()
		elif _take_command(&"attack"):
			_begin_air_attack()
	elif _take_command(&"ultimate"):
		_begin_ultimate()
	elif _take_command(&"heavy"):
		_begin_strike(weapon.heavy)
	elif _take_command(&"attack"):
		_begin_attack()


## The fists know no air and no ultimate, and come down when the fight is over.
func _update_fists() -> void:
	if not body.is_on_floor():
		return
	if _take_command(&"heavy"):
		_begin_strike(weapon.heavy)
	elif _take_command(&"attack"):
		_begin_attack()
	elif _fists_left <= 0.0:
		_take_up(null)


func _begin_attack() -> void:
	var speed := Vector2(body.velocity.x, body.velocity.z).length()
	var is_counter := _counter_left > 0.0
	if is_counter or speed > body.movement_config.walk_speed + 1.0:
		_counter_left = 0.0
		_begin_strike(weapon.dash, COUNTER_DAMAGE if is_counter else 1.0)
		_is_countering = is_counter
		return
	_begin_strike(weapon.combo[_combo_index])
	_combo_index = (_combo_index + 1) % weapon.combo.size()


func _begin_air_attack() -> void:
	if _air_hits >= AIR_HITS:
		_begin_plunge()
		return
	var next := weapon.combo[_air_hits % weapon.combo.size()]
	_air_hits += 1
	_begin_strike(next, AIR_DAMAGE, true)


func _begin_plunge() -> void:
	_air_hits = AIR_HITS
	_begin_strike(weapon.plunge, 1.0, true)


func _begin_strike(attack: AttackData, damage_scale: float = 1.0, is_in_air: bool = false) -> void:
	action = Action.STRIKING
	_is_countering = false
	_is_ultimate = false
	strike.is_held = attack == weapon.heavy and _is_second_held
	strike.begin(weapon, attack, _strike_direction(), target, damage_scale, is_in_air)


func _begin_ultimate() -> void:
	if energy < MAXIMUM_ENERGY:
		return
	if weapon.is_gun():
		var targets := _targets_by_distance(weapon.shot_range * 0.4, 70.0)
		gunplay.burst(targets.slice(0, 4))
	else:
		_begin_strike(weapon.ultimate)
	_is_ultimate = true
	_add_energy(-MAXIMUM_ENERGY)
	_model.flash(1.0)
	_play(weapon.ultimate_sound)


func _strike_direction() -> Vector3:
	if is_instance_valid(target):
		return target.global_position - body.global_position
	var wish := body.wish_direction()
	return wish if wish.length_squared() > 0.01 else body.facing_direction()


func _update_strike(delta: float) -> void:
	# A dodge always gets through; the next attack waits for the chain frame.
	if _command == &"dodge" and _command_left > 0.0 and not _is_ultimate and _can_dodge():
		strike.cancel()
		_stop_action()
		return
	var had_charged := strike.charge >= 1.0
	strike.is_held = _is_second_held and strike.is_held
	if strike.can_chain() and not _is_ultimate and not body.is_on_floor() and not weapon.is_bare:
		if _take_command(&"heavy"):
			_begin_plunge()
		elif _take_command(&"attack"):
			_begin_air_attack()
	elif strike.can_chain() and not _is_ultimate and body.is_on_floor():
		if body.is_jump_waiting():
			_stop_action()
			return
		if weapon.ultimate != null and _take_command(&"ultimate") and energy >= MAXIMUM_ENERGY:
			_begin_ultimate()
		elif _take_command(&"heavy"):
			_begin_strike(weapon.heavy)
		elif _take_command(&"attack"):
			if strike.attack == weapon.combo[-1]:
				_combo_index = 0
			_begin_attack()
		elif body.wish_direction().length_squared() > 0.01 and strike.frame > strike.attack.chain_frame + 14.0:
			# Walking cuts the slow return to the guard short.
			strike.cancel()
			_stop_action()
			return
	var was_cutting := strike.is_cutting()
	var blow := strike.attack
	if not strike.advance(delta):
		_stop_action()
		# What is left of the blow's own speed would look like the start of a walk.
		if body.is_on_floor() and body.wish_direction().length_squared() <= 0.01:
			body.drive(Vector3.ZERO)
			animator.settle(blow.rest_clip)
		return
	if strike.is_cutting() and not was_cutting:
		_follow(_play(weapon.heavy_swing_sound if strike.attack.impact > 1 else weapon.swing_sound, _blade_tip()), _blade_tip)
	if strike.charge >= 1.0 and not had_charged:
		if _model != null:
			_model.flash(1.0)
		_play(&"charged")
		camera_rig.motion.punch(3.0)


## How many dodges are left before the rest, for the interface.
func dodges_left() -> int:
	return clampi(DODGES_IN_A_ROW - _dodge_count, 0, DODGES_IN_A_ROW) if body.is_on_floor() or not _has_air_dodged else 0


## What is left of the rest that brings the dodges back, 1 to 0.
func dodge_rest_share() -> float:
	return _dodge_rest / DODGE_COOLDOWN if _dodge_count > 0 else 0.0


## Two in a row on the ground, and one more in each jump.
func _can_dodge() -> bool:
	if _dodge_count >= DODGES_IN_A_ROW or body.is_crouching():
		return false
	return body.is_on_floor() or not _has_air_dodged


func _begin_dodge() -> void:
	if not _can_dodge():
		return
	_has_air_dodged = not body.is_on_floor()
	_dodge_count += 1
	_dodge_rest = DODGE_COOLDOWN
	gunplay.interrupt()
	action = Action.DODGING
	_action_left = DODGE_TIME
	var wish := body.wish_direction()
	_dodge_direction = wish.normalized() if wish.length_squared() > 0.01 else body.facing_direction()
	_effects.start_dash(_dodge_direction, DODGE_TIME)
	animator.play_action(&"Dodge", 0.0, 0.52 / DODGE_TIME, 0.06)
	animator.set_action_pace(1.0)
	_follow(_play(&"dodge", _middle()), _middle)


func _update_dodge(_delta: float) -> void:
	var progress := 1.0 - _action_left / DODGE_TIME
	var speed := lerpf(DODGE_START_SPEED, DODGE_END_SPEED, progress)
	body.drive(_dodge_direction * speed, _dodge_direction, 0.0 if _has_air_dodged else NAN)
	# The second half can already turn into the counter, or another dodge.
	if weapon != null and progress > 0.55 and _command_left > 0.0 and _command in [&"attack", &"dodge", &"heavy"]:
		if _command == &"attack" and not weapon.is_gun() and body.is_on_floor():
			_take_command(&"attack")
			var is_counter := _counter_left > 0.0
			_counter_left = 0.0
			animator.end_action()
			_begin_strike(weapon.dash, COUNTER_DAMAGE if is_counter else 1.0)
			_is_countering = is_counter
			return
		_stop_action()
		return
	if _action_left <= 0.0:
		_stop_action()


func _stop_action() -> void:
	if action == Action.STRIKING:
		_combo_left = COMBO_MEMORY
	strike.cancel()
	animator.end_action()
	_effects.stop_dash()
	action = Action.FREE
	_is_countering = false
	_is_ultimate = false


func _update_gun(delta: float) -> void:
	if weapon == null or not weapon.is_gun():
		return
	if not gunplay.is_bursting():
		_is_ultimate = false
	gunplay.is_aiming = _is_second_held and action == Action.FREE
	gunplay.target = target
	# Raising the gun brings the crosshair to the enemy it was already leaning towards.
	if gunplay.is_aiming and not _was_aiming and lock_target == null and not weapon.has_scope():
		var wanted := target
		if not is_instance_valid(wanted):
			wanted = find_target(_view_direction(), weapon.shot_range * 0.5, RAISE_ANGLE)
		if wanted != null:
			camera_rig.snap_to(wanted)
	_was_aiming = gunplay.is_aiming
	camera_rig.is_on_target = gunplay.is_on_target
	var was_reloading := gunplay.is_reloading()
	gunplay.advance(delta, _is_trigger_held, _was_trigger_pulled, action == Action.FREE)
	if gunplay.is_reloading() and not was_reloading:
		_play(&"reload_out", _attachment.global_position)
	camera_rig.is_aiming = gunplay.is_aiming and not gunplay.is_reloading()


# --- Targets ------------------------------------------------------------------


func _update_targets() -> void:
	if is_instance_valid(lock_target):
		var kept := Damageable.of(lock_target)
		var is_far := body.global_position.distance_to(lock_target.global_position) > LOCK_RANGE + 5.0
		if not kept.is_alive() or is_far:
			lock_target = null
	camera_rig.lock_target = lock_target
	if weapon == null:
		target = null
	elif is_instance_valid(lock_target):
		target = lock_target
	elif weapon.is_gun():
		# A near enemy fills more of the view than a far one.
		target = find_target(_view_direction(), NEAR_GUN_RANGE, NEAR_GUN_ANGLE)
		if target == null:
			target = find_target(_view_direction(), minf(weapon.shot_range * 0.5, FAR_GUN_RANGE), GUN_ANGLE)
	elif action != Action.STRIKING:
		var wish := body.wish_direction()
		var way := wish if wish.length_squared() > 0.01 else body.facing_direction()
		target = find_target(way, MELEE_RANGE, MELEE_ANGLE)


func _view_direction() -> Vector3:
	return -camera_rig.get_movement_basis().z


## The best living target in a level cone: near ones and ones straight ahead win.
func find_target(direction: Vector3, reach: float, degrees: float) -> Node3D:
	var best: Node3D = null
	var best_score := INF
	var way := Vector3(direction.x, 0.0, direction.z).normalized()
	for candidate: Node3D in get_tree().get_nodes_in_group(TARGET_GROUP):
		var damage_taker := Damageable.of(candidate)
		if damage_taker == null or not damage_taker.is_alive():
			continue
		var gap := candidate.global_position - body.global_position
		var distance := gap.length()
		gap.y = 0.0
		var angle := rad_to_deg(way.angle_to(gap)) if gap.length_squared() > 0.01 else 0.0
		if distance > reach or angle > degrees:
			continue
		var score := distance / reach + angle / degrees
		if score < best_score:
			best_score = score
			best = candidate
	return best


func _targets_by_distance(reach: float, degrees: float) -> Array[Node3D]:
	var found: Array[Node3D] = []
	for candidate: Node3D in get_tree().get_nodes_in_group(TARGET_GROUP):
		var gap := candidate.global_position - body.global_position
		if gap.length() < reach and Damageable.of(candidate).is_alive():
			gap.y = 0.0
			if rad_to_deg(_view_direction().angle_to(gap)) < degrees:
				found.append(candidate)
	found.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return (
			a.global_position.distance_squared_to(body.global_position)
			< b.global_position.distance_squared_to(body.global_position)
		)
	)
	return found


func toggle_lock() -> void:
	if is_instance_valid(lock_target):
		lock_target = null
		InterfaceSound.of(self).play(&"lock_off")
	elif weapon != null:
		lock_target = find_target(_view_direction(), LOCK_RANGE, 60.0)
		if lock_target != null:
			InterfaceSound.of(self).play(&"lock_on")


# --- Blows given and taken ----------------------------------------------------


func _on_landed(hit: CombatHit, result: Damageable.Result) -> void:
	if result != Damageable.Result.LANDED:
		return
	if not _is_ultimate:
		_add_energy(hit.daze * ENERGY_PER_DAZE)
	var effects := CombatEffects.of(self)
	var is_heavy := hit.impact > 1
	if hit.is_melee:
		_effects.show_hit(hit, strike.attack, strike.charge)
		_play(weapon.heavy_hit_sound if is_heavy else weapon.hit_sound, hit.point)
	else:
		HitEffects.shot_landed(effects, hit.point, hit.sweep, weapon.tone(), hit.is_weak_point)
		_play(&"hit_shot", hit.point)


func _on_stone_struck(
	stone: Node3D, point: Vector3, normal: Vector3, sweep: Vector3, damage: float
) -> void:
	var result := StoneBreaker.of(self).strike(stone, point, normal, sweep, damage)
	_effects.show_stone(point, sweep, damage, result == StoneBreaker.Result.SHATTERED)
	_effects.show_struck(point, sweep, weapon)


func _on_tree_struck(
	body: CollisionObject3D, shape: int, point: Vector3, normal: Vector3, sweep: Vector3, damage: float
) -> void:
	var result := TreeFeller.of(self).strike(body, shape, point, normal, sweep, damage)
	_effects.show_stone(point, sweep, damage, result == TreeFeller.Result.FELLED)
	_effects.show_struck(point, sweep, weapon)


## Bullets chip stones and trees, and raise the ground's own dust.
func _on_world_shot(found: Dictionary, along: Vector3, damage: float) -> void:
	var struck := found["collider"] as Node3D
	var point: Vector3 = found["position"]
	var normal: Vector3 = found["normal"]
	_effects.show_world_shot(struck, point, normal, weapon)
	if StoneBreaker.is_stone(struck):
		StoneBreaker.of(self).strike(struck, point, normal, along, damage)
	elif TreeFeller.is_tree(struck):
		TreeFeller.of(self).strike(struck as CollisionObject3D, found["shape"], point, normal, along, damage)
	elif struck.is_class("Terrain3D") or struck.is_in_group(GroundKind.CONCRETE_GROUP):
		GroundDust.of(self).stir(struck, point, normal, normal, 0.4, 4)


func _on_fired(from: Vector3, to: Vector3) -> void:
	_effects.show_fire(from, to, weapon, gunplay.is_scoped())
	_model.cycle()
	_play(weapon.shot_sound, from)
	_effects.show_shot(from.direction_to(to), weapon)


func is_safe() -> bool:
	if action == Action.DODGING:
		return DODGE_TIME - _action_left < DODGE_SAFE_TIME
	return _is_countering or (_is_ultimate and action == Action.STRIKING) or action == Action.DOWN


func _guard(_hit: CombatHit) -> bool:
	if not is_safe():
		return false
	if action == Action.DODGING and DODGE_TIME - _action_left <= PERFECT_TIME and _counter_left <= 0.0:
		_counter_left = SLOW_TIME
		CombatClock.slow_enemies(SLOW_SCALE, SLOW_TIME)
		_dodge_count = 0
		_add_energy(8.0)
		var middle := body.global_position + Vector3.UP
		_effects.show_perfect_dodge(middle, SLOW_TIME)
		_play(&"perfect_dodge")
		dodged_perfectly.emit()
	return true


## Called by an enemy whose blow was struck aside.
func reward_parry(point: Vector3) -> void:
	_add_energy(12.0)
	_effects.show_parry(point)
	_play(&"parry", point)
	parried.emit()


func _on_hurt(hit: CombatHit, amount: float) -> void:
	_since_hurt = 0.0
	_effects.show_hurt(hit, amount / damageable.maximum_health)
	_play(&"hurt")
	animator.body_motion.strike(hit.knockback if hit.knockback.length() > 0.05 else hit.sweep, 6.0 + 3.0 * hit.impact)
	# Heavy swings are not shaken by a light blow.
	var is_steady := action == Action.STRIKING and strike.attack.impact > 1 and hit.impact < 2
	# Burning ground hurts without shaking anyone.
	if not damageable.is_alive() or is_steady or hit.impact < 1:
		return
	gunplay.interrupt()
	_stop_action()
	action = Action.HURT
	_action_left = HEAVY_HURT_TIME if hit.impact > 1 else HURT_TIME
	body.velocity = Vector3(hit.knockback.x, body.velocity.y, hit.knockback.z)
	animator.play_action(HitReaction.of_hit(hit, body.facing_direction()), 0.0, 1.0, 0.05)
	animator.set_action_pace(1.0)


func _on_fell() -> void:
	gunplay.interrupt()
	_stop_action()
	equip(-1)
	action = Action.DOWN
	_action_left = DOWN_TIME
	lock_target = null
	animator.play_action(&"Death", 0.0, 1.2, 0.1)
	_play(&"player_fall")
	animator.set_action_pace(1.0)
	fell.emit()


func _stand_again() -> void:
	damageable.restore()
	_stop_action()
	body.respawn()
	_play(&"rise")


func _add_energy(amount: float) -> void:
	var was_full := energy >= MAXIMUM_ENERGY
	energy = clampf(energy + amount, 0.0, MAXIMUM_ENERGY)
	if energy >= MAXIMUM_ENERGY and not was_full:
		InterfaceSound.of(self).play(&"energy_full")
	energy_changed.emit(energy)


## For parts of the fight that have no place of their own in the world.
func play_sound(sound: StringName) -> void:
	_play(sound)


func _play(sound: StringName, point := Vector3.INF, volume_db: float = 0.0) -> AudioStreamPlayer3D:
	var place := point if point.is_finite() else _middle()
	return CombatEffects.of(self).play_sound(sound, place, volume_db, SoundBank.Rank.PLAYER)


func _follow(voice: AudioStreamPlayer3D, path: Callable) -> void:
	CombatEffects.of(self).sounds().follow(voice, path)


func _middle() -> Vector3:
	return body.global_position + Vector3.UP


func _blade_tip() -> Vector3:
	return _attachment.global_transform * Vector3(0.0, weapon.blade_end if weapon != null else 0.0, 0.0)

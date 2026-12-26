class_name PlayerCombat
extends Node
## The player's fighting state: which weapon is out, what the player is doing with it, and
## which command waits its turn. MeleeStrike and Gunplay perform the attacks themselves.

signal weapon_changed(weapon: WeaponData)
signal energy_changed(energy: float)
signal dodged_perfectly
signal parried
signal fell

enum Action { FREE, STRIKING, DODGING, HURT, DOWN, GUARDING, FALLEN }

const TARGET_GROUP := &"combat_target"
const HAND_BONE := "Weapon"
## The bone that carries a weapon before it is drawn and after it is put back.
const HANG_BONE := "J_Bip_C_UpperChest"
## The time in which a weapon that the hand has just taken settles in the fist.
const HOLD_TIME := 0.07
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

## A dodge beyond this angle from the enemy is one to the side, and beyond the second one back.
const DODGE_ASIDE := 50.0
const DODGE_BACK := 125.0
const DODGE_BACK_PACE := 0.8

const AIR_HURT := &"Hit_Air"
## With less life than this she stands bent and out of breath.
const WORN_HEALTH := 0.3
## A blow that meets the guard this soon after it went up is struck aside.
const GUARD_PARRY_TIME := 0.2
## Only blows from ahead meet it.
const GUARD_ANGLE := 75.0
const GUARD_DAMAGE := 0.25
const GUARD_PUSH := 0.35
const GUARD_REST := 0.35
## A blow that throws at least this hard takes her off her feet. She is safe until she stands.
const KNOCKDOWN_PUSH := 12.0
## This much of the fall must have passed before a dodge brings her up at once, in seconds.
const EARLIEST_RISE := 0.8
const GET_UP_PACE := 1.15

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
## On its way back to where it hangs.
var _stowed: WeaponModel
var _stow_clip: StringName
var _stow_left: float = 0.0
## Until the hand has the drawn weapon, and then until it lies still in the fist.
var _hang_left: float = 0.0
var _hold_left: float = 0.0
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
var _is_guard_held: bool = false
var _guard_time: float = 0.0
var _guard_rest: float = 0.0
var _guard_push := Vector3.ZERO
var _guard_facing := Vector3.FORWARD
## Where a dodge keeps looking.
var _dodge_facing := Vector3.FORWARD
var _dodge_pace: float = 1.0
var _fall_time: float = 0.0
var _fall_facing := Vector3.FORWARD
var _is_rising: bool = false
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
@onready var _hanger: BoneAttachment3D = BoneAttachment3D.new()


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
	_hanger.name = "HungWeapon"
	_skeleton.add_child(_hanger)
	_hanger.bone_name = HANG_BONE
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
	if event.is_action_released("guard"):
		_is_guard_held = false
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
	elif event.is_action_pressed("guard") and weapon != null and not weapon.is_gun():
		_is_guard_held = true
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
		_is_guard_held = false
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
	if action in [Action.STRIKING, Action.DOWN, Action.FALLEN] or body.is_swimming() and index >= 0:
		return
	if body.is_busy() and index >= 0:
		body.task.rise()
		return
	_take_up(weapons[index] if index >= 0 else null)


func _take_up(chosen: WeaponData) -> void:
	if chosen == weapon:
		return
	gunplay.holster()
	_let_go_stowed()
	if chosen == null and not weapon.is_bare:
		_play(&"stow")
		if _hang_left <= 0.0 and not weapon.stow_clip.is_empty() and body.is_physics_processing() and not body.is_swimming():
			animator.gesture(weapon.stow_clip)
			_stow_clip = weapon.stow_clip
			_stow_left = weapon.stow_frame / 60.0
			_stowed = _model
			_model = null
	if _model != null:
		_model.leave(_hanger if _hang_left > 0.0 else null)
		_model = null
	_hang_left = 0.0
	_hold_left = 0.0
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
		if not weapon.draw_clip.is_empty():
			animator.gesture(weapon.draw_clip)
			_hang_left = weapon.draw_frame / 60.0
			_hanger.add_child(_model)
			_model.transform = _hung_place(weapon)
		else:
			_attachment.add_child(_model)
		_play(weapon.draw_sound, _attachment.global_position)
		if weapon.is_gun():
			gunplay.equip(weapon, _model)
	else:
		lock_target = null
	weapon_changed.emit(weapon)


## Where a weapon hangs, seen from the bone that carries it: where the hand finds it.
func _hung_place(hung: WeaponData) -> Transform3D:
	var clip := animator.clip(hung.draw_clip)
	var time := hung.draw_frame / 60.0
	return ClipSampler.new(clip, _skeleton, HANG_BONE).at(time).affine_inverse() * ClipSampler.new(clip, _skeleton, HAND_BONE).at(time)


## A drawn weapon hangs until the hand has it. Whoever strikes, aims, or guards has it at once.
func _update_drawn(delta: float) -> void:
	if _hang_left > 0.0:
		_hang_left -= delta
		if _hang_left > 0.0 and animator.is_gesturing(weapon.draw_clip) and action == Action.FREE and not _is_trigger_held and not camera_rig.is_aiming:
			return
		_hang_left = 0.0
		_hold_left = HOLD_TIME
		_model.reparent(_attachment)
	_model.transform = _model.transform.interpolate_with(Transform3D.IDENTITY, minf(delta / _hold_left, 1.0))
	_hold_left -= delta


## The weapon stays in the hand until it hangs again, or until the hand has something else to do.
func _update_stowed(delta: float) -> void:
	_stow_left -= delta
	if _stow_left <= 0.0:
		_let_go_stowed(_hanger)
	elif not animator.is_gesturing(_stow_clip) or body.is_swimming():
		_let_go_stowed()


func _let_go_stowed(hanger: Node3D = null) -> void:
	if is_instance_valid(_stowed):
		_stowed.leave(hanger)
	_stowed = null


# --- Each tick ----------------------------------------------------------------


func _physics_process(delta: float) -> void:
	_advance_timers(delta)
	if _stowed != null:
		_update_stowed(delta)
	if _hang_left > 0.0 or _hold_left > 0.0:
		_update_drawn(delta)
	# Swimming, and a body that something else moves, need empty hands.
	if weapon != null and (body.is_swimming() or body.is_busy() or not body.is_physics_processing()):
		_stop_action()
		equip(-1)
	_update_targets()
	match action:
		Action.STRIKING:
			_update_strike(delta)
		Action.DODGING:
			_update_dodge(delta)
		Action.GUARDING:
			_update_guard(delta)
		Action.FALLEN:
			_update_fall(delta)
		Action.HURT:
			body.drive(body.velocity.move_toward(Vector3.ZERO, 20.0 * delta))
			if _action_left <= 0.0:
				_stop_action()
				# Whoever does not move sees the reaction to its end. One in the air ends with the fall.
				if not animator.is_showing(AIR_HURT):
					animator.settle_on()
		Action.DOWN:
			body.drive(Vector3.ZERO)
			if _action_left <= 0.0:
				_stand_again()
	if action == Action.FREE and body.is_physics_processing() and not body.is_busy() and not body.is_swimming():
		_start_next()
	_update_gun(delta)
	animator.is_worn = damageable.is_alive() and damageable.health < damageable.maximum_health * WORN_HEALTH
	_was_trigger_pulled = false


func _advance_timers(delta: float) -> void:
	_command_left = maxf(_command_left - delta, 0.0)
	if body.is_on_floor():
		_air_hits = 0
		_has_air_dodged = false
	_action_left = maxf(_action_left - delta, 0.0)
	_fists_left = FISTS_TIME if action != Action.FREE else maxf(_fists_left - delta, 0.0)
	_combo_left = maxf(_combo_left - delta, 0.0)
	_guard_rest = maxf(_guard_rest - delta, 0.0)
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
	elif _is_guard_held and _guard_rest <= 0.0 and not weapon.guard_clip.is_empty():
		_begin_guard()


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


func is_in_ultimate() -> bool:
	return _is_ultimate and action == Action.STRIKING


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
	var watched := _watched_direction()
	_dodge_direction = wish.normalized() if wish.length_squared() > 0.01 else -watched if watched != Vector3.ZERO else body.facing_direction()
	_dodge_facing = _dodge_direction
	var clip := &"Dodge"
	if watched != Vector3.ZERO and body.is_on_floor():
		clip = dodge_clip_for(watched, _dodge_direction)
		if clip != &"Dodge":
			_dodge_facing = watched
	body.struck_place = body.global_position if _dodge_facing != _dodge_direction else Vector3.INF
	_dodge_pace = DODGE_BACK_PACE if clip == &"Dodge_Back" else 1.0
	_effects.start_dash(_dodge_direction, DODGE_TIME)
	animator.play_action(clip, 0.0, 0.52 / DODGE_TIME if clip == &"Dodge" else 1.0, 0.06)
	animator.set_action_pace(1.0)
	_follow(_play(&"dodge", _middle()), _middle)


## Where the enemy is that she must not turn her back on; zero without one. A raised gun counts too.
func _watched_direction() -> Vector3:
	if weapon == null:
		return Vector3.ZERO
	var watched := lock_target
	if not is_instance_valid(watched) and weapon.is_gun():
		return _view_direction() if gunplay.is_raised() else Vector3.ZERO
	if not is_instance_valid(watched):
		watched = find_target(body.facing_direction(), MELEE_RANGE, MELEE_ANGLE)
	if watched == null:
		return Vector3.ZERO
	var gap := watched.global_position - body.global_position
	gap.y = 0.0
	return gap.normalized()


static func dodge_clip_for(watched: Vector3, way: Vector3) -> StringName:
	var angle := rad_to_deg(watched.signed_angle_to(way, Vector3.UP))
	if absf(angle) < DODGE_ASIDE:
		return &"Dodge"
	if absf(angle) > DODGE_BACK:
		return &"Dodge_Back"
	return &"Dodge_Left" if angle > 0.0 else &"Dodge_Right"


func _update_dodge(_delta: float) -> void:
	var progress := 1.0 - _action_left / DODGE_TIME
	if DODGE_TIME - _action_left > PERFECT_TIME:
		body.struck_place = Vector3.INF
	var speed := lerpf(DODGE_START_SPEED, DODGE_END_SPEED, progress)
	body.drive(_dodge_direction * speed * _dodge_pace, _dodge_facing, 0.0 if _has_air_dodged else NAN)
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
		if _dodge_facing != _dodge_direction and body.is_on_floor():
			# The clip still brings the feet back under her.
			if body.wish_direction().length_squared() < 0.01:
				body.velocity *= Vector3(0.4, 1.0, 0.4)
			animator.settle_on()


# --- Guard, and a fall -----------------------------------------------------------


func _begin_guard() -> void:
	action = Action.GUARDING
	_guard_time = 0.0
	_guard_push = Vector3.ZERO
	_guard_facing = body.facing_direction()
	_show_guard(weapon.guard_clip, 0.07)
	_play(&"stow", _attachment.global_position, -8.0)


func _show_guard(clip: StringName, blend: float) -> void:
	animator.play_action(clip, 0.0, 1.0, blend)
	animator.set_action_pace(1.0)


func _update_guard(delta: float) -> void:
	_guard_time += delta
	_action_left = maxf(_action_left, 0.0)
	var is_wanted := _command_left > 0.0 and _command in [&"attack", &"heavy", &"ultimate", &"dodge"]
	if not body.is_on_floor() or body.is_jump_waiting() or is_wanted or not _is_guard_held and _action_left <= 0.0:
		_guard_rest = GUARD_REST
		_stop_action()
		return
	if _action_left <= 0.0 and not animator.is_showing(weapon.guard_clip):
		_show_guard(weapon.guard_clip, 0.1)
	if is_instance_valid(target):
		_guard_facing = target.global_position - body.global_position
		_guard_facing.y = 0.0
	elif body.wish_direction().length_squared() > 0.01:
		_guard_facing = body.wish_direction()
	_guard_push = _guard_push.move_toward(Vector3.ZERO, 26.0 * delta)
	body.drive(_guard_push, _guard_facing)


## A blow from ahead meets the weapon. Returns true if nothing of it gets through.
func _meet_blow(hit: CombatHit) -> bool:
	if hit.source == null or hit.impact < 1:
		return false
	var gap := hit.source.global_position - body.global_position
	gap.y = 0.0
	if rad_to_deg(body.facing_direction().angle_to(gap)) > GUARD_ANGLE:
		return false
	var is_parried := _guard_time <= GUARD_PARRY_TIME
	var answer := weapon.parry_clip if is_parried else weapon.guard_break_clip if hit.impact > 1 else weapon.guard_hit_clip
	_action_left = animator.clip(answer).length
	_show_guard(answer, 0.03)
	if is_parried:
		reward_parry(hit.point)
		var enemy := hit.source as Enemy
		if enemy != null and enemy.attack != null and enemy.attack.shape != EnemyAttack.Shape.SHOT and not enemy.attack.is_unstoppable:
			enemy.turn_aside(gap.normalized() * 2.0)
		return true
	_guard_push = Vector3(hit.knockback.x, 0.0, hit.knockback.z) * GUARD_PUSH
	_play(&"shield_block", _attachment.global_position)
	hit.damage *= GUARD_DAMAGE
	hit.impact = 0
	return false


func _begin_fall(push: Vector3) -> void:
	action = Action.FALLEN
	_fall_time = 0.0
	_is_rising = false
	push.y = 0.0
	_fall_facing = -push.normalized()
	animator.play_action(&"Knockdown", 0.0, 1.0, 0.05)
	animator.set_action_pace(1.0)


## She flies as far as the clip does, lies for a moment, and gets up. A dodge brings her up sooner.
func _update_fall(delta: float) -> void:
	var before := _fall_time
	_fall_time += delta
	if _is_rising:
		body.drive(Vector3.ZERO, _fall_facing)
		if _fall_time >= animator.clip(&"Get_Up").length / GET_UP_PACE:
			_stop_action()
		return
	var fall := animator.clip(&"Knockdown")
	var step := ClipSampler.travel_at(fall, _fall_time) - ClipSampler.travel_at(fall, before)
	body.drive(Basis(Vector3.UP, atan2(_fall_facing.x, _fall_facing.z)) * step / delta, _fall_facing)
	if _fall_time > EARLIEST_RISE and _command == &"dodge" and _command_left > 0.0 and _can_dodge():
		_stop_action()
	elif _fall_time >= fall.length:
		_is_rising = true
		_fall_time = 0.0
		animator.play_action(&"Get_Up", 0.0, GET_UP_PACE, 0.05)
		animator.set_action_pace(1.0)


func _stop_action() -> void:
	if action == Action.STRIKING:
		_combo_left = COMBO_MEMORY
	strike.cancel()
	animator.end_action()
	_effects.stop_dash()
	body.struck_place = Vector3.INF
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
	return _is_countering or (_is_ultimate and action == Action.STRIKING) or action == Action.DOWN or action == Action.FALLEN or body.is_climbing()


func _guard(hit: CombatHit) -> bool:
	if action == Action.GUARDING:
		return _meet_blow(hit)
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
	if hit.impact > 1 and hit.knockback.length() >= KNOCKDOWN_PUSH and body.is_on_floor():
		_begin_fall(hit.knockback)
		return
	action = Action.HURT
	_action_left = HEAVY_HURT_TIME if hit.impact > 1 else HURT_TIME
	body.velocity = Vector3(hit.knockback.x, body.velocity.y, hit.knockback.z)
	animator.play_action(HitReaction.of_hit(hit, body.facing_direction()) if body.is_on_floor() else AIR_HURT, 0.0, 1.0, 0.05)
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

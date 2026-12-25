class_name Enemy
extends CharacterBody3D
## Any enemy: a body whose health, senses, movement, and attacks all come from its EnemyData.
## This script decides what it does now. EnemySenses knows the player, EnemyMover walks,
## Damageable counts health and daze, and EnemyDirector hands out turns among all of them.
## A subclass or a child only shows it: signals and `state` tell a model what to play.

signal state_changed(state: State)
## A blow of the player landed, and how it suited this enemy.
signal struck(hit: CombatHit, amount: float, answer: Answer)
signal attack_began(attack: EnemyAttack)
signal attack_struck(attack: EnemyAttack)
## One cut or one shot of an attack, counted from 0.
signal cut_began(attack: EnemyAttack, cut: int)
## A blow of its own body or weapon reached the player.
signal landed(attack: EnemyAttack)
## A moment that wants a sound or an effect, by name: notice, warning, daze, fall, ...
signal cued(moment: StringName, place: Vector3)
## The body has lain long enough and may be taken away.
signal gone(enemy: Enemy)

## Up to DEAD it leaves the player alone; everything after that is a fight. BROKEN is what
## a machine calls DEAD.
enum State {
	RESTING, PATROLLING, NOTICING, RETURNING, DEAD, BROKEN = DEAD,
	CHASING, CIRCLING, KEEPING_AWAY, WARNING, STRIKING, RECOVERING, STAGGERED, OPEN, FLEEING,
}
enum Answer { NORMAL, WEAK, RESISTED }

const TARGET_LAYER := 4
const DULL := Color(0.62, 0.62, 0.68)
## Of its running speed, while it waits for its turn.
const CIRCLE_SPEED := 0.35
## It stops this far inside the range of its attack.
const CLOSE_IN := 0.8
## How often it thinks again about which attack comes next.
const CHOICE_INTERVAL := 0.5
const NOTICE_LIMIT := 4.0
## A shield covers this many degrees to each side.
const SHIELD_ANGLE := 65.0
const HOP_TIME := 0.25
## A weapon lands on the player's body, which begins this far before its middle.
const BODY_DEPTH := 0.2
const VANISH_AGAIN := 2.0
const VANISH_GAP := 1.3
const FLEE_TIME := 6.0
## A crowd of blows does not make it cry out more often than this.
const HURT_REST := 0.55
## Moments that its voice carries.
const VOICED: Array[StringName] = [&"notice", &"hurt", &"fall", &"effort", &"order"]
const PATROL_REST := Vector2(3.0, 7.0)
## Seconds without getting anywhere before it gives up, and before it is put home.
const STUCK_GIVES_UP := 5.0
const STUCK_GOES_HOME := 3.0
const STUCK_GOES_HOME_SEEN := 12.0

@export var data: EnemyData
@export_range(1, 30) var level: int = 1
## Takes hits but never fights.
@export var is_passive: bool = false

var state := State.RESTING
var state_time: float = 0.0
var director: EnemyDirector
var senses: EnemySenses
var mover: EnemyMover
## The attack that is coming or running, and the one that is planned next.
var attack: EnemyAttack
var next_attack: EnemyAttack
## White hot when struck, and cools to 0.
var hurt_glow: float = 0.0
var is_asleep: bool = false
## Set by whoever takes it from the pool; one that stands in a scene settles on the ground.
var is_spawned: bool = false

var _home: Vector3
## Where its last stroll ended, from its home.
var _stray := Vector3.ZERO
var _aim := Vector3.FORWARD
var _spot := Vector3.ZERO
## The way it circles: 1 or -1.
var _side: float = 1.0
var _goal := Vector3.INF
## The last blow met its shield.
var _was_shielded: bool = false
var _has_struck: bool = false
var _cut: int = -1
var _has_begun: bool = false
var _has_fled: bool = false
var _has_glinted: bool = false
var _quiet_until: float = 0.0
var _stop_left: float = 0.0
var _clock: float = 0.0
var _choice_left: float = 0.0
var _steady_until: float = 0.0
var _rest_until: float = 0.0
var _ready_at: Dictionary[EnemyAttack, float] = {}
var _shape: CollisionShape3D
var _warning: EnemyWarning

@onready var damageable: Damageable = $Damageable


func _ready() -> void:
	if data == null or not data.report():
		if data == null:
			push_error("%s has no enemy data." % name)
		set_physics_process(false)
		set_process(false)
		return
	add_to_group(PlayerCombat.TARGET_GROUP)
	collision_layer = TARGET_LAYER
	collision_mask = 1 | TARGET_LAYER
	floor_snap_length = 0.3
	# Each slide is a query; three are enough for a corner on a slope.
	max_slides = 3
	_shape = $CollisionShape3D
	if _shape.shape == null:
		var body := CapsuleShape3D.new()
		body.radius = data.size.radius
		body.height = data.size.height
		_shape.shape = body
		_shape.position.y = data.size.height * 0.5
	senses = EnemySenses.new(self)
	mover = EnemyMover.new(self)
	_warning = EnemyWarning.new(data.size.height)
	add_child(_warning)
	damageable.guard = _guard
	damageable.damaged.connect(_on_damaged)
	damageable.dazed.connect(_on_dazed)
	damageable.daze_ended.connect(func() -> void: _enter(State.CHASING))
	damageable.died.connect(_on_died)
	_home = global_position
	if not is_spawned:
		_settle.call_deferred()


## Stands on the ground below its marker, wherever the terrain is.
func _settle() -> void:
	if not is_inside_tree():
		return
	var query := PhysicsRayQueryParameters3D.create(
		_home + Vector3.UP * 60.0, _home + Vector3.DOWN * 200.0, 1
	)
	var found := get_world_3d().direct_space_state.intersect_ray(query)
	EnemyDirector.of(self).admit(self)
	start(found["position"] + Vector3.UP * 0.1 if not found.is_empty() else _home)


## Begins a new life at a place. Nothing of an earlier one stays.
func start(place: Vector3, facing: Vector3 = Vector3.FORWARD) -> void:
	_home = place
	# The look turns with the aim. A spawner that is turned must not turn it once more.
	global_transform = Transform3D(Basis.IDENTITY, place + Vector3.UP * data.role.hover_height)
	velocity = Vector3.ZERO
	_aim = facing
	damageable.maximum_health = EnemyScaling.health(data, level)
	damageable.daze_limit = EnemyScaling.daze_limit(data)
	damageable.daze_duration = data.rank.daze_seconds
	damageable.body_height = data.size.height
	for kind: CombatHit.Kind in CombatHit.Kind.values():
		damageable.kind_scales[kind] = data.scale_for(kind)
	damageable.restore()
	attack = data.attacks[0]
	next_attack = null
	hurt_glow = 0.0
	_goal = Vector3.INF
	_stray = Vector3.ZERO
	_spot = place
	_has_struck = false
	_cut = -1
	_has_begun = false
	_has_fled = false
	_stop_left = 0.0
	_clock = 0.0
	_choice_left = 0.0
	_steady_until = 0.0
	_quiet_until = 0.0
	_rest_until = randf_range(PATROL_REST.x, PATROL_REST.y)
	_ready_at.clear()
	_shape.set_deferred(&"disabled", false)
	senses.reset()
	mover.reset()
	visible = true
	fall_asleep(false)
	_enter(State.RESTING)
	reset_physics_interpolation()


func _exit_tree() -> void:
	if director != null:
		director.dismiss(self)


# --- What others may ask ----------------------------------------------------------


func is_engaged() -> bool:
	return state > State.DEAD


func is_attacking() -> bool:
	return state == State.WARNING or state == State.STRIKING


func aim() -> Vector3:
	return _aim


func home() -> Vector3:
	return _home


## Where it is going, or INF when it only moves about.
func goal() -> Vector3:
	if state == State.CHASING:
		return senses.last_place
	return _goal if state == State.PATROLLING or state == State.RETURNING or state == State.RESTING else Vector3.INF


func can_be_parried() -> bool:
	return state == State.WARNING and attack.parry_time > 0.0 and state_time > attack.warning - attack.parry_time


func is_weak_point(point: Vector3) -> bool:
	var height := data.size.height
	if data.weak_above < 1.0 and point.y - global_position.y > data.weak_above * height:
		return true
	if data.weak_points.is_empty():
		return false
	var local := Basis.looking_at(_aim).inverse() * (point - global_position)
	for ball in data.weak_points:
		# Shots end on the capsule round the body, so a little beside the ball still counts.
		if local.distance_to(Vector3(ball.x, ball.y, ball.z)) <= ball.w:
			return true
	return false


## A companion saw the player.
func answer_call(place: Vector3) -> void:
	if is_passive or is_engaged() or state == State.DEAD:
		return
	fall_asleep(false)
	senses.learn(place)
	_enter(State.CHASING)


## Far from everyone it does nothing at all, and costs nothing.
func fall_asleep(wanted: bool) -> void:
	if wanted and not is_asleep and (state == State.RETURNING or state == State.PATROLLING):
		go_home_at_once()
	is_asleep = wanted
	set_physics_process(not wanted)
	set_process(not wanted)
	damageable.set_physics_process(not wanted)


func go_home_at_once() -> void:
	global_position = _home + Vector3.UP * mover.hover
	velocity = Vector3.ZERO
	_stray = Vector3.ZERO
	mover.stuck_for = 0.0
	_enter(State.RESTING)
	reset_physics_interpolation()


## Reports a moment by name and plays the recording that the data gives it, or the one of
## another moment.
func cue(moment: StringName, sounds_as: StringName = &"") -> void:
	if moment.is_empty():
		return
	var place := Damageable.middle_of(self)
	cued.emit(moment, place)
	_say(sounds_as if not sounds_as.is_empty() else moment, place)


func _say(moment: StringName, place: Vector3) -> void:
	var sound := data.sound_for(moment)
	if sound.is_empty():
		return
	var is_warning := moment == &"warning_parry" or moment == &"warning_dodge" or moment == &"glint"
	CombatEffects.of(self).play_sound(
		sound, place, 0.0, SoundBank.Rank.WARNING if is_warning else SoundBank.Rank.ENEMY,
		data.voice_pitch if moment in VOICED else 1.0
	)


## Where its projectiles leave.
func muzzle() -> Vector3:
	return Damageable.middle_of(self) + _aim * data.size.radius


# --- Blows taken ------------------------------------------------------------------


func _guard(hit: CombatHit) -> bool:
	_was_shielded = _is_shielded_from(hit)
	if _was_shielded:
		hit.damage *= data.front_scale
	if not hit.is_melee or not can_be_parried():
		return false
	turn_aside(hit.knockback)
	var fighter := hit.source.get_node_or_null(^"Combat") as PlayerCombat
	if fighter != null:
		fighter.reward_parry(hit.point)
	return true


## Its blow was struck aside: it staggers, and is nearer to a daze.
func turn_aside(push: Vector3) -> void:
	if attack == null:
		return
	hurt_glow = 1.0
	velocity = push * 3.0 * data.size.knockback_scale
	var daze := attack.parry_daze
	_enter(State.STAGGERED)
	damageable.add_daze(daze)


func _is_shielded_from(hit: CombatHit) -> bool:
	if data.front_scale >= 1.0 or hit.source == null:
		return false
	if is_attacking() or state in [State.RECOVERING, State.STAGGERED, State.OPEN]:
		return false
	var towards := hit.source.global_position - global_position
	towards.y = 0.0
	return _aim.angle_to(towards) < deg_to_rad(SHIELD_ANGLE)


func _on_damaged(hit: CombatHit, amount: float) -> void:
	hurt_glow = 1.0
	_stop_left = maxf(_stop_left, hit.hit_stop)
	if hit.source != null:
		senses.learn(hit.source.global_position)
	var openness := damageable.kind_scales[hit.kind]
	var answer := Answer.NORMAL
	if openness != 1.0:
		answer = Answer.WEAK if openness > 1.0 else Answer.RESISTED
	if _was_shielded:
		answer = Answer.RESISTED
	var is_big := hit.is_weak_point or damageable.is_dazed() or hit.impact > 1
	var tone := EffectPalette.tone(&"sword").base if hit.is_weak_point or answer == Answer.WEAK else Color.WHITE
	if answer == Answer.RESISTED:
		tone = DULL
	var above := global_position + Vector3.UP * 1.7 * data.size.height / Damageable.USUAL_HEIGHT
	CombatEffects.of(self).number(above, amount, tone, is_big)
	velocity += hit.knockback * 2.0 * data.size.knockback_scale
	struck.emit(hit, amount, answer)
	if _was_shielded:
		_say(&"blocked", hit.point)
	elif damageable.is_alive() and not is_passive and _clock >= _quiet_until:
		_quiet_until = _clock + HURT_REST
		_say(&"hurt", Damageable.middle_of(self))
	if state == State.OPEN or not damageable.is_alive():
		return
	if hit.impact >= _impact_needed() and _clock >= _steady_until:
		_steady_until = _clock + data.stagger_time + data.rank.stagger_rest if data.rank.stagger_rest > 0.0 else 0.0
		_enter(State.STAGGERED)
	elif not is_engaged():
		_enter(State.CHASING)


## The impact that staggers it now.
func _impact_needed() -> int:
	if not is_attacking():
		return data.size.flinch_impact
	return data.size.break_impact if not attack.is_unstoppable else 3


## Whether the last blow met a shield.
func was_shielded() -> bool:
	return _was_shielded


func _on_dazed() -> void:
	_enter(State.OPEN)
	EnemyEffects.daze(CombatEffects.of(self), Damageable.middle_of(self))
	cue(&"daze")


func _on_died() -> void:
	_enter(State.DEAD)
	_shape.set_deferred(&"disabled", true)
	EnemyEffects.fall(CombatEffects.of(self), Damageable.middle_of(self), data.size.height / Damageable.USUAL_HEIGHT, data.tone())
	cue(&"fall")


# --- States -----------------------------------------------------------------------


func _enter(next: State) -> void:
	var was_engaged := is_engaged()
	state = next
	state_time = 0.0
	_has_begun = false
	if not is_attacking():
		if director != null:
			director.free_turn(self)
		_warning.stop()
	mover.hover = _hover_height()
	state_changed.emit(next)
	if is_engaged() != was_engaged and director != null:
		director.note_fight(self, is_engaged())
		if is_engaged() and not is_passive:
			cue(&"notice")


## A flyer comes down for a blow of its own body, and falls when it is dazed or dead.
func _hover_height() -> float:
	if state == State.OPEN or state == State.DEAD:
		return 0.0
	var is_near := attack.shape == EnemyAttack.Shape.FAN or attack.shape == EnemyAttack.Shape.LINE
	return minf(data.role.hover_height, 0.3) if is_attacking() and is_near else data.role.hover_height


func _physics_process(delta: float) -> void:
	if director == null:
		return
	var scale := CombatClock.enemy_scale()
	delta *= scale
	hurt_glow = move_toward(hurt_glow, 0.0, delta * 7.0)
	if _stop_left > 0.0:
		_stop_left -= delta
		return
	state_time += delta
	_clock += delta
	if not is_passive and state != State.DEAD:
		senses.advance(delta, director.player)
	var push := _act(delta)
	if state != State.DEAD:
		mover.move(push, delta, state != State.STRIKING, scale)


## What this tick's state does; returns the wanted level velocity.
func _act(delta: float) -> Vector3:
	match state:
		State.RESTING:
			return _rest()
		State.PATROLLING:
			return _patrol()
		State.NOTICING:
			return _notice()
		State.RETURNING:
			return _return()
		State.CHASING, State.CIRCLING, State.KEEPING_AWAY:
			return _fight(delta)
		State.WARNING:
			return _warn()
		State.STRIKING:
			return _strike()
		State.RECOVERING:
			if state_time >= attack.recovery:
				_enter(State.CHASING)
			elif state_time < HOP_TIME:
				return -_aim * attack.hop_back
		State.STAGGERED:
			if state_time >= data.stagger_time:
				_enter(State.CHASING)
		State.FLEEING:
			return _flee()
		State.DEAD:
			_lie_dead()
	return Vector3.ZERO


## True when it found the player, or a sound to look into, and is in another state now.
func _looks_up() -> bool:
	if is_passive or not _is_player_alive():
		return false
	if senses.sees:
		_enter(State.NOTICING if data.notice_time > 0.0 else State.CHASING)
		return true
	if senses.has_heard:
		_enter(State.NOTICING)
		return true
	return false


func _rest() -> Vector3:
	if _looks_up():
		return Vector3.ZERO
	var push := _walk_to(_home + _stray, 0.4)
	if push == Vector3.ZERO and data.patrol_radius > 0.0 and state_time > _rest_until:
		_goal = _home + director.scatter(data.patrol_radius)
		_enter(State.PATROLLING)
	elif mover.stuck_for > 1.0:
		_enter(State.RETURNING)
	return push


func _patrol() -> Vector3:
	if _looks_up():
		return Vector3.ZERO
	var push := _walk_to(_goal, 0.6)
	if push == Vector3.ZERO or mover.stuck_for > 1.0:
		_pause_here()
	return push


## Stands where a stroll ended for a while.
func _pause_here() -> void:
	_rest_until = randf_range(PATROL_REST.x, PATROL_REST.y)
	_stray = global_position - _home
	_enter(State.RESTING)


## Turns to what it saw or heard. Long enough in sight, and the fight begins.
func _notice() -> Vector3:
	senses.has_heard = false
	_turn_to(senses.last_place)
	if not _is_player_alive():
		_enter(State.RETURNING)
	elif senses.sees and senses.seen_for >= data.notice_time:
		_enter(State.CHASING)
		director.call_companions(self)
	elif not senses.sees and state_time > NOTICE_LIMIT:
		_enter(State.RETURNING)
	elif not senses.sees and state_time > 0.6:
		var gap := senses.last_place - global_position
		gap.y = 0.0
		# A sound is looked into, but not beyond the leash.
		if gap.length() > 2.0 and global_position.distance_to(_home) < _leash():
			return _aim * data.walk_speed
	return Vector3.ZERO


func _return() -> Vector3:
	_stray = Vector3.ZERO
	var push := _walk_to(_home, 0.6)
	if push == Vector3.ZERO:
		_enter(State.RESTING)
	elif senses.sees and not is_passive and _is_player_alive() and _is_near_home_again():
		_enter(State.CHASING)
	elif mover.stuck_for > STUCK_GOES_HOME:
		var is_hidden := not director.is_in_view(global_position, data.size.height) and not director.is_in_view(_home, data.size.height)
		if is_hidden or mover.stuck_for > STUCK_GOES_HOME_SEEN:
			go_home_at_once()
			push = Vector3.ZERO
	return push


## Both back within half the leash; without this it would turn round at the leash for ever.
func _is_near_home_again() -> bool:
	var half := _leash() * 0.5
	return global_position.distance_to(_home) < half and senses.last_place.distance_to(_home) < half


func _fight(delta: float) -> Vector3:
	if _gives_up():
		return Vector3.ZERO
	if not _has_fled and damageable.health < damageable.maximum_health * data.family.flee_below:
		_has_fled = true
		_enter(State.FLEEING)
		return Vector3.ZERO
	_turn_to(senses.last_place)
	var gap := senses.last_place - global_position
	gap.y = 0.0
	var distance := gap.length()
	if not senses.sees and not data.sees_through_cover:
		_show_state(State.CHASING)
		return _aim * data.run_speed if distance > 1.0 else Vector3.ZERO
	_choice_left -= delta
	if _choice_left <= 0.0 or next_attack == null:
		_choice_left = CHOICE_INTERVAL
		next_attack = _choose(distance)
		_side = director.open_side(self)
	var has_turn := next_attack != null and director.has_turn(self)
	if has_turn and next_attack.suits(distance):
		if next_attack.vanishes and not _vanish(next_attack):
			_ready_at[next_attack] = _clock + VANISH_AGAIN
			next_attack = null
			return Vector3.ZERO
		director.take_turn(self)
		attack = next_attack
		next_attack = null
		_enter(State.WARNING)
		return Vector3.ZERO
	if distance < data.role.keeps_away:
		_show_state(State.KEEPING_AWAY)
		return -_aim * data.run_speed
	# Those who wait keep a step away and circle.
	var room := data.attack_range() + data.role.wait_gap
	if has_turn:
		room = maxf(next_attack.to_range * CLOSE_IN, data.role.keeps_away)
	if distance > room:
		_show_state(State.CHASING)
		return _aim * data.run_speed
	if has_turn and distance < next_attack.from_range:
		_show_state(State.KEEPING_AWAY)
		return -_aim * data.run_speed
	_show_state(State.CIRCLING)
	var push := _aim.cross(Vector3.UP) * _side
	# One that waits makes room for those who have the turn.
	if not has_turn and distance < room - 1.0:
		push -= _aim
	return push * data.run_speed * CIRCLE_SPEED


## Stands behind the player, or beside them when there is no room. False when there is none.
func _vanish(blow: EnemyAttack) -> bool:
	var middle := director.player.global_position
	for turn: float in [0.0, 40.0, -40.0, 80.0, -80.0]:
		var place := mover.free_place(middle + _aim.rotated(Vector3.UP, deg_to_rad(turn)) * maxf(blow.reach * 0.75, VANISH_GAP), middle)
		if not place.is_finite():
			continue
		var effects := CombatEffects.of(self)
		EnemyEffects.vanish(effects, Damageable.middle_of(self), data.tone(), true)
		global_position = place
		velocity = Vector3.ZERO
		mover.reset()
		_turn_to(middle)
		EnemyEffects.vanish(effects, Damageable.middle_of(self), data.tone(), false)
		cue(&"vanish")
		reset_physics_interpolation()
		return true
	return false


## Its leader fell: it loses its turn and a moment.
func falter() -> void:
	if is_engaged() and state != State.OPEN:
		_enter(State.STAGGERED)


## Changes between the ways to move in a fight without starting the state over each tick.
func _show_state(wanted: State) -> void:
	if state != wanted:
		_enter(wanted)


func _gives_up() -> bool:
	if is_passive or director.player == null:
		_enter(State.RESTING)
		return true
	if not _is_player_alive():
		_enter(State.RETURNING)
		return true
	var is_lost := (
		global_position.distance_to(senses.last_place) > data.lose_range
		or (not data.sees_through_cover and senses.unseen_for > data.memory)
		or (data.sees_through_cover and not senses.sees and state_time > EnemySenses.LOOK_INTERVAL * 2.0)
	)
	if not is_lost and global_position.distance_to(_home) <= _leash() and mover.stuck_for < STUCK_GIVES_UP:
		return false
	damageable.restore()
	_enter(State.RETURNING)
	return true


func _leash() -> float:
	return data.leash * data.rank.leash_scale


func _is_player_alive() -> bool:
	return director.player_life != null and director.player_life.is_alive()


## An attack that is ready, by weight; one that suits the distance now goes first.
func _choose(distance: float) -> EnemyAttack:
	var best: Array[EnemyAttack] = []
	var others: Array[EnemyAttack] = []
	for one in data.attacks:
		if _clock < _ready_at.get(one, 0.0) or damageable.health > damageable.maximum_health * one.health_below:
			continue
		if one.shape == EnemyAttack.Shape.AID and not director.is_companion_hurt(self, one.reach):
			continue
		if one.shape == EnemyAttack.Shape.ORDER and director.waiting_companions(self, one.reach).is_empty():
			continue
		(best if one.suits(distance) else others).append(one)
	return director.pick(best if not best.is_empty() else others)


func _warn() -> Vector3:
	if not _has_begun:
		_has_begun = true
		_has_glinted = false
		_cut = -1
		var answer := &"order" if attack.is_help() else &"warning_parry" if attack.parry_time > 0.0 else &"warning_dodge"
		cue(attack.warning_cue, answer if attack.warning_cue == &"warning" else &"")
		attack_began.emit(attack)
	if state_time >= attack.warning:
		_enter(State.STRIKING)
		return Vector3.ZERO
	if state_time < attack.warning - attack.aim_fixed and director.player != null:
		_turn_to(director.player.global_position)
		_spot = director.player.global_position
	if not _has_glinted and can_be_parried():
		_has_glinted = true
		_say(&"glint", Damageable.middle_of(self))
	var travel := attack.lunge_length(data.acceleration) if attack.lunge > 0.0 else 0.0
	var travelled := attack.lunge * maxf(state_time - attack.warning + attack.step_time, 0.0)
	var body := BODY_DEPTH if data.swing_of(attack) != null else 0.0
	_warning.show_at(attack, state_time, global_position, _aim, _spot, travel, travelled, body)
	return _aim * attack.lunge if state_time > attack.warning - attack.step_time else Vector3.ZERO


func _strike() -> Vector3:
	if not _has_begun:
		_has_begun = true
		_warning.stop()
		cue(attack.strike_cue)
		if not attack.is_help():
			_say(&"effort", Damageable.middle_of(self))
		attack_struck.emit(attack)
		director.note_strike(self, attack)
		_show_strike()
		match attack.shape:
			EnemyAttack.Shape.AID:
				director.mend_companions(self, attack)
			EnemyAttack.Shape.ORDER:
				director.order_companions(self, attack)
			EnemyAttack.Shape.SPOT when attack.lingers > 0.0:
				director.leave_patch(self, attack, _spot)
	var cut := attack.cut_at(state_time)
	if cut > _cut:
		_cut = cut
		_has_struck = false
		cut_began.emit(attack, cut)
		if attack.shape == EnemyAttack.Shape.SHOT:
			director.shoot(self, attack)
	if cut >= 0 and not _has_struck and director.player != null:
		if attack.covers(global_position, _aim, _spot, _nearest_of_player()):
			_has_struck = true
			if land(attack, director.player.global_position + Vector3.UP, _aim) == Damageable.Result.LANDED:
				landed.emit(attack)
	if state_time >= attack.active:
		_ready_at[attack] = _clock + attack.recovery + attack.cooldown
		_enter(State.RECOVERING)
	return _aim * attack.lunge


## Only blows on a place of the ground have a picture here; weapons and shots draw their own.
func _show_strike() -> void:
	if attack.shape == EnemyAttack.Shape.SPOT:
		EnemyEffects.strike_ground(CombatEffects.of(self), _spot, attack.reach, data.tone())
	elif attack.shape == EnemyAttack.Shape.FAN and attack.angle >= 360.0:
		EnemyEffects.strike_ground(CombatEffects.of(self), global_position, attack.reach, data.tone())


func _nearest_of_player() -> Vector3:
	var middle := director.player.global_position
	if director.player.struck_place.is_finite():
		middle = director.player.struck_place
	if data.swing_of(attack) == null or attack.shape == EnemyAttack.Shape.SPOT:
		return middle
	var gap := global_position - middle
	gap.y = 0.0
	return middle + gap.limit_length(BODY_DEPTH)


## A blow or a projectile of this enemy reaches the player.
func land(blow: EnemyAttack, point: Vector3, along: Vector3) -> Damageable.Result:
	var hit := CombatHit.new()
	hit.damage = EnemyScaling.damage(data, blow.damage, level)
	hit.impact = blow.impact
	hit.source = self
	hit.knockback = along * blow.knockback
	hit.point = point
	hit.sweep = along
	var result := director.player_life.take(hit)
	if result == Damageable.Result.LANDED:
		HitEffects.on_player(CombatEffects.of(self), point, along, data.tone(), blow.impact > 1)
	return result


## Burning ground of this enemy hurts the player without a push.
func singe(damage: float, point: Vector3) -> void:
	var hit := CombatHit.new()
	hit.damage = EnemyScaling.damage(data, damage, level)
	hit.impact = 0
	hit.source = self
	hit.point = point
	hit.sweep = Vector3.UP
	director.player_life.take(hit)


func _flee() -> Vector3:
	var away := global_position - senses.last_place
	away.y = 0.0
	if state_time > FLEE_TIME or away.length() > data.lose_range * 0.8 or global_position.distance_to(_home) > _leash():
		_enter(State.RETURNING)
		return Vector3.ZERO
	_aim = away.normalized() if away.length_squared() > 0.01 else _aim
	return _aim * data.run_speed * 1.1


func _lie_dead() -> void:
	if state_time >= data.remains_time:
		visible = false
		set_physics_process(false)
		gone.emit(self)
		if not is_spawned:
			queue_free()


func _walk_to(place: Vector3, near: float) -> Vector3:
	var gap := place - global_position
	gap.y = 0.0
	_goal = place
	if gap.length() < near:
		return Vector3.ZERO
	_aim = gap.normalized()
	return _aim * data.walk_speed


func _turn_to(place: Vector3) -> void:
	var gap := place - global_position
	gap.y = 0.0
	if gap.length_squared() > 0.01:
		_aim = gap.normalized()

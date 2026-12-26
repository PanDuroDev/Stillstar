class_name Enemy
extends CharacterBody3D
## Any enemy: a body whose health, senses, movement, and attacks all come from its EnemyData.
## EnemyMind decides what it does next, and this script does it: blows given and taken, and
## the steps that the tasks of the mind ask for. EnemySenses knows the player, EnemyMover
## walks, Damageable counts health and daze, and EnemyDirector hands out turns among them all.
## A subclass or a child only shows it: signals, `state`, and `gesture` tell what to play.

signal state_changed(state: State)
## A small thing to show for some seconds: guard, look_about, stretch, chat, call, duck,
## shrink, reload, or taunt. An empty name ends it, and so does the next state.
signal gestured(gesture: StringName, seconds: float)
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

## What a body does, for all who show it or ask. Up to DEAD it leaves the player alone;
## everything after that is a fight. BROKEN is what a machine calls DEAD.
enum State {
	RESTING, PATROLLING, NOTICING, SEARCHING, ALARMED, RETURNING, DEAD, BROKEN = DEAD,
	CHASING, CIRCLING, KEEPING_AWAY, TAKING_COVER, FLANKING, DODGING, TAUNTING,
	WARNING, STRIKING, RECOVERING, STAGGERED, OPEN, FLEEING,
}
enum Answer { NORMAL, WEAK, RESISTED }

const TARGET_LAYER := 4
const DULL := Color(0.62, 0.62, 0.68)
## How often it thinks again about which attack comes next.
const CHOICE_INTERVAL := 0.5
## A shield covers this many degrees to each side.
const SHIELD_ANGLE := 65.0
const HOP_TIME := 0.25
## A weapon lands on the player's body, which begins this far before its middle.
const BODY_DEPTH := 0.2
const VANISH_AGAIN := 2.0
const VANISH_GAP := 1.3
## A crowd of blows does not make it cry out more often than this.
const HURT_REST := 0.55
## Moments that its voice carries.
const VOICED: Array[StringName] = [&"notice", &"hurt", &"fall", &"effort", &"order"]
## Seconds without getting anywhere before it gives up a fight.
const STUCK_GIVES_UP := 5.0
## A shot from beyond its reach keeps its head down this long.
const FRIGHT_TIME := Vector2(6.0, 10.0)
## Cover in a fight, and once in its life when it is badly hurt.
const COVER_TIME := Vector2(1.5, 2.8)
const FALL_BACK_TIME := 3.5
## How often a gun that rests on it may send it into cover, and from how far away.
const COVER_REST := 4.0
const AIM_FEAR := 9.0
const BLOW_TIME := 0.4
const BLOW_REST := 3.0
## Courage lets it follow a shooter farther than usual, up to this much of its reach.
const BRAVE_REACH := 0.6
## Of the waiting ring's width while the player is busy and it presses.
const PRESSING := 0.3
const WEAVE_TIME := 0.6
const RING_INSIDE := 0.5
const NARROWEST_RING := 3.8
const WIDEST_RING := 6.0
const RING_NEAR := 0.4
const RING_TURN := 0.5
## This far off its place it runs.
const RING_HURRY := 1.5
const RING_STUCK := 1.0
const WEAVE_ANGLE := deg_to_rad(32.0)
## Pushed farther than this from its post, it walks back.
const POST_SLACK := 1.2
## A post this far above the ground is a floor that nobody strolls from.
const RAISED := 1.0
## How often a stroll follows the camp's round.
const ROUND_CHANCE := 0.4

@export var data: EnemyData
@export_range(1, 30) var level: int = 1
## Takes hits but never fights.
@export var is_passive: bool = false

var state := State.RESTING
var state_time: float = 0.0
var director: EnemyDirector
var senses: EnemySenses
var mover: EnemyMover
var mind: EnemyMind
## What it knows about its camp; null for one that lives nowhere in particular.
var camp: CampGround
## It has something to guard and does not stroll.
var is_sentry: bool = false
## What it shows beside its state, or empty.
var gesture: StringName = &""
## The attack that is coming or running, and the one that is planned next.
var attack: EnemyAttack
var next_attack: EnemyAttack
## White hot when struck, and cools to 0.
var hurt_glow: float = 0.0
var is_asleep: bool = false
## Set by whoever takes it from the pool; one that stands in a scene settles on the ground.
var is_spawned: bool = false

var _home: Vector3
## Its first way to look.
var _facing := Vector3.FORWARD
## Where its last stroll ended, from its home.
var _stray := Vector3.ZERO
var _aim := Vector3.FORWARD
var _spot := Vector3.ZERO
## The way it circles: 1 or -1.
var _side: float = 1.0
var _goal := Vector3.INF
## The level velocity that it wants, until something else is asked of it.
var _push := Vector3.ZERO
var _is_facing_player: bool = false
var _gesture_left: float = 0.0
## Who shoots at it from where, and how long it stays down.
var _threat := Vector3.ZERO
var _cover_until: float = 0.0
var _cover_again: float = 0.0
var _has_fallen_back: bool = false
var _blow_until: float = 0.0
var _blow_again: float = 0.0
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
	# A sleeper can still be shot.
	disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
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
	mind = EnemyMind.new(self)
	add_child(mind)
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
	_facing = facing
	camp = null
	is_sentry = false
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
	_cover_until = 0.0
	_cover_again = 0.0
	_has_fallen_back = false
	_blow_until = 0.0
	_blow_again = 0.0
	_ready_at.clear()
	_shape.set_deferred(&"disabled", false)
	senses.reset()
	mover.reset()
	visible = true
	fall_asleep(false)
	_enter(State.RESTING)
	mind.follow(State.RESTING, true)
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


## Between two blows, with nothing that it must finish.
func is_waiting() -> bool:
	return state >= State.CHASING and state <= State.TAUNTING and state != State.DODGING


## Where it is going, or INF when it only moves about.
func goal() -> Vector3:
	return senses.last_place if state == State.CHASING and not _goal.is_finite() else _goal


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


## Far from everyone it neither moves nor thinks. Whatever happens to it wakes it at once.
func fall_asleep(wanted: bool) -> void:
	if wanted and not is_asleep and state != State.RESTING:
		go_home_at_once()
	is_asleep = wanted
	set_physics_process(not wanted)
	set_process(not wanted)
	damageable.set_physics_process(not wanted)
	# The skeleton and the nodes of the mind have loops of their own.
	process_mode = Node.PROCESS_MODE_DISABLED if wanted else Node.PROCESS_MODE_INHERIT


func _wake() -> void:
	if is_asleep:
		fall_asleep(false)


## Whether it has nothing to do. One that is on its way first gets there, or out of view.
func may_sleep(is_shown: bool) -> bool:
	if senses.has_heard or senses.has_trace or _clock < _cover_until:
		return false
	return state == State.RESTING or not is_shown and (state == State.PATROLLING or state == State.RETURNING)


func go_home_at_once() -> void:
	global_position = _home + Vector3.UP * mover.hover
	velocity = Vector3.ZERO
	mover.stuck_for = 0.0
	arrive_home()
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
	_wake()
	hurt_glow = 1.0
	_stop_left = maxf(_stop_left, hit.hit_stop)
	if hit.source != null:
		senses.learn(hit.source.global_position)
		if not is_passive and global_position.distance_to(hit.source.global_position) > reach():
			_keep_down(hit.source.global_position)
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
		_enter(State.ALARMED if _clock < _cover_until else State.CHASING)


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
	_wake()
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
	stand()
	gesticulate(&"", 0.0)
	if not is_attacking():
		if director != null:
			director.free_turn(self)
		_warning.stop()
	mover.hover = _hover_height()
	# Whoever gives up a fight is whole again.
	if next == State.RETURNING and not is_passive:
		damageable.restore()
	mind.follow(next)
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
	if _gesture_left > 0.0:
		_gesture_left -= delta
		if _gesture_left <= 0.0:
			gesticulate(&"", 0.0)
	if not is_passive and state != State.DEAD:
		senses.advance(delta, director.player)
	if _is_facing_player:
		_turn_to(senses.last_place)
	mind.think(delta)
	if state != State.DEAD:
		mover.move(_push, delta, state != State.STRIKING and state != State.DODGING, scale)


# --- What the tasks of the mind ask -------------------------------------------------


# The conditions of a branch are asked again at every thought, so each holds until its
# branch is done.


## Somebody is in sight or was heard, and it may care.
func senses_somebody() -> bool:
	if is_passive or not _is_player_alive() or not (senses.sees or senses.has_heard):
		return false
	# Without this it would turn round at the leash for ever.
	return state != State.RETURNING or _is_near_home_again()


func is_away_from_post() -> bool:
	if state == State.PATROLLING or state == State.RETURNING:
		return state == State.RETURNING
	var gap := post() - global_position
	return Vector2(gap.x, gap.z).length() > POST_SLACK


## Under fire, badly hurt, or in the sights of a gun, and not brave enough to mind it.
func needs_cover() -> bool:
	if _clock < _cover_until:
		return true
	if not is_engaged() or is_passive:
		return false
	if not _has_fallen_back and damageable.health < damageable.maximum_health * data.manner.falls_back_below:
		_has_fallen_back = true
		_cover_until = _clock + FALL_BACK_TIME
		return true
	if _clock >= _cover_again and distance() > AIM_FEAR and director.is_aimed_at(self):
		_consider_cover()
	return _clock < _cover_until


func _consider_cover() -> void:
	_cover_again = _clock + COVER_REST
	if randf() < data.manner.covers:
		_threat = senses.last_place
		_cover_until = _clock + randf_range(COVER_TIME.x, COVER_TIME.y)


## Runs once in its life, when it is nearly dead and of a family that fears death.
func is_afraid() -> bool:
	if not _has_fled and damageable.health < damageable.maximum_health * data.family.flee_below:
		_has_fled = true
		return true
	return state == State.FLEEING


func expects_blow() -> bool:
	return _clock < _blow_until


func forget_blow() -> void:
	_blow_until = 0.0


## How far away it still fights somebody. The brave go after a shooter.
func reach() -> float:
	return data.lose_range * (1.0 + data.manner.courage * BRAVE_REACH)


func is_within_leash(place: Vector3) -> bool:
	return place.distance_to(_home) <= data.leash * data.rank.leash_scale


## Level metres to where it believes the player is.
func distance() -> float:
	var gap := senses.last_place - global_position
	return Vector2(gap.x, gap.z).length()


func away_from_player() -> Vector3:
	return _level_way(senses.last_place, global_position)


func threat() -> Vector3:
	return _threat


func away_from_threat() -> Vector3:
	return _level_way(_threat, global_position)


func _level_way(from: Vector3, to: Vector3) -> Vector3:
	var gap := to - from
	gap.y = 0.0
	return gap.normalized() if gap.length_squared() > 0.0001 else -_aim


## Round the player, away from the nearest companion.
func sideways() -> Vector3:
	return _aim.cross(Vector3.UP) * _side


## The way ahead, or from side to side while a gun rests on it from afar.
func weave(ahead: Vector3) -> Vector3:
	if distance() < AIM_FEAR or not director.is_aimed_at(self):
		return ahead
	return ahead.rotated(Vector3.UP, WEAVE_ANGLE if fmod(_clock, WEAVE_TIME * 2.0) < WEAVE_TIME else -WEAVE_ANGLE)


## The ring in which it waits for its turn; closer while the player has no hand free.
func waiting_room() -> float:
	var is_pressing := data.manner.presses and director.is_player_busy()
	return data.attack_range() + data.role.wait_gap * (PRESSING if is_pressing else 1.0)


## How far from the player its place in the ring is: within its waiting room, and for blades
## near enough to be seen as a threat.
func ring() -> float:
	var reach := waiting_room() - RING_INSIDE
	if data.role.pool == EnemyRole.Pool.MELEE:
		reach = minf(reach, WIDEST_RING)
	return maxf(reach, NARROWEST_RING) + director.ring_row(self) * EnemyDirector.ROW_GAP


## Moves round the player towards its own place in the ring, never through the middle. True
## once it is there. The farther it is off, the faster it goes.
func keep_ring() -> bool:
	face_player()
	if mover.stuck_for > RING_STUCK:
		mover.stuck_for = 0.0
		director.move_in_ring(self, 0)
	var wanted := director.ring_place(self)
	var mine := away_from_player()
	var turn := mine.signed_angle_to(wanted, Vector3.UP)
	var next := senses.last_place + mine.rotated(Vector3.UP, clampf(turn, -RING_TURN, RING_TURN)) * ring()
	var gap := next - global_position
	gap.y = 0.0
	if gap.length() < RING_NEAR:
		push(Vector3.ZERO)
		return true
	push(gap.normalized() * data.run_speed * clampf(gap.length() / RING_HURRY, data.manner.circle_pace, 1.0))
	return false


## Changes between ways to move without starting the state over each time.
func show_state(wanted: State) -> void:
	if state != wanted:
		_enter(wanted)


## Shows a small thing beside the state for some seconds.
func gesticulate(wanted: StringName, seconds: float) -> void:
	_gesture_left = seconds
	if gesture != wanted:
		gesture = wanted
		gestured.emit(wanted, seconds)


func stand() -> void:
	push(Vector3.ZERO)
	_is_facing_player = false


func push(level_velocity: Vector3) -> void:
	_push = level_velocity
	_goal = Vector3.INF


func go(way: Vector3, speed: float) -> void:
	_is_facing_player = false
	_aim = way
	push(way * speed)


func turn_to(place: Vector3) -> void:
	_is_facing_player = false
	_turn_to(place)


## Keeps its eyes on where the player is, whichever way it walks.
func face_player() -> void:
	_is_facing_player = true
	_turn_to(senses.last_place)


## Walks to a place, through the gate of its camp if need be. True once it is there.
func walk_to(place: Vector3, near: float, speed: float) -> bool:
	var gap := place - global_position
	gap.y = 0.0
	if gap.length() < near:
		stand()
		return true
	var next := camp.way_to(global_position, place) if camp != null else place
	go(_level_way(global_position, next), speed)
	_goal = next
	return false


func post() -> Vector3:
	return _home + _stray


func may_stroll() -> bool:
	if is_passive or is_sentry or data.patrol_radius <= 0.0:
		return false
	var ground := director.terrain_height(_home)
	return not is_finite(ground) or _home.y - ground < RAISED


## Picks where the next stroll ends: near its home, or at the next corner of the camp's round.
func choose_post() -> void:
	_stray = director.scatter(data.patrol_radius)
	if camp != null and randf() < ROUND_CHANCE:
		var corner := camp.next_corner(global_position)
		if corner.is_finite():
			_stray = corner - _home


## Something was in the way of a stroll; here is as good as there.
func settle_here() -> void:
	_stray = global_position - _home


func arrive_home() -> void:
	_stray = Vector3.ZERO
	_aim = _facing
	_enter(State.RESTING)


func go_back() -> void:
	_stray = Vector3.ZERO
	_enter(State.RETURNING)


## It is sure of what it sees: the fight begins, for its companions too.
func raise_alarm() -> void:
	_enter(State.CHASING)
	gesticulate(&"call", 0.8)
	director.call_companions(self)


## A heavy blow of the player begins nearby. Few see it in time.
func see_blow() -> void:
	if not is_waiting() or _clock < _blow_again:
		return
	_blow_again = _clock + BLOW_REST
	if randf() < data.manner.dodges:
		_blow_until = _clock + BLOW_TIME
		mind.think_soon()


## Shot at from beyond its reach, it goes behind cover and looks for the shooter later.
func take_fright(from: Vector3) -> void:
	if is_passive or is_engaged() or state == State.DEAD:
		return
	fall_asleep(false)
	_keep_down(from)
	mind.think_soon()


func _keep_down(from: Vector3) -> void:
	_threat = from
	_cover_until = _clock + randf_range(FRIGHT_TIME.x, FRIGHT_TIME.y)
	senses.has_trace = true
	senses.has_heard = false


## A companion fell nearby: the calm look, and in a fight the timid shrink back.
func witness_fall(place: Vector3) -> void:
	if is_passive or state == State.DEAD:
		return
	if not is_engaged() and _clock >= _cover_until:
		senses.hear(place, INF)
	elif is_waiting() and randf() > data.manner.courage:
		_threat = senses.last_place
		_cover_until = _clock + COVER_TIME.x
		show_state(State.TAKING_COVER)
		gesticulate(&"shrink", 0.8)


## Both back within half the leash.
func _is_near_home_again() -> bool:
	var half := data.leash * data.rank.leash_scale * 0.5
	return global_position.distance_to(_home) < half and senses.last_place.distance_to(_home) < half


## Thinks about which attack comes next, and about its side of the player.
func plan_attack(delta: float) -> void:
	_choice_left -= delta
	if _choice_left <= 0.0 or next_attack == null:
		_choice_left = CHOICE_INTERVAL
		next_attack = _choose(distance())
		_side = director.open_side(self)


func begin_attack() -> void:
	if next_attack.vanishes and not _vanish(next_attack):
		_ready_at[next_attack] = _clock + VANISH_AGAIN
		next_attack = null
		return
	director.take_turn(self)
	attack = next_attack
	next_attack = null
	_enter(State.WARNING)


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


## Leaves a fight that is over. True when it did.
func gives_up() -> bool:
	if is_passive or director.player == null:
		_enter(State.RESTING)
		return true
	if not _is_player_alive():
		go_back()
		return true
	if state == State.FLEEING:
		return false
	var is_far := global_position.distance_to(senses.last_place) > reach()
	var is_lost := senses.unseen_for > (EnemySenses.LOOK_INTERVAL * 2.0 if data.sees_through_cover else data.memory)
	var is_held := not is_within_leash(global_position) or mover.stuck_for >= STUCK_GIVES_UP
	if not (is_far or is_lost or is_held):
		return false
	if is_far and _clock < _cover_until:
		_enter(State.ALARMED)
	elif is_lost and not is_far and not is_held and not data.sees_through_cover:
		senses.has_trace = true
		_enter(State.SEARCHING)
	else:
		senses.has_trace = false
		go_back()
	return true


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


## The three parts of a blow, each tick. The mind only calls them; their times are the data's.
func warn(_delta: float) -> void:
	if not _has_begun:
		_has_begun = true
		_has_glinted = false
		_cut = -1
		var answer := &"order" if attack.is_help() else &"warning_parry" if attack.parry_time > 0.0 else &"warning_dodge"
		cue(attack.warning_cue, answer if attack.warning_cue == &"warning" else &"")
		attack_began.emit(attack)
	if state_time >= attack.warning:
		_enter(State.STRIKING)
		return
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
	push(_aim * attack.lunge if state_time > attack.warning - attack.step_time else Vector3.ZERO)


func strike(_delta: float) -> void:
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
	# A blow that was struck aside has ended in another state.
	if state != State.STAGGERED:
		push(_aim * attack.lunge)


func recover(_delta: float) -> void:
	if state_time >= attack.recovery:
		_enter(State.CHASING)
		# One who shoots does not wait in the open for the answer.
		if data.role.pool == EnemyRole.Pool.RANGED and _clock >= _cover_again:
			_consider_cover()
	elif attack.hop_back > 0.0 and state_time < HOP_TIME:
		push(-_aim * attack.hop_back)
	else:
		push(Vector3.ZERO)
		# An opening that can be read: who stands and reloads does not shoot.
		if not _has_begun and data.role.pool == EnemyRole.Pool.RANGED and attack.shape in [EnemyAttack.Shape.SHOT, EnemyAttack.Shape.SPOT]:
			_has_begun = true
			gesticulate(&"reload", attack.recovery - state_time)


## Shaken by a blow; the push of the blow carries it.
func reel(_delta: float) -> void:
	if state_time >= data.stagger_time:
		_enter(State.CHASING)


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


func lie_dead(_delta: float) -> void:
	if state_time >= data.remains_time:
		visible = false
		set_physics_process(false)
		gone.emit(self)
		if not is_spawned:
			queue_free()


func _turn_to(place: Vector3) -> void:
	var gap := place - global_position
	gap.y = 0.0
	if gap.length_squared() > 0.01:
		_aim = gap.normalized()

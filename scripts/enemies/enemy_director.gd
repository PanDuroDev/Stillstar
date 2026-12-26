class_name EnemyDirector
extends Node
## What enemies share: who may attack now, who hears what, who sleeps, the pool of bodies
## and projectiles, and the news for the interface. One node per game, made on first use.

## A fight with an enemy begins and ends.
signal engaged(enemy: Enemy)
signal disengaged(enemy: Enemy)
## The same for ranks with a large bar. Health and daze are read from `enemy.damageable`.
signal boss_engaged(enemy: Enemy)
signal boss_left(enemy: Enemy)
signal enemy_struck(enemy: Enemy, hit: CombatHit, amount: float, answer: Enemy.Answer)
signal enemy_fell(enemy: Enemy)

const GROUP := &"enemy_director"
## Turns in EnemyRole.Pool order. A crowd stays readable when few act at once.
const POOL_SLOTS: Array[int] = [2, 1]
## The most that EnemyRank.budget_cost may add up to among spawned enemies near the player.
## The two camps nearest to each other cost 31, and both may be in sight.
const BUDGET := 40
## Calm enemies farther away than this sleep, and wake a little nearer. A scope brings those
## in its view nearer, so whoever is watched lives.
const SLEEP_RANGE := 75.0
const WAKE_RANGE := 65.0
## How many enemies are looked at per tick for that.
const CHECKS_PER_TICK := 8
const POOLED_PER_KIND := 12
const POOLED_SHOTS := 24
const NOISE_GAP_MSEC := 250
## Steps are heard this many metres away for each metre per second; softly when crouching.
const STEP_NOISE := 1.0
const SOFT_STEPS := 0.3
const STRIKE_ALARM := 30.0
## The terrain has a body only round the camera, some 256 m far; beyond this nobody trusts it.
const SOLID_RANGE := 200.0
## How finely a shot feels for the land beyond that, and how much of a hill it forgives.
const GROUND_STEP := 5.0
const GROUND_SLACK := 0.3
## The field of view of a player without a scope.
const USUAL_VIEW := 70.0
## A bullet that ends this near alarms, and so does a companion who falls to one: a camp
## stands wide apart, and all of it should mind.
const BULLET_FRIGHT := 9.0
const SNIPED_RANGE := 35.0
const WITNESS_RANGE := 18.0
## Those this near to a heavy blow of the player may hop away from it.
const BLOW_RANGE := 4.5
const HEAVY_IMPACT := 2
const SEARCHERS := 2
const FLANKERS := 2
const BODYGUARDS := 2
const TAUNT_REST := 5.0
## One that needs more turns than others would never find them all free. After this wait, in
## seconds, the lighter ones leave them to it, while it stands near enough to use them.
const PATIENCE := 4.0
const ASKED_LATELY := 0.5
const NEAR_ITS_RING := 3.0
## One on its way to a blow holds the turn already, or all would come at once; but not for
## ever. After a blow it lets those go first who had none.
const CLAIM_LIFE := 0.3
const LONGEST_CLAIM := 5.0
const REST := 2.5
## Nobody else sets out for a blow while this many blades stand right at the player.
const MOST_NEAR := 3
const NEAR := 2.2
## Those who wait have places of their own round the player, in rows of this many.
const RING_PLACES := 12
const ROW_GAP := 1.8
const BESIDE_COST := 0.7
const RING_INTERVAL := 1.0
const VIEW_HALF := deg_to_rad(50.0)
## Each blow in a fight draws in one more of the camp who is this near, up to so many.
const JOIN_RANGE := 28.0
const MOST_JOINED := 8
const DOOR_GROUP := &"world_door"
const DOORS_INTERVAL := 1.0
## A leader in the fight adds this many turns to each pool.
const LEADER_TURNS := 1

var enemies: Array[Enemy] = []
var player: PlayerController
var player_life: Damageable
var fighter: PlayerCombat
var player_rids: Array[RID] = []
## What no way has to go round: the player, and doors, which open for whoever comes.
var passable: Array[RID] = []
## How much larger than usual the camera shows things.
var zoom: float = 1.0
## How far the player's steps carry now.
var step_noise: float = 0.0
var random := RandomNumberGenerator.new()

## Turns that enemies hold now.
var _turns: Dictionary[Enemy, int] = {}
## Those that a leader sent: they may attack beyond the usual turns.
var _sent: Array[Enemy] = []
var _patches: Array[EnemyPatch] = []
var _free_patches: Array[EnemyPatch] = []
var _fighting: Array[Enemy] = []
var _check: int = 0
var _pool: Dictionary[EnemyData, Array] = {}
var _shots: Array[EnemyShot] = []
var _free_shots: Array[EnemyShot] = []
## Those who asked for a turn in vain: when they began to, and when they did last.
var _asking: Dictionary[Enemy, Vector2] = {}
## Those on their way to a blow: since when, and when they last said so.
var _claims: Dictionary[Enemy, Vector2] = {}
var _struck_at: Dictionary[Enemy, float] = {}
var _ring: Dictionary[Enemy, int] = {}
var _ring_at: float = 0.0
var _age: float = 0.0
var _taunt_at: float = 0.0
var _doors_at: float = 0.0
var _blow_frame: float = 0.0
var _is_healing: bool = false
var _last_health: float = 0.0
var _last_noise: int = -NOISE_GAP_MSEC
var _waters: Array[WaterSurface] = []
var _terrain_data: Object


## Finds the shared director, or adds one beside the running scene.
static func of(node: Node) -> EnemyDirector:
	var tree := node.get_tree()
	var found := tree.get_first_node_in_group(GROUP) as EnemyDirector
	if found == null:
		found = EnemyDirector.new()
		found.name = "EnemyDirector"
		found.add_to_group(GROUP)
		var home: Node = tree.current_scene if tree.current_scene != null else tree.root
		home.add_child(found)
	return found


func _ready() -> void:
	random.randomize()
	# Knows where the player is before any enemy moves.
	process_physics_priority = -1
	for surface: WaterSurface in get_tree().get_nodes_in_group(WaterSurface.GROUP):
		_waters.append(surface)
	var terrain := GroundKind.find_terrain(get_tree())
	if terrain != null:
		_terrain_data = terrain.get("data")
	if OS.is_debug_build():
		add_child(EnemyOverlay.new())


func _exit_tree() -> void:
	for spare: Array in _pool.values():
		for enemy: Enemy in spare:
			enemy.free()
	_pool.clear()


func _physics_process(delta: float) -> void:
	_find_player()
	if player == null:
		return
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	step_noise = speed * STEP_NOISE * (SOFT_STEPS if player.is_crouching() else 1.0)
	_age += delta
	var camera := get_viewport().get_camera_3d()
	zoom = maxf(tan(deg_to_rad(USUAL_VIEW) * 0.5) / tan(deg_to_rad(camera.fov) * 0.5), 1.0) if camera != null else 1.0
	_watch_player()
	if _age >= _doors_at:
		_doors_at = _age + DOORS_INTERVAL
		_find_doors()
	if _age >= _ring_at:
		_ring_at = _age + RING_INTERVAL
		_thin_view()
	for _index in range(mini(CHECKS_PER_TICK, enemies.size())):
		_check = (_check + 1) % enemies.size()
		_consider_sleep(enemies[_check])
	_advance_shots(delta * CombatClock.enemy_scale())
	_advance_patches(delta * CombatClock.enemy_scale())


func _find_player() -> void:
	if is_instance_valid(player) and player.is_inside_tree():
		return
	player = get_tree().get_first_node_in_group(&"player") as PlayerController
	player_rids.clear()
	player_life = null
	if player == null:
		return
	player_rids.append(player.get_rid())
	player_life = Damageable.of(player)
	fighter = player.get_node_or_null(^"Combat") as PlayerCombat
	if fighter == null:
		return
	# The same sounds that scare animals, and as far.
	fighter.strike.cut_began.connect(func(_cut: int) -> void: make_noise(player.global_position, Wildlife.BLADE_ALARM))
	fighter.strike.slammed.connect(func(place: Vector3, _power: float) -> void: make_noise(place, Wildlife.SHOT_ALARM))
	fighter.gunplay.fired.connect(func(from: Vector3, to: Vector3) -> void:
		make_noise(from, Wildlife.SHOT_ALARM)
		_frighten(to, from, BULLET_FRIGHT))


func _find_doors() -> void:
	passable.assign(player_rids)
	for door in get_tree().get_nodes_in_group(DOOR_GROUP):
		if door is CollisionObject3D:
			passable.append((door as CollisionObject3D).get_rid())
		for part: CollisionObject3D in door.find_children("*", "CollisionObject3D", true, false):
			passable.append(part.get_rid())


## Tells those near a heavy blow of the player that it comes, once for each blow.
func _watch_player() -> void:
	if player_life != null:
		_is_healing = player_life.health > _last_health
		_last_health = player_life.health
	if fighter == null or fighter.action != PlayerCombat.Action.STRIKING or fighter.strike.attack == null:
		_blow_frame = INF
		return
	var is_new := fighter.strike.frame < _blow_frame
	_blow_frame = fighter.strike.frame
	if not is_new or fighter.strike.attack.impact < HEAVY_IMPACT:
		return
	for enemy in _fighting:
		if enemy.global_position.distance_to(player.global_position) < BLOW_RANGE:
			enemy.see_blow()


# --- Who is here --------------------------------------------------------------------


func admit(enemy: Enemy) -> void:
	if not enemies.has(enemy):
		enemies.append(enemy)
		enemy.struck.connect(_pass_on.bind(enemy))
	enemy.director = self


func dismiss(enemy: Enemy) -> void:
	free_turn(enemy)
	note_fight(enemy, false)
	if enemies.has(enemy):
		enemies.erase(enemy)
		enemy.struck.disconnect(_pass_on)
	enemy.director = null


func _pass_on(hit: CombatHit, amount: float, answer: Enemy.Answer, enemy: Enemy) -> void:
	enemy_struck.emit(enemy, hit, amount, answer)
	if not enemy.damageable.is_alive():
		enemy_fell.emit(enemy)
		for other in _companions(enemy, enemy.data.leads_range):
			_sent.erase(other)
			other.falter()
		var from := hit.source.global_position if hit.source != null else enemy.global_position
		_frighten(enemy.global_position, from, SNIPED_RANGE)
		for other in enemies:
			if other != enemy and not other.is_asleep and _is_near_companion(other, enemy, WITNESS_RANGE):
				other.witness_fall(enemy.global_position)


## Those round a place where a bullet struck, whose shooter is beyond their reach. Nearer
## ones hear the shot itself.
func _frighten(place: Vector3, from: Vector3, reach: float) -> void:
	for enemy in enemies:
		if enemy.global_position.distance_to(place) < reach and enemy.global_position.distance_to(from) > enemy.reach():
			enemy.take_fright(from)


func note_fight(enemy: Enemy, is_begun: bool) -> void:
	if is_begun == _fighting.has(enemy) or (is_begun and enemy.is_passive):
		return
	if is_begun:
		_fighting.append(enemy)
		engaged.emit(enemy)
	else:
		_fighting.erase(enemy)
		_sent.erase(enemy)
		_asking.erase(enemy)
		_claims.erase(enemy)
		_struck_at.erase(enemy)
		_ring.erase(enemy)
		disengaged.emit(enemy)
	if enemy.data.rank.has_boss_bar:
		(boss_engaged if is_begun else boss_left).emit(enemy)


## Those who fight the player now.
func fighting() -> Array[Enemy]:
	return _fighting


func _consider_sleep(enemy: Enemy) -> void:
	var distance := enemy.global_position.distance_to(player.global_position)
	var camera := get_viewport().get_camera_3d()
	var is_shown := camera != null and camera.is_position_in_frustum(enemy.global_position + Vector3.UP)
	if is_shown:
		distance /= zoom
	if enemy.is_asleep:
		if distance < WAKE_RANGE:
			enemy.fall_asleep(false)
	elif distance > SLEEP_RANGE and enemy.may_sleep(is_shown):
		enemy.fall_asleep(true)


# --- Turns --------------------------------------------------------------------------


## Whether an enemy could attack now, or holds a turn already.
func has_turn(enemy: Enemy) -> bool:
	if _turns.has(enemy) or _sent.has(enemy):
		return true
	var role := enemy.data.role
	var taken := 0
	for holder in _turns:
		if holder.data.role.pool == role.pool:
			taken += _turns[holder]
	for other in _claims:
		if other != enemy and other.data.role.pool == role.pool and _age - _claims[other].y < CLAIM_LIFE:
			taken += other.data.role.slots
	var is_free := taken + role.slots <= POOL_SLOTS[role.pool] + (LEADER_TURNS if _is_led(enemy) else 0)
	if is_free and not _is_reserved(role) and not _is_crowded(enemy) and not (_is_resting(enemy) and _does_other_wait(enemy)):
		_claim(enemy)
		return true
	_asking[enemy] = Vector2(_asking[enemy].x if _asking.has(enemy) else _age, _age)
	return false


func _claim(enemy: Enemy) -> void:
	_asking.erase(enemy)
	var is_new := not _claims.has(enemy) or _age - _claims[enemy].y >= CLAIM_LIFE
	_claims[enemy] = Vector2(_age if is_new else _claims[enemy].x, _age)
	if _age - _claims[enemy].x > LONGEST_CLAIM:
		_claims.erase(enemy)
		_struck_at[enemy] = _age


func _is_crowded(enemy: Enemy) -> bool:
	if enemy.data.role.pool != EnemyRole.Pool.MELEE:
		return false
	var count := 0
	for other in _fighting:
		count += 1 if other != enemy and other.distance() < NEAR else 0
	return count >= MOST_NEAR + (LEADER_TURNS if _is_led(enemy) else 0)


func _is_resting(enemy: Enemy) -> bool:
	return _age - _struck_at.get(enemy, -REST) < REST


func _does_other_wait(enemy: Enemy) -> bool:
	for other in _asking:
		if other != enemy and other.data.role.pool == enemy.data.role.pool and _age - _asking[other].y < ASKED_LATELY and not _is_resting(other):
			if other.distance() < other.waiting_room() + NEAR_ITS_RING:
				return true
	return false


## A heavier one of the same pool has waited too long.
func _is_reserved(role: EnemyRole) -> bool:
	for other in _asking:
		var asked := _asking[other]
		if other.data.role.pool != role.pool or other.data.role.slots <= role.slots or _age - asked.x < PATIENCE or _age - asked.y > ASKED_LATELY:
			continue
		if other.distance() < other.waiting_room() + NEAR_ITS_RING:
			return true
	return false


func take_turn(enemy: Enemy) -> void:
	_asking.erase(enemy)
	_claims.erase(enemy)
	_ring.erase(enemy)
	_turns[enemy] = enemy.data.role.slots
	_sent.erase(enemy)


func free_turn(enemy: Enemy) -> void:
	if _turns.erase(enemy):
		_struck_at[enemy] = _age


func turns_taken(pool: EnemyRole.Pool) -> int:
	var taken := 0
	for holder in _turns:
		if holder.data.role.pool == pool:
			taken += _turns[holder]
	return taken


# --- The ring of those who wait -----------------------------------------------------


## The way from the player to the place that an enemy has in the ring, and its row. It gets
## the free place that is nearest to it, and at most half of them stand in the view.
func ring_place(enemy: Enemy) -> Vector3:
	if not _ring.has(enemy):
		_ring[enemy] = _free_place(enemy, 0)
	return _way_of(_ring[enemy])


func ring_row(enemy: Enemy) -> int:
	return _ring.get(enemy, 0) / RING_PLACES


## Gives another place to one that cannot reach its own, or with a side only a step on to
## that side, if there is one before its neighbour.
func move_in_ring(enemy: Enemy, side: int) -> void:
	_ring[enemy] = _free_place(enemy, side)


func leave_ring(enemy: Enemy) -> void:
	_ring.erase(enemy)


static func _way_of(place: int) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.UP, (place + 0.5 * (place / RING_PLACES)) * TAU / RING_PLACES)


func _free_place(enemy: Enemy, side: int) -> int:
	var mine := enemy.away_from_player()
	var is_view_full := _seen_in_ring(enemy) >= ceili((_ring.size() + (0 if _ring.has(enemy) else 1)) * 0.5)
	var best := 0
	var least := INF
	# Nobody squeezes past a neighbour to get somewhere else.
	var open_to := PI
	for other in _ring:
		var theirs := mine.signed_angle_to(_way_of(_ring[other]), Vector3.UP) * side
		if other != enemy and theirs > 0.0:
			open_to = minf(open_to, theirs)
	for place in range(RING_PLACES * 2):
		if _ring.values().has(place) and (side == 0 or _ring.get(enemy, -1) != place):
			continue
		var turn := mine.signed_angle_to(_way_of(place), Vector3.UP)
		var cost := absf(turn) + TAU * (place / RING_PLACES)
		# Shoulder to shoulder only once the ring is full.
		for other in _ring:
			cost += BESIDE_COST if other != enemy and _way_of(_ring[other]).angle_to(_way_of(place)) < TAU / RING_PLACES + 0.01 else 0.0
		if side != 0 and (turn * side < 0.0 or absf(turn) > open_to):
			cost += TAU
		if is_view_full and _is_way_seen(_way_of(place)):
			cost += PI
		if cost < least:
			least = cost
			best = place
	return best


func _is_way_seen(way: Vector3) -> bool:
	return way.angle_to(-blind_side()) < VIEW_HALF


func _seen_in_ring(but: Enemy) -> int:
	var count := 0
	for other in _ring:
		count += 1 if other != but and _is_way_seen(_way_of(_ring[other])) else 0
	return count


## The player turned round, and more than half stand before her: one of them goes elsewhere.
func _thin_view() -> void:
	if _ring.size() < 2 or _seen_in_ring(null) <= ceili(_ring.size() * 0.5):
		return
	var widest: Enemy
	var most := 0.0
	for other in _ring:
		var angle := _way_of(_ring[other]).angle_to(-blind_side())
		if angle < VIEW_HALF and angle >= most:
			most = angle
			widest = other
	_ring[widest] = _free_place(widest, 0)


## The way round the player that leads away from the nearest companion: 1 or -1.
func open_side(enemy: Enemy) -> float:
	var middle := enemy.senses.last_place
	var mine := enemy.global_position - middle
	mine.y = 0.0
	var nearest := PI
	var side := 1.0
	for other in _fighting:
		if other == enemy:
			continue
		var theirs := other.global_position - middle
		theirs.y = 0.0
		var turn := mine.signed_angle_to(theirs, Vector3.UP)
		if absf(turn) < nearest:
			nearest = absf(turn)
			side = -1.0 if turn >= 0.0 else 1.0
	return side


## A push away from companions that stand too close, up to length 1.
func room_around(enemy: Enemy) -> Vector3:
	var push := Vector3.ZERO
	for other in _fighting:
		if other == enemy:
			continue
		var gap := enemy.global_position - other.global_position
		gap.y = 0.0
		var room := enemy.data.size.radius + other.data.size.radius + 0.9
		var distance := gap.length()
		if distance < room and distance > 0.01:
			push += gap / distance * (1.0 - distance / room)
	return push.limit_length(1.0)


## Whether another one may run to the player's back now.
func may_flank(enemy: Enemy) -> bool:
	return _count(enemy, func(other: Enemy) -> bool: return other.state == Enemy.State.FLANKING) < FLANKERS


## Whether another one may go to look into a sound.
func may_search(enemy: Enemy) -> bool:
	return _count(enemy, func(other: Enemy) -> bool: return other.senses.has_trace) < SEARCHERS


func _count(asking: Enemy, suits: Callable) -> int:
	var count := 0
	for other in enemies:
		count += 1 if other != asking and suits.call(other) else 0
	return count


## True at most every few seconds.
func may_taunt() -> bool:
	if _age < _taunt_at:
		return false
	_taunt_at = _age + TAUNT_REST
	return true


## The level way out of the player's view, from the player.
func blind_side() -> Vector3:
	var camera := get_viewport().get_camera_3d()
	var way := camera.global_basis.z if camera != null else Vector3.BACK
	way.y = 0.0
	return way.normalized() if way.length_squared() > 0.0001 else Vector3.BACK


## The player's gun rests on it.
func is_aimed_at(enemy: Enemy) -> bool:
	return fighter != null and fighter.gunplay.is_aiming and fighter.gunplay.aimed_at == enemy.damageable


## The player reloads or heals.
func is_player_busy() -> bool:
	return _is_healing or fighter != null and fighter.gunplay.is_reloading()


## The leader whom it has to protect, or null: the two fighters nearest to her do.
func guarded_by(enemy: Enemy) -> Enemy:
	if enemy.data.role.pool != EnemyRole.Pool.MELEE or enemy.data.leads_range > 0.0 or enemy.data.rank.budget_cost > 1:
		return null
	for leader in _fighting:
		if leader.data.leads_range <= 0.0 or not _is_near_companion(enemy, leader, leader.data.leads_range):
			continue
		var mine := enemy.global_position.distance_squared_to(leader.global_position)
		var nearer := 0
		for other in _fighting:
			if other != enemy and other != leader and other.data.role.pool == EnemyRole.Pool.MELEE and _is_near_companion(other, leader, leader.data.leads_range):
				var theirs := other.global_position.distance_squared_to(leader.global_position)
				nearer += 1 if theirs < mine or theirs == mine and other.get_instance_id() < enemy.get_instance_id() else 0
		if nearer < BODYGUARDS:
			return leader
	return null


func _is_near_companion(enemy: Enemy, other: Enemy, within: float) -> bool:
	return enemy.data.family.id == other.data.family.id and enemy.global_position.distance_to(other.global_position) <= within


## A companion who has nothing to do, for a talk.
func idle_companion(enemy: Enemy, reach: float) -> Enemy:
	for other in enemies:
		if other != enemy and not other.is_asleep and other.state == Enemy.State.RESTING and other.gesture.is_empty() and _is_near_companion(other, enemy, reach):
			return other
	return null


# --- News between enemies -----------------------------------------------------------


func call_companions(enemy: Enemy) -> void:
	for other in enemies:
		if other != enemy and _is_near_companion(other, enemy, enemy.data.call_range):
			other.answer_call(enemy.senses.last_place)


## The noise of a fight brings the nearest of its camp who still stands idle.
func _draw_in(enemy: Enemy) -> void:
	if _fighting.size() >= MOST_JOINED:
		return
	var nearest: Enemy
	for other in enemies:
		if other.is_engaged() or other.is_passive or other.state == Enemy.State.DEAD or not other.is_within_leash(enemy.senses.last_place):
			continue
		if _is_near_companion(other, enemy, JOIN_RANGE) and (nearest == null or other.global_position.distance_squared_to(enemy.global_position) < nearest.global_position.distance_squared_to(enemy.global_position)):
			nearest = other
	if nearest != null:
		nearest.answer_call(enemy.senses.last_place)


## A sound that every enemy in reach looks into.
func make_noise(place: Vector3, carries: float) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_noise < NOISE_GAP_MSEC:
		return
	_last_noise = now
	for enemy in enemies:
		if not enemy.is_asleep and not enemy.is_passive:
			enemy.senses.hear(place, carries)


## Those of the same family who fight within a distance.
func _companions(enemy: Enemy, reach: float) -> Array[Enemy]:
	return _fighting.filter(func(other: Enemy) -> bool:
		return other != enemy and _is_near_companion(other, enemy, reach))


func _is_led(enemy: Enemy) -> bool:
	for other in _fighting:
		if other.data.leads_range > 0.0 and other != enemy and _is_near_companion(other, enemy, other.data.leads_range):
			return true
	return false


## Companions that only wait for a turn, the nearest to the player first.
func waiting_companions(enemy: Enemy, reach: float) -> Array[Enemy]:
	var found := _companions(enemy, reach).filter(func(other: Enemy) -> bool:
		return other.is_waiting() and not _sent.has(other))
	var middle := enemy.senses.last_place
	found.sort_custom(func(one: Enemy, other: Enemy) -> bool:
		return one.global_position.distance_squared_to(middle) < other.global_position.distance_squared_to(middle))
	return found


func order_companions(enemy: Enemy, attack: EnemyAttack) -> void:
	for other in waiting_companions(enemy, attack.reach).slice(0, attack.order_count):
		_sent.append(other)
		EnemyEffects.order(CombatEffects.of(self), Damageable.middle_of(enemy), Damageable.middle_of(other), enemy.data.tone())
		other.cue(&"ordered")


func is_companion_hurt(enemy: Enemy, reach: float) -> bool:
	return not _hurt_companions(enemy, reach).is_empty()


func mend_companions(enemy: Enemy, attack: EnemyAttack) -> void:
	for other in _hurt_companions(enemy, attack.reach):
		other.damageable.heal(other.damageable.maximum_health * attack.aid_share)
		EnemyEffects.mend(CombatEffects.of(self), Damageable.middle_of(other))
		other.cue(&"mended")


func _hurt_companions(enemy: Enemy, reach: float) -> Array[Enemy]:
	return _companions(enemy, reach).filter(func(other: Enemy) -> bool:
		return other.damageable.is_alive() and other.damageable.health < other.damageable.maximum_health * 0.99)


## A blow shakes the ground under the player and scares the animals.
func note_strike(enemy: Enemy, attack: EnemyAttack) -> void:
	var wildlife := get_tree().get_first_node_in_group(Wildlife.GROUP) as Wildlife
	if wildlife != null:
		wildlife.raise_alarm(enemy.global_position, STRIKE_ALARM)
	_draw_in(enemy)
	if attack.ground_shake <= 0.0 or player == null:
		return
	var rig := player.get_node_or_null(^"CameraRig") as ThirdPersonCameraRig
	if rig != null:
		rig.motion.shake_from(enemy.global_position, player.global_position, attack.ground_shake)


# --- Chance -------------------------------------------------------------------------


## One of some attacks by their weights, or null.
func pick(attacks: Array[EnemyAttack]) -> EnemyAttack:
	var total := 0.0
	for attack in attacks:
		total += attack.weight
	var left := random.randf() * total
	for attack in attacks:
		left -= attack.weight
		if left <= 0.0:
			return attack
	return null


## A level step in any direction, up to a length.
func scatter(length: float) -> Vector3:
	return Vector3.FORWARD.rotated(Vector3.UP, random.randf() * TAU) * length * sqrt(random.randf())


# --- The land -----------------------------------------------------------------------


func water_level(point: Vector3) -> float:
	var highest := -INF
	for surface in _waters:
		highest = maxf(highest, surface.level_at(point))
	return highest


## Whether the terrain at a place has a body that feet and rays meet.
func is_ground_solid(point: Vector3) -> bool:
	if not is_instance_valid(_terrain_data):
		return true
	var camera := get_viewport().get_camera_3d()
	return camera == null or camera.global_position.distance_to(point) < SOLID_RANGE


## Where a line meets the land beyond the terrain's body, or INF. A shot flies on where no
## ray can find the hill.
func far_ground(from: Vector3, to: Vector3) -> Vector3:
	var length := from.distance_to(to)
	if length <= SOLID_RANGE or not is_instance_valid(_terrain_data):
		return Vector3.INF
	var way := (to - from) / length
	var above := from + way * SOLID_RANGE
	var gone := SOLID_RANGE
	while gone < length:
		gone = minf(gone + GROUND_STEP, length)
		var here := from + way * gone
		if _is_under_land(here):
			for _halving in range(5):
				var middle := (above + here) * 0.5
				if _is_under_land(middle):
					here = middle
				else:
					above = middle
			return here
		above = here
	return Vector3.INF


func _is_under_land(point: Vector3) -> bool:
	var height := terrain_height(point)
	return is_finite(height) and height - GROUND_SLACK > point.y


func far_ground_normal(point: Vector3) -> Vector3:
	var normal: Vector3 = _terrain_data.call("get_normal", point)
	return normal if normal.is_finite() else Vector3.UP


## INF where there is no terrain.
func terrain_height(point: Vector3) -> float:
	if not is_instance_valid(_terrain_data):
		return INF
	var height: float = _terrain_data.call("get_height", point)
	return INF if is_nan(height) else height


## Whether the camera could show a body at a place: inside its view, and not behind cover.
func is_in_view(place: Vector3, height: float, farthest: float = INF) -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_to(place) > farthest:
		return false
	var space := camera.get_world_3d().direct_space_state
	for point: Vector3 in [place + Vector3.UP * 0.2, place + Vector3.UP * height]:
		if not camera.is_position_in_frustum(point):
			continue
		var query := PhysicsRayQueryParameters3D.create(camera.global_position, point, 1, player_rids)
		if space.intersect_ray(query).is_empty():
			return true
	return false


# --- Bodies -------------------------------------------------------------------------


## What the spawned enemies weigh in the budget.
func budget_used() -> int:
	var used := 0
	for enemy in enemies:
		if enemy.is_spawned and enemy.state != Enemy.State.DEAD:
			used += enemy.data.rank.budget_cost
	return used


## Puts an enemy into the world, from the pool when one of its kind is spare; null when the
## data is broken.
func fetch(data: EnemyData, level: int, place: Vector3, facing: Vector3, parent: Node) -> Enemy:
	var spare: Array = _pool.get(data, [])
	var enemy: Enemy = spare.pop_back() if not spare.is_empty() else null
	if enemy == null:
		if not data.report():
			return null
		enemy = (load(data.scene_path) as PackedScene).instantiate() as Enemy
		if enemy == null:
			push_error("The scene of %s has no Enemy as its root: %s" % [data.id, data.scene_path])
			return null
		enemy.data = data
		enemy.is_spawned = true
	enemy.level = level
	enemy.position = place
	parent.add_child(enemy)
	admit(enemy)
	enemy.start(place, facing)
	return enemy


func give_back(enemy: Enemy) -> void:
	for shot: EnemyShot in _shots:
		if shot.enemy == enemy:
			shot.enemy = null
	for patch in _patches:
		if patch.enemy == enemy:
			patch.enemy = null
	enemy.get_parent().remove_child(enemy)
	var spare: Array = _pool.get_or_add(enemy.data, [])
	if spare.size() >= POOLED_PER_KIND:
		enemy.queue_free()
	else:
		spare.append(enemy)


func pooled(data: EnemyData) -> int:
	return (_pool.get(data, []) as Array).size()


# --- Projectiles --------------------------------------------------------------------


func shoot(enemy: Enemy, attack: EnemyAttack) -> void:
	var from := enemy.muzzle()
	var goal := Damageable.middle_of(player) if player != null else from + enemy.aim()
	var along := enemy.aim()
	# The aim was fixed on the level; the height still follows the player.
	along.y = clampf((goal.y - from.y) / maxf(Vector2(goal.x - from.x, goal.z - from.z).length(), 0.5), -1.5, 1.5)
	var shot: EnemyShot = _free_shots.pop_back() if not _free_shots.is_empty() else null
	if shot == null:
		shot = EnemyShot.new()
		add_child(shot)
	shot.begin(enemy, attack, from, along.normalized())
	_shots.append(shot)


func shots_in_air() -> int:
	return _shots.size()


func _advance_shots(delta: float) -> void:
	for index in range(_shots.size() - 1, -1, -1):
		var shot := _shots[index]
		if shot.advance(delta, self):
			continue
		shot.end()
		_shots.remove_at(index)
		if _free_shots.size() < POOLED_SHOTS:
			_free_shots.append(shot)
		else:
			shot.queue_free()


# --- Burning ground -----------------------------------------------------------------


func leave_patch(enemy: Enemy, attack: EnemyAttack, place: Vector3) -> void:
	var patch: EnemyPatch = _free_patches.pop_back() if not _free_patches.is_empty() else null
	if patch == null:
		patch = EnemyPatch.new()
		add_child(patch)
	patch.begin(enemy, attack, place)
	_patches.append(patch)


func patches() -> int:
	return _patches.size()


func _advance_patches(delta: float) -> void:
	for index in range(_patches.size() - 1, -1, -1):
		if not _patches[index].advance(delta, self):
			_patches[index].visible = false
			_free_patches.append(_patches[index])
			_patches.remove_at(index)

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
const BUDGET := 28
## Calm enemies farther away than this sleep, and wake a little nearer.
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
## A leader in the fight adds this many turns to each pool.
const LEADER_TURNS := 1

var enemies: Array[Enemy] = []
var player: PlayerController
var player_life: Damageable
var fighter: PlayerCombat
var player_rids: Array[RID] = []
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
	fighter.gunplay.fired.connect(func(from: Vector3, _to: Vector3) -> void: make_noise(from, Wildlife.SHOT_ALARM))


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


func note_fight(enemy: Enemy, is_begun: bool) -> void:
	if is_begun == _fighting.has(enemy) or (is_begun and enemy.is_passive):
		return
	if is_begun:
		_fighting.append(enemy)
		engaged.emit(enemy)
	else:
		_fighting.erase(enemy)
		_sent.erase(enemy)
		disengaged.emit(enemy)
	if enemy.data.rank.has_boss_bar:
		(boss_engaged if is_begun else boss_left).emit(enemy)


## Those who fight the player now.
func fighting() -> Array[Enemy]:
	return _fighting


func _consider_sleep(enemy: Enemy) -> void:
	var distance := enemy.global_position.distance_to(player.global_position)
	if enemy.is_asleep:
		if distance < WAKE_RANGE:
			enemy.fall_asleep(false)
	elif distance > SLEEP_RANGE and not enemy.is_engaged() and enemy.state != Enemy.State.DEAD:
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
	return taken + role.slots <= POOL_SLOTS[role.pool] + (LEADER_TURNS if _is_led(enemy) else 0)


func take_turn(enemy: Enemy) -> void:
	_turns[enemy] = enemy.data.role.slots
	_sent.erase(enemy)


func free_turn(enemy: Enemy) -> void:
	_turns.erase(enemy)


func turns_taken(pool: EnemyRole.Pool) -> int:
	var taken := 0
	for holder in _turns:
		if holder.data.role.pool == pool:
			taken += _turns[holder]
	return taken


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


# --- News between enemies -----------------------------------------------------------


func call_companions(enemy: Enemy) -> void:
	for other in enemies:
		if other == enemy or other.data.family.id != enemy.data.family.id:
			continue
		if other.global_position.distance_to(enemy.global_position) <= enemy.data.call_range:
			other.answer_call(enemy.senses.last_place)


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
		return other != enemy and other.data.family.id == enemy.data.family.id and other.global_position.distance_to(enemy.global_position) <= reach)


func _is_led(enemy: Enemy) -> bool:
	for other in _fighting:
		if other.data.leads_range > 0.0 and other != enemy and other.data.family.id == enemy.data.family.id:
			if other.global_position.distance_to(enemy.global_position) <= other.data.leads_range:
				return true
	return false


## Companions that only wait for a turn, the nearest to the player first.
func waiting_companions(enemy: Enemy, reach: float) -> Array[Enemy]:
	var found := _companions(enemy, reach).filter(func(other: Enemy) -> bool:
		return other.state in [Enemy.State.CHASING, Enemy.State.CIRCLING, Enemy.State.KEEPING_AWAY] and not _sent.has(other))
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

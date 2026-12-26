class_name EnemySpawner
extends Node3D
## Keeps a camp of enemies at one place, or lets camps roam an area around the player. It is
## off until `is_enabled` is set, so a world may hold spawners without holding enemies.
## Enemies appear out of view, by climate, hour, and weather, within the shared budget, and
## go back to the pool when the player is far.

## CAMP stands at this node. AREA picks places around the player, inside `area_radius`.
enum Mode { CAMP, AREA }

const GROUP := &"enemy_spawner"
const PLAN_INTERVAL := 0.4
## Physics steps that a covered screen may last longer for the camps.
const MOST_COVERED := 45
## A camp is set up inside the first distance from its edge and taken away beyond the second:
## as far as the sniper rifle shoots and the tents are drawn, so that nobody aims at an empty
## camp.
const APPEAR_RANGE := 440.0
const LEAVE_RANGE := 480.0
## Nearer than this nothing appears or vanishes in view, and a scope brings everything nearer.
## A person this far away is about ten pixels tall.
const UNSEEN_RANGE := 120.0
const AREA_RING := Vector2(45.0, 80.0)
const AREA_LEAVE := 120.0
const PLACE_TRIES := 6
## Members with a point of their own look outwards, but more to the front of the camp than that.
const FRONT_WATCH := 1.5

@export var is_enabled: bool = false
@export var mode: Mode = Mode.CAMP
@export var camp: EnemyCamp
## AREA only: how far from this node it reaches, and how many camps may roam at once.
@export_range(10.0, 1500.0, 1.0) var area_radius: float = 200.0
@export_range(1, 8) var most_camps: int = 2
## CAMP only: places of the members in the order of the groups, from this node. The first
## belongs to the leader if her group is first. Members without one stand anywhere in the camp.
@export var spawn_points := PackedVector3Array()
## Enemies who do not come, by id, although they have a place here.
var absent: Array[StringName] = []

## Without it any weather will do.
@export var weather_path: NodePath


## One place in a camp: who belongs there, who stands there, and when the next one may.
class Post:
	var group: EnemyGroup
	var enemy: Enemy
	var free_at: float = 0.0
	## INF for a member without a place of its own.
	var spot := Vector3.INF
	## Its place in the camp's list of posts.
	var index: int = 0


## A camp in the world now. In AREA mode its place is new each time.
class Site:
	var place: Vector3
	var posts: Array[Post] = []


var sites: Array[Site] = []

var _clock: float = 0.0
var _until_plan: float = 0.0
var _is_sound: bool = false
## The screen is covered, so nobody sees who comes and goes.
var _is_covered: bool = false
var _ground: CampGround
var _kept: Array[Resource] = []


## A camp from plain data, for places that are listed in a file. The place, the facing, and
## the points are in the world. Add it to the tree to begin.
static func make(lives: EnemyCamp, place: Vector3, facing := Vector3.FORWARD, points := PackedVector3Array()) -> EnemySpawner:
	var spawner := EnemySpawner.new()
	spawner.camp = lives
	spawner.is_enabled = true
	var ahead := Vector3(facing.x, 0.0, facing.z)
	if ahead.length() > 0.01:
		spawner.basis = Basis.looking_at(ahead)
	spawner.position = place
	spawner.spawn_points = spawner.transform.affine_inverse() * points
	return spawner


func _ready() -> void:
	add_to_group(GROUP)
	if camp == null:
		if is_enabled:
			push_error("%s is enabled and has no camp." % name)
		return
	if not is_enabled:
		return
	var found := camp.problems()
	_is_sound = found.is_empty()
	if not _is_sound:
		push_error("%s: %s." % [camp.resource_path, "; ".join(found)])
		return
	for group in camp.groups:
		# Loading a scene when its enemy is due would hold the picture.
		_kept.append(load(group.data.scene_path))
		if not group.data.model_path.is_empty():
			_kept.append(load(group.data.model_path))
	if mode == Mode.CAMP:
		sites.append(_new_site(global_position))
		_ground = CampGround.of_place(WorldPlaces.read().find(camp.id))


func _physics_process(delta: float) -> void:
	if not is_enabled or not _is_sound:
		return
	_clock += delta
	_until_plan -= delta
	if _until_plan > 0.0:
		return
	_until_plan = PLAN_INTERVAL
	var director := EnemyDirector.of(self)
	if director.player != null:
		plan(director)


## Fills every camp in reach while something covers the screen, one enemy per camp and step.
static func fill_covered(tree: SceneTree) -> void:
	var spawners: Array[EnemySpawner] = []
	spawners.assign(tree.get_nodes_in_group(GROUP).filter(func(one: EnemySpawner) -> bool: return one.is_enabled and one._is_sound))
	for _step in range(MOST_COVERED):
		var has_come := false
		for spawner in spawners:
			if is_instance_valid(spawner):
				var before := spawner.living()
				spawner._is_covered = true
				var director := EnemyDirector.of(spawner)
				if director.player != null:
					spawner.plan(director)
				spawner._is_covered = false
				has_come = has_come or spawner.living() > before
		if not has_come:
			return
		await tree.physics_frame


## Everything a spawner decides: at most one enemy comes per call, which spreads the cost.
func plan(director: EnemyDirector) -> void:
	var here := director.player.global_position
	_release_far(director, here)
	if mode == Mode.AREA and here.distance_to(global_position) < area_radius and sites.size() < most_camps:
		var place := _find_area_place(director, here)
		if place.is_finite():
			sites.append(_new_site(place))
	for site in sites:
		if here.distance_to(site.place) > APPEAR_RANGE + camp.radius:
			continue
		for post in site.posts:
			if post.enemy == null and _clock >= post.free_at and _fill(director, site, post):
				return


## Whoever was beaten need not wait any longer.
func call_back(ids: Array[StringName]) -> void:
	for site in sites:
		for post in site.posts:
			if post.group.data.id in ids:
				post.free_at = 0.0


func living() -> int:
	var count := 0
	for site in sites:
		for post in site.posts:
			count += 1 if post.enemy != null else 0
	return count


## Takes everyone away at once.
func clear() -> void:
	for site in sites:
		for post in site.posts:
			_release(post)
			post.free_at = 0.0


func _exit_tree() -> void:
	for site in sites:
		for post in site.posts:
			post.enemy = null


func _new_site(place: Vector3) -> Site:
	var site := Site.new()
	site.place = place
	for group in camp.groups:
		for _index in range(group.count):
			var post := Post.new()
			post.group = group
			if mode == Mode.CAMP and site.posts.size() < spawn_points.size():
				post.spot = global_transform * spawn_points[site.posts.size()]
				post.index = site.posts.size()
			site.posts.append(post)
	return site


func _fill(director: EnemyDirector, site: Site, post: Post) -> bool:
	var data := post.group.data
	if data.id in absent:
		return false
	if director.budget_used() + data.rank.budget_cost > EnemyDirector.BUDGET:
		return false
	if not _lives_here(data, site.place):
		return false
	var has_spot := post.spot.is_finite()
	for _attempt in range(1 if has_spot else PLACE_TRIES):
		var ground := floor_at(self, post.spot) if has_spot else ground_at(self, site.place + director.scatter(camp.radius), data.size.radius)
		if not ground.is_finite() or _is_seen(director, ground, data.size.height):
			continue
		if _is_taken(site, ground, data.size.radius):
			continue
		var outwards := ground - site.place
		outwards.y = 0.0
		var facing := outwards.normalized() if outwards.length() > 0.5 else -global_basis.z
		if has_spot:
			facing = (facing - global_basis.z * FRONT_WATCH).normalized()
			if _ground != null and _ground.look_of(post.index) != Vector3.ZERO:
				facing = _ground.look_of(post.index)
		post.enemy = director.fetch(data, post.group.level, ground, facing, self)
		if post.enemy == null:
			return false
		post.enemy.camp = _ground
		post.enemy.is_sentry = has_spot and _ground != null and _ground.is_sentry(post.index)
		post.enemy.gone.connect(_on_gone.bind(post), CONNECT_ONE_SHOT)
		return true
	return false


func _is_seen(director: EnemyDirector, place: Vector3, height: float) -> bool:
	return not _is_covered and director.is_in_view(place, height, UNSEEN_RANGE * director.zoom)


func _is_taken(site: Site, place: Vector3, radius: float) -> bool:
	for post in site.posts:
		if post.enemy != null and post.enemy.global_position.distance_to(place) < radius + post.enemy.data.size.radius + 0.6:
			return true
	return false


func _on_gone(enemy: Enemy, post: Post) -> void:
	post.free_at = _clock + enemy.data.rank.respawn_minutes * 60.0
	post.enemy = null
	EnemyDirector.of(self).give_back(enemy)


func _release(post: Post) -> void:
	if post.enemy == null:
		return
	for link in post.enemy.gone.get_connections():
		post.enemy.gone.disconnect(link["callable"])
	EnemyDirector.of(self).give_back(post.enemy)
	post.enemy = null


## The far go, and so do the calm whose hour or weather is over, once nobody looks.
func _release_far(director: EnemyDirector, here: Vector3) -> void:
	var leave := LEAVE_RANGE + camp.radius if mode == Mode.CAMP else AREA_LEAVE
	for site: Site in sites.duplicate():
		var is_far := here.distance_to(site.place) > leave
		var is_empty := true
		for post in site.posts:
			var enemy := post.enemy
			if enemy == null:
				continue
			var is_calm := not enemy.is_engaged() and enemy.state != Enemy.State.DEAD
			var is_over := is_far or not _lives_here(enemy.data, site.place)
			if is_calm and is_over and not _is_seen(director, enemy.global_position, enemy.data.size.height):
				_release(post)
			else:
				is_empty = false
		# A roaming camp that is far, or beaten, makes room for another one.
		var is_beaten := site.posts.all(func(post: Post) -> bool: return post.enemy == null and post.free_at > 0.0)
		if mode == Mode.AREA and is_empty and (is_far or (is_beaten and site.posts.all(func(post: Post) -> bool: return _clock >= post.free_at))):
			sites.erase(site)


func _find_area_place(director: EnemyDirector, here: Vector3) -> Vector3:
	var way := Vector3.FORWARD.rotated(Vector3.UP, director.random.randf() * TAU)
	var place := here + way * director.random.randf_range(AREA_RING.x, AREA_RING.y)
	if place.distance_to(global_position) > area_radius:
		return Vector3.INF
	for site in sites:
		if site.place.distance_to(place) < camp.radius * 2.0 + 20.0:
			return Vector3.INF
	var ground := ground_at(self, place, 0.5)
	# In plain view it could not be filled.
	return ground if ground.is_finite() and not director.is_in_view(ground, 1.8, UNSEEN_RANGE) else Vector3.INF


# --- Where and when -----------------------------------------------------------------


func _lives_here(data: EnemyData, place: Vector3) -> bool:
	var clock := DayClock.of(self)
	var is_night := clock != null and clock.night() > 0.5
	return data.lives_at(habitat_at(get_tree(), place), is_night, _weather_at(place))


func _weather_at(place: Vector3) -> StringName:
	var weather := get_node_or_null(weather_path) as BiomeWeather if not weather_path.is_empty() else null
	if weather == null:
		return &""
	return weather.spell_of(ClimateField.strongest(ClimateField.shares(ClimateField.sample(place))))


## The flag of EnemyData.habitats that a place has. A city is a home of its own.
static func habitat_at(tree: SceneTree, place: Vector3) -> int:
	if AreaTracker.city_at(tree, place) != null:
		return EnemyData.CITY
	return 1 << ClimateField.strongest(ClimateField.shares(ClimateField.sample(place)))


## The floor under a chosen point, which may be inside a building, or else the terrain: far
## from the player the terrain has no body that a ray could meet.
static func floor_at(from: Node3D, point: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 1.5, point + Vector3.DOWN * 3.0, 1)
	var found := from.get_world_3d().direct_space_state.intersect_ray(query)
	if not found.is_empty():
		return found["position"]
	var height := EnemyDirector.of(from).terrain_height(point)
	return Vector3(point.x, height, point.z) if is_finite(height) else Vector3.INF


## Open, dry, level ground at a place, or INF. Without a terrain the highest floor counts.
static func ground_at(from: Node3D, place: Vector3, radius: float) -> Vector3:
	if GroundKind.find_terrain(from.get_tree()) != null:
		return Habitat.drop_to_ground(from, place, radius)
	var query := PhysicsRayQueryParameters3D.create(place + Vector3.UP * 30.0, place + Vector3.DOWN * 60.0, 1)
	var found := from.get_world_3d().direct_space_state.intersect_ray(query)
	if found.is_empty() or (found["normal"] as Vector3).y < Habitat.STEEPEST:
		return Vector3.INF
	var ground: Vector3 = found["position"]
	return ground if Habitat.has_room(from, ground + Vector3.UP * (radius + 0.12), radius) else Vector3.INF

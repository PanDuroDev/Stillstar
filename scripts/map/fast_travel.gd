class_name FastTravel
## Takes the player to a place she has found: decides whether she may go, looks for firm and
## free ground there, and moves her once that ground is ready.

## Landings are tried on rings around the place, out to this many metres.
const REACH := 110.0
const RING := 4.0
## The foot of a fall is not its top: ground this much higher or lower comes second.
const LEVEL := 9.0
## The ground may fall this much for each metre: flat is best, a slope that carries her will do.
const FLAT := 0.35
const STEEP := 0.65
const ROOM_RADIUS := 0.6
const ROOM_HEIGHT := 1.9
## Physics steps to wait for the ground before the journey is called off.
const PATIENCE := 90
const WORLD_MASK := 1


## Why she cannot leave now, or "" if she can.
static func refusal(player: PlayerController, is_fighting: bool) -> String:
	var combat := player.get_node(^"Combat") as PlayerCombat
	if not combat.damageable.is_alive() or combat.action == PlayerCombat.Action.DOWN:
		return "Not while you are down"
	if is_fighting or combat.action != PlayerCombat.Action.FREE:
		return "Not during a fight"
	if not player.is_on_floor() and not player.is_swimming():
		return "Not in the air"
	return ""


## Dry, flat, and free ground near a point, or INF.
static func landing_for(player: PlayerController, mark: MapMark, limit: Rect2) -> Vector3:
	var known := _try(player, mark.landing, STEEP) if mark.landing.is_finite() else Vector3.INF
	return known if known.is_finite() else landing_near(player, mark.point, limit)


## What she looks at when she arrives: the place, or from a summit the land below it.
static func view_from(mark: MapMark, spot: Vector3) -> Vector3:
	if mark.facing.is_finite():
		return mark.facing
	return spot * 2.0 - mark.point if mark.kind == &"summit" else mark.point


static func landing_near(player: PlayerController, point: Vector3, limit: Rect2) -> Vector3:
	for wish: Array in [[REACH * 0.35, FLAT, LEVEL], [REACH * 0.35, STEEP, LEVEL], [REACH, FLAT, LEVEL], [REACH, STEEP, INF]]:
		var spot := _search(player, point, limit, wish[0], wish[1], wish[2])
		if spot.is_finite():
			return spot
	return Vector3.INF


static func _search(
	player: PlayerController, point: Vector3, limit: Rect2, reach: float, steepest: float, level: float
) -> Vector3:
	var ring := 0.0
	while ring <= reach:
		var count := maxi(int(ring * 0.8), 1)
		for index in range(count):
			var trial := point + Vector3.FORWARD.rotated(Vector3.UP, TAU * index / count) * ring
			var spot := _try(player, trial, steepest) if limit.has_point(MapLand.place_of(trial)) else Vector3.INF
			if spot.is_finite() and absf(spot.y - point.y) <= level:
				return spot
		ring += RING
	return Vector3.INF


static func _try(player: PlayerController, point: Vector3, steepest: float) -> Vector3:
	var ground := player.ground_height_at(point)
	if not is_finite(ground):
		return Vector3.INF
	for way: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		if absf(player.ground_height_at(point + way * 1.5) - ground) > steepest * 1.5:
			return Vector3.INF
	var floor_hit := _floor_below(player, Vector3(point.x, ground, point.z))
	# A roof, a bridge pillar, or a car is no place to land, but a street is.
	if not floor_hit.is_empty() and (absf(floor_hit.position.y - ground) > 1.0 or floor_hit.normal.y < 0.8):
		return Vector3.INF
	# The ground and the trunks far away have no bodies yet. There the terrain's own height
	# counts, and move() waits until the ground is solid.
	var spot: Vector3 = floor_hit.get("position", Vector3(point.x, ground, point.z))
	var trees := player.get_tree().get_first_node_in_group(TreeColliders.GROUP) as TreeColliders
	if trees != null and trees.hides_trunk(spot, ROOM_RADIUS):
		return Vector3.INF
	if WaterSurface.highest_level_at(player.get_tree(), spot) > spot.y - 0.1:
		return Vector3.INF
	var body := CapsuleShape3D.new()
	body.radius = ROOM_RADIUS
	body.height = ROOM_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = body
	query.transform = Transform3D(Basis.IDENTITY, spot + Vector3.UP * (ROOM_HEIGHT * 0.5 + 0.35))
	query.collision_mask = player.collision_mask
	query.exclude = [player.get_rid()]
	return spot if player.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty() else Vector3.INF


static func _floor_below(player: PlayerController, point: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 60.0, point + Vector3.DOWN * 4.0, WORLD_MASK)
	query.exclude = [player.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(query)


## Moves her and waits until she stands. If the ground does not come, she returns to where
## she was. The tree must not be paused, and something should cover the screen.
static func move(player: PlayerController, spot: Vector3, towards: Vector3) -> bool:
	var home := player.global_position
	var tree := player.get_tree()
	player.stop_task()
	player.set_physics_process(false)
	_place(player, spot, towards)
	var is_there := await _wait_for_ground(player, spot)
	if not is_there:
		_place(player, home, towards)
		await _wait_for_ground(player, home)
	player.set_physics_process(true)
	for _step in range(PATIENCE):
		await tree.physics_frame
		if player.is_on_floor() or player.is_swimming():
			break
	await EnemySpawner.fill_covered(tree)
	await _rest_camera(player)
	BodyEffects.arrive(CombatEffects.of(player), player.global_position, EffectPalette.tone(&"dash"), 0.2)
	return is_there


## The ground is built around the camera, a moment after she arrives. She hangs still until then.
static func _wait_for_ground(player: PlayerController, spot: Vector3) -> bool:
	for _step in range(PATIENCE):
		await player.get_tree().physics_frame
		if not _floor_below(player, spot).is_empty():
			return true
	return false


## The view swings round softly, so the wipe stays until it stands still behind her.
static func _rest_camera(player: PlayerController) -> void:
	var camera := player.get_node(^"CameraRig/Camera3D") as Camera3D
	var tree := player.get_tree()
	var calm := 0
	for _step in range(PATIENCE):
		var last := camera.global_transform
		await tree.physics_frame
		await tree.process_frame
		var is_calm := camera.global_position.distance_to(last.origin) < 0.02 and camera.global_basis.z.dot(last.basis.z) > 0.99999
		calm = calm + 1 if is_calm else 0
		if calm >= 4:
			return


static func _place(player: PlayerController, spot: Vector3, towards: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.global_position = spot + Vector3.UP * 0.05
	player.reset_physics_interpolation()
	var way := towards - spot
	way.y = 0.0
	var rig := player.get_node(^"CameraRig") as ThirdPersonCameraRig
	if way.length() > 3.0:
		var yaw := atan2(-way.x, -way.z)
		(player.get_node(^"VisualRoot") as Node3D).rotation.y = yaw
		rig._yaw = rad_to_deg(yaw)
	rig._pitch = rig.default_pitch_degrees
	rig._phantom_camera.call_deferred(&"teleport_position")

class_name DialogueStage
extends Node3D
## Sets two people in front of each other for a talk and puts everything back afterwards. The
## player keeps her place and only turns. The other is brought from her own scene to free and
## level ground nearby, unless somebody who is there already, such as an enemy, takes part.

## The second person's distance, and how much higher or lower she may stand.
const GAPS: Array[float] = [1.45, 1.75, 1.2]
const STEP := 0.4
## A difference in height costs as much as this many free shots for each meter.
const STEP_COST := 14.0
const TURNS: Array[float] = [0.0, 30.0, -30.0, 60.0, -60.0, 95.0, -95.0, 130.0, -130.0, 180.0]
const BODY_RADIUS := 0.3
const BODY_HEIGHT := 1.5
## A guest must stand between these distances, with nothing between.
const NEAREST_GUEST := 1.1
const FARTHEST_GUEST := 7.0
## This many free shots are enough; fewer send the search on.
const GOOD_VIEW := 6
const LEAST_VIEW := 2
const WORLD_MASK := 1

var camera: DialogueCamera
var actors: Dictionary[StringName, DialogueActor] = {}

var _player: PlayerController
var _facing: float = 0.0
var _debts: Array[Callable] = []


## Free ground for the second person, or INF.
static func spot_beside(player: PlayerController) -> Vector3:
	var best := Vector3.INF
	var most := -INF
	var ahead := player.facing_direction()
	var space := player.get_world_3d().direct_space_state
	var ignoring: Array[RID] = [player.get_rid()]
	for gap in GAPS:
		for turn in TURNS:
			var spot := _ground(player, player.global_position + ahead.rotated(Vector3.UP, deg_to_rad(turn)) * gap)
			if not spot.is_finite():
				continue
			var mine := player.global_position + Vector3.UP * 1.42
			var hers := spot + Vector3.UP * 1.42
			var shots := maxi(DialogueCamera.free_shots(space, mine, hers, 1.0, ignoring), DialogueCamera.free_shots(space, mine, hers, -1.0, ignoring))
			if shots < LEAST_VIEW:
				continue
			var worth := minf(shots, GOOD_VIEW) - STEP_COST * absf(spot.y - player.global_position.y)
			if worth > most:
				most = worth
				best = spot
			if worth > GOOD_VIEW - 1.0:
				return best
	return best


static func _ground(player: PlayerController, point: Vector3) -> Vector3:
	var space := player.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 1.2, point + Vector3.DOWN * 1.2, WORLD_MASK, [player.get_rid()])
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or absf(hit.position.y - player.global_position.y) > STEP or hit.normal.y < 0.8:
		return Vector3.INF
	var spot: Vector3 = hit.position
	if WaterSurface.highest_level_at(player.get_tree(), spot) > spot.y - 0.02:
		return Vector3.INF
	var body := CapsuleShape3D.new()
	body.radius = BODY_RADIUS
	body.height = BODY_HEIGHT
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = body
	room.transform.origin = spot + Vector3.UP * (BODY_HEIGHT * 0.5 + 0.3)
	room.exclude = [player.get_rid()]
	if not space.intersect_shape(room, 1).is_empty():
		return Vector3.INF
	var chest := player.global_position + Vector3.UP
	var between := PhysicsRayQueryParameters3D.create(chest, spot + Vector3.UP, 0xFFFFFFFF, [player.get_rid()])
	return spot if space.intersect_ray(between).is_empty() else Vector3.INF


## Whether somebody who stands in the world already can be talked to from here.
static func can_reach(player: PlayerController, guest: Node3D) -> bool:
	var gap := guest.global_position.distance_to(player.global_position)
	if gap < NEAREST_GUEST or gap > FARTHEST_GUEST:
		return false
	var ignoring: Array[RID] = [player.get_rid()]
	if guest is CollisionObject3D:
		ignoring.append((guest as CollisionObject3D).get_rid())
	var between := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP, guest.global_position + Vector3.UP, 0xFFFFFFFF, ignoring)
	return player.get_world_3d().direct_space_state.intersect_ray(between).is_empty()


## The body of a guest: a character's own scene, or an enemy that wears one.
static func body_of(guest: Node3D) -> Node3D:
	if guest is CharacterEnemy:
		return (guest as CharacterEnemy)._model
	return guest if guest.has_node(^"AnimationPlayer") and guest.has_node(^"Skeleton3D") else null


## `mine` is who the player is in this talk. `body` is the second person's: a guest's, or a new
## one for a free spot.
func arrange(player: PlayerController, mine: StringName, hers: StringName, body: Node3D, spot: Vector3, guest: Node3D) -> void:
	_player = player
	var visual := player.get_node(^"VisualRoot") as Node3D
	_facing = visual.rotation.y
	var turned := player.turns_with_view
	_debts.append(func() -> void:
		if is_instance_valid(player):
			player.turns_with_view = turned
			(player.get_node(^"PlayerAnimator") as PlayerAnimator).wait_anew()
	)
	player.turns_with_view = false
	var ignoring: Array[RID] = [player.get_rid()]
	if guest == null:
		add_child(body)
		body.global_position = spot
	elif guest is CollisionObject3D:
		ignoring.append((guest as CollisionObject3D).get_rid())
	var self_actor := DialogueActor.new(mine, player.get_node(^"VisualRoot/Character") as Node3D, false)
	var other := DialogueActor.new(hers, body, guest == null)
	actors = {mine: self_actor, hers: other}
	var away := other.character.global_position - player.global_position
	visual.global_rotation.y = atan2(-away.x, -away.z)
	if guest is CharacterEnemy:
		var look := (guest as CharacterEnemy)._look
		var was := look.rotation.y
		_debts.append(func() -> void:
			if is_instance_valid(look):
				look.rotation.y = was
		)
		look.global_rotation.y = atan2(-away.x, -away.z)
	elif guest != null:
		var was := guest.global_transform
		_debts.append(func() -> void:
			if is_instance_valid(guest):
				guest.global_transform = was
		)
	if not guest is CharacterEnemy:
		other.turn_to(player.global_position)
	for actor: DialogueActor in actors.values():
		_settle(actor)
	camera = DialogueCamera.new()
	add_child(camera)
	camera.begin(self_actor, other, ignoring)


## A quick turn must not leave the hair and the coat flying.
func _settle(actor: DialogueActor) -> void:
	for springs: SpringBoneSimulator3D in actor.character.find_children("*", "SpringBoneSimulator3D", true, false):
		springs.reset()


## Points everybody's eyes: speakers at listeners, unless the line asks for something else.
func watch(speaking: DialogueActor, look: StringName) -> void:
	for actor: DialogueActor in actors.values():
		var other := camera.other_than(actor)
		var way := (other.eyes() - actor.eyes()).normalized()
		actor.gaze.is_speaking = actor == speaking
		actor.gaze.goal = other.eyes()
		if actor != speaking:
			continue
		match look:
			&"away":
				actor.gaze.goal = actor.eyes() + way.rotated(Vector3.UP, deg_to_rad(62.0)) * 5.0
			&"up":
				actor.gaze.goal = actor.eyes() + (way + Vector3.UP * 0.5) * 5.0
			&"down":
				actor.gaze.goal = actor.eyes() + (way + Vector3.DOWN * 0.36) * 2.0
			&"viewer":
				actor.gaze.goal = camera.global_position


func is_whole() -> bool:
	return is_instance_valid(_player) and actors.values().all(func(actor: DialogueActor) -> bool: return actor.is_here())


func advance(delta: float) -> void:
	for actor: DialogueActor in actors.values():
		actor.advance(delta)


func clear() -> void:
	for actor: DialogueActor in actors.values():
		if actor.is_here():
			_settle(actor)
	for actor: DialogueActor in actors.values():
		actor.leave()
	actors.clear()
	for index in range(_debts.size() - 1, -1, -1):
		_debts[index].call()
	_debts.clear()
	if is_instance_valid(_player):
		(_player.get_node(^"VisualRoot") as Node3D).rotation.y = _facing
	if camera != null:
		# It lives until the end of this picture, but nobody stands before it any more.
		camera.speaker = null
		camera.queue_free()
		camera = null

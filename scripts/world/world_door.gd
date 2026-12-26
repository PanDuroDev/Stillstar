class_name WorldDoor
extends Node3D
## A door or a gate, of one leaf or two. It swings away from whoever opens it. The player uses
## it with interact, and DialogueDirector shows the offer; for enemies it opens by itself. Its
## origin is the foot of the opening, in the middle, and its +Z looks outside.

const GROUP := &"world_door"
const ENEMY_LAYER := 4
const PEOPLE := 1 | ENEMY_LAYER
## How near one must be to the opening to use it, in metres.
const REACH := 1.7
## Enemies this near who walk towards it need not ask.
const NOTICE := 3.0
const WALK := 0.3
## Seconds until it shuts behind an enemy.
const SHUTS_AFTER := 4.0
const TURN := deg_to_rad(104.0)
const THICK := 0.12

## Someone uses it with a hand. `handle` is where the hand goes, in the world.
signal used(by: Node3D, is_opening: bool, handle: Vector3)

## One leaf, with its hinge at the origin and its other end towards +X.
@export var leaf: Mesh
@export var paint: Material
@export_range(1, 2) var leaves: int = 1
## The opening, in metres.
@export var width: float = 1.9
@export var height: float = 2.4
@export var seconds: float = 0.55
@export var is_gate: bool = false
## Beyond this it is not drawn; 0 is never.
@export var draw_end: float = 0.0

var is_open: bool = false

## -1 to 1: how far it stands open, towards -Z or towards +Z.
var _swing: float = 0.0
var _goal: float = 0.0
var _until_shut: float = 0.0
var _is_settled: bool = false
var _hinges: Array[StaticBody3D] = []
var _notice: Area3D


func _ready() -> void:
	add_to_group(GROUP)
	for side in range(leaves):
		_hinges.append(_make_leaf(side))
	_notice = Area3D.new()
	var room := BoxShape3D.new()
	room.size = Vector3(width + 1.0, height, NOTICE * 2.0)
	var shape := CollisionShape3D.new()
	shape.shape = room
	shape.position.y = height * 0.5
	_notice.add_child(shape)
	_notice.collision_layer = 0
	_notice.collision_mask = ENEMY_LAYER
	_notice.monitorable = false
	add_child(_notice)
	_notice.body_entered.connect(func(_body: Node3D) -> void: set_physics_process(true))
	_turn_leaves()


## The door that the player can use now, or null: the nearest one that is before her.
static func offered_to(player: Node3D) -> WorldDoor:
	var camera := player.get_viewport().get_camera_3d()
	var best: WorldDoor = null
	var nearest := REACH
	for door: WorldDoor in player.get_tree().get_nodes_in_group(GROUP):
		var at := door.to_local(player.global_position)
		var gap := Vector2(maxf(absf(at.x) - door.width * 0.5, 0.0), at.z).length()
		if gap >= nearest or absf(at.y) > 1.5:
			continue
		var way := door.middle() - camera.global_position if camera != null else Vector3.ZERO
		if camera == null or way.dot(-camera.global_basis.z) > 0.0:
			nearest = gap
			best = door
	return best


func clear_width() -> float:
	return width


func middle() -> Vector3:
	return to_global(Vector3.UP * height * 0.5)


## Id of the words that offer it, in resources/dialogue/text.
func offer() -> StringName:
	if is_gate:
		return &"ui.shut_gate" if is_open else &"ui.open_gate"
	return &"ui.shut_door" if is_open else &"ui.open_door"


## Opens or shuts it by hand. False if somebody stands in the way.
func use(by: Node3D) -> bool:
	var is_opening := not is_open
	var side := _side_of(by.global_position)
	var handle := to_global(Vector3(0.0 if leaves == 2 else width * 0.5 - 0.15, minf(1.05, height * 0.5), side * 0.12))
	if is_opening:
		open(by.global_position)
		# Whoever opens it herself also shuts it herself.
		_until_shut = 0.0
	elif not shut():
		return false
	used.emit(by, is_opening, handle)
	return true


## Away from a point.
func open(from: Vector3) -> void:
	if is_open:
		return
	is_open = true
	_until_shut = SHUTS_AFTER
	# A leaf that still stands open to one side goes on to that side.
	_start(signf(_swing) if absf(_swing) > 0.05 else -_side_of(from), 1.0)


func shut() -> bool:
	if not is_open:
		return true
	if _is_blocked():
		return false
	is_open = false
	_until_shut = 0.0
	_start(0.0, 0.85)
	return true


func _start(goal: float, pitch: float) -> void:
	_goal = goal
	_is_settled = false
	_set_solid(false)
	set_physics_process(true)
	var effects := CombatEffects.of(self)
	if effects != null:
		effects.play_sound(&"tree_crack" if is_gate else &"stow", middle(), -10.0 if is_gate else -4.0, SoundBank.Rank.WORLD, 0.7 * pitch)


func _side_of(point: Vector3) -> float:
	return 1.0 if to_local(point).z >= 0.0 else -1.0


func _physics_process(delta: float) -> void:
	_let_enemies_through(delta)
	if _swing != _goal:
		if _goal == 0.0 and _is_blocked():
			# Never against somebody: it gives way again.
			is_open = true
			_goal = signf(_swing)
			_until_shut = SHUTS_AFTER
		_swing = move_toward(_swing, _goal, delta / seconds)
		_turn_leaves()
		if _swing == _goal:
			var effects := CombatEffects.of(self)
			if _goal == 0.0 and effects != null:
				effects.play_sound(&"wood_chop", middle(), -14.0, SoundBank.Rank.WORLD, 0.75)
	elif not _is_settled and not _touches_somebody():
		_is_settled = true
		_set_solid(true)
	if _is_settled and _until_shut <= 0.0 and not _notice.has_overlapping_bodies():
		set_physics_process(false)


func _let_enemies_through(delta: float) -> void:
	var is_needed := false
	for body in _notice.get_overlapping_bodies():
		var walker := body as CharacterBody3D
		# Whoever was just taken out of the world is still counted for a moment.
		if walker == null or not walker.is_inside_tree():
			continue
		var way := (global_position - walker.global_position) * Vector3(1, 0, 1)
		if walker.velocity.dot(way.normalized()) > WALK:
			is_needed = true
			if not is_open:
				open(walker.global_position)
		is_needed = is_needed or is_open and way.length() < width
	if is_needed and _until_shut > 0.0:
		_until_shut = SHUTS_AFTER
	elif _until_shut > 0.0:
		_until_shut -= delta
		if _until_shut <= 0.0 and not shut():
			_until_shut = 1.0


func _turn_leaves() -> void:
	var share := signf(_swing) * smoothstep(0.0, 1.0, absf(_swing))
	for side in range(_hinges.size()):
		_hinges[side].rotation.y = PI * side + share * TURN * (-1.0 if side == 0 else 1.0)


## Somebody stands in the opening itself.
func _is_blocked() -> bool:
	return _finds_somebody(Vector3(width, height - 0.2, 0.7), global_transform * Transform3D(Basis.IDENTITY, Vector3.UP * (height * 0.5 + 0.1)))


## A leaf at rest becomes solid only once nobody would be inside it.
func _touches_somebody() -> bool:
	return _hinges.any(func(hinge: StaticBody3D) -> bool:
		var shape := hinge.get_child(0) as CollisionShape3D
		return _finds_somebody((shape.shape as BoxShape3D).size + Vector3(0.1, 0.0, 0.1), shape.global_transform))


func _finds_somebody(size: Vector3, at: Transform3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = size
	query.shape = box
	query.transform = at.orthonormalized()
	query.collision_mask = PEOPLE
	return get_world_3d().direct_space_state.intersect_shape(query).any(func(hit: Dictionary) -> bool: return hit["collider"] is CharacterBody3D)


func _set_solid(is_solid: bool) -> void:
	for hinge in _hinges:
		(hinge.get_child(0) as CollisionShape3D).set_deferred(&"disabled", not is_solid)


func _make_leaf(side: int) -> StaticBody3D:
	var hinge := StaticBody3D.new()
	hinge.add_to_group(GROUP + &"_leaf")
	hinge.position.x = width * (0.5 if side == 1 else -0.5)
	var wide := width / leaves
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(wide, height, THICK)
	shape.shape = box
	shape.position = Vector3(wide * 0.5, height * 0.5, 0.0)
	hinge.add_child(shape)
	var visual := MeshInstance3D.new()
	visual.mesh = leaf
	visual.material_override = paint
	visual.visibility_range_end = draw_end
	hinge.add_child(visual)
	add_child(hinge)
	return hinge

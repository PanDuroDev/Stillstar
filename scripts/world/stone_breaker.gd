class_name StoneBreaker
extends Node3D
## Cracks and shatters stones that weapons strike. A stone needs nothing of its own: any body
## in the group `breakable_stone`, and every Rock of a region's PropsRoot, breaks when struck.
## The wounds are kept here, so the region scenes stay as they were generated.

enum Result { CHIPPED, SHATTERED }

const GROUP := &"stone_breaker"
const STONE_GROUP := &"breakable_stone"
## Optional metadata on a stone: the damage it withstands, and the colour of its dust.
const TOUGHNESS_META := &"stone_toughness"
const COLOR_META := &"stone_color"
const CRACKS := preload("res://resources/shaders/stone_cracks.gdshader")
## Damage withstood by a stone one metre across; it grows with the square of the size.
const TOUGHNESS := 22.0
## Smaller stones break at the first touch, and larger ones only chip.
const PEBBLE_SIZE := 1.05
const OUTCROP_SIZE := 7.0
const GRAY := Color(0.62, 0.62, 0.62)
const MOST_CRACKS := 6
## A blow knocks a corner off; a piece wider than this share of the stone stays on.
const WIDEST_BITE := 0.62
## Bites stop once this share of the stone's extent is left, until it shatters.
const LEAST_LEFT := 0.72

class Wound:
	var damage: float = 0.0
	var toughness: float = 1.0
	var size: float = 1.0
	var color := Color.GRAY
	var mesh: MeshInstance3D
	var cracks: ShaderMaterial
	var marks := PackedVector4Array()
	var next_mark: int = 0
	## What is left of the stone, and its first extent.
	var solid: MeshSolid
	var extent: float = 0.0
	var is_cutting: bool = false
	var is_gone: bool = false

var _wounds: Dictionary[int, Wound] = {}
var _chunks: StoneChunks
var _cuts: BackgroundCuts


## Finds the shared node, or adds one beside the running scene.
static func of(node: Node) -> StoneBreaker:
	var tree := node.get_tree()
	var found := tree.get_first_node_in_group(GROUP) as StoneBreaker
	if found == null:
		found = StoneBreaker.new()
		found.name = "StoneBreaker"
		found.add_to_group(GROUP)
		var home: Node = tree.current_scene if tree.current_scene != null else tree.root
		home.add_child(found)
	return found


static func is_stone(body: Object) -> bool:
	var node := body as CollisionObject3D
	if node == null or node.collision_layer == 0:
		return false
	if node.is_in_group(STONE_GROUP):
		return true
	var home := node.get_parent()
	return home != null and home.name == &"PropsRoot" and node.name.begins_with("Rock")


## Damage a stone of this size withstands; INF never breaks.
static func toughness_for(size: float) -> float:
	if size <= PEBBLE_SIZE:
		return 1.0
	return TOUGHNESS * size * size if size <= OUTCROP_SIZE else INF


func _ready() -> void:
	top_level = true
	_chunks = StoneChunks.new()
	_chunks.name = "Chunks"
	add_child(_chunks)
	_cuts = BackgroundCuts.new()
	_cuts.name = "Cuts"
	add_child(_cuts)


## Draws a crack and a chunk once, too small to see, so the first blow does not wait.
func warm_up(place: Vector3) -> void:
	var speck := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.004
	speck.mesh = box
	speck.material_overlay = _crack_material()
	add_child(speck)
	speck.global_position = place
	get_tree().create_timer(0.3).timeout.connect(speck.queue_free)
	_chunks.warm_up(place)
	# Reading a mesh back is slow; every kind of stone is read while the world opens.
	var props := get_tree().root.find_child("PropsRoot", true, false)
	for body: Node in get_tree().get_nodes_in_group(STONE_GROUP) + (props.get_children() if props != null else []):
		var mesh := _mesh_of(body as Node3D) if is_stone(body) else null
		if mesh != null and mesh.mesh != null:
			MeshSolid.of(mesh.mesh)


## One blow on a stone. `sweep` is the way the weapon or the bullet moved.
func strike(
	body: Node3D, point: Vector3, normal: Vector3, sweep: Vector3, damage: float
) -> Result:
	var wound := _wound_of(body)
	wound.damage += damage
	var dust := GroundDust.of(self)
	var kind := GroundKind.of_surface(get_tree(), body, point)
	var force := clampf(damage / 80.0, 0.15, 1.0)
	dust.throw_chips(point, (normal * 1.4 - sweep * 0.4).normalized(), wound.color, force, roundi(4 + force * 12))
	if wound.damage >= wound.toughness:
		_shatter(body, wound, point, sweep, kind)
		return Result.SHATTERED
	dust.burst_stone(kind, point, normal, wound.color, 0.2 + force * 0.5, roundi(2 + force * 6))
	_add_crack(wound, point, force)
	_bite(body as CollisionObject3D, wound, point, normal, sweep, force)
	CombatEffects.of(self).play_sound(&"stone_chip", point, lerpf(-8.0, 0.0, force))
	return Result.CHIPPED


func _wound_of(body: Node3D) -> Wound:
	var id := body.get_instance_id()
	if _wounds.has(id):
		return _wounds[id]
	var wound := Wound.new()
	wound.mesh = _mesh_of(body)
	var extent := Vector3.ONE
	if wound.mesh != null:
		extent = wound.mesh.get_aabb().size * wound.mesh.global_basis.get_scale().abs()
	wound.size = pow(maxf(extent.x * extent.y * extent.z, 0.0001), 1.0 / 3.0)
	wound.toughness = float(body.get_meta(TOUGHNESS_META, toughness_for(wound.size)))
	wound.color = body.get_meta(COLOR_META, _color_of(wound.mesh))
	if wound.mesh != null and wound.mesh.mesh != null and wound.size > PEBBLE_SIZE * 0.6:
		wound.solid = MeshSolid.of(wound.mesh.mesh)
		wound.extent = wound.solid.bounds.size.length()
	_wounds[id] = wound
	return wound


## Knocks off the corner or the edge that was hit. A blow on the middle of a flat side only
## cracks it, as nothing there sticks out.
func _bite(
	body: CollisionObject3D, wound: Wound, point: Vector3, normal: Vector3, sweep: Vector3, force: float
) -> void:
	if wound.solid == null or wound.is_cutting or wound.solid.bounds.size.length() < wound.extent * LEAST_LEFT:
		return
	wound.is_cutting = true
	var solid := wound.solid
	var inside := wound.mesh.global_transform.affine_inverse()
	var hit := inside * point
	var out := (hit - solid.bounds.get_center()).normalized() + (inside.basis * normal).normalized() * 0.5
	var depth := solid.bounds.size.length() * (0.045 + 0.075 * force)
	var tilts: Array[Vector3] = []
	for index in range(4):
		tilts.append(Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * (0.12 + 0.16 * index))
	var work := func() -> Array:
		for tilt in tilts:
			var facing := (out + tilt).normalized()
			var halves := solid.cut(Plane(facing, hit - facing * depth))
			if halves[0].is_empty() or halves[1].is_empty():
				continue
			if halves[0].bounds.size.length() < solid.bounds.size.length() * WIDEST_BITE:
				return halves
		return []
	_cuts.run(work, func(halves: Array) -> void:
		wound.is_cutting = false
		if halves.is_empty() or wound.is_gone or not is_instance_valid(body):
			return
		wound.solid = halves[1]
		var material := _material_of(wound.mesh)
		var push := normal * randf_range(1.0, 2.0) + sweep * (0.6 + force * 1.6) + Vector3.UP * 1.6
		_chunks.throw_piece(halves[0], wound.mesh.global_transform, material, push, 4.0, body.get_rid())
		_reshape(body, wound, material)
	)


func _reshape(body: CollisionObject3D, wound: Wound, material: Material) -> void:
	var left := ArrayMesh.new()
	wound.solid.add_to(left, material)
	wound.mesh.mesh = left
	var shapes := body.find_children("*", "CollisionShape3D", false, false)
	if shapes.size() != 1:
		return
	var holder := shapes[0] as CollisionShape3D
	var shape := ConcavePolygonShape3D.new()
	var place := holder.global_transform.affine_inverse() * wound.mesh.global_transform
	shape.set_faces(place * wound.solid.faces())
	holder.shape = shape


static func _mesh_of(body: Node3D) -> MeshInstance3D:
	for child in body.get_children():
		if child is MeshInstance3D:
			return child as MeshInstance3D
	return body.get_parent() as MeshInstance3D


static func _color_of(mesh: MeshInstance3D) -> Color:
	var material := _material_of(mesh)
	if material is ShaderMaterial:
		var paint: Variant = (material as ShaderMaterial).get_shader_parameter(&"light_color")
		return paint if paint is Color else GRAY
	var plain := material as BaseMaterial3D
	# A picture on the surface hides the plain colour, so it says little.
	return plain.albedo_color if plain != null and plain.albedo_texture == null else GRAY


static func _material_of(mesh: MeshInstance3D) -> Material:
	if mesh == null or mesh.mesh == null or mesh.mesh.get_surface_count() == 0:
		return null
	return mesh.get_active_material(0)


func _crack_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = CRACKS
	return material


## Cracks spread around each blow and lengthen as the stone comes closer to breaking.
func _add_crack(wound: Wound, point: Vector3, force: float) -> void:
	if wound.mesh == null:
		return
	if wound.cracks == null:
		wound.cracks = _crack_material()
		wound.cracks.set_shader_parameter(&"cell_size", clampf(wound.size * 0.22, 0.16, 0.6))
		wound.mesh.material_overlay = wound.cracks
	var worn := clampf(wound.damage / wound.toughness, 0.0, 1.0)
	var reach := minf(0.35 + force * 0.55 + worn * wound.size * 0.5, 2.4)
	var mark := Vector4(point.x, point.y, point.z, reach)
	if wound.marks.size() < MOST_CRACKS:
		wound.marks.append(mark)
	else:
		wound.marks[wound.next_mark] = mark
		wound.next_mark = (wound.next_mark + 1) % MOST_CRACKS
	wound.cracks.set_shader_parameter(&"marks", wound.marks)
	wound.cracks.set_shader_parameter(&"mark_count", wound.marks.size())
	wound.cracks.set_shader_parameter(&"wear", worn)


func _shatter(
	body: Node3D, wound: Wound, point: Vector3, sweep: Vector3, kind: GroundKind.Kind
) -> void:
	_wounds.erase(body.get_instance_id())
	var effects := CombatEffects.of(self)
	var solid := body as CollisionObject3D
	var middle := body.global_position
	if wound.mesh != null:
		middle = wound.mesh.global_transform * wound.mesh.get_aabb().get_center()
	wound.is_gone = true
	if wound.solid != null:
		_burst(body, wound, point, sweep)
	else:
		if wound.mesh != null:
			_chunks.scatter(
				wound.mesh, _material_of(wound.mesh), wound.color, wound.size, point, sweep, solid.get_rid()
			)
		_hide(body, wound)
	# The stone stays in the tree, unseen and untouchable, for whoever still refers to it.
	solid.collision_layer = 0
	solid.collision_mask = 0
	var dust := GroundDust.of(self)
	var cloud := clampf(wound.size, 0.5, 3.2)
	dust.burst_stone(kind, middle, Vector3.UP, wound.color, cloud * 0.75, roundi(5 + cloud * 5))
	dust.throw_chips(middle, Vector3.UP, wound.color, cloud * 0.6, roundi(8 + cloud * 8))
	dust.stir_below(middle + Vector3.UP * 0.2, Vector3.UP, cloud * 0.5, roundi(3 + cloud * 2), 6.0)
	effects.stage.shape(EffectStage.Shape.BURST, point, EffectPalette.tone(&"plain"), 0.8 + cloud * 0.4, 0.14, randf() * TAU)
	effects.play_sound(&"stone_break", middle, clampf(-7.0 + cloud * 2.5, -7.0, 0.0))


static func _hide(body: Node3D, wound: Wound) -> void:
	if wound.mesh != null:
		wound.mesh.material_overlay = null
		wound.mesh.visible = false
	body.visible = false


## Splits what is left around the point of the last blow. The pieces beside the blow fly;
## those far from it only slump.
func _burst(body: Node3D, wound: Wound, point: Vector3, sweep: Vector3) -> void:
	var solid := wound.solid
	var hit := wound.mesh.global_transform.affine_inverse() * point
	var count := clampi(roundi(4.0 + wound.size * 3.0), StoneChunks.FEWEST, 14)
	_cuts.run(func() -> Array: return solid.shatter(hit, count), func(pieces: Array) -> void:
		if not is_instance_valid(body) or not is_instance_valid(wound.mesh):
			return
		var place := wound.mesh.global_transform
		var material := _material_of(wound.mesh)
		for piece: MeshSolid in pieces:
			var away := place * piece.bounds.get_center() - point
			var near := exp(-away.length() / maxf(wound.size * 0.55, 0.3))
			var push := away.normalized() * lerpf(0.5, 2.6, near) + sweep * lerpf(0.4, 4.2, near)
			push += Vector3.UP * lerpf(0.4, 3.2, near)
			_chunks.throw_piece(
				piece, place, material, push * randf_range(0.8, 1.2), lerpf(0.8, 7.0, near),
				(body as CollisionObject3D).get_rid()
			)
		_hide(body, wound)
	)

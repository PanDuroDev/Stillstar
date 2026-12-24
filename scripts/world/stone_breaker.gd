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

class Wound:
	var damage: float = 0.0
	var toughness: float = 1.0
	var size: float = 1.0
	var color := Color.GRAY
	var mesh: MeshInstance3D
	var cracks: ShaderMaterial
	var marks := PackedVector4Array()
	var next_mark: int = 0

var _wounds: Dictionary[int, Wound] = {}
var _chunks: StoneChunks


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
	CombatEffects.of(self).play_sound(&"stone_chip", point, lerpf(-9.0, -1.0, force))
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
	_wounds[id] = wound
	return wound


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
		_chunks.scatter(
			wound.mesh, _material_of(wound.mesh), wound.color, wound.size, point, sweep, solid.get_rid()
		)
		wound.mesh.material_overlay = null
		wound.mesh.visible = false
	body.visible = false
	# The stone stays in the tree, unseen and untouchable, for whoever still refers to it.
	solid.collision_layer = 0
	solid.collision_mask = 0
	var dust := GroundDust.of(self)
	var cloud := clampf(wound.size, 0.5, 3.2)
	dust.burst_stone(kind, middle, Vector3.UP, wound.color, cloud * 0.75, roundi(5 + cloud * 5))
	dust.throw_chips(middle, Vector3.UP, wound.color, cloud * 0.6, roundi(8 + cloud * 8))
	dust.stir_below(middle + Vector3.UP * 0.2, Vector3.UP, cloud * 0.5, roundi(3 + cloud * 2), 6.0)
	effects.flash(CombatEffects.Shape.STAR, point, Color.WHITE, 0.3, 0.8 + cloud * 0.5, 0.1)
	effects.play_sound(&"stone_break", middle, clampf(-7.0 + cloud * 2.5, -7.0, 1.0))

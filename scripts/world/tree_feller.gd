class_name TreeFeller
extends Node3D
## Lets weapons fell trees. A struck tree leaves the terrain's instances and stands as a node
## of its own; after enough blows it topples away from the blow, breaks into logs and leaves,
## and leaves a stump. The region's saved data is never written.

enum Result { CHIPPED, FELLED }

const GROUP := &"tree_feller"
const INSTANCE_CELL := 32.0
## Damage withstood by a tree of ordinary size; it grows with the square of the scale.
const TOUGHNESS := 85.0
const CACTUS_TOUGHNESS := 35.0
## The great tree of the meadow is a landmark: it is only chipped.
const GIANT_SCALE := 2.0
const WOOD := Color(0.93, 0.76, 0.5)
const CACTUS_FLESH := Color(0.74, 0.9, 0.62)
## A blade that falls straight down still cuts no steeper than this.
const STEEPEST_CUT := 0.5
## Pairs of inner and outer radius: pale wood, then a darker ring, and so on.
const RINGS: PackedFloat32Array = [0.0, 0.5, 0.5, 0.62, 0.62, 0.88, 0.88, 1.0]
## Length of a log one metre thick.
const LOG_LENGTH := 2.4
const FALL_SPEED := 2.6
const LIE_TIME := 0.7
const SHAKE_TIME := 0.45
const MOST_NOTCHES := 4

class Trunk:
	var node: MeshInstance3D
	var body: CollisionObject3D
	var shape_owner: int = 0
	var scale: float = 1.0
	var height: float = 8.0
	var radius: float = 0.3
	var damage: float = 0.0
	var toughness: float = 1.0
	var is_cactus: bool = false
	var bark: Material
	var bark_color := Color.SADDLE_BROWN
	var leaf_color := Color.FOREST_GREEN
	var upright := Basis.IDENTITY
	var way := Vector3.FORWARD
	var notches: Array[MeshInstance3D] = []
	var shake_left: float = 0.0
	var is_falling: bool = false
	var lean: float = 0.0
	var speed: float = 0.0
	var rest_lean: float = PI * 0.5
	var lie_left: float = 0.0
	var foot := Vector3.ZERO
	## Height of the cut above the foot.
	var cut: float = 0.0

var _trees: Dictionary[Vector3, Trunk] = {}
## Trees that shake, fall, or lie: only these cost anything.
var _moving: Array[Trunk] = []
var _logs: StoneChunks
var _log_meshes: Dictionary[Material, ArrayMesh] = {}
var _notch_mesh: Mesh
var _crowns: Dictionary[Mesh, ArrayMesh] = {}
static var _paint_of_wood: StandardMaterial3D


## Finds the shared node, or adds one beside the running scene.
static func of(node: Node) -> TreeFeller:
	var tree := node.get_tree()
	var found := tree.get_first_node_in_group(GROUP) as TreeFeller
	if found == null:
		found = TreeFeller.new()
		found.name = "TreeFeller"
		found.add_to_group(GROUP)
		var home: Node = tree.current_scene if tree.current_scene != null else tree.root
		home.add_child(found)
	return found


static func is_tree(body: Object) -> bool:
	var node := body as CollisionObject3D
	return node != null and node.get_parent() is TreeColliders


## The foot of one trunk; every trunk of a map cell is a shape of the same body.
static func foot_of(body: CollisionObject3D, shape: int) -> Vector3:
	var middle := body.shape_owner_get_transform(body.shape_find_owner(shape)).origin
	var trunk := body.shape_owner_get_shape(body.shape_find_owner(shape), 0) as CylinderShape3D
	return body.global_transform * (middle - Vector3.UP * trunk.height * 0.45)


## Damage a tree of this scale withstands; INF never falls.
static func toughness_for(size: float, is_cactus: bool) -> float:
	if size >= GIANT_SCALE:
		return INF
	return (CACTUS_TOUGHNESS if is_cactus else TOUGHNESS) * size * size


func _ready() -> void:
	top_level = true
	_logs = StoneChunks.new()
	_logs.name = "Logs"
	add_child(_logs)
	var notch := SphereMesh.new()
	notch.radius = 0.5
	notch.height = 1.0
	notch.radial_segments = 8
	notch.rings = 4
	var paint := StandardMaterial3D.new()
	paint.albedo_color = WOOD
	paint.roughness = 1.0
	notch.material = paint
	_notch_mesh = notch
	set_physics_process(false)


## One blow on a trunk. `sweep` is the way the weapon or the bullet moved.
func strike(
	body: CollisionObject3D, shape: int, point: Vector3, normal: Vector3, sweep: Vector3, damage: float
) -> Result:
	var tree := _tree_of(body, shape)
	if tree == null or tree.is_falling:
		return Result.CHIPPED
	tree.damage += damage
	var force := clampf(damage / 80.0, 0.15, 1.0)
	var flat := Vector3(sweep.x, 0.0, sweep.z).normalized() * 0.5 - Vector3(normal.x, 0.0, normal.z)
	tree.way = flat.normalized() if flat.length_squared() > 0.01 else Vector3.FORWARD
	var dust := GroundDust.of(self)
	var out := (normal * 1.4 - sweep * 0.4).normalized()
	dust.throw_chips(point, out, _flesh(tree), force, roundi(4 + force * 8))
	dust.throw_chips(point, out, tree.bark_color, force, roundi(3 + force * 6))
	var crown := tree.node.global_position + Vector3.UP * tree.height * 0.6
	if not tree.is_cactus:
		dust.throw_leaves(crown, tree.height * 0.16, tree.leaf_color, roundi(5 + force * 9))
	if tree.damage >= tree.toughness:
		_fell(tree, point, sweep)
		return Result.FELLED
	_add_notch(tree, point, normal, force)
	tree.shake_left = SHAKE_TIME
	_move(tree)
	CombatEffects.of(self).play_sound(&"wood_chop", point, lerpf(-8.0, 0.0, force))
	return Result.CHIPPED


func _tree_of(body: CollisionObject3D, shape: int) -> Trunk:
	var foot := foot_of(body, shape)
	if _trees.has(foot):
		return _trees[foot]
	var tree := _take_from_terrain(foot)
	if tree == null:
		return null
	tree.body = body
	tree.shape_owner = body.shape_find_owner(shape)
	tree.radius = (body.get_parent() as TreeColliders).trunk_radius * tree.scale
	_trees[foot] = tree
	return tree


## Swaps the instance at this place for a node with the same mesh.
func _take_from_terrain(foot: Vector3) -> Trunk:
	var terrain := GroundKind.find_terrain(get_tree())
	if terrain == null:
		return null
	var region: Object = terrain.get("data").call("get_regionp", foot)
	if region == null:
		return null
	var spacing: float = terrain.get("vertex_spacing")
	var location: Vector2i = region.get("location")
	var corner := Vector2(location) * float(terrain.get("region_size")) * spacing
	var local := Vector2(foot.x, foot.z) - corner
	var cell := Vector2i((local / (INSTANCE_CELL * spacing)).floor())
	var plants: Dictionary = region.get("instances")
	for mesh_id: int in plants:
		var asset: Object = terrain.get("assets").call("get_mesh_asset", mesh_id)
		var title := String(asset.get("name"))
		var is_cactus := title.begins_with("cactus")
		if not (is_cactus or title.begins_with("tree_")) or not plants[mesh_id].has(cell):
			continue
		var spots: Array = plants[mesh_id][cell][0]
		for index in range(spots.size()):
			var spot: Transform3D = spots[index]
			if Vector2(spot.origin.x, spot.origin.z).distance_to(local) > 0.4 or spot.basis.x.length() < 0.01:
				continue
			# An instance of no size draws nothing, and the others keep their places.
			spots[index] = Transform3D(spot.basis.scaled(Vector3.ONE * 0.0001), spot.origin)
			# Only a cell that is marked as changed is drawn anew.
			plants[mesh_id][cell][2] = true
			terrain.get("instancer").call("update_mmis", mesh_id, location, false)
			PlantStreamer.remember(get_tree(), location)
			spot.origin += Vector3(corner.x, 0.0, corner.y)
			return _stand(asset.call("get_mesh", 0) as Mesh, spot, is_cactus)
	return null


func _stand(mesh: Mesh, place: Transform3D, is_cactus: bool) -> Trunk:
	var tree := Trunk.new()
	tree.node = MeshInstance3D.new()
	tree.node.mesh = mesh
	add_child(tree.node)
	tree.node.global_transform = place
	tree.upright = place.basis
	tree.foot = place.origin
	tree.scale = place.basis.y.length()
	tree.height = mesh.get_aabb().end.y * tree.scale
	tree.is_cactus = is_cactus
	tree.toughness = toughness_for(tree.scale, is_cactus)
	tree.bark = mesh.surface_get_material(0)
	tree.bark_color = _paint(tree.bark, &"light_color", tree.bark_color)
	if mesh.get_surface_count() > 1:
		tree.leaf_color = _paint(mesh.surface_get_material(1), &"palette_light", tree.leaf_color)
	return tree


static func _paint(material: Material, parameter: StringName, otherwise: Color) -> Color:
	var shaded := material as ShaderMaterial
	var paint: Variant = shaded.get_shader_parameter(parameter) if shaded != null else null
	if paint is Vector3:
		return Color(paint.x, paint.y, paint.z)
	return paint if paint is Color else otherwise


static func _flesh(tree: Trunk) -> Color:
	return CACTUS_FLESH if tree.is_cactus else WOOD


## A pale cut in the bark where the blow landed.
func _add_notch(tree: Trunk, point: Vector3, normal: Vector3, force: float) -> void:
	var notch: MeshInstance3D
	if tree.notches.size() < MOST_NOTCHES:
		notch = MeshInstance3D.new()
		notch.mesh = _notch_mesh
		notch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tree.node.add_child(notch)
	else:
		notch = tree.notches.pop_front()
	tree.notches.append(notch)
	var out := Vector3(normal.x, 0.0, normal.z).normalized()
	if out.is_zero_approx():
		out = -tree.way
	var side := out.cross(Vector3.UP)
	var tilt := randf_range(-0.35, 0.35)
	var size := Vector3(0.3 + force * 0.25, 0.07 + force * 0.08, 0.12) * tree.scale
	var turned := Basis(side, Vector3.UP, side.cross(Vector3.UP)).rotated(out, tilt)
	# The trunk is thinner than its collider, so the cut sits a little inside.
	var axis := Vector3(tree.node.global_position.x, point.y, tree.node.global_position.z)
	notch.global_transform = Transform3D(turned * Basis.from_scale(size), axis + out * tree.radius * 0.8)


func _move(tree: Trunk) -> void:
	if tree not in _moving:
		_moving.append(tree)
	set_physics_process(true)


func _fell(tree: Trunk, point: Vector3, sweep: Vector3) -> void:
	tree.is_falling = true
	tree.speed = 0.3
	tree.rest_lean = _rest_lean(tree)
	tree.body.shape_owner_set_disabled(tree.shape_owner, true)
	_sever(tree, point, sweep)
	_move(tree)
	CombatEffects.of(self).play_sound(&"tree_crack", tree.node.global_position + Vector3.UP, 0.0)


## How far the trunk can turn before the land, or a wall, holds it. Other trees do not.
func _rest_lean(tree: Trunk) -> float:
	var foot := tree.node.global_position
	var lean := deg_to_rad(100.0)
	var space := get_world_3d().direct_space_state
	for share: float in [0.3, 0.45, 0.6, 0.8, 0.95]:
		var away := tree.height * share
		var from := foot + tree.way * away + Vector3.UP * tree.height
		var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * tree.height * 2.0, 1)
		var found := space.intersect_ray(query)
		if not found.is_empty() and not is_tree(found["collider"]):
			lean = minf(lean, atan2(away, (found["position"] as Vector3).y - foot.y + tree.radius))
	return maxf(lean, deg_to_rad(20.0))


## Cuts the trunk through where the last blow landed, along the way the blade went. The lower
## part stays as the stump.
func _sever(tree: Trunk, point: Vector3, sweep: Vector3) -> void:
	var foot := tree.node.global_position
	tree.cut = clampf(point.y - foot.y, 0.3, tree.height * 0.4)
	var flat := (Vector3.UP - sweep * sweep.y).normalized()
	if flat.y < cos(STEEPEST_CUT):
		var lean := Vector3(flat.x, 0.0, flat.z).normalized()
		flat = Vector3.UP * cos(STEEPEST_CUT) + lean * sin(STEEPEST_CUT)
	var place := Transform3D(tree.upright, foot)
	var inside := place.affine_inverse()
	var facing := (inside.basis * flat).normalized()
	var whole := tree.node.mesh
	var halves := MeshSolid.of(whole).cut(Plane(facing, inside * (foot + Vector3.UP * tree.cut)), false)
	var trunk := MeshInstance3D.new()
	trunk.mesh = _trunk_mesh(tree, halves[0], -facing)
	tree.node.mesh = _crown_of(whole)
	tree.node.add_child(trunk)

	var stump := StaticBody3D.new()
	var mesh := MeshInstance3D.new()
	mesh.mesh = _trunk_mesh(tree, halves[1], facing)
	mesh.visibility_range_end = 150.0
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = tree.radius
	cylinder.height = tree.cut
	shape.shape = cylinder
	stump.add_child(mesh)
	stump.add_child(shape)
	add_child(stump)
	stump.global_position = foot
	shape.position.y = tree.cut * 0.5
	mesh.basis = tree.upright
	for notch in tree.notches:
		if notch.global_position.y < foot.y + tree.cut:
			notch.reparent(stump)


func _trunk_mesh(tree: Trunk, half: MeshSolid, facing: Vector3) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	half.add_to(mesh, tree.bark)
	if half.rim.size() >= 6:
		_add_wood(mesh, half.rim, facing, _flesh(tree))
	return mesh


## Closes a cut trunk with pale wood and darker rings.
static func _add_wood(mesh: ArrayMesh, rim: PackedVector3Array, facing: Vector3, wood: Color) -> void:
	var middle := Vector3.ZERO
	for point in rim:
		middle += point
	middle /= rim.size()
	var face := SurfaceTool.new()
	face.begin(Mesh.PRIMITIVE_TRIANGLES)
	face.set_normal(facing)
	for at in range(0, rim.size(), 2):
		var a := rim[at] - middle
		var b := rim[at + 1] - middle
		if a.cross(b).dot(facing) > 0.0:
			var other := a
			a = b
			b = other
		for ring in range(0, RINGS.size(), 2):
			face.set_color(wood if ring % 4 == 0 else wood.darkened(0.25))
			var inner := RINGS[ring]
			var outer := RINGS[ring + 1]
			for corner: Vector3 in [a * inner, a * outer, b * outer, a * inner, b * outer, b * inner]:
				face.add_vertex(middle + corner)
	face.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, _wood_paint())


static func _wood_paint() -> StandardMaterial3D:
	if _paint_of_wood == null:
		_paint_of_wood = StandardMaterial3D.new()
		_paint_of_wood.vertex_color_use_as_albedo = true
		_paint_of_wood.vertex_color_is_srgb = true
		_paint_of_wood.roughness = 1.0
	return _paint_of_wood


## The leaves of a tree without its trunk; null when it has none.
func _crown_of(mesh: Mesh) -> ArrayMesh:
	if mesh.get_surface_count() < 2:
		return null
	if not _crowns.has(mesh):
		var crown := ArrayMesh.new()
		crown.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(1))
		crown.surface_set_material(0, mesh.surface_get_material(1))
		_crowns[mesh] = crown
	return _crowns[mesh]


func _physics_process(delta: float) -> void:
	for index in range(_moving.size() - 1, -1, -1):
		if not _advance(_moving[index], delta):
			_moving.remove_at(index)
	set_physics_process(not _moving.is_empty())


## Returns false once the tree is still.
func _advance(tree: Trunk, delta: float) -> bool:
	if not tree.is_falling:
		tree.shake_left = maxf(tree.shake_left - delta, 0.0)
		var swing := sin(tree.shake_left * 38.0) * tree.shake_left / SHAKE_TIME * 0.022
		_lean(tree, swing)
		return tree.shake_left > 0.0
	if tree.lean < tree.rest_lean:
		tree.speed += FALL_SPEED * sin(maxf(tree.lean, 0.06)) * delta
		tree.lean = minf(tree.lean + tree.speed * delta, tree.rest_lean)
		_lean(tree, tree.lean)
		if tree.lean >= tree.rest_lean:
			tree.lie_left = LIE_TIME
			_land(tree)
		return true
	# The trunk bounces a little before it breaks.
	tree.lie_left -= delta
	var past := 1.0 - tree.lie_left / LIE_TIME
	_lean(tree, tree.rest_lean - absf(sin(past * PI * 2.0)) * (1.0 - past) * 0.05)
	if tree.lie_left > 0.0:
		return true
	_break_up(tree)
	return false


func _lean(tree: Trunk, angle: float) -> void:
	var axis := Vector3.UP.cross(tree.way).normalized()
	tree.node.global_basis = Basis(axis, angle) * tree.upright
	if not tree.is_falling:
		return
	# The butt slides off the stump and then drops beside it. The node only moves up and
	# down, because the wind in the leaves starts from its place on the map.
	var slid := 1.0 - smoothstep(0.55, 1.0, angle / tree.rest_lean)
	tree.node.global_position = tree.foot + Vector3.UP * tree.cut * (1.0 - cos(angle)) * slid


func _land(tree: Trunk) -> void:
	var dust := GroundDust.of(self)
	for share: float in [0.35, 0.65, 0.95]:
		dust.stir_below(_along(tree, share) + Vector3.UP * 1.2, Vector3.UP, 0.9, 6, 4.0)
	if not tree.is_cactus:
		dust.throw_leaves(_along(tree, 0.7), tree.height * 0.18, tree.leaf_color, 24)
	var middle := _along(tree, 0.6)
	CombatEffects.of(self).play_sound(&"tree_fall", middle, 0.0)
	for body: Node3D in get_tree().get_nodes_in_group(&"player"):
		var rig := body.get_node_or_null(^"CameraRig") as ThirdPersonCameraRig
		if rig != null:
			rig.motion.shake_from(middle, body.global_position, 0.6)


## The fallen trunk comes apart into logs, and the crown into leaves.
func _break_up(tree: Trunk) -> void:
	var dust := GroundDust.of(self)
	var trunk := (tree.node.global_basis.y).normalized()
	var length := tree.radius * 2.0 * LOG_LENGTH
	var count := clampi(roundi(tree.height * 0.62 / length), 2, 7)
	for index in range(count):
		var share := lerpf(maxf(tree.cut / tree.height, 0.08), 0.74, (index + 0.5) / count)
		var thick := tree.radius * 2.0 * lerpf(1.0, 0.6, share)
		_logs.drop_log(_along(tree, share), trunk, thick, _log_mesh(tree))
	dust.throw_chips(_along(tree, 0.3), Vector3.UP, _flesh(tree), 0.8, 14)
	if not tree.is_cactus:
		for share: float in [0.45, 0.62, 0.8, 0.97]:
			dust.throw_leaves(_along(tree, share), tree.height * 0.17, tree.leaf_color, 40)
			dust.puff(_along(tree, share), tree.leaf_color.lightened(0.25), tree.height * 0.17, 9)
	CombatEffects.of(self).play_sound(&"wood_chop", _along(tree, 0.4), -2.0)
	tree.node.queue_free()
	tree.node = null


func _along(tree: Trunk, share: float) -> Vector3:
	var place := tree.node.global_position + tree.node.global_basis.y.normalized() * tree.height * share
	return place + Vector3.UP * tree.radius


func _log_mesh(tree: Trunk) -> ArrayMesh:
	if not _log_meshes.has(tree.bark):
		_log_meshes[tree.bark] = _make_log(tree.bark, _flesh(tree))
	return _log_meshes[tree.bark]


## A log one metre thick: bark around it, and pale wood with a darker ring at both ends.
static func _make_log(bark: Material, wood: Color) -> ArrayMesh:
	const SIDES := 10
	var around := SurfaceTool.new()
	var ends := SurfaceTool.new()
	around.begin(Mesh.PRIMITIVE_TRIANGLES)
	ends.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := LOG_LENGTH * 0.5
	for side in range(SIDES):
		var a := Vector3.RIGHT.rotated(Vector3.UP, TAU * side / SIDES) * 0.5
		var b := Vector3.RIGHT.rotated(Vector3.UP, TAU * (side + 1) / SIDES) * 0.5
		var up := Vector3.UP * half
		# The bark's painted shader reads its tone from UV2.
		around.set_uv2(Vector2(0.45 + 0.3 * (side % 3) * 0.5, 0.0))
		for corner: Vector3 in [a - up, b + up, b - up, a - up, a + up, b + up]:
			around.set_normal(Vector3(corner.x, 0.0, corner.z).normalized())
			around.set_uv(Vector2(float(side) / SIDES, corner.y))
			around.add_vertex(corner)
		for level: float in [half, -half]:
			ends.set_normal(Vector3.UP * signf(level))
			for ring in range(0, RINGS.size(), 2):
				ends.set_color(wood if ring % 4 == 0 else wood.darkened(0.25))
				var lift := Vector3.UP * level
				var inner := RINGS[ring]
				var outer := RINGS[ring + 1]
				var quad := [a * inner, a * outer, b * outer, a * inner, b * outer, b * inner]
				if level > 0.0:
					quad.reverse()
				for corner: Vector3 in quad:
					ends.add_vertex(corner + lift)
	var mesh := around.commit()
	mesh.surface_set_material(0, bark)
	ends.commit(mesh)
	mesh.surface_set_material(1, _wood_paint())
	return mesh


## Draws a tree, a cut, and a log once, too small to see, so the first blow does not wait.
func warm_up(place: Vector3) -> void:
	var terrain := GroundKind.find_terrain(get_tree())
	if terrain == null:
		return
	var assets: Object = terrain.get("assets")
	for mesh_id in range(assets.call("get_mesh_count")):
		var asset: Object = assets.call("get_mesh_asset", mesh_id)
		if not String(asset.get("name")).begins_with("tree_"):
			continue
		var source := asset.call("get_mesh", 0) as Mesh
		MeshSolid.of(source)
		_crown_of(source)
		var tree := _stand(source, Transform3D(Basis.from_scale(Vector3.ONE * 0.0005), place), false)
		for mesh: Mesh in [_notch_mesh, _log_mesh(tree)]:
			var speck := MeshInstance3D.new()
			speck.mesh = mesh
			tree.node.add_child(speck)
		get_tree().create_timer(0.3).timeout.connect(tree.node.queue_free)
	GroundDust.of(self).throw_leaves(place, 0.01, Color.GREEN, 1, 0.01)

class_name StoneChunks
extends Node3D
## The pieces of shattered stones: they fly, tumble, come to rest on the real ground, and
## shrink away. The bodies are made once; a new break takes over the oldest pieces.

const POOL := 54
const SHAPES := 5
const FEWEST := 5
const MOST := 18
const REST_TIME := 2.6
const FADE_TIME := 0.7
const WORLD_MASK := 1

class Chunk:
	var body: RigidBody3D
	var mesh: MeshInstance3D
	var box: BoxShape3D
	## The mesh at full size, seen from the middle of the body.
	var base := Transform3D.IDENTITY
	## Seconds until it is gone; 0 rests in the pool.
	var left: float = 0.0

var _chunks: Array[Chunk] = []
var _meshes: Array[ArrayMesh] = []
var _next: int = 0


func _ready() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for _index in range(SHAPES):
		_meshes.append(_make_mesh(random))
	for _index in range(POOL):
		_chunks.append(_make_chunk())
	set_physics_process(false)


func warm_up(place: Vector3) -> void:
	_launch(place, 0.004, null, Color.GRAY, Vector3.ZERO, 0.3)


## Breaks the space of a mesh into pieces that fly away from the blow.
func scatter(
	source: MeshInstance3D, material: Material, color: Color, size: float, point: Vector3, sweep: Vector3,
	stone: RID
) -> void:
	var count := clampi(roundi(4.0 + size * 3.5), FEWEST, MOST)
	var bounds := source.get_aabb()
	var top := (source.global_transform * bounds).end.y
	for _index in range(count):
		var inside := Vector3(randfn(0.0, 0.45), randfn(0.0, 0.45), randfn(0.0, 0.45)).limit_length(0.8)
		var place := source.global_transform * (bounds.get_center() + bounds.size * 0.5 * inside)
		var away := (place - point).normalized()
		var push := away * randf_range(1.0, 2.6) + sweep * randf_range(0.8, 2.4)
		push += Vector3.UP * randf_range(1.8, 3.6)
		var piece := size * randf_range(0.2, 0.42)
		place.y = maxf(place.y, _ground_under(place, top, stone) + piece * 0.6)
		_launch(place, piece, material, color, push * (0.7 + size * 0.22), REST_TIME + randf() * 1.2)


## Lets one piece of a felled trunk roll. The mesh brings its own materials.
func drop_log(place: Vector3, along: Vector3, thick: float, mesh: ArrayMesh) -> void:
	var chunk := _chunks[_next]
	var push := Vector3(randf_range(-0.8, 0.8), randf_range(1.0, 2.2), randf_range(-0.8, 0.8))
	_launch(place, thick, null, Color.WHITE, push, REST_TIME + randf() * 1.6)
	chunk.mesh.mesh = mesh
	chunk.mesh.material_override = null
	chunk.box.size = mesh.get_aabb().size * thick * Vector3(0.86, 1.0, 0.86)
	chunk.body.global_basis = Basis(Quaternion(Vector3.UP, along))
	chunk.body.angular_velocity = Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2))


## Lets go of a piece that was cut out of a stone, exactly where it sat. `place` is the
## transform of the stone's mesh.
func throw_piece(
	solid: MeshSolid, place: Transform3D, material: Material, push: Vector3, spin: float, stone: RID
) -> void:
	var middle := solid.bounds.get_center()
	var mesh := ArrayMesh.new()
	solid.add_to(mesh, material)
	var chunk := _chunks[_next]
	_launch(place * middle, 1.0, material, Color.WHITE, push, REST_TIME + randf() * 1.4)
	var turned := place.basis.orthonormalized()
	var stretch := turned.inverse() * place.basis
	chunk.mesh.mesh = mesh
	chunk.base = Transform3D(stretch, stretch * -middle)
	chunk.mesh.transform = chunk.base
	chunk.box.size = (solid.bounds.size * place.basis.get_scale() * 0.74).max(Vector3.ONE * 0.04)
	chunk.body.global_basis = turned
	chunk.body.angular_velocity = Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * spin
	var box := place * solid.bounds
	var lowest := _ground_under(place * middle, maxf(box.end.y, (place * middle).y + 0.5), stone)
	chunk.body.global_position.y += maxf(lowest + minf(box.size.y, 0.8) * 0.4 - (place * middle).y, 0.0)


## Rubble is often half buried; a piece that starts inside the pavement would sink through it.
func _ground_under(place: Vector3, top: float, stone: RID) -> float:
	var from := Vector3(place.x, top, place.z)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 12.0, WORLD_MASK, [stone])
	var found := get_world_3d().direct_space_state.intersect_ray(query)
	return place.y - 100.0 if found.is_empty() else (found["position"] as Vector3).y


func _launch(
	place: Vector3, size: float, material: Material, color: Color, push: Vector3, seconds: float
) -> void:
	var chunk := _chunks[_next]
	_next = (_next + 1) % _chunks.size()
	chunk.left = seconds + FADE_TIME
	chunk.mesh.mesh = _meshes[randi() % _meshes.size()]
	chunk.base = Transform3D(Basis.from_scale(Vector3.ONE * size), Vector3.ZERO)
	chunk.mesh.transform = chunk.base
	if material != null:
		chunk.mesh.material_override = material
	else:
		var plain := StandardMaterial3D.new()
		plain.albedo_color = color
		chunk.mesh.material_override = plain
	chunk.box.size = Vector3.ONE * size * 0.68
	var body := chunk.body
	body.process_mode = Node.PROCESS_MODE_INHERIT
	body.visible = true
	body.freeze = false
	var turned := Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, 0.0))
	body.global_transform = Transform3D(turned, place)
	body.linear_velocity = push
	body.angular_velocity = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	var is_any_left := false
	for chunk in _chunks:
		if chunk.left <= 0.0:
			continue
		chunk.left -= delta
		if chunk.left <= 0.0:
			_put_away(chunk)
			continue
		is_any_left = true
		if chunk.left < FADE_TIME:
			chunk.body.freeze = true
			var share := maxf(chunk.left / FADE_TIME, 0.001)
			chunk.mesh.transform = Transform3D(chunk.base.basis * share, chunk.base.origin * share)
	set_physics_process(is_any_left)


func _put_away(chunk: Chunk) -> void:
	chunk.left = 0.0
	chunk.mesh.material_override = null
	chunk.body.visible = false
	chunk.body.freeze = true
	# A disabled body leaves the physics world.
	chunk.body.process_mode = Node.PROCESS_MODE_DISABLED


func _make_chunk() -> Chunk:
	var chunk := Chunk.new()
	chunk.box = BoxShape3D.new()
	chunk.mesh = MeshInstance3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = chunk.box
	chunk.body = RigidBody3D.new()
	chunk.body.top_level = true
	# Nothing finds the pieces: they fall on the world, but no foot or camera meets them.
	chunk.body.collision_layer = 0
	chunk.body.collision_mask = WORLD_MASK
	chunk.body.mass = 4.0
	chunk.body.angular_damp = 0.8
	chunk.body.gravity_scale = 1.35
	chunk.body.continuous_cd = true
	chunk.body.add_child(shape)
	chunk.body.add_child(chunk.mesh)
	add_child(chunk.body)
	_put_away(chunk)
	return chunk


## A lump about one metre across with flat sides: the hull of a few points on a ball.
static func _make_mesh(random: RandomNumberGenerator) -> ArrayMesh:
	var points := PackedVector3Array()
	for index in range(11):
		var height := 1.0 - 2.0 * (index + 0.5) / 11.0
		var turn := index * 2.4 + random.randf_range(-0.4, 0.4)
		var ring := sqrt(1.0 - height * height)
		var way := Vector3(cos(turn) * ring, height, sin(turn) * ring)
		points.append(way * random.randf_range(0.36, 0.56) * Vector3(1.1, 0.85, 0.95))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in range(points.size()):
		for b in range(a + 1, points.size()):
			for c in range(b + 1, points.size()):
				_add_side(tool, points, a, b, c, random)
	return tool.commit()


## Three points make a side of the hull when every other point lies behind them.
static func _add_side(
	tool: SurfaceTool, points: PackedVector3Array, a: int, b: int, c: int, random: RandomNumberGenerator
) -> void:
	var normal := (points[b] - points[a]).cross(points[c] - points[a]).normalized()
	if normal.dot(points[a]) < 0.0:
		normal = -normal
	for index in range(points.size()):
		if index != a and index != b and index != c and normal.dot(points[index] - points[a]) > 0.0001:
			return
	var is_turned := (points[b] - points[a]).cross(points[c] - points[a]).dot(normal) > 0.0
	# The stone's painted shader reads its tone from UV2; each side gets its own.
	var tone := random.randf_range(0.35, 0.95)
	for index: int in ([a, c, b] if is_turned else [a, b, c]):
		tool.set_normal(normal)
		tool.set_color(Color.WHITE)
		tool.set_uv(Vector2(points[index].x + points[index].z, points[index].y))
		tool.set_uv2(Vector2(tone, 0.0))
		tool.add_vertex(points[index])

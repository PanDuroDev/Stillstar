class_name MeshSolid
extends RefCounted
## The triangles of one mesh surface, ready to be cut by planes while the game runs. Both
## halves of a cut are closed again, so a stone or a trunk breaks where it was really hit.

## How much paler the inside of a stone is than its weathered skin.
const FRESH := 0.22

static var _known: Dictionary[Mesh, MeshSolid] = {}

var points: PackedVector3Array
var normals: PackedVector3Array
var colors: PackedColorArray
var uvs: PackedVector2Array
var tones: PackedVector2Array
var indices: PackedInt32Array
var bounds: AABB
## The outline of the last cut: two points for every edge.
var rim: PackedVector3Array


## The first surface of a mesh. Reading it back is slow, so it is kept.
static func of(mesh: Mesh) -> MeshSolid:
	if _known.has(mesh):
		return _known[mesh]
	var solid := MeshSolid.new()
	var data := mesh.surface_get_arrays(0)
	solid.points = data[Mesh.ARRAY_VERTEX]
	var count := solid.points.size()
	solid.normals = data[Mesh.ARRAY_NORMAL]
	if data[Mesh.ARRAY_COLOR] != null:
		solid.colors = data[Mesh.ARRAY_COLOR]
	if data[Mesh.ARRAY_TEX_UV] != null:
		solid.uvs = data[Mesh.ARRAY_TEX_UV]
	if data[Mesh.ARRAY_TEX_UV2] != null:
		solid.tones = data[Mesh.ARRAY_TEX_UV2]
	if solid.colors.size() != count:
		solid.colors.resize(count)
		solid.colors.fill(Color.WHITE)
	if solid.uvs.size() != count:
		solid.uvs.resize(count)
	if solid.tones.size() != count:
		solid.tones.resize(count)
		solid.tones.fill(Vector2(0.6, 0.0))
	if data[Mesh.ARRAY_INDEX] != null:
		solid.indices = data[Mesh.ARRAY_INDEX]
	else:
		solid.indices = PackedInt32Array(range(count))
	solid._measure()
	_known[mesh] = solid
	return solid


func is_empty() -> bool:
	return indices.is_empty()


## The part in front of a plane, then the part behind it. Either can be empty. This solid
## stays as it is, so a cut may run on another thread.
func cut(plane: Plane, is_closed: bool = true) -> Array[MeshSolid]:
	var work := MeshSolid.new()
	work.points = points.duplicate()
	work.normals = normals.duplicate()
	work.colors = colors.duplicate()
	work.uvs = uvs.duplicate()
	work.tones = tones.duplicate()
	work.indices = indices
	return work._cut(plane, is_closed)


func _cut(plane: Plane, is_closed: bool) -> Array[MeshSolid]:
	var front := _blank()
	var back := _blank()
	var heights := PackedFloat32Array()
	heights.resize(points.size())
	for index in range(points.size()):
		heights[index] = plane.distance_to(points[index])
	var edge := PackedInt32Array()
	for at in range(0, indices.size(), 3):
		var a := indices[at]
		var b := indices[at + 1]
		var c := indices[at + 2]
		var is_a := heights[a] >= 0.0
		var is_b := heights[b] >= 0.0
		var is_c := heights[c] >= 0.0
		if is_a == is_b and is_b == is_c:
			var whole := front.indices if is_a else back.indices
			whole.append(a)
			whole.append(b)
			whole.append(c)
			if is_a:
				front.indices = whole
			else:
				back.indices = whole
			continue
		# Turn the triangle until its lone corner comes first.
		if is_b != is_a and is_b != is_c:
			var first := a
			a = b
			b = c
			c = first
		elif is_c != is_a and is_c != is_b:
			var last := c
			c = b
			b = a
			a = last
		var ab := _between(a, b, heights)
		var ac := _between(a, c, heights)
		var lone := front if heights[a] >= 0.0 else back
		var pair := back if lone == front else front
		lone.indices.append_array([a, ab, ac])
		pair.indices.append_array([ab, b, c, ab, c, ac])
		edge.append(ab)
		edge.append(ac)
	if is_closed and edge.size() >= 6:
		_close(front, edge, -plane.normal)
		_close(back, edge, plane.normal)
	for half: MeshSolid in [front, back]:
		for index in edge:
			half.rim.append(points[index])
		half._take_corners(self)
	return [front, back]


## Appends this solid to a mesh as one surface.
func add_to(mesh: ArrayMesh, material: Material = null) -> void:
	if is_empty():
		return
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = points
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_TEX_UV] = uvs
	data[Mesh.ARRAY_TEX_UV2] = tones
	data[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


## Every triangle's corners, for a collision shape.
func faces() -> PackedVector3Array:
	var corners := PackedVector3Array()
	corners.resize(indices.size())
	for at in range(indices.size()):
		corners[at] = points[indices[at]]
	return corners


## Breaks the solid around the point that was hit: small pieces there, and large ones away
## from it. Cracks run outwards from the blow.
func shatter(hit: Vector3, count: int) -> Array[MeshSolid]:
	var pieces: Array[MeshSolid] = [self]
	for attempt in range(count * 2):
		if pieces.size() >= count:
			break
		var chosen := 0
		var most := -1.0
		for index in range(pieces.size()):
			var piece := pieces[index]
			var size := piece.bounds.size.length()
			var away := piece.bounds.get_center().distance_to(hit)
			var need := size * size / (0.15 * bounds.size.length() + away)
			if need > most:
				most = need
				chosen = index
		var whole := pieces[chosen]
		var middle := whole.bounds.get_center()
		var out := middle - hit
		var turn := Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()
		# The first cracks run out from the blow; the rest cross the longest side of a piece.
		var normal := turn.cross(out)
		if attempt >= 2 or normal.length_squared() < 0.0001:
			normal = Vector3.ZERO
			normal[whole.bounds.size.max_axis_index()] = 1.0
			normal += turn * 0.4
		var through := middle.move_toward(hit, whole.bounds.get_longest_axis_size() * 0.12)
		var halves := whole.cut(Plane(normal.normalized(), through))
		if halves[0].is_empty() or halves[1].is_empty():
			continue
		pieces[chosen] = halves[0]
		pieces.append(halves[1])
	return pieces


func _blank() -> MeshSolid:
	return MeshSolid.new()


## Adds the corner where an edge crosses the plane.
func _between(a: int, b: int, heights: PackedFloat32Array) -> int:
	var share := heights[a] / (heights[a] - heights[b])
	points.append(points[a].lerp(points[b], share))
	normals.append(normals[a].lerp(normals[b], share).normalized())
	colors.append(colors[a].lerp(colors[b], share))
	uvs.append(uvs[a].lerp(uvs[b], share))
	tones.append(tones[a].lerp(tones[b], share))
	return points.size() - 1


## Fills the open side with a fan around the middle of its outline.
func _close(half: MeshSolid, edge: PackedInt32Array, normal: Vector3) -> void:
	var middle := Vector3.ZERO
	for index in edge:
		middle += points[index]
	middle /= edge.size()
	var hub := _corner(middle, normal, edge[0], 0.06)
	for at in range(0, edge.size(), 2):
		var a := points[edge[at]]
		var b := points[edge[at + 1]]
		var is_turned := (b - a).cross(middle - a).dot(normal) > 0.0
		var first := _corner(a, normal, edge[at], 0.0)
		var second := _corner(b, normal, edge[at + 1], 0.0)
		half.indices.append_array([hub, second, first] if is_turned else [hub, first, second])


func _corner(point: Vector3, normal: Vector3, like: int, lift: float) -> int:
	points.append(point)
	normals.append(normal)
	colors.append(colors[like])
	uvs.append(uvs[like])
	tones.append(Vector2(clampf(tones[like].x * 0.5 + 0.3 + FRESH + lift, 0.0, 1.0), 0.0))
	return points.size() - 1


## Keeps only the corners that the triangles of this half use.
func _take_corners(from: MeshSolid) -> void:
	var places := PackedInt32Array()
	places.resize(from.points.size())
	places.fill(-1)
	for at in range(indices.size()):
		var old := indices[at]
		if places[old] < 0:
			places[old] = points.size()
			points.append(from.points[old])
			normals.append(from.normals[old])
			colors.append(from.colors[old])
			uvs.append(from.uvs[old])
			tones.append(from.tones[old])
		indices[at] = places[old]
	_measure()


func _measure() -> void:
	if points.is_empty():
		return
	bounds = AABB(points[0], Vector3.ZERO)
	for point in points:
		bounds = bounds.expand(point)

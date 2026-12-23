class_name ProceduralVegetationBuilder
extends RefCounted
## Deterministic mesh and texture builders for the project's own vegetation.
## Nothing here runs during gameplay; tools/build_vegetation_assets.gd saves the results.

const GOLDEN_ANGLE := 2.39996323


## Builds one tuft of tapered, bent blades. COLOR.r runs from 0 (root) to 1 (tip).
static func build_grass_clump(
	seed_value: int,
	blade_count: int,
	radius: float,
	minimum_height: float,
	maximum_height: float,
	blade_width: float
) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	for blade in range(blade_count):
		var azimuth := float(blade) * GOLDEN_ANGLE
		var distance := radius * sqrt((float(blade) + 0.5) / float(blade_count))
		var root := Vector3(cos(azimuth), 0.0, sin(azimuth)) * distance
		root += Vector3(rng.randf_range(-0.05, 0.05), -0.03, rng.randf_range(-0.05, 0.05))
		var facing := rng.randf_range(0.0, TAU)
		var side := Vector3(cos(facing), 0.0, sin(facing))
		var lean := Vector3(-side.z, 0.0, side.x)
		var height := rng.randf_range(minimum_height, maximum_height)
		var bend := height * rng.randf_range(0.15, 0.6)
		var first := vertices.size()
		for level in [[0.0, 1.0], [0.5, 0.75], [1.0, 0.0]]:
			var t: float = level[0]
			var half_width: float = blade_width * 0.5 * float(level[1])
			var center := root + Vector3.UP * height * t + lean * bend * t * t
			var normal := (Vector3.UP + lean * 0.35).normalized()
			var offsets: Array = [-1.0, 1.0] if t < 1.0 else [0.0]
			for offset: float in offsets:
				vertices.append(center + side * half_width * offset)
				normals.append(normal)
				colors.append(Color(t, t, t))
				uvs.append(Vector2(offset * 0.5 + 0.5, 1.0 - t))
		indices.append_array([
			first, first + 2, first + 1,
			first + 1, first + 2, first + 3,
			first + 2, first + 4, first + 3,
		])

	var mesh := ArrayMesh.new()
	_add_surface(mesh, vertices, normals, uvs, indices, colors, false)
	return mesh


## Builds a broadleaf tree: surface 0 is bark, surface 1 is leaf cards.
## The same seed always yields the same branch skeleton, whatever the detail level.
static func build_tree(
	seed_value: int,
	height: float,
	trunk_radius: float,
	radial_sides: int,
	leaf_fraction: float,
	bark_depth: int = 3
) -> ArrayMesh:
	var tree := {
		"rng": RandomNumberGenerator.new(),
		"sides": radial_sides,
		"bark_depth": bark_depth,
		"leaf_points": [],
		"vertices": PackedVector3Array(),
		"normals": PackedVector3Array(),
		"uvs": PackedVector2Array(),
		"indices": PackedInt32Array(),
	}
	(tree["rng"] as RandomNumberGenerator).seed = seed_value
	_grow_branch(tree, Vector3(0.0, -0.3, 0.0), Vector3.UP, height * 0.72, trunk_radius, 0)

	var mesh := ArrayMesh.new()
	_add_surface(
		mesh, tree["vertices"], tree["normals"], tree["uvs"], tree["indices"],
		PackedColorArray(), true
	)
	_add_leaf_surface(mesh, tree["leaf_points"], seed_value, leaf_fraction)
	return mesh


## Paints a leafy twig with transparency for the tree crowns.
static func build_leaf_image(seed_value: int, size: int) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.29, 0.09, 0.0))
	var stem_color := Color(0.27, 0.2, 0.11, 1.0)
	for y in range(int(size * 0.12), size):
		var center_x := size * (0.5 + 0.03 * sin(float(y) / size * 5.0))
		for x in range(int(center_x - size * 0.006), int(center_x + size * 0.006) + 1):
			image.set_pixel(x, y, stem_color)
	for leaf in range(26):
		var t := float(leaf) / 25.0
		var side := -1.0 if leaf % 2 == 0 else 1.0
		var origin := Vector2(size * (0.5 + 0.03 * sin((0.95 - 0.8 * t) * 5.0)), size * (0.95 - 0.8 * t))
		var angle := side * lerpf(1.25, 0.35, t) + rng.randf_range(-0.3, 0.3)
		var length := size * lerpf(0.36, 0.2, absf(t - 0.35)) * rng.randf_range(0.8, 1.1)
		var brightness := rng.randf_range(0.72, 1.18)
		_paint_leaf(image, origin, angle, length, length * 0.24, Color(
			0.21 * brightness + rng.randf_range(0.0, 0.05), 0.33 * brightness, 0.09 * brightness
		))
	return image


static func _paint_leaf(
	image: Image, origin: Vector2, angle: float, length: float, half_width: float, color: Color
) -> void:
	var axis := Vector2(sin(angle), -cos(angle))
	var across := Vector2(-axis.y, axis.x)
	var size := image.get_width()
	var reach := int(ceil(length + half_width))
	for y in range(maxi(int(origin.y) - reach, 0), mini(int(origin.y) + reach, size)):
		for x in range(maxi(int(origin.x) - reach, 0), mini(int(origin.x) + reach, size)):
			var local := Vector2(x, y) - origin
			var along := local.dot(axis) / length
			if along < 0.0 or along > 1.0:
				continue
			var offset := local.dot(across) / half_width
			var outline := sin(PI * pow(along, 0.75))
			if absf(offset) > outline:
				continue
			var shade := 1.0
			if absf(offset) < 0.07:
				shade = 1.35
			elif fposmod(along * 9.0 - absf(offset) * 1.6, 1.0) < 0.14:
				shade = 1.14
			shade *= 0.88 if offset < 0.0 else 1.04
			image.set_pixel(x, y, Color(color.r * shade, color.g * shade, color.b * shade, 1.0))


static func _grow_branch(
	tree: Dictionary, start: Vector3, start_direction: Vector3, length: float, radius: float, depth: int
) -> void:
	var rng: RandomNumberGenerator = tree["rng"]
	var sides := maxi(int(tree["sides"]) - depth * 2, 3)
	var segments: int = [9, 6, 4, 3][depth]
	var tip_radius := radius * (0.22 if depth == 0 else 0.15)
	var points: Array[Vector3] = [start]
	var direction := start_direction.normalized()
	for segment in range(segments):
		var wobble := 0.09 if depth == 0 else 0.2
		direction += Vector3(
			rng.randf_range(-wobble, wobble), 0.0, rng.randf_range(-wobble, wobble)
		)
		# Limbs arc upwards towards the light.
		direction += Vector3.UP * (0.0 if depth == 0 else 0.1)
		direction = direction.normalized()
		points.append(points[-1] + direction * length / float(segments))
	if depth <= int(tree["bark_depth"]):
		_add_tube(tree, points, radius, tip_radius, sides, depth == 0)

	if depth >= 2:
		for index in range(1, points.size()):
			(tree["leaf_points"] as Array).append(points[index])
	if depth == 3:
		return

	var child_count: int = [11, 6, 3][depth]
	var first_fraction: float = [0.36, 0.3, 0.35][depth]
	var azimuth := rng.randf_range(0.0, TAU)
	for child in range(child_count):
		var fraction := lerpf(first_fraction, 0.98, float(child) / float(child_count - 1))
		var scaled := fraction * float(segments)
		var index := mini(int(scaled), segments - 1)
		var position := points[index].lerp(points[index + 1], scaled - float(index))
		var parent_direction := (points[index + 1] - points[index]).normalized()
		azimuth += GOLDEN_ANGLE + rng.randf_range(-0.35, 0.35)
		var frame := _frame_for(parent_direction)
		var outward := frame.x * cos(azimuth) + frame.y * sin(azimuth)
		var spread := rng.randf_range(0.75, 1.15)
		var child_direction := parent_direction * cos(spread) + outward * sin(spread)
		var child_length := length * rng.randf_range(0.42, 0.58)
		child_length *= lerpf(1.0, 0.5, inverse_lerp(first_fraction, 0.98, fraction))
		var child_radius := lerpf(radius, tip_radius, fraction) * 0.55
		_grow_branch(tree, position, child_direction, child_length, child_radius, depth + 1)


## Returns a basis whose x and y span the plane across the direction (x cross y = z).
static func _frame_for(direction: Vector3) -> Basis:
	var reference := Vector3.RIGHT if absf(direction.x) < 0.9 else Vector3.BACK
	var u := (reference - direction * reference.dot(direction)).normalized()
	return Basis(u, direction.cross(u), direction)


static func _add_tube(
	tree: Dictionary, points: Array[Vector3], start_radius: float, end_radius: float,
	sides: int, is_trunk: bool
) -> void:
	var vertices: PackedVector3Array = tree["vertices"]
	var normals: PackedVector3Array = tree["normals"]
	var uvs: PackedVector2Array = tree["uvs"]
	var indices: PackedInt32Array = tree["indices"]
	var first := vertices.size()
	var around := maxf(roundf(start_radius * TAU / 0.9), 1.0)
	var travelled := 0.0
	for ring in range(points.size()):
		var t := float(ring) / float(points.size() - 1)
		var direction := (
			points[mini(ring + 1, points.size() - 1)] - points[maxi(ring - 1, 0)]
		).normalized()
		var frame := _frame_for(direction)
		var radius := lerpf(start_radius, end_radius, t)
		if is_trunk and ring == 0:
			radius *= 1.7
		if ring > 0:
			travelled += points[ring].distance_to(points[ring - 1])
		for side in range(sides + 1):
			var angle := TAU * float(side) / float(sides)
			var normal := frame.x * cos(angle) + frame.y * sin(angle)
			vertices.append(points[ring] + normal * radius)
			normals.append(normal)
			uvs.append(Vector2(float(side) / float(sides) * around, travelled / 1.2))
	for ring in range(points.size() - 1):
		for side in range(sides):
			var a := first + ring * (sides + 1) + side
			var b := a + sides + 1
			indices.append_array([a, b, b + 1, a, b + 1, a + 1])
	tree["vertices"] = vertices
	tree["normals"] = normals
	tree["uvs"] = uvs
	tree["indices"] = indices


static func _add_leaf_surface(
	mesh: ArrayMesh, leaf_points: Array, seed_value: int, leaf_fraction: float
) -> void:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var center := Vector3.ZERO
	for point: Vector3 in leaf_points:
		center += point
	center /= maxf(float(leaf_points.size()), 1.0)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 7919
	# Fewer cards grow larger, so the crown keeps its silhouette at distance.
	var card_scale := 1.0 / sqrt(maxf(leaf_fraction, 0.01))
	for point: Vector3 in leaf_points:
		var keep := rng.randf() < leaf_fraction
		var card_size := rng.randf_range(0.65, 1.0) * card_scale
		var outward := (point - center).normalized()
		var up := (outward + Vector3(
			rng.randf_range(-0.8, 0.8), rng.randf_range(-0.5, 0.7), rng.randf_range(-0.8, 0.8)
		)).normalized()
		var spin := rng.randf_range(0.0, TAU)
		if not keep:
			continue
		var frame := _frame_for(up)
		for card in range(2):
			var angle := spin + float(card) * PI * 0.5
			var side := frame.x * cos(angle) + frame.y * sin(angle)
			var base := point - up * card_size * 0.3
			var first := vertices.size()
			for corner in [Vector2(-0.5, 0.0), Vector2(-0.5, 1.0), Vector2(0.5, 1.0), Vector2(0.5, 0.0)]:
				var vertex: Vector3 = base + side * corner.x * card_size + up * corner.y * card_size
				vertices.append(vertex)
				normals.append(((vertex - center).normalized() + Vector3.UP * 0.35).normalized())
				uvs.append(Vector2(corner.x + 0.5, 1.0 - corner.y))
			indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])
	_add_surface(mesh, vertices, normals, uvs, indices, PackedColorArray(), false)


static func _add_surface(
	mesh: ArrayMesh, vertices: PackedVector3Array, normals: PackedVector3Array,
	uvs: PackedVector2Array, indices: PackedInt32Array, colors: PackedColorArray, tangents: bool
) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	if tangents:
		var tool := SurfaceTool.new()
		tool.create_from_arrays(arrays)
		tool.generate_tangents()
		arrays = tool.commit_to_arrays()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

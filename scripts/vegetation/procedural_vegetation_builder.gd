class_name ProceduralVegetationBuilder
extends RefCounted
## Deterministic mesh builder for the project's grass. Trees, rocks, and the cactus come
## from tools/build_blender_assets.py.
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
	_add_surface(mesh, vertices, normals, uvs, indices, colors)
	return mesh


static func _add_surface(
	mesh: ArrayMesh, vertices: PackedVector3Array, normals: PackedVector3Array,
	uvs: PackedVector2Array, indices: PackedInt32Array, colors: PackedColorArray
) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

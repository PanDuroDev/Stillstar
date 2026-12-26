class_name ProceduralVegetationBuilder
extends RefCounted
## Deterministic mesh builder for the project's grass, tall tufts, and flowers. Trees, bushes,
## ferns, rocks, and the cactus come from tools/build_blender_assets.py.
## Nothing here runs during gameplay; tools/build_vegetation_assets.gd saves the results.
##
## Vertex colour, as foliage.gdshaderinc reads it: r runs from 0 (root) to 1 (tip); g says what
## the vertex belongs to; b is a random number for each blade or flower; a decides where it
## grows: 1 everywhere, SEASONAL wherever flowers can live, less only in drifts of flowers, the
## higher the rarer.

const GOLDEN_ANGLE := 2.39996323
const BLADE := 0.0
const SEED_HEAD := 0.5
const PETAL := 1.0
const SEASONAL := 0.95

var _vertices := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _rng := RandomNumberGenerator.new()


func _init(seed_value: int) -> void:
	_rng.seed = seed_value


## One tuft of tapered, bent blades, of which every `step`th is made, and a few flowers that only
## show in drifts. A level of detail with a larger step keeps blades of the finer one.
static func build_grass_clump(
	seed_value: int, blade_count: int, step: int, radius: float, heights: Vector2, blade_width: float,
	flowers: int, petals: int
) -> ArrayMesh:
	var made := ProceduralVegetationBuilder.new(seed_value)
	for blade in range(blade_count):
		var root := made._spot(blade, blade_count, radius)
		var height := made._rng.randf_range(heights.x, heights.y)
		var bend := made._rng.randf_range(0.2, 0.7)
		var facing := made._rng.randf() * TAU
		var chance := made._rng.randf()
		if blade % step == 0:
			made._blade(root, facing, height, bend, blade_width, step < 5, Color(0.0, BLADE, chance, 1.0))
	made._rng.seed = seed_value + 1
	for flower in range(flowers):
		var root := made._spot(flower, flowers, radius * 0.9)
		made._flower(root, heights.y * made._rng.randf_range(0.85, 1.15), 0.045 if petals > 1 else 0.075, petals, 0.12 + 0.7 * flower / flowers)
	return made._mesh()


## Long blades around a few stalks with seed heads, for meadows and shores.
static func build_tall_tuft(seed_value: int, blade_count: int, stalks: int, blade_width: float) -> ArrayMesh:
	var made := ProceduralVegetationBuilder.new(seed_value)
	for blade in range(blade_count):
		var root := made._spot(blade, blade_count, 0.2)
		made._blade(root, made._rng.randf() * TAU, made._rng.randf_range(0.5, 0.85), made._rng.randf_range(0.3, 0.8), blade_width, true, Color(0.0, BLADE, made._rng.randf(), 1.0))
	for stalk in range(stalks):
		var root := made._spot(stalk, stalks, 0.12)
		var facing := made._rng.randf() * TAU
		var height := made._rng.randf_range(0.8, 1.05)
		made._blade(root, facing, height, 0.28, blade_width * 0.4, true, Color(0.0, BLADE, 0.5, 1.0))
		var out := Vector3(-sin(facing), 0.0, cos(facing))
		var top := root + Vector3.UP * height + out * height * 0.28
		for grain in range(3):
			var middle := top + (Vector3.UP * (0.02 - 0.05 * grain) + out * 0.012 * (1 - grain))
			var turned := facing + grain * 1.9
			made._kite(middle - Vector3.UP * 0.035, middle + Vector3.UP * 0.035 + Vector3(cos(turned), 0.0, sin(turned)) * 0.02, Vector3(cos(turned), 0.0, sin(turned)) * 0.011, Color(0.95 - 0.25 * grain, SEED_HEAD, 0.5, 1.0))
	return made._mesh()


## A handful of flowers over their leaves.
static func build_flowers(seed_value: int, leaves: int, flowers: int, petals: int) -> ArrayMesh:
	var made := ProceduralVegetationBuilder.new(seed_value)
	for leaf in range(leaves):
		var root := made._spot(leaf, leaves, 0.18)
		made._blade(root, made._rng.randf() * TAU, made._rng.randf_range(0.12, 0.26), 0.9, 0.06, true, Color(0.0, BLADE, made._rng.randf(), 1.0))
	for flower in range(flowers):
		var root := made._spot(flower, flowers, 0.24)
		made._flower(root, made._rng.randf_range(0.2, 0.42), 0.055 if petals > 1 else 0.08, petals, SEASONAL)
	return made._mesh()


func _spot(index: int, count: int, radius: float) -> Vector3:
	var angle := float(index) * GOLDEN_ANGLE
	var root := Vector3(cos(angle), 0.0, sin(angle)) * radius * sqrt((float(index) + 0.5) / float(count))
	return root + Vector3(_rng.randf_range(-0.05, 0.05), -0.03, _rng.randf_range(-0.05, 0.05))


func _blade(root: Vector3, facing: float, height: float, bend: float, width: float, is_bent: bool, color: Color) -> void:
	var side := Vector3(cos(facing), 0.0, sin(facing))
	var lean := Vector3(-side.z, 0.0, side.x) * height * bend
	var first := _vertices.size()
	for level: Vector2 in ([Vector2(0.0, 0.45), Vector2(0.45, 0.85), Vector2(1.0, 0.0)] if is_bent else [Vector2(0.0, 0.9), Vector2(1.0, 0.0)]):
		var middle := root + Vector3.UP * height * level.x + lean * level.x * level.x
		for offset: float in ([-0.5, 0.5] if level.x < 1.0 else [0.0]):
			_vertices.append(middle + side * width * offset * level.y)
			_colors.append(Color(level.x, color.g, color.b, color.a))
	_indices.append_array([first, first + 2, first + 1])
	if is_bent:
		_indices.append_array([first + 1, first + 2, first + 3, first + 2, first + 4, first + 3])


## Petals that open upwards around the end of a stem, or one flat patch of colour for far away.
func _flower(root: Vector3, height: float, size: float, petals: int, share: float) -> void:
	var facing := _rng.randf() * TAU
	var chance := _rng.randf()
	var tilt := Vector3(cos(facing), 0.0, sin(facing)) * 0.35
	var top := root + Vector3.UP * height + tilt * height * 0.5
	_blade(root, facing + PI * 0.5, height, 0.17, 0.012, false, Color(0.0, BLADE, chance, share))
	var up := (Vector3.UP + tilt).normalized()
	var across := up.cross(Vector3.RIGHT).normalized()
	var along := up.cross(across)
	if petals == 1:
		_kite(top - across * size, top + across * size, along * size, Color(1.0, PETAL, chance, share))
		return
	for petal in range(petals):
		var out := across.rotated(up, TAU * petal / petals)
		_kite(top, top + out * size + up * size * 0.35, up.cross(out) * size * 0.42, Color(0.9 if petal % 2 else 1.0, PETAL, chance, share))
	_kite(top + (up - across) * size * 0.24, top + (up + across) * size * 0.24, along * size * 0.24, Color(0.9, SEED_HEAD, chance, share))


## Two triangles from one point to another, widest between them.
func _kite(from: Vector3, to: Vector3, half: Vector3, color: Color) -> void:
	var first := _vertices.size()
	var middle := from.lerp(to, 0.6)
	_vertices.append_array([from, middle - half, middle + half, to])
	for _corner in range(4):
		_colors.append(color)
	_indices.append_array([first, first + 1, first + 2, first + 1, first + 3, first + 2])


func _mesh() -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(_vertices.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

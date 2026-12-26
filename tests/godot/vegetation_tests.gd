extends SceneTree
## Checks the procedural vegetation builder and the committed generated scenes.

const Builder = preload("res://scripts/vegetation/procedural_vegetation_builder.gd")
const GENERATED := "res://assets/vegetation/generated"

var _assertion_count := 0
var _failure_count := 0


func _initialize() -> void:
	var grass := Builder.build_grass_clump(31, 40, 1, 0.8, Vector2(0.12, 0.36), 0.02, 0, 0)
	_expect(grass.get_faces().size() == 40 * 9, "Each grass blade must use exactly three triangles.")
	_expect(grass.get_aabb().end.y <= 0.37, "Grass must respect its maximum height.")
	_test_thinned_grass()
	_test_dabs()
	_test_meadow_copy()
	_test_great_crown()

	for tree_name in ["tree_broadleaf_a", "tree_broadleaf_b", "tree_broadleaf_c"]:
		_expect_shrinking_lods(tree_name, 4)
	for conifer_name in ["tree_conifer_a", "tree_conifer_b", "tree_conifer_snow"]:
		_expect_shrinking_lods(conifer_name, 4)
	_expect_shrinking_lods("tree_palm", 3)
	_expect_shrinking_lods("cactus", 2)
	_expect_shrinking_lods("grass_clump", 3)
	_expect_shrinking_lods("grass_tall", 2)
	_expect_shrinking_lods("flowers", 2)
	_expect_shrinking_lods("bush", 3)
	_expect_shrinking_lods("fern", 2)
	for shape in ["boulder", "slab", "spire", "outcrop", "pebbles"]:
		for style in ["meadow", "snow", "desert"]:
			var rock_name := "rock_%s_%s" % [shape, style]
			var rock := (load(GENERATED.path_join(rock_name + ".tscn")) as PackedScene).instantiate()
			var solid := rock.get_node("CollisionShape3D") as CollisionShape3D
			_expect(solid.shape is ConcavePolygonShape3D, rock_name + " must be solid.")
			rock.free()

	for tree_name in ["tree_broadleaf_a", "tree_conifer_a", "tree_palm"]:
		var scene := (load(GENERATED.path_join(tree_name + ".tscn")) as PackedScene).instantiate()
		var bounds := (scene.get_child(0) as MeshInstance3D).mesh.get_aabb()
		_expect(bounds.end.y > 6.0 and bounds.end.y < 17.0, tree_name + " must have its modelled height.")
		_expect(bounds.position.y < 0.0, tree_name + " must start below the ground surface.")
		scene.free()
	var bridge := (load(GENERATED + "/wooden_bridge.tscn") as PackedScene).instantiate()
	_expect(
		(bridge.get_node("CollisionShape3D") as CollisionShape3D).shape is ConcavePolygonShape3D,
		"The bridge must be solid along its arched deck."
	)
	bridge.free()

	print("Vegetation tests: %d assertions, %d failures." % [_assertion_count, _failure_count])
	quit(0 if _failure_count == 0 else 1)


## A thinner tuft keeps blades of the full one in their places, so nothing jumps between levels.
func _test_thinned_grass() -> void:
	var full := _roots(Builder.build_grass_clump(31, 40, 1, 0.8, Vector2(0.12, 0.36), 0.02, 0, 0))
	var thin := _roots(Builder.build_grass_clump(31, 40, 4, 0.8, Vector2(0.12, 0.36), 0.02, 0, 0))
	_expect(thin.size() == 10 and thin.all(func(root: Vector3) -> bool: return _has_near(full, root)), "A thinned tuft must keep the roots of the full one.")


func _roots(clump: ArrayMesh) -> Array[Vector3]:
	var points: PackedVector3Array = clump.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var roots: Array[Vector3] = []
	for index in range(0, points.size(), 5):
		roots.append((points[index] + points[index + 1]) * 0.5)
	return roots


func _has_near(points: Array[Vector3], wanted: Vector3) -> bool:
	return points.any(func(point: Vector3) -> bool: return point.distance_to(wanted) < 0.002)


## A giant tree changes its level of detail much farther away than an ordinary one, so its dabs
## must not grow before that, and must not be culled by a box that forgets their size.
func _test_great_crown() -> void:
	var crown := GreatCrown.new()
	for level: int in GreatCrown.LEVELS:
		var leaves := crown._mesh(level)
		var paint := leaves.surface_get_material(0) as ShaderMaterial
		_expect(paint.get_shader_parameter("blends_levels") == false, "The dabs of a great crown must keep their size.")
		_expect(leaves.custom_aabb.has_volume(), "A great crown must be culled by the box of its dabs.")
	crown.free()


## What one level of detail grows until its end is what the next one begins with: the same
## dabs, at the same places and of the same size.
func _test_dabs() -> void:
	for plant: String in ["tree_broadleaf_a", "tree_broadleaf_b", "tree_broadleaf_c", "tree_conifer_a", "bush"]:
		for lod in range(2 if plant == "bush" else 3):
			var grown := _dabs(plant, lod, true)
			var next := _dabs(plant, lod + 1, false)
			var is_same := grown.size() == next.size()
			for spot: Vector3i in next:
				is_same = is_same and grown.has(spot) and absf(grown[spot] - next[spot]) < 0.02
			_expect(is_same, "%s must not jump from level %d to the next (%d and %d dabs)." % [plant, lod, grown.size(), next.size()])


## Centre of each dab in millimetres -> half its diagonal, as it is or as it ends.
func _dabs(plant: String, lod: int, is_at_end: bool) -> Dictionary:
	var mesh := load(GENERATED.path_join("%s_lod%d.res" % [plant, lod])) as ArrayMesh
	var arrays := mesh.surface_get_arrays(mesh.get_surface_count() - 1)
	var centers: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var corners: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var dabs := {}
	for index in range(centers.size()):
		var size := corners[index].length() * (colors[index].b * 2.0 if is_at_end else 1.0)
		if size > 0.01:
			dabs[Vector3i((centers[index] * 100.0).round())] = size
	return dabs


func _test_meadow_copy() -> void:
	var shared := FileAccess.get_file_as_string("res://resources/shaders/meadow.gdshaderinc")
	var terrain := FileAccess.get_file_as_string("res://resources/shaders/terrain.gdshader")
	var body := shared.substr(shared.find("const vec3 MEADOW_DEEP")).strip_edges()
	_expect(body.length() > 500 and terrain.contains(body), "The ground must paint the meadow with the same functions as the grass.")


func _expect_shrinking_lods(asset_name: String, lod_count: int) -> void:
	var scene := (load(GENERATED.path_join(asset_name + ".tscn")) as PackedScene).instantiate()
	_expect(scene.get_child_count() == lod_count, asset_name + " must provide every level of detail.")
	var previous := 1 << 30
	for child in scene.get_children():
		var triangles := (child as MeshInstance3D).mesh.get_faces().size() / 3
		_expect(triangles < previous, asset_name + " levels of detail must get lighter.")
		previous = triangles
	scene.free()


func _expect(condition: bool, description: String) -> void:
	_assertion_count += 1
	if condition:
		return
	_failure_count += 1
	push_error("FAIL: " + description)

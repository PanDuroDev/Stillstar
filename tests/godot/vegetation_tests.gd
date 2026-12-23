extends SceneTree
## Checks the procedural vegetation builder and the committed generated scenes.

const Builder = preload("res://scripts/vegetation/procedural_vegetation_builder.gd")
const GENERATED := "res://assets/vegetation/generated"

var _assertion_count := 0
var _failure_count := 0


func _initialize() -> void:
	var grass := Builder.build_grass_clump(31, 40, 0.8, 0.12, 0.36, 0.02)
	_expect(grass.get_faces().size() == 40 * 9, "Each grass blade must use exactly three triangles.")
	_expect(grass.get_aabb().end.y <= 0.37, "Grass must respect its maximum height.")

	for tree_name in ["tree_broadleaf_a", "tree_broadleaf_b", "tree_broadleaf_c"]:
		_expect_shrinking_lods(tree_name, 4)
	for conifer_name in ["tree_conifer_a", "tree_conifer_b", "tree_conifer_snow"]:
		_expect_shrinking_lods(conifer_name, 4)
	_expect_shrinking_lods("tree_palm", 3)
	_expect_shrinking_lods("cactus", 2)
	_expect_shrinking_lods("grass_clump", 2)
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

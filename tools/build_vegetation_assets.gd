extends SceneTree
## Builds the meshes, materials, and Terrain3D mesh-asset scenes used by the meadow.
## 1. python tools/fetch_free_assets.py
## 2. godot --headless --path . --import
## 3. godot --headless --path . --script res://tools/build_vegetation_assets.gd -- --textures
## 4. godot --headless --path . --import
## 5. godot --headless --path . --script res://tools/build_vegetation_assets.gd

const Builder = preload("res://scripts/vegetation/procedural_vegetation_builder.gd")
const FOLIAGE_SHADER = preload("res://resources/shaders/foliage_wind.gdshader")
const OUTPUT := "res://assets/vegetation/generated"
const PROP_SHADER = preload("res://resources/shaders/stylized_prop.gdshader")
const FIR_TEXTURE := OUTPUT + "/fir_skirt.png"
const PROPS := "res://assets/props"
const LEAF_TEXTURE := OUTPUT + "/leaf_twig.png"
const BARK := "res://assets/vegetation/bark/bark_brown_02/bark_brown_02_"
const POLYHAVEN := "res://assets/vegetation/polyhaven"

## Poly Haven id -> [source node, wind strength in metres, sway height in metres].
const DETAIL_MODELS := {
	"grass_medium_02": ["grass_medium_02_e", 0.05, 0.4],
	"fern_02": ["fern_02_a", 0.05, 0.6],
	"shrub_03": ["shrub_03_a", 0.06, 1.0],
	"celandine_01": ["celandine_01_a_LOD0", 0.02, 0.2],
}
## Output name -> [Poly Haven id, source node].
const ROCKS := {
	"rock_boulder": ["boulder_01", "boulder_01"],
	"rock_mossy_a": ["rock_moss_set_01", "rock_moss_set_01_rock01"],
	"rock_mossy_b": ["rock_moss_set_01", "rock_moss_set_01_rock04"],
	"rock_mossy_c": ["rock_moss_set_01", "rock_moss_set_01_rock06"],
}
## Name, seed, height, trunk radius.
const TREES := [
	["tree_broadleaf_a", 4101, 11.0, 0.26],
	["tree_broadleaf_b", 7207, 8.5, 0.2],
	["tree_broadleaf_c", 9311, 13.5, 0.33],
]
## Radial sides, leaf fraction, and deepest branch level with bark, per level of detail.
const TREE_LODS := [[10, 0.55, 3], [6, 0.26, 2], [4, 0.12, 1], [3, 0.045, 0]]
## Name, seed, height, trunk radius, dark and light needle colours.
const CONIFERS := [
	["tree_conifer_a", 6101, 15.0, 0.26, Color("2f7a5c"), Color("6fae68")],
	["tree_conifer_b", 6203, 11.0, 0.2, Color("2f7a5c"), Color("6fae68")],
	["tree_conifer_snow", 6311, 13.0, 0.24, Color("4f8390"), Color("f4f9ff")],
]
## Radial sides and tiers per level of detail.
const CONIFER_LODS := [[16, 8], [12, 8], [8, 6], [6, 4]]

var _failed := false


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	if OS.get_cmdline_user_args().has("--textures"):
		_check(Builder.build_leaf_image(515, 512).save_png(LEAF_TEXTURE), LEAF_TEXTURE)
		_check(Builder.build_fir_image(616, 512).save_png(FIR_TEXTURE), FIR_TEXTURE)
	else:
		_build_grass()
		_build_trees()
		_build_cactus()
		_build_blender_props()
		_build_detail_models()
		_build_rocks()
	quit(1 if _failed else 0)


func _build_grass() -> void:
	var material := _foliage_material(0.07, 0.4)
	material.set_shader_parameter("use_vertex_gradient", true)
	_save(material, OUTPUT + "/grass_material.tres")
	_save_scene("grass_clump", [
		_with_materials(Builder.build_grass_clump(31, 120, 0.8, 0.14, 0.4, 0.026), [material]),
		_with_materials(Builder.build_grass_clump(31, 42, 0.8, 0.18, 0.4, 0.05), [material]),
	])


func _build_trees() -> void:
	var bark := _prop_material(BARK + "diffuse.jpg", Color("6b4a3a"), Color("a87c58"), 0.0)
	_save(bark, OUTPUT + "/bark_material.tres")
	var leaves := _foliage_material(0.16, 9.0)
	leaves.set_shader_parameter("use_albedo_texture", true)
	leaves.set_shader_parameter("albedo_texture", _texture(LEAF_TEXTURE))
	leaves.set_shader_parameter("flutter", 0.012)
	leaves.set_shader_parameter("color_variation", 0.3)
	_set_palette(leaves, Color("4a9150"), Color("93c25c"), Vector2(0.0, 0.8))
	leaves.set_shader_parameter("height_shade", 0.6)
	_save(leaves, OUTPUT + "/leaf_material.tres")
	for tree: Array in TREES:
		var lods: Array[Mesh] = []
		for lod: Array in TREE_LODS:
			lods.append(_with_materials(
				Builder.build_tree(tree[1], tree[2], tree[3], lod[0], lod[1], lod[2]), [bark, leaves]
			))
		_save_scene(tree[0], lods)

	for tree: Array in CONIFERS:
		var needles := leaves.duplicate() as ShaderMaterial
		needles.set_shader_parameter("albedo_texture", _texture(FIR_TEXTURE))
		_set_palette(needles, tree[4], tree[5], Vector2(0.0, 0.8))
		_save(needles, OUTPUT + "/%s_material.tres" % tree[0])
		var lods: Array[Mesh] = []
		for lod: Array in CONIFER_LODS:
			lods.append(_with_materials(
				Builder.build_conifer(tree[1], tree[2], tree[3], lod[0], lod[1]), [bark, needles]
			))
		_save_scene(tree[0], lods)


func _build_cactus() -> void:
	var material := _foliage_material(0.0, 3.0)
	material.set_shader_parameter("albedo_tint", Color("5fa06a"))
	material.set_shader_parameter("height_shade", 0.4)
	_save(material, OUTPUT + "/cactus_material.tres")
	_save_scene("cactus", [
		_with_materials(Builder.build_cactus(12), [material]),
		_with_materials(Builder.build_cactus(5), [material]),
	])


## Gives the models from tools/build_blender_props.py the project's materials.
func _build_blender_props() -> void:
	var bark := load(OUTPUT + "/bark_material.tres") as Material
	var fronds := _foliage_material(0.18, 8.0)
	fronds.set_shader_parameter("albedo_tint", Color("6fb35a"))
	fronds.set_shader_parameter("color_variation", 0.3)
	_save(fronds, OUTPUT + "/palm_material.tres")
	var palm := (load(PROPS + "/palm.glb") as PackedScene).instantiate()
	var lods: Array[Mesh] = []
	for lod in range(3):
		var node := palm.find_child("PalmLOD%d" % lod, true, false) as MeshInstance3D
		lods.append(_with_materials(node.mesh.duplicate(), [bark, fronds]))
	_save_scene("tree_palm", lods)
	palm.free()

	var source := (load(PROPS + "/wooden_bridge.glb") as PackedScene).instantiate()
	var mesh := (source.find_child("Bridge", true, false) as MeshInstance3D).mesh.duplicate() as Mesh
	source.free()
	var wood := _prop_material(BARK + "diffuse.jpg", Color("8a5a3a"), Color("cf9c66"), 0.0)
	_save(wood, OUTPUT + "/wood_material.tres")
	_save_static_body("wooden_bridge", _with_materials(mesh, [wood]), mesh.create_trimesh_shape())


func _build_detail_models() -> void:
	for model_id: String in DETAIL_MODELS:
		var settings: Array = DETAIL_MODELS[model_id]
		var folder := POLYHAVEN.path_join(model_id)
		var packed := load(folder.path_join(model_id + ".gltf")) as PackedScene
		if packed == null:
			_fail("Could not load the imported model " + model_id)
			continue
		var source := packed.instantiate()
		var node := source.find_child(settings[0], true, false) as MeshInstance3D
		if node == null:
			_fail("Model %s has no mesh node %s." % [model_id, settings[0]])
			source.free()
			continue
		var material := _foliage_material(settings[1], settings[2])
		var texture_root := folder.path_join("textures").path_join(model_id)
		material.set_shader_parameter("use_albedo_texture", true)
		material.set_shader_parameter("albedo_texture", _texture(texture_root + "_diff_1k.jpg"))
		material.set_shader_parameter("use_normal_texture", true)
		material.set_shader_parameter("normal_texture", _texture(texture_root + "_nor_gl_1k.jpg"))
		# The celandine keeps its yellow flowers.
		if model_id != "celandine_01":
			_set_palette(material, Color("3f8a3f"), Color("a4d052"), Vector2(0.02, 0.25))
		_save(material, OUTPUT + "/%s_material.tres" % model_id)
		_save_scene(model_id, [_with_materials(node.mesh.duplicate(), [material])])
		source.free()


## Rocks are ordinary static bodies: Godot's imported mesh LODs handle distance.
func _build_rocks() -> void:
	for rock_name: String in ROCKS:
		var model_id: String = ROCKS[rock_name][0]
		var packed := load(POLYHAVEN.path_join(model_id).path_join(model_id + ".gltf")) as PackedScene
		var source := packed.instantiate() if packed != null else Node3D.new()
		var node := source.find_child(ROCKS[rock_name][1], true, false) as MeshInstance3D
		if node == null:
			_fail("Could not find rock " + rock_name)
			source.free()
			continue
		var mesh := node.mesh.duplicate() as Mesh
		var original := mesh.surface_get_material(0) as BaseMaterial3D
		var material := _prop_material(
			original.albedo_texture.resource_path, Color("8a93a8"), Color("d6d9de"), 0.25
		)
		_save(material, OUTPUT + "/%s_material.tres" % rock_name)
		mesh.surface_set_material(0, material)
		_save_static_body(rock_name, mesh, mesh.create_convex_shape(true, true))
		source.free()


func _save_static_body(asset_name: String, mesh: Mesh, shape: Shape3D) -> void:
	_save(mesh, OUTPUT + "/%s_mesh.res" % asset_name)
	_save(shape, OUTPUT + "/%s_shape.res" % asset_name)
	var body := StaticBody3D.new()
	body.name = asset_name.to_pascal_case()
	var visual := MeshInstance3D.new()
	visual.name = "Mesh"
	visual.mesh = mesh
	body.add_child(visual)
	visual.owner = body
	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	collision.shape = shape
	body.add_child(collision)
	collision.owner = body
	var scene := PackedScene.new()
	scene.pack(body)
	_save(scene, OUTPUT + "/%s.tscn" % asset_name)
	body.free()
	print("Built ", asset_name)


func _foliage_material(wind_strength: float, sway_height: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = FOLIAGE_SHADER
	material.set_shader_parameter("wind_strength", wind_strength)
	material.set_shader_parameter("sway_height", sway_height)
	return material


func _set_palette(material: ShaderMaterial, dark: Color, light: Color, tones: Vector2) -> void:
	material.set_shader_parameter("palette_strength", 1.0)
	material.set_shader_parameter("palette_dark", dark)
	material.set_shader_parameter("palette_light", light)
	material.set_shader_parameter("palette_range", tones)


func _prop_material(texture: String, dark: Color, light: Color, top_coverage: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = PROP_SHADER
	material.set_shader_parameter("albedo_texture", _texture(texture))
	material.set_shader_parameter("dark_color", dark)
	material.set_shader_parameter("light_color", light)
	material.set_shader_parameter("top_coverage", top_coverage)
	return material


func _with_materials(mesh: Mesh, materials: Array) -> Mesh:
	for surface in range(mesh.get_surface_count()):
		mesh.surface_set_material(surface, materials[mini(surface, materials.size() - 1)])
	return mesh


## Terrain3D reads each MeshInstance3D named *LOD<n> as one level of detail.
func _save_scene(asset_name: String, lods: Array) -> void:
	var scene_root := Node3D.new()
	scene_root.name = asset_name.to_pascal_case()
	var triangles := PackedInt32Array()
	for lod in range(lods.size()):
		var mesh: Mesh = lods[lod]
		_save(mesh, OUTPUT + "/%s_lod%d.res" % [asset_name, lod])
		var instance := MeshInstance3D.new()
		instance.name = "%sLOD%d" % [scene_root.name, lod]
		instance.mesh = mesh
		scene_root.add_child(instance)
		instance.owner = scene_root
		triangles.append(mesh.get_faces().size() / 3)
	var packed := PackedScene.new()
	packed.pack(scene_root)
	_save(packed, OUTPUT + "/%s.tscn" % asset_name)
	scene_root.free()
	print("Built ", asset_name, " triangles per LOD: ", triangles)


func _texture(path: String) -> Texture2D:
	var texture := load(path) as Texture2D
	if texture == null:
		_fail("Missing imported texture " + path)
	return texture


func _save(resource: Resource, path: String) -> void:
	_check(ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS), path)
	resource.take_over_path(path)


func _check(error: Error, path: String) -> void:
	if error != OK:
		_fail("Could not save %s: %s" % [path, error_string(error)])


func _fail(message: String) -> void:
	push_error(message)
	_failed = true

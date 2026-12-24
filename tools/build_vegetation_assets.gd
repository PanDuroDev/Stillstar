extends SceneTree
## Builds the meshes, materials, and Terrain3D mesh-asset scenes used by the meadow.
## 1. python tools/fetch_free_assets.py
## 2. blender --background --factory-startup --python tools/build_blender_assets.py
## 3. godot --headless --path . --import
## 4. godot --headless --path . --script res://tools/build_vegetation_assets.gd

const Builder = preload("res://scripts/vegetation/procedural_vegetation_builder.gd")
const FOLIAGE_SHADER = preload("res://resources/shaders/foliage_wind.gdshader")
const TREE_SHADER = preload("res://resources/shaders/tree_leaves.gdshader")
const OUTPUT := "res://assets/vegetation/generated"
const PROP_SHADER = preload("res://resources/shaders/stylized_prop.gdshader")
const MODELS := "res://assets/models"
const TEXTURES := MODELS + "/textures"
const POLYHAVEN := "res://assets/vegetation/polyhaven"

## Poly Haven id -> [source node, wind strength in metres, sway height in metres].
const DETAIL_MODELS := {
	"grass_medium_02": ["grass_medium_02_e", 0.05, 0.4],
	"fern_02": ["fern_02_a", 0.05, 0.6],
	"shrub_03": ["shrub_03_a", 0.06, 1.0],
	"celandine_01": ["celandine_01_a_LOD0", 0.02, 0.2],
}
## Name -> foliage atlas, dark and light leaf colours.
const TREES := {
	"tree_broadleaf_a": ["leaf_atlas", Color("2c6b45"), Color("a6cf57")],
	"tree_broadleaf_b": ["leaf_atlas", Color("33754a"), Color("bcd661")],
	"tree_broadleaf_c": ["leaf_atlas", Color("23624a"), Color("8cc45c")],
	"tree_conifer_a": ["fir_atlas", Color("164a44"), Color("66ab68")],
	"tree_conifer_b": ["fir_atlas", Color("1a5247"), Color("7ab96a")],
	"tree_palm": ["", Color("2f7a48"), Color("a5d25c")],
}
## season_kind of tree_leaves.gdshader; every other plant is low growth with foliage_wind.gdshader.
const SEASON_KINDS := {
	"tree_broadleaf_a": 1, "tree_broadleaf_b": 1, "tree_broadleaf_c": 1, "tree_conifer_a": 2,
	"tree_conifer_b": 2, "tree_conifer_snow": 3, "celandine_01": 4, "tree_palm": 5,
}
const TREE_LODS := 4
const ROCKS := ["rock_boulder", "rock_slab", "rock_spire", "rock_outcrop", "rock_pebbles"]
## Rock setting -> dark, light, and cap colours, and how much of the top the cap covers.
const ROCK_STYLES := {
	"meadow": [Color("4a5573"), Color("b4b6bd"), Color("6fa750"), 0.2, Color("dcd8cd")],
	"snow": [Color("4a5c80"), Color("a9b7cc"), Color("eef5fd"), 0.42, Color("dfe9f5")],
	"desert": [Color("85463c"), Color("dd9c70"), Color("efd29c"), 0.1, Color("f6cf9f")],
}

var _failed := false


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	_build_grass()
	_build_trees()
	_build_detail_models()
	_build_rocks()
	_build_bridge()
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
	var bark := _prop_material("bark", Color("3f2d2b"), Color("a9805c"), 0.0)
	_save(bark, OUTPUT + "/bark_material.tres")
	for tree_name: String in TREES:
		_build_tree(tree_name, tree_name, TREES[tree_name], bark)
	_build_tree(
		"tree_conifer_b", "tree_conifer_snow", ["fir_atlas", Color("3e6f82"), Color("f7fbff")], bark
	)
	var skin := _prop_material("rock", Color("2f7058"), Color("93cf83"), 0.0)
	skin.set_shader_parameter("detail_strength", 0.15)
	_save(skin, OUTPUT + "/cactus_material.tres")
	_save_scene("cactus", _load_lods("cactus", [skin]))


func _build_tree(model: String, asset_name: String, style: Array, bark: Material) -> void:
	var leaves := _foliage_material(0.16, 9.0)
	leaves.set_shader_parameter("use_painted_shade", true)
	leaves.set_shader_parameter("flutter", 0.012)
	leaves.set_shader_parameter("color_variation", 0.22)
	_set_palette(leaves, style[1], style[2], Vector2(0.0, 1.0))
	if not String(style[0]).is_empty():
		leaves.set_shader_parameter("use_albedo_texture", true)
		leaves.set_shader_parameter("albedo_texture", _texture(TEXTURES.path_join(style[0] + ".png")))
	leaves.shader = TREE_SHADER
	leaves.set_shader_parameter("season_kind", SEASON_KINDS[asset_name])
	_save(leaves, OUTPUT + "/%s_material.tres" % asset_name)
	_save_scene(asset_name, _load_lods(model, [bark, leaves]))


## Reads the numbered meshes of a Blender model and gives them the project's materials.
func _load_lods(model: String, materials: Array) -> Array:
	var source := (load(MODELS.path_join(model + ".glb")) as PackedScene).instantiate()
	var lods := []
	for lod in range(TREE_LODS):
		var node := source.find_child("%s_LOD%d" % [model, lod], true, false) as MeshInstance3D
		if node != null:
			lods.append(_with_materials(node.mesh.duplicate(), materials))
	source.free()
	if lods.is_empty():
		_fail("The model %s has no levels of detail." % model)
	return lods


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
		if SEASON_KINDS.has(model_id):
			material.shader = TREE_SHADER
			material.set_shader_parameter("season_kind", SEASON_KINDS[model_id])
		_save(material, OUTPUT + "/%s_material.tres" % model_id)
		_save_scene(model_id, [_with_materials(node.mesh.duplicate(), [material])])
		source.free()


## Each rock shape is saved once per setting; the scenes share its mesh and collision.
func _build_rocks() -> void:
	var materials := {}
	for style: String in ROCK_STYLES:
		var colors: Array = ROCK_STYLES[style]
		var material := _prop_material("rock", colors[0], colors[1], colors[3])
		material.set_shader_parameter("top_color", colors[2])
		material.set_shader_parameter("projection_scale", 0.4)
		material.set_shader_parameter("detail_strength", 0.7)
		material.set_shader_parameter("tone_steps", 0.6)
		material.set_shader_parameter("edge_color", colors[4])
		material.set_shader_parameter("edge_strength", 0.75)
		_save(material, OUTPUT + "/rock_%s_material.tres" % style)
		materials[style] = material
	for rock_name: String in ROCKS:
		var mesh := _load_single(rock_name)
		_save(mesh, OUTPUT + "/%s_mesh.res" % rock_name)
		# Trimesh collision keeps the gaps between chunks open.
		var shape := mesh.create_trimesh_shape()
		_save(shape, OUTPUT + "/%s_shape.res" % rock_name)
		for style: String in ROCK_STYLES:
			_save_static_body("%s_%s" % [rock_name, style], mesh, shape, materials[style])


func _build_bridge() -> void:
	var wood := _prop_material("bark", Color("6e4530"), Color("d8a873"), 0.0)
	_save(wood, OUTPUT + "/wood_material.tres")
	var mesh := _load_single("wooden_bridge")
	_save(mesh, OUTPUT + "/wooden_bridge_mesh.res")
	var shape := mesh.create_trimesh_shape()
	_save(shape, OUTPUT + "/wooden_bridge_shape.res")
	_save_static_body("wooden_bridge", mesh, shape, wood)


func _load_single(model: String) -> Mesh:
	var source := (load(MODELS.path_join(model + ".glb")) as PackedScene).instantiate()
	var mesh := (source.find_child(model, true, false) as MeshInstance3D).mesh.duplicate() as Mesh
	source.free()
	return _with_materials(mesh, [null])


func _save_static_body(asset_name: String, mesh: Mesh, shape: Shape3D, material: Material) -> void:
	var body := StaticBody3D.new()
	body.name = asset_name.to_pascal_case()
	var visual := MeshInstance3D.new()
	visual.name = "Mesh"
	visual.mesh = mesh
	visual.material_override = material
	if asset_name.begins_with("rock"):
		visual.visibility_range_end = 160.0 if "pebbles" in asset_name else 550.0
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
	material.set_shader_parameter("detail_texture", _texture(TEXTURES.path_join(texture + ".png")))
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

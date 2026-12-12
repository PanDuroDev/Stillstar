extends SceneTree
## Deterministically creates the first editable Terrain3D validation region.
## Run after installing Terrain3D 1.1.0:
## godot --headless --path . --script res://tools/create_first_terrain_region.gd

const EXTENSION_PATH := "res://addons/terrain_3d/terrain.gdextension"
const TEMPLATE_PATH := "res://scenes/world/regions/region_template.tscn"
const REGION_SCENE_PATH := "res://scenes/world/regions/validation_meadow.tscn"
const TERRAIN_RESOURCE_ROOT := "res://resources/terrain/validation_meadow"
const DATA_DIRECTORY := TERRAIN_RESOURCE_ROOT + "/data"
const ASSETS_PATH := TERRAIN_RESOURCE_ROOT + "/assets.tres"
const MATERIAL_PATH := TERRAIN_RESOURCE_ROOT + "/material.tres"
const GRASS_ALBEDO_PATH := TERRAIN_RESOURCE_ROOT + "/grass_albedo.tres"
const GRASS_NORMAL_PATH := TERRAIN_RESOURCE_ROOT + "/grass_normal.tres"
const SOIL_ALBEDO_PATH := TERRAIN_RESOURCE_ROOT + "/soil_albedo.tres"
const SOIL_NORMAL_PATH := TERRAIN_RESOURCE_ROOT + "/soil_normal.tres"
const BACKUP_RESOURCE_ROOT_PREFIX := "res://resources/terrain/validation_meadow.backup"
const BACKUP_SCENE_PATH_PREFIX := REGION_SCENE_PATH + ".backup"
const TerrainGeneratorCore = preload("res://addons/procedural_terrain_generator/procedural_terrain_generator_core.gd")

const REGION_SIZE := 256
const TEXTURE_SIZE := 128

var _owns_resource_directory := false
var _owns_scene_file := false
var _backup_resource_directory := false
var _backup_scene_file := false
var _backup_resource_root := ""
var _backup_scene_path := ""
var _generation_result: Dictionary = {}


func _initialize() -> void:
	call_deferred("_generate")


func _generate() -> void:
	var absolute_extension_path := ProjectSettings.globalize_path(EXTENSION_PATH)
	if not ClassDB.class_exists("Terrain3D"):
		var load_status: int = GDExtensionManager.load_extension(absolute_extension_path)
		if load_status != 0 and load_status != 2:
			_fail("Could not load Terrain3D 1.1.0 GDExtension. Load status: " + str(load_status))
			return

	if not ClassDB.class_exists("Terrain3D") or not ClassDB.can_instantiate("Terrain3D"):
		_fail("Terrain3D 1.1.0 is unavailable. Install the pinned add-on first.")
		return

	if not _prepare_output_paths():
		return

	var template := ResourceLoader.load(TEMPLATE_PATH) as PackedScene
	if template == null or not template.can_instantiate():
		_fail("Could not load the shared World Region Builder template.")
		return

	var region_root := template.instantiate() as Node3D
	if region_root == null:
		_fail("The shared region template did not instantiate as Node3D.")
		return

	region_root.name = "ValidationMeadow"
	_owns_resource_directory = true
	var directory_error := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(DATA_DIRECTORY)
	)
	if directory_error != OK:
		region_root.free()
		_fail("Could not create the terrain resource directory: " + error_string(directory_error))
		return

	var terrain: Object = ClassDB.instantiate("Terrain3D")
	if terrain == null:
		region_root.free()
		_fail("Terrain3D could not be instantiated.")
		return
	terrain.set("region_size", REGION_SIZE)
	terrain.set("vertex_spacing", 1.0)
	terrain.set("free_editor_textures", false)
	terrain.set("data_directory", DATA_DIRECTORY)
	# Terrain3D needs an active camera for clipmap updates, and its collision
	# mode only applies once the node is inside the tree.
	var generation_camera := Camera3D.new()
	root.add_child(generation_camera)
	generation_camera.current = true
	var terrain_node: Node = terrain as Node
	terrain_node.name = "Terrain3D"
	region_root.get_node("TerrainRoot").add_child(terrain_node, true)
	terrain_node.owner = region_root

	root.add_child(region_root)
	current_scene = region_root
	await process_frame

	# Full/Game collision: the single validation region must be walkable before
	# the camera-centered dynamic collision radius reaches it.
	terrain.set("collision_mode", 3)

	var assets: Object = terrain.get("assets") as Object
	var material: Object = terrain.get("material") as Object
	var data: Object = terrain.get("data") as Object
	var instancer: Object = terrain.get("instancer") as Object
	if assets == null or material == null or data == null or instancer == null:
		_fail("Terrain3D did not initialize its assets, material, data, or instancer objects.")
		return

	var grass_asset := _create_texture_asset(
		"Meadow Grass",
		Color(0.27, 0.43, 0.24, 1.0),
		11,
		GRASS_ALBEDO_PATH,
		GRASS_NORMAL_PATH
	)
	if grass_asset == null:
		return
	grass_asset.set("uv_scale", 0.055)

	var soil_asset := _create_texture_asset(
		"Warm Exposed Soil",
		Color(0.47, 0.34, 0.22, 1.0),
		29,
		SOIL_ALBEDO_PATH,
		SOIL_NORMAL_PATH
	)
	if soil_asset == null:
		return
	soil_asset.set("uv_scale", 0.045)

	assets.call("set_texture_asset", 0, grass_asset)
	assets.call("set_texture_asset", 1, soil_asset)

	var foliage_asset: Object = ClassDB.instantiate("Terrain3DMeshAsset")
	if foliage_asset == null:
		_fail("Terrain3DMeshAsset could not be instantiated.")
		return
	foliage_asset.set("name", "Meadow Tuft Placeholder")
	foliage_asset.set(
		"generated_type",
		ClassDB.class_get_integer_constant("Terrain3DMeshAsset", "TYPE_TEXTURE_CARD")
	)
	foliage_asset.set("generated_size", Vector2(1.25, 1.9))
	foliage_asset.set("height_offset", 0.85)
	foliage_asset.set("lod0_range", 96.0)
	var foliage_material := StandardMaterial3D.new()
	foliage_material.albedo_color = Color(0.37, 0.57, 0.28, 1.0)
	foliage_material.roughness = 0.92
	foliage_asset.set("material_override", foliage_material)
	assets.call("set_mesh_asset", 0, foliage_asset)

	var assets_error: Error = assets.call("save", ASSETS_PATH)
	if assets_error != OK:
		_fail("Could not save Terrain3D assets: " + error_string(assets_error))
		return

	material.set(
		"world_background",
		ClassDB.class_get_integer_constant("Terrain3DMaterial", "NONE")
	)
	material.set("auto_shader_enabled", false)
	material.call("set_shader_param", "blend_sharpness", 0.94)
	var material_resource: Resource = material as Resource
	var material_error: Error = ResourceSaver.save(material_resource, MATERIAL_PATH)
	if material_error != OK:
		_fail("Could not save the Terrain3D material: " + error_string(material_error))
		return
	material_resource.take_over_path(MATERIAL_PATH)
	terrain.set("material", material_resource)

	var height_map := _create_height_map()
	# Height samples are already expressed in metres. Do not apply an extra height multiplier.
	data.call(
		"import_images",
		[height_map, null, null],
		Vector3.ZERO,
		0.0,
		1.0
	)
	_paint_two_layer_control_map(data)
	data.call("calc_height_range", true)

	var foliage_transforms: Array[Transform3D] = []
	for z in range(64, 193, 16):
		for x in range(64, 193, 16):
			var position := Vector3(float(x), 0.0, float(z))
			position.y = float(data.call("get_surface_height", position))
			var variation := float((x * 13 + z * 7) % 31) / 31.0
			var scale := 0.78 + variation * 0.42
			var yaw := deg_to_rad(float((x * 5 + z * 11) % 360))
			var basis := Basis().rotated(Vector3.UP, yaw).scaled(Vector3.ONE * scale)
			foliage_transforms.append(Transform3D(basis, position))

	instancer.call("add_transforms", 0, foliage_transforms)
	data.call("save_directory", DATA_DIRECTORY)

	if not _directory_has_resource(DATA_DIRECTORY):
		_fail("Terrain3D did not write any region data files.")
		return

	_add_scale_marker(region_root, data, Vector3(145.0, 0.0, 128.0))

	var packed_scene := PackedScene.new()
	var pack_error: Error = packed_scene.pack(region_root)
	if pack_error != OK:
		_fail("Could not pack the validation region scene: " + error_string(pack_error))
		return

	var scene_error: Error = ResourceSaver.save(packed_scene, REGION_SCENE_PATH)
	if scene_error != OK:
		_fail("Could not save the validation region scene: " + error_string(scene_error))
		return
	_owns_scene_file = true

	var height_range: Vector2 = data.call("get_height_range")
	print(
		"GENERATED_TERRAIN_REGION name=validation_meadow dimensions=256x256m ",
		"region_count=", data.call("get_region_count"),
		"texture_layers=", assets.call("get_texture_count"),
		"vegetation_instances=", foliage_transforms.size(),
		"height_span_m=", absf(height_range.y - height_range.x)
	)
	print("Generated scene: ", REGION_SCENE_PATH)
	print("Generated data directory: ", DATA_DIRECTORY)
	quit(0)


func _create_height_map() -> Image:
	var settings := TerrainGeneratorCore.default_settings()
	settings["seed"] = 20261211
	settings["width"] = REGION_SIZE
	settings["height"] = REGION_SIZE
	settings["origin_x"] = 0.0
	settings["origin_z"] = 0.0
	settings["vertex_spacing"] = 1.0
	_generation_result = TerrainGeneratorCore.generate(settings)
	var metrics: Dictionary = _generation_result["metrics"]
	print("PROCEDURAL_TERRAIN_METRICS ", JSON.stringify(metrics))
	return _generation_result["height_map"]


func _paint_two_layer_control_map(data: Object) -> void:
	var soil_blend: PackedFloat32Array = _generation_result["soil_blend"]
	for z in range(REGION_SIZE):
		for x in range(REGION_SIZE):
			var position := Vector3(float(x), 0.0, float(z))
			var index := z * REGION_SIZE + x
			data.call("set_control_base_id", position, 0)
			data.call("set_control_overlay_id", position, 1)
			data.call("set_control_blend", position, soil_blend[index])
			data.call("set_control_auto", position, false)

	data.call(
		"update_maps",
		ClassDB.class_get_integer_constant("Terrain3DRegion", "TYPE_CONTROL"),
		true,
		false
	)


func _prepare_output_paths() -> bool:
	var has_scene := FileAccess.file_exists(REGION_SCENE_PATH)
	var has_resources := DirAccess.dir_exists_absolute(
		ProjectSettings.globalize_path(TERRAIN_RESOURCE_ROOT)
	)
	if not has_scene and not has_resources:
		return true

	if not OS.get_cmdline_user_args().has("--replace-existing"):
		_fail(
			"The validation region already contains authored data. Pass --replace-existing "
			+ "to preserve a backup and regenerate it."
		)
		return false

	var backup_suffix := str(int(Time.get_unix_time_from_system()))
	var attempt := 0
	_backup_resource_root = BACKUP_RESOURCE_ROOT_PREFIX + "_" + backup_suffix
	_backup_scene_path = BACKUP_SCENE_PATH_PREFIX + "_" + backup_suffix
	while (
		DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(_backup_resource_root))
		or FileAccess.file_exists(_backup_scene_path)
	):
		attempt += 1
		_backup_resource_root = BACKUP_RESOURCE_ROOT_PREFIX + "_" + backup_suffix + "_" + str(attempt)
		_backup_scene_path = BACKUP_SCENE_PATH_PREFIX + "_" + backup_suffix + "_" + str(attempt)

	if has_resources:
		var resource_error: Error = DirAccess.rename_absolute(
			ProjectSettings.globalize_path(TERRAIN_RESOURCE_ROOT),
			ProjectSettings.globalize_path(_backup_resource_root)
		)
		if resource_error != OK:
			_fail("Could not back up the existing terrain data: " + error_string(resource_error))
			return false
		_backup_resource_directory = true

	if has_scene:
		var scene_error: Error = DirAccess.rename_absolute(
			ProjectSettings.globalize_path(REGION_SCENE_PATH),
			ProjectSettings.globalize_path(_backup_scene_path)
		)
		if scene_error != OK:
			_restore_backups()
			_fail("Could not back up the existing validation scene: " + error_string(scene_error))
			return false
		_backup_scene_file = true
	return true


func _restore_backups() -> void:
	if _backup_resource_directory:
		DirAccess.rename_absolute(
			ProjectSettings.globalize_path(_backup_resource_root),
			ProjectSettings.globalize_path(TERRAIN_RESOURCE_ROOT)
		)
		_backup_resource_directory = false
	if _backup_scene_file:
		DirAccess.rename_absolute(
			ProjectSettings.globalize_path(_backup_scene_path),
			ProjectSettings.globalize_path(REGION_SCENE_PATH)
		)
		_backup_scene_file = false


func _create_texture_asset(
	asset_name: String,
	base_color: Color,
	seed_value: int,
	albedo_path: String,
	normal_path: String
) -> Object:
	var albedo_noise := FastNoiseLite.new()
	albedo_noise.seed = seed_value
	albedo_noise.frequency = 0.075

	var albedo_image := Image.create_empty(
		TEXTURE_SIZE,
		TEXTURE_SIZE,
		false,
		Image.FORMAT_RGBA8
	)
	var normal_image := Image.create_empty(
		TEXTURE_SIZE,
		TEXTURE_SIZE,
		false,
		Image.FORMAT_RGBA8
	)

	for y in range(TEXTURE_SIZE):
		for x in range(TEXTURE_SIZE):
			var variation := albedo_noise.get_noise_2d(float(x), float(y)) * 0.055
			var albedo := Color(
				clampf(base_color.r + variation, 0.0, 1.0),
				clampf(base_color.g + variation, 0.0, 1.0),
				clampf(base_color.b + variation, 0.0, 1.0),
				clampf(0.52 + variation, 0.0, 1.0)
			)
			albedo_image.set_pixel(x, y, albedo)

			var nx := 0.5 + albedo_noise.get_noise_2d(float(x) + 17.0, float(y)) * 0.025
			var ny := 0.5 + albedo_noise.get_noise_2d(float(x), float(y) + 31.0) * 0.025
			normal_image.set_pixel(x, y, Color(nx, ny, 1.0, 0.84))

	albedo_image.generate_mipmaps()
	normal_image.generate_mipmaps()
	var albedo_texture := _save_image_texture(albedo_image, albedo_path)
	var normal_texture := _save_image_texture(normal_image, normal_path)
	if albedo_texture == null or normal_texture == null:
		return null

	var asset: Object = ClassDB.instantiate("Terrain3DTextureAsset")
	if asset == null:
		_fail("Terrain3DTextureAsset could not be instantiated.")
		return null
	asset.set("name", asset_name)
	asset.set("albedo_texture", albedo_texture)
	asset.set("normal_texture", normal_texture)
	asset.set("roughness", 0.88)
	return asset


func _save_image_texture(image: Image, path: String) -> Texture2D:
	var texture := ImageTexture.create_from_image(image)
	var save_error: Error = ResourceSaver.save(texture, path)
	if save_error != OK:
		_fail("Could not save generated texture %s: %s" % [path, error_string(save_error)])
		return null

	var saved_texture := ResourceLoader.load(path) as Texture2D
	if saved_texture == null:
		_fail("Could not reload generated texture: " + path)
		return null
	return saved_texture


func _add_scale_marker(region_root: Node3D, data: Object, position: Vector3) -> void:
	var marker := MeshInstance3D.new()
	marker.name = "ScaleMarker"
	var marker_mesh := SphereMesh.new()
	marker_mesh.radius = 0.65
	marker_mesh.height = 1.3
	marker.mesh = marker_mesh

	var marker_material := StandardMaterial3D.new()
	marker_material.albedo_color = Color(0.39, 0.37, 0.32, 1.0)
	marker_material.roughness = 0.92
	marker.material_override = marker_material

	position.y = float(data.call("get_surface_height", position)) + 0.65
	marker.position = position
	region_root.get_node("PropsRoot").add_child(marker)
	marker.owner = region_root


func _directory_has_resource(path: String) -> bool:
	var directory := DirAccess.open(path)
	if directory == null:
		return false
	for file_name in directory.get_files():
		if file_name.ends_with(".res") or file_name.ends_with(".tres"):
			return true
	return false


func _remove_generated_directory(path: String) -> void:
	var absolute_path := ProjectSettings.globalize_path(path)
	if not DirAccess.dir_exists_absolute(absolute_path):
		return
	var directory := DirAccess.open(path)
	if directory != null:
		directory.list_dir_begin()
		var entry := directory.get_next()
		while not entry.is_empty():
			var child_path := path.path_join(entry)
			if directory.current_is_dir():
				_remove_generated_directory(child_path)
			else:
				DirAccess.remove_absolute(ProjectSettings.globalize_path(child_path))
			entry = directory.get_next()
		directory.list_dir_end()
	DirAccess.remove_absolute(absolute_path)


func _fail(message: String) -> void:
	push_error(message)
	if _owns_scene_file and FileAccess.file_exists(REGION_SCENE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(REGION_SCENE_PATH))
	if _owns_resource_directory:
		_remove_generated_directory(TERRAIN_RESOURCE_ROOT)
	_restore_backups()
	quit(1)

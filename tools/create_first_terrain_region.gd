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
const TERRAIN_TEXTURE_ROOT := "res://assets/terrain"
const VEGETATION_ROOT := "res://assets/vegetation/generated"

const LAYER_GRASS := 0
const LAYER_SOIL := 1
const LAYER_ROCK := 2
## Poly Haven texture id, name, UV scale, and albedo tint for each layer.
const TERRAIN_LAYERS := [
	["rocky_terrain_02", "Meadow Grass", 0.22, Color(1.0, 1.0, 1.0)],
	["forest_ground_04", "Exposed Soil", 0.25, Color(1.0, 0.96, 0.9)],
	["rock_face_03", "Weathered Rock", 0.16, Color(0.85, 0.87, 0.88)],
]
const ROCK_SLOPE_START := 13.0
const ROCK_SLOPE_FULL := 21.0

## Mesh asset ids. Draw ranges are in metres, one per level of detail.
const MESH_GRASS := 0
const MESH_TREE_FIRST := 1
const TREE_VARIANTS := 3
const MESH_DETAIL_FIRST := 4
const MESH_ASSETS := [
	["grass_clump", [18.0, 75.0], false],
	["tree_broadleaf_a", [35.0, 90.0, 420.0], true],
	["tree_broadleaf_b", [35.0, 90.0, 420.0], true],
	["tree_broadleaf_c", [35.0, 90.0, 420.0], true],
	["grass_medium_02", [40.0], false],
	["fern_02", [60.0], true],
	["shrub_03", [60.0], true],
	["celandine_01", [30.0], false],
]
## Target counts for the sparse detail meshes, in MESH_ASSETS order.
const DETAIL_COUNTS := [1400, 160, 320, 700]
const TREE_COUNT := 130
const TREE_SPACING := 6.0
const ROCKS := ["rock_boulder", "rock_mossy_a", "rock_mossy_b", "rock_mossy_c"]
const ROCK_COUNT := 26
const SCATTER_SEED := 20261223
const SPAWN_POSITION := Vector2(112.64, 128.0)
const BACKUP_RESOURCE_ROOT_PREFIX := "res://resources/terrain/validation_meadow.backup"
const BACKUP_SCENE_PATH_PREFIX := REGION_SCENE_PATH + ".backup"
const TerrainGeneratorCore = preload("res://addons/procedural_terrain_generator/procedural_terrain_generator_core.gd")

const REGION_SIZE := 256

var _owns_resource_directory := false
var _owns_scene_file := false
var _backup_resource_directory := false
var _backup_scene_file := false
var _backup_resource_root := ""
var _backup_scene_path := ""
var _generation_result: Dictionary = {}
var _tree_positions: Array[Vector3] = []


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

	for layer in range(TERRAIN_LAYERS.size()):
		var texture_asset := _create_texture_asset(TERRAIN_LAYERS[layer])
		if texture_asset == null:
			return
		assets.call("set_texture_asset", layer, texture_asset)
	for mesh_id in range(MESH_ASSETS.size()):
		var mesh_asset := _create_mesh_asset(MESH_ASSETS[mesh_id])
		if mesh_asset == null:
			return
		assets.call("set_mesh_asset", mesh_id, mesh_asset)

	var assets_error: Error = assets.call("save", ASSETS_PATH)
	if assets_error != OK:
		_fail("Could not save Terrain3D assets: " + error_string(assets_error))
		return

	material.set(
		"world_background",
		ClassDB.class_get_integer_constant("Terrain3DMaterial", "NOISE")
	)
	# Distant hills beyond the playable region; they are visual only.
	material.call("set_shader_param", "world_noise_height", 45.0)
	material.call("set_shader_param", "world_noise_scale", 4.0)
	material.set("macro_variation_enabled", true)
	material.call("set_shader_param", "macro_variation1", Color(0.88, 0.92, 0.78))
	material.call("set_shader_param", "macro_variation2", Color(0.84, 0.86, 0.8))
	material.set("auto_shader_enabled", false)
	material.call("set_shader_param", "blend_sharpness", 0.7)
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
	_paint_control_map(data)
	data.call("calc_height_range", true)

	var vegetation_count := _scatter_vegetation(data, instancer)
	data.call("save_directory", DATA_DIRECTORY)

	if not _directory_has_resource(DATA_DIRECTORY):
		_fail("Terrain3D did not write any region data files.")
		return

	_add_tree_colliders(region_root)
	if not _add_rocks(region_root, data):
		return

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
		" texture_layers=", assets.call("get_texture_count"),
		" vegetation_instances=", vegetation_count,
		" height_span_m=", absf(height_range.y - height_range.x)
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


## Grass is the base everywhere; rock replaces soil as the overlay on steep ground.
func _paint_control_map(data: Object) -> void:
	var soil_blend: PackedFloat32Array = _generation_result["soil_blend"]
	for z in range(REGION_SIZE):
		for x in range(REGION_SIZE):
			var position := Vector3(float(x), 0.0, float(z))
			var rock := smoothstep(ROCK_SLOPE_START, ROCK_SLOPE_FULL, _slope_degrees(data, position))
			var soil: float = soil_blend[z * REGION_SIZE + x]
			data.call("set_control_base_id", position, LAYER_GRASS)
			data.call("set_control_overlay_id", position, LAYER_ROCK if rock > soil else LAYER_SOIL)
			data.call("set_control_blend", position, maxf(rock, soil))
			data.call("set_control_auto", position, false)

	data.call(
		"update_maps",
		ClassDB.class_get_integer_constant("Terrain3DRegion", "TYPE_CONTROL"),
		true,
		false
	)


func _slope_degrees(data: Object, position: Vector3) -> float:
	var step := Vector3(1.0, 0.0, 0.0)
	var limit := float(REGION_SIZE - 1)
	var gradient := Vector2.ZERO
	for axis in range(2):
		var low := (position - step).clamp(Vector3.ZERO, Vector3(limit, 0.0, limit))
		var high := (position + step).clamp(Vector3.ZERO, Vector3(limit, 0.0, limit))
		gradient[axis] = (
			float(data.call("get_height", high)) - float(data.call("get_height", low))
		) / maxf(low.distance_to(high), 0.001)
		step = Vector3(0.0, 0.0, 1.0)
	return rad_to_deg(atan(gradient.length()))


## Plants everything through Terrain3D's instancer and returns the instance count.
func _scatter_vegetation(data: Object, instancer: Object) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = SCATTER_SEED
	var grove_noise := FastNoiseLite.new()
	grove_noise.seed = SCATTER_SEED
	grove_noise.frequency = 0.013
	var soil_blend: PackedFloat32Array = _generation_result["soil_blend"]
	var total := 0

	var trees: Array = []
	for variant in range(TREE_VARIANTS):
		trees.append([] as Array[Transform3D])
	for attempt in range(TREE_COUNT * 40):
		if _tree_positions.size() >= TREE_COUNT:
			break
		var position := Vector3(rng.randf_range(5.0, 250.0), 0.0, rng.randf_range(5.0, 250.0))
		var chance := smoothstep(-0.05, 0.35, grove_noise.get_noise_2d(position.x, position.z)) + 0.04
		if rng.randf() > chance or not _is_open_ground(position, 14.0):
			continue
		if _nearest_tree_distance(position) < TREE_SPACING or _slope_degrees(data, position) > 18.0:
			continue
		position.y = float(data.call("get_surface_height", position))
		_tree_positions.append(position)
		var variant := rng.randi_range(0, TREE_VARIANTS - 1)
		(trees[variant] as Array[Transform3D]).append(_upright(rng, position, 0.8, 1.2))
	for variant in range(TREE_VARIANTS):
		instancer.call("add_transforms", MESH_TREE_FIRST + variant, trees[variant])
	total += _tree_positions.size()

	var grass: Array[Transform3D] = []
	for z in range(1, REGION_SIZE - 2):
		for x in range(1, REGION_SIZE - 2):
			var position := Vector3(
				float(x) + rng.randf_range(-0.45, 0.45), 0.0, float(z) + rng.randf_range(-0.45, 0.45)
			)
			var bare := maxf(
				soil_blend[z * REGION_SIZE + x],
				smoothstep(ROCK_SLOPE_START, ROCK_SLOPE_FULL, _slope_degrees(data, position))
			)
			if rng.randf() < smoothstep(0.25, 0.7, bare):
				continue
			position.y = float(data.call("get_surface_height", position))
			grass.append(_upright(rng, position, 0.7, 1.35))
	instancer.call("add_transforms", MESH_GRASS, grass)
	total += grass.size()

	for detail in range(DETAIL_COUNTS.size()):
		var transforms: Array[Transform3D] = []
		# Ferns and shrubs gather near trees; grass tufts and flowers grow anywhere.
		var near_trees := detail == 1 or detail == 2
		for attempt in range(int(DETAIL_COUNTS[detail]) * 12):
			if transforms.size() >= int(DETAIL_COUNTS[detail]):
				break
			var position := Vector3(rng.randf_range(2.0, 253.0), 0.0, rng.randf_range(2.0, 253.0))
			if near_trees and _nearest_tree_distance(position) > 7.0:
				continue
			if _slope_degrees(data, position) > ROCK_SLOPE_FULL:
				continue
			position.y = float(data.call("get_surface_height", position))
			transforms.append(_upright(rng, position, 0.8, 1.5))
		instancer.call("add_transforms", MESH_DETAIL_FIRST + detail, transforms)
		total += transforms.size()
	return total


func _upright(
	rng: RandomNumberGenerator, position: Vector3, minimum_scale: float, maximum_scale: float
) -> Transform3D:
	var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
	return Transform3D(
		basis.scaled(Vector3.ONE * rng.randf_range(minimum_scale, maximum_scale)), position
	)


## Keeps solid objects away from the spawn point.
func _is_open_ground(position: Vector3, spawn_clearance: float) -> bool:
	return Vector2(position.x, position.z).distance_to(SPAWN_POSITION) > spawn_clearance


func _nearest_tree_distance(position: Vector3) -> float:
	var nearest := INF
	for tree in _tree_positions:
		nearest = minf(nearest, Vector2(tree.x - position.x, tree.z - position.z).length())
	return nearest


## Terrain3D instances have no collision, so trunks get simple shared cylinders.
func _add_tree_colliders(region_root: Node3D) -> void:
	var body := StaticBody3D.new()
	body.name = "TreeColliders"
	region_root.get_node("VegetationRoot").add_child(body)
	body.owner = region_root
	var trunk := CylinderShape3D.new()
	trunk.radius = 0.3
	trunk.height = 4.0
	for index in range(_tree_positions.size()):
		var collision := CollisionShape3D.new()
		collision.name = "Trunk%03d" % index
		collision.shape = trunk
		collision.position = _tree_positions[index] + Vector3.UP * 1.8
		body.add_child(collision)
		collision.owner = region_root


func _add_rocks(region_root: Node3D, data: Object) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = SCATTER_SEED + 1
	var scenes: Array[PackedScene] = []
	for rock_name: String in ROCKS:
		var scene := load(VEGETATION_ROOT.path_join(rock_name + ".tscn")) as PackedScene
		if scene == null:
			_fail("Missing rock scene %s. Run tools/build_vegetation_assets.gd." % rock_name)
			return false
		scenes.append(scene)
	var placed := 0
	for attempt in range(ROCK_COUNT * 20):
		if placed >= ROCK_COUNT:
			break
		var position := Vector3(rng.randf_range(6.0, 249.0), 0.0, rng.randf_range(6.0, 249.0))
		if not _is_open_ground(position, 10.0) or _nearest_tree_distance(position) < 2.5:
			continue
		position.y = float(data.call("get_surface_height", position))
		var rock := scenes[placed % scenes.size()].instantiate() as Node3D
		rock.name = "Rock%02d" % placed
		rock.transform = _upright(rng, position, 0.6, 1.3)
		region_root.get_node("PropsRoot").add_child(rock)
		rock.owner = region_root
		placed += 1
	return true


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


func _create_texture_asset(layer: Array) -> Object:
	var texture_id: String = layer[0]
	var base := TERRAIN_TEXTURE_ROOT.path_join(texture_id).path_join(texture_id)
	var albedo_texture := load(base + "_albedo_height.png") as Texture2D
	var normal_texture := load(base + "_normal_rough.png") as Texture2D
	if albedo_texture == null or normal_texture == null:
		_fail("Missing terrain textures for %s. Import the project first." % texture_id)
		return null
	var asset: Object = ClassDB.instantiate("Terrain3DTextureAsset")
	asset.set("name", layer[1])
	asset.set("albedo_texture", albedo_texture)
	asset.set("normal_texture", normal_texture)
	asset.set("uv_scale", layer[2])
	asset.set("albedo_color", layer[3])
	# Rotating and shifting each tile hides the repetition.
	asset.set("detiling_rotation", 0.12)
	asset.set("detiling_shift", 0.12)
	return asset


func _create_mesh_asset(settings: Array) -> Object:
	var scene := load(VEGETATION_ROOT.path_join(settings[0] + ".tscn")) as PackedScene
	if scene == null:
		_fail("Missing vegetation %s. Run tools/build_vegetation_assets.gd." % settings[0])
		return null
	var asset: Object = ClassDB.instantiate("Terrain3DMeshAsset")
	asset.set("name", settings[0])
	asset.set("scene_file", scene)
	var ranges: Array = settings[1]
	asset.set("last_lod", ranges.size() - 1)
	for lod in range(ranges.size()):
		asset.set("lod%d_range" % lod, ranges[lod])
	asset.set("cast_shadows", (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if settings[2]
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	))
	return asset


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

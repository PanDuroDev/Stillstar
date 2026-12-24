extends SceneTree
## Deterministically creates the world: the validation meadow and the land around it.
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
const LAYER_SNOW := 3
const LAYER_SAND := 4
const LAYER_RED_ROCK := 5
## Poly Haven texture id, name, UV scale, and albedo tint for each layer.
const TERRAIN_LAYERS := [
	["rocky_terrain_02", "Meadow Grass", 0.22, Color(1.0, 1.0, 1.0)],
	["forest_ground_04", "Exposed Soil", 0.25, Color(1.0, 0.96, 0.9)],
	["rock_face_03", "Weathered Rock", 0.16, Color(0.85, 0.87, 0.88)],
	["painted_snow", "Snow", 0.2, Color(1.0, 1.0, 1.0)],
	["painted_sand", "Sand", 0.18, Color(1.0, 1.0, 1.0)],
	["painted_red_rock", "Red Rock", 0.12, Color(1.0, 1.0, 1.0)],
]
const ROCK_SLOPE_START := 13.0
const ROCK_SLOPE_FULL := 21.0
## Beyond the meadow, hills stay green on much steeper ground.
const PAINT_SAMPLES: Array[Vector2] = [
	Vector2(3, 0), Vector2(-3, 0), Vector2(0, 3), Vector2(0, -3),
	Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1),
]
const WORLD_ROCK_SLOPE_START := 33.0
const WORLD_ROCK_SLOPE_FULL := 42.0

## Mesh asset ids. Draw ranges are in metres, one per level of detail.
const MESH_GRASS := 0
const MESH_TREE_FIRST := 1
const TREE_VARIANTS := 3
const MESH_DETAIL_FIRST := 4
const MESH_CONIFER_FIRST := 8
const MESH_SNOWY_CONIFER := 10
const MESH_CACTUS := 11
const MESH_PALM := 12
const TREE_RANGES := [24.0, 58.0, 130.0, 650.0]
const MESH_ASSETS := [
	["grass_clump", [18.0, 75.0], false],
	["tree_broadleaf_a", TREE_RANGES, true],
	["tree_broadleaf_b", TREE_RANGES, true],
	["tree_broadleaf_c", TREE_RANGES, true],
	["grass_medium_02", [40.0], false],
	["fern_02", [60.0], true],
	["shrub_03", [60.0], true],
	["celandine_01", [30.0], false],
	["tree_conifer_a", TREE_RANGES, true],
	["tree_conifer_b", TREE_RANGES, true],
	["tree_conifer_snow", TREE_RANGES, true],
	["cactus", [50.0, 300.0], true],
	["tree_palm", [40.0, 110.0, 500.0], true],
]
## Target counts for the sparse detail meshes, in MESH_ASSETS order.
const DETAIL_COUNTS := [1400, 160, 320, 700]
const TREE_COUNT := 130
const TREE_SPACING := 5.6
## Must be at least the largest distance _nearest_tree_distance() is compared with.
const TREE_BUCKET := 8.0
## Rock shape -> radius it needs free at scale 1, in metres.
const ROCKS := {
	"rock_outcrop": 1.9, "rock_spire": 1.2, "rock_boulder": 1.3, "rock_slab": 1.4, "rock_pebbles": 0.8,
}
const ROCK_COUNT := 26
## Rocks sit this much deeper than the ground at their centre, per unit of scale.
const ROCK_SINK := 0.12
const SCATTER_SEED := 20261223
## One wild tree is tried in every cell of this size, in metres.
const WILD_TREE_CELL := 8
const WILD_GRASS_CHANCE := 0.3
const WILD_ROCK_GROUPS := 170
## Share of forest and desert covered: tries per 100 square metres for each detail mesh.
const WILD_DETAIL_CHANCES := [0.02, 0.012, 0.02, 0.012]
## River index and the world z where a bridge crosses it.
const BRIDGES := [[1, 80.0], [1, 540.0], [3, 120.0], [3, 520.0]]
const GIANT_TREE_POSITION := Vector2(-545.0, 185.0)
const GIANT_TREE_SCALE := 3.4
const SPAWN_POSITION := Vector2(112.64, 128.0)
const BACKUP_RESOURCE_ROOT_PREFIX := "res://resources/terrain/validation_meadow.backup"
const BACKUP_SCENE_PATH_PREFIX := REGION_SCENE_PATH + ".backup"
const TerrainGeneratorCore = preload("res://addons/procedural_terrain_generator/procedural_terrain_generator_core.gd")
const Landscape = preload("res://scripts/world/landscape_builder.gd")
const CityPlan = preload("res://scripts/world/ruined_city_plan.gd")
const CITY_SCENES := "res://scenes/world/structures/%s.tscn"
const WATER_SHADER = preload("res://resources/shaders/water.gdshader")
const ICE_SHADER = preload("res://resources/shaders/ice.gdshader")
const WATERFALL_SHADER = preload("res://resources/shaders/waterfall.gdshader")

const REGION_SIZE := 256
const WORLD_SIZE := Landscape.SIZE
const WORLD_ORIGIN := Landscape.ORIGIN

var _owns_resource_directory := false
var _owns_scene_file := false
var _backup_resource_directory := false
var _backup_scene_file := false
var _backup_resource_root := ""
var _backup_scene_path := ""
var _generation_result: Dictionary = {}
var _tree_positions: Array[Vector3] = []
## Tree positions by TREE_BUCKET cell, for quick distance checks.
var _tree_buckets := {}
## Centre x, z, and radius of every rock.
var _rock_spots: Array[Vector3] = []
## Rock spots by 16 m cell.
var _rock_buckets := {}
## Trunk foot in x, y, z and tree scale in w.
var _trunks := PackedVector4Array()
var _landscape: Landscape
var _cities: Array[CityPlan] = []
## World grids in row order, one value per metre.
var _heights: PackedFloat32Array
var _water: PackedFloat32Array
var _slopes: PackedFloat32Array
var _snow: PackedFloat32Array
var _desert: PackedFloat32Array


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
		ClassDB.class_get_integer_constant("Terrain3DMaterial", "NONE")
	)
	# Cliffs would stretch a texture projected only from above.
	material.set("projection_enabled", true)
	material.set("macro_variation_enabled", true)
	material.call("set_shader_param", "macro_variation1", Color(1.0, 0.98, 0.93))
	material.call("set_shader_param", "macro_variation2", Color(0.92, 0.97, 1.0))
	material.set("auto_shader_enabled", false)
	material.call("set_shader_param", "blend_sharpness", 0.45)
	material.set("shader_override", load("res://resources/shaders/terrain.gdshader"))
	material.set("shader_override_enabled", true)
	var material_resource: Resource = material as Resource
	var material_error: Error = ResourceSaver.save(material_resource, MATERIAL_PATH)
	if material_error != OK:
		_fail("Could not save the Terrain3D material: " + error_string(material_error))
		return
	material_resource.take_over_path(MATERIAL_PATH)
	terrain.set("material", material_resource)

	_create_world_maps(_create_height_map())
	# Height samples are already expressed in metres. Do not apply an extra height multiplier.
	data.call(
		"import_images",
		[
			Image.create_from_data(
				WORLD_SIZE, WORLD_SIZE, false, Image.FORMAT_RF, _heights.to_byte_array()
			),
			_create_control_map(), null
		],
		Vector3(WORLD_ORIGIN, 0.0, WORLD_ORIGIN),
		0.0,
		1.0
	)
	data.call("calc_height_range", true)

	if not _add_rocks(region_root):
		return
	var vegetation_count := _scatter_vegetation(instancer)
	vegetation_count += _scatter_wild_plants(instancer)
	data.call("save_directory", DATA_DIRECTORY)

	if not _directory_has_resource(DATA_DIRECTORY):
		_fail("Terrain3D did not write any region data files.")
		return

	_add_tree_colliders(region_root)
	_add_water(region_root)
	_add_bridges(region_root)
	if not _add_cities(region_root):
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
		"GENERATED_TERRAIN_REGION name=validation_meadow dimensions=%dx%dm " % [WORLD_SIZE, WORLD_SIZE],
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


func _create_world_maps(meadow_heights: Image) -> void:
	_landscape = Landscape.new(meadow_heights)
	for city: Dictionary in CityPlan.CITIES:
		_cities.append(CityPlan.new(city))
	_heights = _landscape.build_heights()
	_water = _landscape.build_grid(_landscape.water_level_at)
	_snow = _landscape.build_grid(_landscape.snow_at)
	_desert = _landscape.build_grid(_landscape.desert_at)
	_slopes = _landscape.build_grid(_measure_slope)


func _measure_slope(x: float, z: float) -> float:
	# Measured across two metres, so paint and plants ignore single bumps.
	var step := 1.0 if _outside_meadow(x, z) < 4.0 else 2.0
	var step_x := Vector2(step, 0.0)
	var step_z := Vector2(0.0, step)
	var here := Vector2(x, z)
	return rad_to_deg(atan(0.5 / step * Vector2(
		_height_at(here + step_x) - _height_at(here - step_x),
		_height_at(here + step_z) - _height_at(here - step_z)
	).length()))


## The slope averaged over a few metres, which keeps the borders of cliffs smooth. Faces
## much steeper than their surroundings still count as cliffs.
func _paint_slope(x: float, z: float) -> float:
	var total := _slopes[_grid_index(x, z)]
	if _outside_meadow(x, z) < 4.0:
		return total
	for offset in PAINT_SAMPLES:
		total += _slopes[_grid_index(x + offset.x, z + offset.y)]
	return maxf(total / (PAINT_SAMPLES.size() + 1.0), _slopes[_grid_index(x, z)] - 12.0)


static func _grid_index(x: float, z: float) -> int:
	var column := clampi(roundi(x) - WORLD_ORIGIN, 0, WORLD_SIZE - 1)
	return clampi(roundi(z) - WORLD_ORIGIN, 0, WORLD_SIZE - 1) * WORLD_SIZE + column


func _height_at(point: Vector2) -> float:
	return _heights[_grid_index(point.x, point.y)]


## Height between vertices, matching the triangles closely enough to plant on.
func _surface_height(x: float, z: float) -> float:
	var corner := Vector2(floorf(x), floorf(z))
	var weight := Vector2(x, z) - corner
	return lerpf(
		lerpf(_height_at(corner), _height_at(corner + Vector2(1, 0)), weight.x),
		lerpf(_height_at(corner + Vector2(0, 1)), _height_at(corner + Vector2(1, 1)), weight.x),
		weight.y
	)


func _slope_degrees(position: Vector3) -> float:
	return _slopes[_grid_index(position.x, position.z)]


## Metres outside the original meadow, or 0 within it.
static func _outside_meadow(x: float, z: float) -> float:
	var last := float(REGION_SIZE - 1)
	return Vector2(
		maxf(maxf(-x, x - last), 0.0), maxf(maxf(-z, z - last), 0.0)
	).length()


## Encodes Terrain3D control pixels: base layer, overlay layer, and overlay blend.
func _create_control_map() -> Image:
	var soil_noise := FastNoiseLite.new()
	soil_noise.seed = SCATTER_SEED + 2
	soil_noise.frequency = 0.02
	var controls := _landscape.build_grid(_paint.bind(soil_noise))
	return Image.create_from_data(
		WORLD_SIZE, WORLD_SIZE, false, Image.FORMAT_RF, controls.to_byte_array()
	)


## Gives every ground layer a share and paints the two largest. The pair is always stored in
## layer order, so neighbouring vertices agree and borders stay soft.
func _paint(x: float, z: float, soil_noise: FastNoiseLite) -> float:
	var index := _grid_index(x, z)
	var height := _heights[index]
	var slope := _paint_slope(x, z)
	var desert := _desert[index]
	var outside := _outside_meadow(x, z)
	var wild := smoothstep(0.0, 40.0, outside)
	var noise := soil_noise.get_noise_2d(x, z)
	# High peaks are white everywhere but in the desert.
	var snow := maxf(_snow[index], smoothstep(80.0, 105.0, height + noise * 22.0) * (1.0 - desert))
	# Snow holds on steeper ground than grass does.
	var cliff_start := lerpf(ROCK_SLOPE_START, WORLD_ROCK_SLOPE_START + 4.0 * snow - 6.0 * desert, wild)
	var cliff_full := lerpf(ROCK_SLOPE_FULL, WORLD_ROCK_SLOPE_FULL + 5.0 * snow, wild)
	var rock := smoothstep(cliff_start, cliff_full, slope + noise * 5.0 * wild)

	var above := height - _water[index]
	var soil := smoothstep(0.35, 0.65, noise) * 0.45 * wild
	var sand := desert
	if outside > 0.0 and _water[index] <= Landscape.SEA_LEVEL:
		sand = maxf(sand, smoothstep(2.6, 1.0, above + noise))
	elif outside > 0.0:
		soil = maxf(soil, smoothstep(0.9, 0.2, above))
	if outside < 25.0:
		var soil_blend: PackedFloat32Array = _generation_result["soil_blend"]
		var column := clampi(roundi(x), 0, REGION_SIZE - 1)
		var meadow := soil_blend[clampi(roundi(z), 0, REGION_SIZE - 1) * REGION_SIZE + column]
		soil = maxf(soil, meadow * (1.0 - outside / 25.0))

	soil = maxf(soil, _trampled(x, z, noise))

	var ground := 1.0 - rock
	var bare := (1.0 - snow) * (1.0 - sand)
	var shares := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	shares[LAYER_GRASS] = ground * bare * (1.0 - soil)
	shares[LAYER_SOIL] = ground * bare * soil
	shares[LAYER_ROCK] = rock * (1.0 - desert)
	shares[LAYER_SNOW] = ground * snow
	shares[LAYER_SAND] = ground * (1.0 - snow) * sand
	shares[LAYER_RED_ROCK] = rock * desert
	var first := 0
	for layer in range(1, shares.size()):
		if shares[layer] > shares[first]:
			first = layer
	var second := LAYER_SOIL if first == LAYER_GRASS else LAYER_GRASS
	for layer in range(shares.size()):
		if layer != first and shares[layer] > shares[second]:
			second = layer
	if shares[second] <= 0.0:
		return _control(first, first, 0.0)
	var base := mini(first, second)
	var overlay := maxi(first, second)
	return _control(base, overlay, shares[overlay] / (shares[base] + shares[overlay]))


static func _control(base: int, overlay: int, blend: float) -> float:
	var bits := PackedInt32Array([base << 27 | overlay << 22 | roundi(blend * 255.0) << 14])
	return bits.to_byte_array().to_float32_array()[0]


## Plants everything through Terrain3D's instancer and returns the instance count.
func _scatter_vegetation(instancer: Object) -> int:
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
		if (
			_nearest_tree_distance(position) < TREE_SPACING or _slope_degrees(position) > 18.0
			or _is_on_rock(position, 1.0)
		):
			continue
		position.y = _surface_height(position.x, position.z)
		var variant := rng.randi_range(0, TREE_VARIANTS - 1)
		(trees[variant] as Array[Transform3D]).append(_plant_tree(rng, position, 0.8, 1.2))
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
				smoothstep(ROCK_SLOPE_START, ROCK_SLOPE_FULL, _slope_degrees(position))
			)
			if rng.randf() < smoothstep(0.25, 0.7, bare):
				continue
			position.y = _surface_height(position.x, position.z)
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
			var tree_distance := _nearest_tree_distance(position)
			if tree_distance < 0.9 or (near_trees and tree_distance > 7.0) or _is_on_rock(position, 0.2):
				continue
			if _slope_degrees(position) > ROCK_SLOPE_FULL:
				continue
			position.y = _surface_height(position.x, position.z)
			transforms.append(_upright(rng, position, 0.8, 1.5))
		instancer.call("add_transforms", MESH_DETAIL_FIRST + detail, transforms)
		total += transforms.size()
	return total


## Plants the land around the meadow, area by area.
func _scatter_wild_plants(instancer: Object) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = SCATTER_SEED + 3
	var grove_noise := FastNoiseLite.new()
	grove_noise.seed = SCATTER_SEED + 4
	grove_noise.frequency = 0.012
	var plants := []
	for mesh_id in range(MESH_ASSETS.size()):
		plants.append([] as Array[Transform3D])

	var giant := Vector3(GIANT_TREE_POSITION.x, 0.0, GIANT_TREE_POSITION.y)
	giant.y = _surface_height(giant.x, giant.z) - 0.5
	(plants[MESH_TREE_FIRST + 2] as Array[Transform3D]).append(
		_plant_tree(rng, giant, GIANT_TREE_SCALE, GIANT_TREE_SCALE)
	)
	var last := WORLD_ORIGIN + WORLD_SIZE - 4
	for z in range(WORLD_ORIGIN + 4, last, WILD_TREE_CELL):
		for x in range(WORLD_ORIGIN + 4, last, WILD_TREE_CELL):
			var position := Vector3(
				x + rng.randf() * WILD_TREE_CELL, 0.0, z + rng.randf() * WILD_TREE_CELL
			)
			var grove := grove_noise.get_noise_2d(position.x, position.z)
			var mesh_id := _wild_tree_at(position, grove, rng)
			if (
				mesh_id >= 0 and _nearest_tree_distance(position) > TREE_SPACING
				and not _is_on_rock(position, 1.0)
			):
				position.y = _surface_height(position.x, position.z) - 0.1
				(plants[mesh_id] as Array[Transform3D]).append(_plant_tree(rng, position, 0.75, 1.45))

	for z in range(WORLD_ORIGIN + 2, last):
		for x in range(WORLD_ORIGIN + 2, last):
			var index := _grid_index(x, z)
			var roll := rng.randf()
			if roll > WILD_GRASS_CHANCE or not _is_green(index, x, z) or _is_paved(x, z) or _trampled(x, z, 0.0) > rng.randf() + 0.25:
				continue
			var position := Vector3(x + rng.randf() - 0.5, 0.0, z + rng.randf() - 0.5)
			position.y = _surface_height(position.x, position.z)
			(plants[MESH_GRASS] as Array[Transform3D]).append(_upright(rng, position, 0.95, 1.7))
			for detail in range(WILD_DETAIL_CHANCES.size()):
				if rng.randf() > float(WILD_DETAIL_CHANCES[detail]):
					continue
				var near_trees := detail == 1 or detail == 2
				var tree_distance := _nearest_tree_distance(position)
				if tree_distance < 0.9 or (near_trees and tree_distance > 7.0):
					continue
				if _is_on_rock(position, 0.2):
					continue
				(plants[MESH_DETAIL_FIRST + detail] as Array[Transform3D]).append(
					_upright(rng, position, 0.8, 1.6)
				)

	var total := 0
	for mesh_id in range(plants.size()):
		instancer.call("add_transforms", mesh_id, plants[mesh_id])
		total += (plants[mesh_id] as Array).size()
	return total


## Picks the tree mesh that grows at a position, or -1 for open ground.
func _wild_tree_at(position: Vector3, grove: float, rng: RandomNumberGenerator) -> int:
	var x := position.x
	var z := position.z
	var index := _grid_index(x, z)
	var height := _heights[index]
	if (
		_outside_meadow(x, z) < 4.0 or _slopes[index] > 34.0 or height < _water[index] + 1.0
		or _is_in_city(x, z, 4.0)
		or Vector2(x, z).distance_to(GIANT_TREE_POSITION) < 26.0
	):
		return -1
	# Neighbours in a map cell share a kind, which keeps draw calls low.
	var kind := absi(hash(Vector2i(floori(x / 64.0), floori(z / 64.0))))
	if _snow[index] > 0.4 or height > 85.0:
		var open := height > 120.0 or rng.randf() > 0.05 + smoothstep(0.0, 0.3, grove) * 0.4
		return -1 if open else MESH_SNOWY_CONIFER
	if _desert[index] > 0.3:
		if height < _water[index] + 5.0 and rng.randf() < 0.5:
			return MESH_PALM
		return MESH_CACTUS if _slopes[index] < 22.0 and rng.randf() < 0.05 else -1
	if _water[index] <= Landscape.SEA_LEVEL and height < Landscape.SEA_LEVEL + 3.5:
		return MESH_PALM if rng.randf() < 0.12 else -1
	var forest := _landscape.forest_at(x, z)
	var chance := lerpf(
		0.02 + smoothstep(0.1, 0.4, grove) * 0.45, 0.5 + smoothstep(-0.3, 0.1, grove) * 0.4, forest
	)
	if rng.randf() > chance:
		return -1
	var conifers := z < -260.0 or height > 30.0 or (forest > 0.5 and kind % 5 < 3)
	return MESH_CONIFER_FIRST + kind % 2 if conifers else MESH_TREE_FIRST + kind % TREE_VARIANTS


## True where the ground is grass: dry, gentle, and outside the snow and the desert.
func _is_green(index: int, x: int, z: int) -> bool:
	return (
		_snow[index] < 0.35 and _desert[index] < 0.35 and _slopes[index] < 33.0
		and _heights[index] > _water[index] + (1.6 if _water[index] <= Landscape.SEA_LEVEL else 0.7)
		and _heights[index] < 80.0 and _outside_meadow(x, z) > 0.0
	)


## Records a tree for spacing and collision, and returns its transform.
func _plant_tree(
	rng: RandomNumberGenerator, position: Vector3, minimum_scale: float, maximum_scale: float
) -> Transform3D:
	_tree_positions.append(position)
	var bucket := Vector2i(floori(position.x / TREE_BUCKET), floori(position.z / TREE_BUCKET))
	(_tree_buckets.get_or_add(bucket, []) as Array).append(Vector2(position.x, position.z))
	var planted := _upright(rng, position, minimum_scale, maximum_scale)
	_trunks.append(Vector4(position.x, position.y, position.z, planted.basis.x.length()))
	return planted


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


## Exact up to TREE_BUCKET metres; farther trees may be reported as INF.
func _nearest_tree_distance(position: Vector3) -> float:
	var nearest := INF
	var here := Vector2(position.x, position.z)
	var center := Vector2i(floori(here.x / TREE_BUCKET), floori(here.y / TREE_BUCKET))
	for row in range(-1, 2):
		for column in range(-1, 2):
			for tree: Vector2 in _tree_buckets.get(center + Vector2i(column, row), []):
				nearest = minf(nearest, tree.distance_to(here))
	return nearest


## Terrain3D instances have no collision, so trunks get simple shared cylinders.
func _add_tree_colliders(region_root: Node3D) -> void:
	var colliders := TreeColliders.new()
	colliders.name = "TreeColliders"
	colliders.trunks = _trunks
	region_root.get_node("VegetationRoot").add_child(colliders)
	colliders.owner = region_root


## Single rocks in the meadow, and groups of one large rock and smaller ones elsewhere.
func _add_rocks(region_root: Node3D) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = SCATTER_SEED + 1
	for attempt in range(ROCK_COUNT * 20):
		if _rock_spots.size() >= ROCK_COUNT:
			break
		var position := Vector3(rng.randf_range(6.0, 249.0), 0.0, rng.randf_range(6.0, 249.0))
		if _is_open_ground(position, 10.0):
			var shape: String = ROCKS.keys()[rng.randi_range(1, ROCKS.size() - 1)]
			if not _place_rock(region_root, rng, shape, position, rng.randf_range(0.6, 1.2)):
				return false
	var limit := float(WORLD_SIZE) * 0.5 - 40.0
	var groups := 0
	while groups < WILD_ROCK_GROUPS:
		var center := Vector3(rng.randf_range(-limit, limit), 0.0, rng.randf_range(-limit, limit))
		# Rocks gather below slopes and beside water; a few lie in the open.
		var slope := _slope_degrees(center)
		var above := _height_at(Vector2(center.x, center.z)) - _water[_grid_index(center.x, center.z)]
		var by_water := above > -0.5 and above < 3.0
		if not (slope > 14.0 and slope < 34.0) and not by_water and rng.randf() > 0.15:
			continue
		if not _is_rock_ground(center, 6.0):
			continue
		groups += 1
		var largest := rng.randf_range(2.4, 4.2) if rng.randf() < 0.2 else rng.randf_range(1.1, 2.2)
		var lead: String = ["rock_outcrop", "rock_spire", "rock_boulder"][rng.randi_range(0, 2)]
		if not _place_rock(region_root, rng, lead, center, largest):
			return false
		for follower in range(rng.randi_range(2, 4)):
			var angle := rng.randf_range(0.0, TAU)
			var distance := largest * rng.randf_range(1.9, 3.4)
			var position := center + Vector3(cos(angle), 0.0, sin(angle)) * distance
			var shape: String = ["rock_boulder", "rock_slab", "rock_pebbles"][rng.randi_range(0, 2)]
			if _is_rock_ground(position, 2.0):
				if not _place_rock(region_root, rng, shape, position, largest * rng.randf_range(0.3, 0.6)):
					return false
	return true


func _is_rock_ground(position: Vector3, meadow_gap: float) -> bool:
	var here := Vector2(position.x, position.z)
	return (
		_outside_meadow(here.x, here.y) > meadow_gap and _slope_degrees(position) < 38.0
		and _height_at(here) > _water[_grid_index(here.x, here.y)] - 1.0
		and not _is_in_city(here.x, here.y, 12.0)
		and here.distance_to(GIANT_TREE_POSITION) > 22.0
		and not _is_near_bridge(here)
	)


## True within a city, on the road between them, or this close to either.
func _is_in_city(x: float, z: float, margin: float) -> bool:
	for city: Dictionary in CityPlan.CITIES:
		if Vector2(x, z).distance_to(city.center) < float(city.radius) + margin:
			return true
	return _is_paved(x, z)


func _is_paved(x: float, z: float) -> bool:
	for city in _cities:
		if city.covers(x, z):
			return true
	return false


## How bare the ground is worn in the cities: patches in the first, nearly all of the second.
func _trampled(x: float, z: float, noise: float) -> float:
	var here := Vector2(x, z)
	var first := smoothstep(Landscape.TOWN_RADIUS, 40.0, here.distance_to(Landscape.TOWN_CENTER))
	var second := smoothstep(Landscape.WRECK_RADIUS + 12.0, 50.0, here.distance_to(Landscape.WRECK_CENTER))
	return maxf(first * smoothstep(0.0, 0.4, noise + 0.1), second * smoothstep(-0.7, 0.0, noise))


func _is_near_bridge(point: Vector2) -> bool:
	for bridge: Array in BRIDGES:
		var crossing := _landscape.river_crossing(bridge[0], bridge[1]).origin
		if point.distance_to(Vector2(crossing.x, crossing.z)) < 22.0:
			return true
	return false


## True within a margin of any rock.
func _is_on_rock(position: Vector3, margin: float) -> bool:
	for column in range(-1, 2):
		for row in range(-1, 2):
			var bucket := Vector2i(floori(position.x / 16.0) + column, floori(position.z / 16.0) + row)
			for spot: Vector3 in _rock_buckets.get(bucket, []):
				if Vector2(position.x - spot.x, position.z - spot.y).length() < spot.z + margin:
					return true
	return false


## Leans a rock with the ground and sinks it in. Skips spots that overlap another rock.
## Returns false only when the scene is missing.
func _place_rock(
	region_root: Node3D, rng: RandomNumberGenerator, shape: String, position: Vector3, size: float
) -> bool:
	var radius: float = float(ROCKS[shape]) * size
	if _is_on_rock(position, radius * 0.8):
		return true
	var index := _grid_index(position.x, position.z)
	var style := "snow" if _snow[index] > 0.5 else "desert" if _desert[index] > 0.5 else "meadow"
	var scene := load(VEGETATION_ROOT.path_join("%s_%s.tscn" % [shape, style])) as PackedScene
	if scene == null:
		_fail("Missing rock %s. Run tools/build_vegetation_assets.gd." % shape)
		return false
	var normal := Vector3(
		_surface_height(position.x - 2.0, position.z) - _surface_height(position.x + 2.0, position.z), 4.0,
		_surface_height(position.x, position.z - 2.0) - _surface_height(position.x, position.z + 2.0)
	).normalized()
	normal = Vector3.UP.lerp(normal, 0.6).normalized()
	position.y = _surface_height(position.x, position.z) - ROCK_SINK * size
	var turned := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * size)
	var rock := scene.instantiate() as Node3D
	rock.name = "Rock%03d" % _rock_spots.size()
	rock.transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)) * turned, position)
	region_root.get_node("PropsRoot").add_child(rock)
	rock.owner = region_root
	var spot := Vector3(position.x, position.z, radius)
	_rock_spots.append(spot)
	var bucket := Vector2i(floori(position.x / 16.0), floori(position.z / 16.0))
	(_rock_buckets.get_or_add(bucket, []) as Array).append(spot)
	return true


## Adds the sea, lakes, rivers, waterfalls, and their mist.
func _add_water(region_root: Node3D) -> void:
	var effects := region_root.get_node("EnvironmentEffectsRoot")
	var falls := PackedVector4Array()
	for foot in _landscape.waterfall_feet():
		falls.append(foot)

	var still := ShaderMaterial.new()
	still.shader = WATER_SHADER
	still.set_shader_parameter("waterfalls", falls)
	still.set_shader_parameter("waterfall_directions", _landscape.waterfall_directions())
	still.set_shader_parameter("waterfall_count", falls.size())
	var flowing := still.duplicate() as ShaderMaterial
	flowing.set_shader_parameter("flows_along_uv", true)
	flowing.set_shader_parameter("flow_speed", 0.7)
	flowing.set_shader_parameter("pattern_scale", 0.6)
	var falling := ShaderMaterial.new()
	falling.shader = WATERFALL_SHADER

	# The sea lies under the whole land, so it also closes the horizon behind the mountains.
	var sea := PlaneMesh.new()
	sea.size = Vector2.ONE * WORLD_SIZE * 4.0
	_add_surface(effects, region_root, "Sea", sea, still, Vector3(0.0, Landscape.SEA_LEVEL, 0.0), INF)
	for index in range(Landscape.LAKES.size()):
		var lake := Landscape.LAKES[index]
		var radius := lake.z * Landscape.LAKE_REACH
		var lake_position := Vector3(lake.x, lake.w, lake.y)
		_add_surface(effects, region_root, "Lake%d" % index, _create_lake_surface(radius), still, lake_position, radius)
	for river in range(Landscape.RIVERS.size()):
		var surface := _add_surface(
			effects, region_root, "River%d" % river, _landscape.build_river_mesh(river), flowing,
			Vector3.ZERO, 0.0
		)
		surface.course = _landscape.river_course(river)
	var waterfalls := MeshInstance3D.new()
	waterfalls.name = "Waterfalls"
	waterfalls.mesh = _landscape.build_waterfall_mesh()
	waterfalls.material_override = falling
	waterfalls.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	effects.add_child(waterfalls)
	waterfalls.owner = region_root
	for index in range(Landscape.FROZEN_LAKES.size()):
		_add_ice(region_root, index)
	for index in range(falls.size()):
		var mist := _create_mist(falls[index].w)
		mist.name = "Mist%d" % index
		mist.position = Vector3(falls[index].x, falls[index].y, falls[index].z)
		effects.add_child(mist)
		mist.owner = region_root


## A disc whose UV2.x runs from 0 at the centre to 1 at the edge.
func _create_lake_surface(radius: float) -> ArrayMesh:
	const SIDES := 48
	const RINGS := 6
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in range(RINGS + 1):
		for side in range(SIDES + 1):
			var share := float(ring) / RINGS
			tool.set_normal(Vector3.UP)
			tool.set_uv2(Vector2(share, 0.0))
			tool.add_vertex(Vector3.FORWARD.rotated(Vector3.UP, TAU * side / SIDES) * radius * share)
	for ring in range(RINGS):
		for side in range(SIDES):
			var a := ring * (SIDES + 1) + side
			for corner in [a, a + SIDES + 1, a + 1, a + 1, a + SIDES + 1, a + SIDES + 2]:
				tool.add_index(corner)
	return tool.commit()


func _create_disc(radius: float) -> CylinderMesh:
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = 0.001
	disc.radial_segments = 48
	disc.rings = 0
	disc.cap_bottom = false
	return disc


## A frozen lake is a solid sheet to walk on.
func _add_ice(region_root: Node3D, index: int) -> void:
	var lake := Landscape.FROZEN_LAKES[index]
	var radius := lake.z * Landscape.LAKE_REACH
	var ice := StaticBody3D.new()
	ice.name = "Ice%d" % index
	ice.position = Vector3(lake.x, lake.w, lake.y)
	var sheet := MeshInstance3D.new()
	sheet.name = "MeshInstance3D"
	sheet.mesh = _create_disc(radius)
	var material := ShaderMaterial.new()
	material.shader = ICE_SHADER
	sheet.material_override = material
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = 1.0
	collision.shape = shape
	collision.position.y = -0.5
	region_root.get_node("EnvironmentEffectsRoot").add_child(ice)
	ice.owner = region_root
	for part: Node in [sheet, collision]:
		ice.add_child(part)
		part.owner = region_root


func _add_bridges(region_root: Node3D) -> void:
	var scene := load(VEGETATION_ROOT + "/wooden_bridge.tscn") as PackedScene
	for index in range(BRIDGES.size()):
		var crossing := _landscape.river_crossing(BRIDGES[index][0], BRIDGES[index][1])
		var bridge := scene.instantiate() as Node3D
		bridge.name = "Bridge%d" % index
		# The model spans local X, so X points across the stream.
		var along := Vector3(-crossing.basis.z.z, 0.0, crossing.basis.z.x)
		var ends := [crossing.origin + along * 9.8, crossing.origin - along * 9.8]
		var ground := maxf(
			_surface_height(ends[0].x, ends[0].z), _surface_height(ends[1].x, ends[1].z)
		)
		bridge.transform = Transform3D(
			Basis(along, Vector3.UP, along.cross(Vector3.UP)),
			Vector3(crossing.origin.x, ground, crossing.origin.z)
		)
		region_root.get_node("StructuresRoot").add_child(bridge)
		bridge.owner = region_root


func _add_cities(region_root: Node3D) -> bool:
	for city: Dictionary in CityPlan.CITIES:
		var scene := load(CITY_SCENES % String(city.name).to_snake_case()) as PackedScene
		if scene == null:
			_fail("Missing city %s. Run tools/build_ruined_cities.gd." % city.name)
			return false
		var placed := scene.instantiate() as Node3D
		placed.position = Vector3(city.center.x, Landscape.TOWN_HEIGHT, city.center.y)
		region_root.get_node("StructuresRoot").add_child(placed)
		placed.owner = region_root
	return true


func _add_surface(
	parent: Node, region_root: Node3D, surface_name: String, mesh: Mesh, material: Material,
	position: Vector3, radius: float
) -> WaterSurface:
	var surface := WaterSurface.new()
	surface.name = surface_name
	surface.mesh = mesh
	surface.material_override = material
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.position = position
	surface.radius = radius
	parent.add_child(surface)
	surface.owner = region_root
	return surface


func _create_mist(drop: float) -> GPUParticles3D:
	var size := 3.0 + drop * 0.12
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(6.5, 0.5, 3.0)
	process.direction = Vector3.UP
	process.spread = 60.0
	process.initial_velocity_min = 1.0
	process.initial_velocity_max = 2.5
	process.gravity = Vector3(0.0, -0.6, 0.0)
	process.scale_min = 0.5
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.28), Color(1, 1, 1, 0)])
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	var puff := GradientTexture2D.new()
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(0.5, 0.0)
	puff.gradient = Gradient.new()
	puff.gradient.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	puff.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = puff
	material.proximity_fade_enabled = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = material
	var mist := GPUParticles3D.new()
	mist.amount = 36
	mist.lifetime = 3.0
	mist.preprocess = 3.0
	mist.process_material = process
	mist.draw_pass_1 = quad
	mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mist.visibility_aabb = AABB(Vector3(-12, -4, -12), Vector3(24, 16, 24))
	mist.visibility_range_end = 260.0
	return mist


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

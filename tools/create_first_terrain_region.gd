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
	["grass_clump", [16.0, 38.0, 75.0], false],
	["tree_broadleaf_a", TREE_RANGES, true],
	["tree_broadleaf_b", TREE_RANGES, true],
	["tree_broadleaf_c", TREE_RANGES, true],
	["grass_tall", [24.0, 70.0], false],
	["fern", [22.0, 60.0], false],
	["bush", [18.0, 42.0, 90.0], true],
	["flowers", [20.0, 60.0], false],
	["tree_conifer_a", TREE_RANGES, true],
	["tree_conifer_b", TREE_RANGES, true],
	["tree_conifer_snow", TREE_RANGES, true],
	["cactus", [50.0, 300.0], true],
	["tree_palm", [40.0, 110.0, 500.0], true],
]
const TREE_MESHES := [1, 2, 3, 8, 9, 10, 11, 12]
const LOW_MESHES := [0, 4, 5, 6, 7]
## Rocks sit this much deeper than the ground at their centre, per unit of scale.
const ROCK_SINK := 0.12
## What the Python tools leave for this one.
const CACHE := "res://.asset_cache/world"
const PLANT_DIRECTORY := TERRAIN_RESOURCE_ROOT + "/plants"
## Metres at the rim of the first tile that are painted anew.
const MEADOW_RIM := 20
## The first tile of the world, kept as it was made.
const START_MEADOW := "res://resources/world/start_meadow.res"
## No tree stands this close to the house, and no grass this close.
const HOUSE_CLEARING := 17.0
const HOUSE_YARD := 10.0
## A bridge about every 450 m of river, and never at a fall, a lake, or on a slope.
const BRIDGE_GAP := 450.0
## What the water shader has room for in one surface.
const MOST_FALLS := 8
const BACKUP_RESOURCE_ROOT_PREFIX := "res://resources/terrain/validation_meadow.backup"
const BACKUP_SCENE_PATH_PREFIX := REGION_SCENE_PATH + ".backup"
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
## Trunk foot in x, y, z and tree scale in w.
var _trunks := PackedVector4Array()
var _landscape := Landscape.new()
## Heights in row order, one per metre.
var _heights: PackedFloat32Array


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

	# Dynamic/Game collision: full shapes for 256 tiles would take 18 s and 2 GB more.
	terrain.set("collision_mode", 1)
	terrain.set("collision_radius", 256)
	terrain.set("collision_shape_size", 32)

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

	var heights := _read_grid("ground.f32")
	_heights = heights.get_data().to_float32_array()
	var controls := _read_grid("control.u32")
	var meadow := (load(START_MEADOW) as Resource).get("control_map") as Image
	# The rim takes the paint of the land around it, so that no patch ends in a straight line.
	var inner := REGION_SIZE - 2 * MEADOW_RIM
	controls.blit_rect(meadow, Rect2i(MEADOW_RIM, MEADOW_RIM, inner, inner), Vector2i.ONE * (MEADOW_RIM - WORLD_ORIGIN))
	# Height samples are already expressed in metres. Do not apply an extra height multiplier.
	data.call("import_images", [heights, controls, null], Vector3(WORLD_ORIGIN, 0.0, WORLD_ORIGIN), 0.0, 1.0)
	data.call("calc_height_range", true)
	data.call("save_directory", DATA_DIRECTORY)
	if not _directory_has_resource(DATA_DIRECTORY):
		_fail("Terrain3D did not write any region data files.")
		return
	var vegetation_count := _pack_plants()
	if vegetation_count == 0:
		_fail("No plants. Run tools/plant_world.py first.")
		return
	if not _add_rocks(region_root):
		return
	_add_streamer(region_root)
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


## Reads a grid that tools/shape_land.py or tools/plant_world.py wrote, one value per metre.
static func _read_grid(file: String) -> Image:
	var bytes := FileAccess.get_file_as_bytes(CACHE.path_join(file))
	return Image.create_from_data(WORLD_SIZE, WORLD_SIZE, false, Image.FORMAT_RF, bytes)


## Packs the plants of every tile, and collects the trunks. The start meadow keeps its own.
func _pack_plants() -> int:
	var total := 0
	var made := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PLANT_DIRECTORY))
	if made != OK:
		return 0
	var trees := PackedInt32Array(TREE_MESHES)
	var files := DirAccess.get_files_at(CACHE.path_join("plants"))
	if files.is_empty():
		return 0
	files.append("0_0.bin")
	for file in files:
		var tile := PlantTile.new()
		tile.data = FileAccess.get_file_as_bytes(CACHE.path_join("plants").path_join(file)) if file != "0_0.bin" else PlantTile.pack({})
		var parts := file.get_basename().split("_")
		var place := Vector2i(int(parts[0]), int(parts[1]))
		if place == Vector2i.ZERO:
			tile.data = PlantTile.pack(_meadow_plants(tile))
		for count: int in tile.counts().values():
			total += count
		var corner := Vector3(place.x, 0.0, place.y) * REGION_SIZE
		var standing := tile.unpack(trees)
		for mesh: int in standing:
			for cell: Vector2i in standing[mesh]:
				for spot: Transform3D in standing[mesh][cell][0]:
					var foot := spot.origin + corner
					_trunks.append(Vector4(foot.x, foot.y, foot.z, spot.basis.y.length()))
		if ResourceSaver.save(tile, PLANT_DIRECTORY.path_join(file.get_basename() + ".res"), ResourceSaver.FLAG_COMPRESS) != OK:
			return 0
	return total


## The plants of the first meadow without those on the ground of the house.
func _meadow_plants(edge: PlantTile) -> Dictionary:
	var all := edge.unpack(PackedInt32Array(range(MESH_ASSETS.size())))
	var old: Dictionary = (load(START_MEADOW) as Resource).get("instances")
	var house: Dictionary = Landscape.place_named("Home")
	var middle := Vector2(house["x"], house["z"])
	for mesh: int in old:
		var room := HOUSE_CLEARING if mesh in TREE_MESHES else HOUSE_YARD
		for cell: Vector2i in old[mesh]:
			var kept: Array = (old[mesh][cell][0] as Array).filter(func(spot: Transform3D) -> bool:
				return Vector2(spot.origin.x, spot.origin.z).distance_to(middle) > room
			)
			var cells: Dictionary = all.get_or_add(mesh, {})
			if cells.has(cell):
				kept.append_array(cells[cell][0])
			cells[cell] = [kept, PackedColorArray(), true]
	return all


func _add_streamer(region_root: Node3D) -> void:
	var streamer := PlantStreamer.new()
	streamer.name = "PlantStreamer"
	streamer.folder = PLANT_DIRECTORY
	streamer.tree_meshes = PackedInt32Array(TREE_MESHES)
	streamer.low_meshes = PackedInt32Array(LOW_MESHES)
	region_root.get_node("VegetationRoot").add_child(streamer)
	streamer.owner = region_root


## Terrain3D instances have no collision, so trunks get simple shared cylinders.
func _add_tree_colliders(region_root: Node3D) -> void:
	var colliders := TreeColliders.new()
	colliders.name = "TreeColliders"
	colliders.trunks = _trunks
	region_root.get_node("VegetationRoot").add_child(colliders)
	colliders.owner = region_root


## Rocks lean with the ground and sink into it.
func _add_rocks(region_root: Node3D) -> bool:
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(CACHE.path_join("rocks.json")))
	for index in range(rows.size()):
		var row: Array = rows[index]
		var scene := load(VEGETATION_ROOT.path_join("%s_%s.tscn" % [row[0], row[1]])) as PackedScene
		if scene == null:
			_fail("Missing rock %s. Run tools/build_vegetation_assets.gd." % row[0])
			return false
		var size: float = row[5]
		var normal := Vector3.UP.lerp(Vector3(row[7], 4.0, row[8]).normalized(), 0.6).normalized()
		var turned := Basis(Vector3.UP, float(row[6])).scaled(Vector3.ONE * size)
		var rock := scene.instantiate() as Node3D
		rock.name = "Rock%04d" % index
		rock.transform = Transform3D(
			Basis(Quaternion(Vector3.UP, normal)) * turned, Vector3(row[2], float(row[3]) - ROCK_SINK * size, row[4])
		)
		region_root.get_node("PropsRoot").add_child(rock)
		rock.owner = region_root
	return true


## Adds the sea, lakes, rivers, waterfalls, and their mist.
func _add_water(region_root: Node3D) -> void:
	var effects := region_root.get_node("EnvironmentEffectsRoot")
	var falls := PackedVector4Array()
	for foot in _landscape.waterfall_feet():
		falls.append(foot)

	var still := ShaderMaterial.new()
	still.shader = WATER_SHADER
	var flowing := still.duplicate() as ShaderMaterial
	flowing.set_shader_parameter("flows_along_uv", true)
	flowing.set_shader_parameter("flow_speed", 0.7)
	flowing.set_shader_parameter("pattern_scale", 0.6)
	var falling := ShaderMaterial.new()
	falling.shader = WATERFALL_SHADER

	# The sea lies under the whole land, so it also closes the horizon behind the mountains.
	var sea := PlaneMesh.new()
	sea.size = Vector2.ONE * WORLD_SIZE * 5.0
	_add_surface(effects, region_root, "Sea", sea, still, Vector3(0.0, Landscape.SEA_LEVEL, 0.0), INF)
	for index in range(Landscape.LAKES.size()):
		var lake := Landscape.LAKES[index]
		var radius := lake.z * Landscape.LAKE_REACH
		var lake_position := Vector3(lake.x, lake.w, lake.y)
		_add_surface(effects, region_root, "Lake%d" % index, _create_lake_surface(radius), _with_falls(still, falls, [Vector4(lake.x, lake.w, lake.y, radius)]), lake_position, radius)
	for river in range(Landscape.RIVERS.size()):
		var surface := _add_surface(
			effects, region_root, "River%d" % river, _kept_mesh(_landscape.build_river_mesh(river), "river_%d" % river),
			_with_falls(flowing, falls, _landscape.river_course(river)),
			Vector3.ZERO, 0.0
		)
		surface.course = _landscape.river_course(river)
	var waterfalls := MeshInstance3D.new()
	waterfalls.name = "Waterfalls"
	waterfalls.mesh = _kept_mesh(_landscape.build_waterfall_mesh(), "waterfalls")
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


## Saves a mesh in a small file of its own; as text in the scene it takes ten times the room.
func _kept_mesh(mesh: ArrayMesh, title: String) -> ArrayMesh:
	var path := TERRAIN_RESOURCE_ROOT.path_join("water").path_join(title + ".res")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	if ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS) != OK:
		push_error("Could not save %s." % path)
		return mesh
	return load(path) as ArrayMesh


## The same water, told of the falls that strike it or land beside it.
func _with_falls(water: ShaderMaterial, falls: PackedVector4Array, course: Array) -> ShaderMaterial:
	var directions := _landscape.waterfall_directions()
	var near := PackedVector4Array()
	var ways := PackedVector2Array()
	for index in range(falls.size()):
		var fall := falls[index]
		var is_near := course.any(func(point: Vector4) -> bool:
			return Vector2(point.x - fall.x, point.z - fall.z).length() < maxf(point.w, 0.0) + 40.0
		)
		if is_near and near.size() < MOST_FALLS:
			near.append(fall)
			ways.append(directions[index])
	if near.is_empty():
		return water
	var made := water.duplicate() as ShaderMaterial
	made.set_shader_parameter("waterfalls", near)
	made.set_shader_parameter("waterfall_directions", ways)
	made.set_shader_parameter("waterfall_count", near.size())
	return made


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
	var index := -1
	for crossing in _find_crossings():
		index += 1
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


## Places where a river can be crossed: far from falls and lakes, on level banks of equal height.
func _find_crossings() -> Array[Transform3D]:
	var found: Array[Transform3D] = []
	for river in range(Landscape.RIVERS.size()):
		var length := _landscape.river_length(river)
		for part in range(maxi(roundi(length / BRIDGE_GAP), 1)):
			var best := 1.6
			var chosen := Transform3D()
			for step in range(24):
				var share := (part + (step + 0.5) / 24.0) / maxi(roundi(length / BRIDGE_GAP), 1)
				var here := _landscape.river_crossing(river, share)
				if share * length < 45.0 or (1.0 - share) * length < 45.0 or _is_near_still_water(here.origin):
					continue
				var level := here.origin.y
				var worst := 0.0
				for side: float in [-14.0, -9.8, 9.8, 14.0]:
					var bank := here.origin + here.basis.x * side
					worst = maxf(worst, absf(_surface_height(bank.x, bank.z) - level - 1.3))
				for along: float in [-30.0, 30.0]:
					var other := _landscape.river_crossing(river, clampf(share + along / length, 0.0, 1.0)).origin
					worst = maxf(worst, absf(other.y - level))
				if worst < best:
					best = worst
					chosen = here
			if best < 1.6 and found.all(func(other: Transform3D) -> bool: return other.origin.distance_to(chosen.origin) > 180.0):
				found.append(chosen)
	return found


static func _is_near_still_water(point: Vector3) -> bool:
	for lake: Vector4 in Landscape.LAKES:
		if Vector2(point.x - lake.x, point.z - lake.y).length() < lake.z * Landscape.LAKE_REACH + 25.0:
			return true
	return point.y < Landscape.SEA_LEVEL + 0.5


func _add_cities(region_root: Node3D) -> bool:
	for city: Dictionary in CityPlan.CITIES:
		var scene := load(CITY_SCENES % String(city.name).to_snake_case()) as PackedScene
		if scene == null:
			_fail("Missing city %s. Run tools/build_ruined_cities.gd." % city.name)
			return false
		var placed := scene.instantiate() as Node3D
		placed.position = Vector3(city.center.x, city.height, city.center.y)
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

extends SceneTree
## Opens the validation region and verifies saved Terrain3D maps and instancer data.


const Landscape = preload("res://scripts/world/landscape_builder.gd")
const EXTENSION_PATH := "res://addons/terrain_3d/terrain.gdextension"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not ClassDB.class_exists("Terrain3D"):
		var extension_path := ProjectSettings.globalize_path(EXTENSION_PATH)
		var load_status: int = GDExtensionManager.load_extension(extension_path)
		if load_status != 0 and load_status != 2:
			push_error("Could not load Terrain3D GDExtension. Load status: " + str(load_status))
			quit(1)
			return

	var scene := ResourceLoader.load(
		"res://scenes/world/regions/validation_meadow.tscn"
	) as PackedScene
	if scene == null:
		push_error("The Terrain3D validation region scene is missing or unloadable.")
		quit(1)
		return

	var region_root := scene.instantiate() as Node3D
	if region_root == null:
		push_error("The validation region root is not Node3D.")
		quit(1)
		return

	var preview_camera := Camera3D.new()
	preview_camera.name = "ValidationPreviewCamera"
	preview_camera.position = Vector3(128.0, 150.0, 340.0)
	preview_camera.rotation_degrees = Vector3(-23.0, 0.0, 0.0)
	preview_camera.current = true
	root.add_child(preview_camera)

	# Held still, or a slow machine builds trunks round the camera before they are counted.
	var held := region_root.get_node_or_null("VegetationRoot/TreeColliders")
	if held != null:
		held.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(region_root)
	current_scene = region_root
	await process_frame

	var terrain: Node = region_root.get_node_or_null("TerrainRoot/Terrain3D")
	if terrain == null or not terrain.is_class("Terrain3D"):
		push_error("The validation region does not contain a real Terrain3D node.")
		quit(1)
		return

	var version := str(terrain.call("get_version"))
	if not version.begins_with("1.1.0"):
		push_error("The region is not using Terrain3D 1.1.0.")
		quit(1)
		return

	var data: Object = terrain.get("data") as Object
	var assets: Object = terrain.get("assets") as Object
	if data == null or assets == null:
		push_error("The Terrain3D node did not load its data and assets resources.")
		quit(1)
		return

	var region_count: int = data.call("get_region_count")
	if region_count != 256:
		push_error("The world must load 256 terrain regions. Found: " + str(region_count))
		quit(1)
		return

	var lowest := INF
	var highest := -INF
	for z in range(0, 256, 2):
		for x in range(0, 256, 2):
			var height := float(data.call("get_height", Vector3(x, 0.0, z)))
			lowest = minf(lowest, height)
			highest = maxf(highest, height)
	var measured_relief := highest - lowest
	if measured_relief < 8.0 or measured_relief > 12.0:
		push_error(
			"The persisted meadow must have 8-12 m relief. Measured: "
			+ str(measured_relief)
		)
		quit(1)
		return

	var slope_samples: Array[float] = []
	var gentle_samples := 0
	for z in range(4, 252, 4):
		for x in range(4, 252, 4):
			var west := float(data.call("get_surface_height", Vector3(float(x - 1), 0.0, float(z))))
			var east := float(data.call("get_surface_height", Vector3(float(x + 1), 0.0, float(z))))
			var north := float(data.call("get_surface_height", Vector3(float(x), 0.0, float(z - 1))))
			var south := float(data.call("get_surface_height", Vector3(float(x), 0.0, float(z + 1))))
			var gradient := Vector2((east - west) * 0.5, (south - north) * 0.5).length()
			var slope_degrees := rad_to_deg(atan(gradient))
			slope_samples.append(slope_degrees)
			if slope_degrees <= 15.0:
				gentle_samples += 1
	slope_samples.sort()
	var p95_index := int(round(float(slope_samples.size() - 1) * 0.95))
	var slope_p95 := slope_samples[p95_index]
	var gentle_fraction := float(gentle_samples) / float(slope_samples.size())
	if slope_p95 > 12.0 or gentle_fraction < 0.90:
		push_error(
			"Meadow slope acceptance failed. p95="
			+ str(slope_p95) + " degrees, gentle_fraction=" + str(gentle_fraction)
		)
		quit(1)
		return

	var texture_count: int = assets.call("get_texture_count")
	if texture_count < 6:
		push_error("The asset list must contain grass, soil, rock, snow, sand, and red rock layers.")
		quit(1)
		return

	var mesh_count: int = assets.call("get_mesh_count")
	if mesh_count < 13:
		push_error("The Terrain3D asset list is missing vegetation mesh assets.")
		quit(1)
		return

	var streamer := region_root.get_node_or_null("VegetationRoot/PlantStreamer") as PlantStreamer
	var plants := _count_plants(streamer.folder) if streamer != null else {}
	var saved_vegetation_instances: int = plants.get(0, 0)
	if saved_vegetation_instances < 800000:
		push_error("The plant files do not hold the expected grass. Found: " + str(saved_vegetation_instances))
		quit(1)
		return

	# Every trunk needs a collider: broadleaf trees, conifers, cacti, and palms.
	var tree_count := 0
	for mesh_id in [1, 2, 3, 8, 9, 10, 11, 12]:
		var count: int = plants.get(mesh_id, 0)
		if count < 100:
			push_error("Tree mesh %d is missing from the world." % mesh_id)
			quit(1)
			return
		tree_count += count
	var tree_colliders := region_root.get_node_or_null("VegetationRoot/TreeColliders") as TreeColliders
	var solid_count := 0
	if tree_colliders != null:
		if tree_colliders.get_child_count() > 0:
			push_error("Trunks must wait until somebody comes near.")
			quit(1)
			return
		tree_colliders.build_around(Vector3.ZERO, 3000.0)
		for body: StaticBody3D in tree_colliders.get_children():
			solid_count += body.get_shape_owners().size()
	if tree_count < 12000 or solid_count != tree_count:
		push_error("Trees and trunk colliders do not match. Trees: %d, trunks: %d" % [tree_count, solid_count])
		quit(1)
		return

	var problem := _check_landscape(region_root, data)
	if not problem.is_empty():
		push_error(problem)
		quit(1)
		return

	var data_directory := str(terrain.get("data_directory"))
	var absolute_data_path := ProjectSettings.globalize_path(data_directory)
	var data_dir := DirAccess.open(absolute_data_path)
	if data_dir == null:
		push_error("The Terrain3D data directory is missing: " + data_directory)
		quit(1)
		return

	var region_resource_found := false
	for file_name in data_dir.get_files():
		if file_name.ends_with(".res") or file_name.ends_with(".tres"):
			region_resource_found = true
			break
	if not region_resource_found:
		push_error("The Terrain3D data directory contains no persisted region resources.")
		quit(1)
		return

	print(
		"PASS: Terrain3D region loaded. region_count=", region_count,
		" height_span_m=", measured_relief,
		" slope_p95_degrees=", slope_p95,
		" gentle_fraction=", gentle_fraction,
		" texture_layers=", texture_count,
		" saved_grass_transforms=", saved_vegetation_instances,
		" trees=", tree_count
	)
	quit(0)


## Checks the areas around the meadow. Returns the first problem, or an empty string.
func _check_landscape(region_root: Node3D, data: Object) -> String:
	# The ground of each climate is painted where the climate map says so, all over the world.
	var wanted := {ClimateField.Climate.SNOW: 3, ClimateField.Climate.DESERT: 4}
	var right := {ClimateField.Climate.SNOW: 0, ClimateField.Climate.DESERT: 0}
	var asked := {ClimateField.Climate.SNOW: 0, ClimateField.Climate.DESERT: 0}
	for x in range(-1900, 1900, 47):
		for z in range(-1900, 1900, 47):
			var point := Vector3(x, 0, z)
			var share := ClimateField.shares(ClimateField.sample(point))
			var climate := ClimateField.strongest(share)
			if not wanted.has(climate) or share[climate] < 0.9:
				continue
			asked[climate] += 1
			# Steep places show their rock, also over sand and snow.
			if wanted[climate] in [int(data.call("get_control_base_id", point)), int(data.call("get_control_overlay_id", point))]:
				right[climate] += 1
	for climate: ClimateField.Climate in wanted:
		if asked[climate] < 50 or right[climate] < asked[climate] * 0.85:
			return "Climate %d and its ground do not match: %d of %d." % [climate, right[climate], asked[climate]]

	var city_problem := _check_cities(region_root, data)
	if not city_problem.is_empty():
		return city_problem

	var effects := region_root.get_node("EnvironmentEffectsRoot")
	for lake in Landscape.LAKES:
		var bed := INF
		for step in range(9):
			var side := Vector2.from_angle(step * TAU / 8.0) * (lake.z * 0.4 if step < 8 else 0.0)
			bed = minf(bed, float(data.call("get_height", Vector3(lake.x + side.x, 0.0, lake.y + side.y))))
		if bed > lake.w - 1.8:
			return "Every lake must be deep enough to swim in."
	if effects.find_children("Lake*", "WaterSurface", false, true).size() != Landscape.LAKES.size():
		return "Every lake needs a water surface."
	if effects.get_node_or_null("Sea") == null:
		return "The sea is missing."
	for index in range(Landscape.FROZEN_LAKES.size()):
		if effects.get_node_or_null("Ice%d/CollisionShape3D" % index) == null:
			return "A frozen lake needs solid ice."
	for river in range(Landscape.RIVERS.size()):
		var surface := effects.get_node_or_null("River%d" % river) as WaterSurface
		if surface == null:
			return "River %d has no water surface." % river
		var course: Array = Landscape.RIVERS[river]
		var middle: Vector3 = course[course.size() - 3]
		if absf(surface.level_at(middle) - middle.y) > 0.2:
			return "River %d reports the wrong water level." % river
		var across: Vector3 = (course[course.size() - 2] - course[course.size() - 4]).slide(Vector3.UP).normalized().cross(Vector3.UP)
		if surface.level_at(middle + across * 40.0) > -INF:
			return "River %d must end at its banks." % river
		var low_bank := _find_low_bank(surface, data)
		if low_bank != Vector3.INF:
			return "River %d must not hang over a low bank at %s." % [river, low_bank]
		var dry_spring := _find_dry_spring(surface, data)
		if dry_spring != Vector3.INF:
			return "River %d must fill the pool at its spring, up to a bank, at %s." % [river, dry_spring]
		if not _is_unbroken(surface, course):
			return "River %d must run over its waterfalls without a gap." % river
		for lake in Landscape.LAKES:
			var center := Vector3(lake.x, lake.w, lake.y)
			for end: Vector3 in [course[0], course[-1]]:
				if Vector2(end.x - lake.x, end.z - lake.y).length() > lake.z:
					continue
				for step in range(21):
					var point := center.lerp(end, step / 20.0)
					if float(data.call("get_height", point)) > point.y - 1.2:
						return "River %d must open into its lake." % river
	for shore: Vector3 in [Vector3(0, 0, 2040), Vector3(-2040, 0, 0)]:
		if float(data.call("get_height", shore)) > Landscape.SEA_LEVEL - 5.0:
			return "The south and the west must end in open sea."

	var falls := 0
	for course: Array in Landscape.RIVERS:
		for index in range(1, course.size()):
			var before: Vector3 = course[index - 1]
			var here: Vector3 = course[index]
			if here.y > before.y:
				return "Rivers must never run uphill."
			falls += int(before.y - here.y >= Landscape.WATERFALL_MINIMUM_DROP)
			var spot := here
			# The pool of a fall is deepest a little before the rock face.
			if before.y - here.y >= Landscape.WATERFALL_MINIMUM_DROP:
				spot += (here - before).slide(Vector3.UP).normalized() * 2.0
			var bed := float(data.call("get_height", Vector3(spot.x, 0.0, spot.z)))
			if bed > here.y - 1.5:
				return "The river bed must lie well below the water at %s." % here
	if effects.find_children("Mist*", "GPUParticles3D", false, true).size() != falls:
		return "Every waterfall needs mist."
	# Each fall has a closed body behind its curtain, so it can be seen from every side.
	var waterfalls := effects.get_node("Waterfalls") as MeshInstance3D
	if waterfalls.mesh.get_surface_count() != falls:
		return "Every waterfall needs a body behind its curtain."
	return ""


## Both cities stand on level ground without rocks. Trees keep off streets and houses, and nothing floats.
func _check_cities(region_root: Node3D, data: Object) -> String:
	var trunks: PackedVector4Array = region_root.get_node("VegetationRoot/TreeColliders").trunks
	for settings: Dictionary in RuinedCityPlan.CITIES:
		var center: Vector2 = settings.center
		var city := region_root.get_node_or_null(
			"StructuresRoot/" + String(settings.name).to_pascal_case()
		) as Node3D
		if city == null or not city.is_in_group("ruined_city"):
			return "%s is missing." % settings.name
		if city.get_meta("area_name") != settings.name or float(city.get_meta("radius")) != float(settings.radius):
			return "%s must tell its name and radius." % settings.name
		for angle in range(0, 360, 15):
			for share in [0.5, 0.8]:
				var point := center + Vector2.from_angle(deg_to_rad(angle)) * float(settings.radius) * float(share)
				if point.distance_to(Landscape.CRATER_CENTER) < Landscape.CRATER_RADIUS * 1.7:
					continue
				var height := float(data.call("get_height", Vector3(point.x, 0.0, point.y)))
				if absf(height - float(settings.height)) > 0.5:
					return "The ground of %s must stay level at %s." % [settings.name, point]
		for prop: Node3D in region_root.get_node("PropsRoot").get_children():
			if Vector2(prop.position.x, prop.position.z).distance_to(center) < float(settings.radius):
				return "%s must stay free of rocks." % settings.name
		var plan := RuinedCityPlan.new(settings)
		for trunk in trunks:
			if plan.covers(trunk.x, trunk.z, 1.0):
				return "A tree stands on a street or a house of %s at %s." % [settings.name, trunk]
		var count := 0
		for places: Array in plan.things.values():
			count += places.size()
		if city.get_child_count() != count:
			return "%s no longer matches its plan. Run tools/build_ruined_cities.gd." % settings.name
		for thing: Node3D in city.get_children():
			if not thing.is_in_group("concrete"):
				return "%s in %s must count as concrete." % [thing.name, settings.name]
			var mesh := thing.get_node_or_null(^"Mesh") as MeshInstance3D
			var solid := thing.get_node_or_null(^"CollisionShape3D") as CollisionShape3D
			if mesh == null or mesh.mesh == null or solid == null or solid.shape == null:
				return "%s in %s must be visible and solid." % [thing.name, settings.name]
			var foot := thing.global_transform * mesh.mesh.get_aabb()
			var ground := float(data.call("get_height", thing.global_position))
			if foot.position.y > ground + 0.35:
				return "%s in %s must not float." % [thing.name, settings.name]
	var crater := float(data.call(
		"get_height", Vector3(Landscape.CRATER_CENTER.x, 0.0, Landscape.CRATER_CENTER.y)
	))
	if crater > Landscape.WRECK_HEIGHT - 3.0:
		return "The Fallen District must have its crater."
	return ""


## A point on the edge of a river's ribbon where the ground lies under the water, or INF.
## The last stretch opens into a lake or the sea.
func _find_low_bank(surface: WaterSurface, data: Object) -> Vector3:
	var arrays := surface.mesh.surface_get_arrays(surface.mesh.get_surface_count() - 1)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var along: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var widest := {}
	var length := 0.0
	for index in range(vertices.size()):
		widest[along[index].y] = maxf(widest.get(along[index].y, 0.0), absf(along[index].x))
		length = maxf(length, along[index].y)
	for index in range(vertices.size()):
		var here := along[index]
		if here.y < 8.0 or here.y > length - 140.0 or colors[index].r > 0.0:
			continue
		if absf(here.x) < widest[here.y] - 0.01:
			continue
		# Where a river begins or ends in a lake, the lake's own water lies beside or over it.
		if Landscape.LAKES.any(func(lake: Vector4) -> bool: return lake.w > vertices[index].y - 0.2 and Vector2(vertices[index].x - lake.x, vertices[index].z - lake.y).length() < lake.z * Landscape.LAKE_REACH):
			continue
		if float(data.call("get_height", vertices[index])) < vertices[index].y - 0.15:
			return vertices[index]
	return Vector3.INF


## The water of a spring outside the lakes closes a circle whose rim lies in the banks.
func _find_dry_spring(surface: WaterSurface, data: Object) -> Vector3:
	var spring := Vector3(surface.course[0].x, surface.course[0].y, surface.course[0].z)
	for lake in Landscape.LAKES:
		if Vector2(spring.x - lake.x, spring.z - lake.y).length() < lake.z:
			return Vector3.INF
	var next := Vector3(surface.course[1].x, spring.y, surface.course[1].z)
	var vertices: PackedVector3Array = surface.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for step in range(-4, 5):
		var away := next.direction_to(spring).rotated(Vector3.UP, step * PI / 9.0)
		var reach := 0.0
		for vertex in vertices:
			if vertex.distance_squared_to(spring) < 900.0:
				reach = maxf(reach, (vertex - spring).dot(away))
		var rim := spring + away * reach
		if reach < surface.course[0].w or float(data.call("get_height", rim)) < spring.y:
			return rim
	return Vector3.INF


## Each reach is one ribbon. Together they pass every course point, and every curtain ends
## under the surface of the next reach.
func _is_unbroken(surface: WaterSurface, course: Array) -> bool:
	var middles := PackedVector3Array()
	for reach in range(surface.mesh.get_surface_count()):
		var arrays := surface.mesh.surface_get_arrays(reach)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var along: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var order: Array[int] = []
		for index in range(vertices.size()):
			if absf(along[index].x) < 0.01:
				order.append(index)
		order.sort_custom(func(a: int, b: int) -> bool: return along[a].y < along[b].y)
		var line := PackedVector3Array()
		for index in order:
			if not line.is_empty() and vertices[index].distance_to(line[-1]) > 4.0:
				return false
			line.append(vertices[index])
		if not middles.is_empty():
			var end := middles[-1]
			var gap := INF
			for point in line:
				gap = minf(gap, Vector2(point.x - end.x, point.z - end.z).length())
			if gap > 1.5 or end.y > line[0].y - 0.3 or end.y < line[0].y - 1.5:
				return false
		middles.append_array(line)
	for point: Vector3 in course.slice(1):
		var nearest := INF
		for middle in middles:
			nearest = minf(nearest, middle.distance_to(point))
		if nearest > 3.0:
			return false
	return true


## Plants of each mesh in all files.
func _count_plants(folder: String) -> Dictionary[int, int]:
	var found: Dictionary[int, int] = {}
	for file in DirAccess.get_files_at(folder):
		var counts := (load(folder.path_join(file)) as PlantTile).counts()
		for mesh: int in counts:
			found[mesh] = found.get(mesh, 0) + counts[mesh]
	return found

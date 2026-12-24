extends SceneTree
## Puts the ruined cities together from their plan, one scene for each.
## Also writes the covered ground and the ends of the streets for tools/plant_world.py.
## Run after tools/build_ruins_assets.gd and tools/shape_land.py:
## godot --headless --path . --script res://tools/build_ruined_cities.gd

const Plan = preload("res://scripts/world/ruined_city_plan.gd")
const ASSETS := "res://assets/ruins"
const OUTPUT := "res://scenes/world/structures"
const CACHE := "res://.asset_cache/world"
const MAP_HALF := 220


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for city: Dictionary in Plan.CITIES:
		if not _build(city):
			quit(1)
			return
	quit(0)


func _build(city: Dictionary) -> bool:
	var plan := Plan.new(city)
	var city_root := Node3D.new()
	city_root.name = String(city.name).to_pascal_case()
	city_root.add_to_group("ruined_city", true)
	city_root.set_meta("area_name", city.name)
	city_root.set_meta("radius", city.radius)
	var total := 0
	for model: String in plan.things:
		var scene := load("%s/%s_%s.tscn" % [ASSETS, model, city.style]) as PackedScene
		if scene == null:
			push_error("Missing ruin %s. Run tools/build_ruins_assets.gd." % model)
			city_root.free()
			return false
		for place: Transform3D in plan.things[model]:
			var thing := scene.instantiate() as Node3D
			thing.name = "%s%03d" % [model.to_pascal_case(), total]
			thing.transform = place
			city_root.add_child(thing)
			thing.owner = city_root
			total += 1
	var packed := PackedScene.new()
	packed.pack(city_root)
	var error := ResourceSaver.save(packed, "%s/%s.tscn" % [OUTPUT, String(city.name).to_snake_case()])
	city_root.free()
	if error != OK:
		push_error("Could not save the city: " + error_string(error))
		return false
	var file := String(city.name).to_snake_case()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE))
	FileAccess.open(CACHE.path_join(file + ".u8"), FileAccess.WRITE).store_buffer(plan.cover_map(MAP_HALF))
	var ends := plan.ends.map(func(end: Vector4) -> Array: return [end.x, end.y, end.z, end.w])
	FileAccess.open(CACHE.path_join(file + ".json"), FileAccess.WRITE).store_string(JSON.stringify(ends))
	print("Built ", city.name, " with ", total, " things")
	return true

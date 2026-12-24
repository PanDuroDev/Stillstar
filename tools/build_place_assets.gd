extends SceneTree
## Gives the models of camps, house, and landmarks their material and collision, and saves
## them as scenes in assets/places.
## 1. blender --background --factory-startup --python tools/build_place_models.py
## 2. godot --headless --path . --import
## 3. godot --headless --path . --script res://tools/build_place_assets.gd

const SHADER = preload("res://resources/shaders/ruins.gdshader")
const DETAIL_TEXTURE := "res://assets/models/textures/rock.png"
const MODELS := "res://assets/models/places"
const OUTPUT := "res://assets/places"
## Things that vanish at a distance, in metres. All others show as far as the camera sees.
const DRAW_ENDS := {
	"tent_a": 420.0, "tent_b": 420.0, "tent_c": 420.0, "palisade_a": 420.0, "palisade_b": 420.0,
	"barricade": 220.0, "crates_a": 200.0, "crates_b": 200.0, "camp_banner": 420.0, "leader_banner": 420.0,
	"camp_fire": 220.0, "brazier": 220.0, "weapon_rack": 170.0, "dummy": 170.0, "camp_table": 150.0,
	"fence": 260.0, "flower_bed_a": 200.0, "flower_bed_b": 200.0, "vegetables": 200.0, "garden_bench": 160.0,
	"stone_lantern": 220.0, "mailbox": 140.0,
}
## Thin or uneven things that get a plain box, as size; it stands on the ground.
const BOXES := {
	"camp_banner": Vector3(0.25, 6.0, 0.25), "leader_banner": Vector3(0.25, 6.0, 0.25), "brazier": Vector3(0.9, 1.4, 0.9),
	"weapon_rack": Vector3(2.4, 1.6, 0.5), "dummy": Vector3(0.6, 1.9, 0.5), "fence": Vector3(3.0, 1.0, 0.16),
	"flower_bed_a": Vector3(3.3, 0.35, 1.2), "flower_bed_b": Vector3(3.3, 0.35, 1.2), "vegetables": Vector3(3.9, 0.3, 2.9),
	"garden_bench": Vector3(1.8, 0.5, 0.5), "stone_lantern": Vector3(0.7, 2.1, 0.7), "mailbox": Vector3(0.4, 1.4, 0.5),
	"palisade_a": Vector3(4.05, 3.4, 0.5), "palisade_b": Vector3(4.05, 3.4, 0.5), "camp_table": Vector3(2.2, 0.8, 1.6),
}
## A warm or cold lamp: model -> place, colour, reach.
const LAMPS := {
	"home": [Vector3(0, 2.7, 0.2), Color(1.0, 0.8, 0.56), 9.0], "camp_fire": [Vector3(0, 1.3, 0), Color(1.0, 0.6, 0.28), 13.0], "brazier": [Vector3(0, 1.9, 0), Color(1.0, 0.6, 0.28), 10.0],
	"stone_lantern": [Vector3(0, 1.5, 0), Color(1.0, 0.72, 0.4), 6.0], "camp_hut_a": [Vector3(0, 2.3, 0), Color(1.0, 0.7, 0.4), 7.0],
	"camp_hut_b": [Vector3(0, 2.3, 0), Color(1.0, 0.7, 0.4), 7.0], "barracks": [Vector3(0, 2.6, 0), Color(1.0, 0.7, 0.4), 9.0],
	"lighthouse_a": [Vector3(0, 21, 0), Color(1.0, 0.85, 0.6), 40.0], "lighthouse_b": [Vector3(0, 21, 0), Color(1.0, 0.85, 0.6), 40.0],
	"lighthouse_c": [Vector3(0, 21, 0), Color(1.0, 0.85, 0.6), 40.0], "glow_caps_a": [Vector3(0, 6, 0), Color(0.35, 0.9, 1.0), 18.0],
	"glow_caps_b": [Vector3(0, 6, 0), Color(0.9, 0.5, 1.0), 18.0], "fort_hall": [Vector3(0, 5, 2), Color(1.0, 0.62, 0.34), 22.0],
	"world_tree": [Vector3(0, 5, 0), Color(0.55, 0.88, 1.0), 26.0],
}
const WOODEN := ["home", "fence", "tent", "palisade", "crates", "barricade", "watchtower", "camp_hut", "garden_bench", "ship_wreck", "weapon_rack", "camp_table"]

var _failed := false


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("detail_texture", load(DETAIL_TEXTURE))
	material.set_shader_parameter("moss_coverage", 0.06)
	material.set_shader_parameter("dust_coverage", -0.45)
	_save(material, OUTPUT + "/places_material.tres")
	for file in DirAccess.get_files_at(MODELS):
		if file.get_extension() == "glb":
			_build(file.get_basename(), material)
	quit(1 if _failed else 0)


func _build(model: String, material: ShaderMaterial) -> void:
	var source := (load(MODELS.path_join(model + ".glb")) as PackedScene).instantiate()
	var mesh := (source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh.duplicate() as Mesh
	source.free()
	mesh.surface_set_material(0, null)
	_save(mesh, OUTPUT + "/%s_mesh.res" % model)
	var body := StaticBody3D.new()
	body.name = model.to_pascal_case()
	if not WOODEN.any(func(start: String) -> bool: return model.begins_with(start)):
		body.add_to_group("concrete", true)
	var visual := MeshInstance3D.new()
	visual.name = "Mesh"
	visual.mesh = mesh
	visual.material_override = material
	visual.visibility_range_end = DRAW_ENDS.get(model, 0.0)
	body.add_child(visual)
	visual.owner = body
	var collision := CollisionShape3D.new()
	collision.name = "CollisionShape3D"
	var shape: Shape3D
	if BOXES.has(model):
		var box := BoxShape3D.new()
		box.size = BOXES[model]
		collision.position.y = box.size.y * 0.5
		shape = box
	else:
		shape = mesh.create_trimesh_shape()
	_save(shape, OUTPUT + "/%s_shape.res" % model)
	collision.shape = shape
	body.add_child(collision)
	collision.owner = body
	if LAMPS.has(model):
		body.add_child(_lamp(LAMPS[model]))
		body.get_child(-1).owner = body
	var scene := PackedScene.new()
	scene.pack(body)
	_save(scene, OUTPUT + "/%s.tscn" % model)
	body.free()
	print("Built ", model)


func _lamp(of: Array) -> NightLamp:
	var lamp := NightLamp.new()
	lamp.name = "Lamp"
	lamp.position = of[0]
	lamp.light_color = of[1]
	lamp.omni_range = of[2]
	lamp.shadow_enabled = false
	# A lived-in room is warm by day as well.
	if of[1] == LAMPS["home"][1]:
		lamp.day_energy = 1.3
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = maxf(of[2] * 5.0, 60.0)
	lamp.distance_fade_length = 20.0
	return lamp


func _save(resource: Resource, path: String) -> void:
	var error := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Could not save %s: %s" % [path, error_string(error)])
		_failed = true
	resource.take_over_path(path)

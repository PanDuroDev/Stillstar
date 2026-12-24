extends SceneTree
## Gives the ruined cities' models their materials and collision, and saves them as scenes.
## 1. blender --background --factory-startup --python tools/build_ruins.py
## 2. godot --headless --path . --import
## 3. godot --headless --path . --script res://tools/build_ruins_assets.gd [-- model ...]

const RUINS_SHADER = preload("res://resources/shaders/ruins.gdshader")
const DETAIL_TEXTURE := "res://assets/models/textures/rock.png"
const MODELS := "res://assets/models/ruins"
const OUTPUT := "res://assets/ruins"
## City -> how much moss and dust lie on its surfaces.
const STYLES := {"green": [0.19, 0.12], "dusty": [0.09, 0.4]}
## Props that are too small to see from far away -> the distance where they vanish.
const DRAW_ENDS := {
	"cone": 90.0, "barrier": 140.0, "bench": 120.0, "kiosk": 160.0, "road_sign": 170.0,
	"chunk_a": 130.0, "chunk_b": 110.0, "chunk_c": 130.0, "lamp": 260.0, "lamp_bent": 260.0,
	"car_red": 240.0, "car_blue": 240.0, "car_yellow": 240.0, "heap_small": 200.0,
}
## Thin things that nobody needs to bump into in detail get one box, in metres.
const BOXES := {
	"lamp": Vector3(0.3, 5.6, 0.3), "lamp_bent": Vector3(0.3, 3.0, 0.3), "relay_pylon": Vector3(0.9, 9.4, 0.9),
	"road_sign": Vector3(0.2, 3.0, 0.2), "cone": Vector3(0.35, 0.7, 0.35), "bench": Vector3(2.1, 0.5, 0.55),
	"kiosk": Vector3(1.4, 2.1, 0.95), "barrier": Vector3(2.0, 0.95, 0.5),
}
## Lumps that a weapon can shatter.
const BREAKABLE := ["chunk_a", "chunk_b", "chunk_c"]

var _failed := false


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var materials := {}
	for style: String in STYLES:
		var material := ShaderMaterial.new()
		material.shader = RUINS_SHADER
		material.set_shader_parameter("detail_texture", load(DETAIL_TEXTURE))
		material.set_shader_parameter("moss_coverage", STYLES[style][0])
		material.set_shader_parameter("dust_coverage", STYLES[style][1])
		_save(material, OUTPUT + "/ruins_%s_material.tres" % style)
		materials[style] = material
	var wanted := OS.get_cmdline_user_args()
	for file in DirAccess.get_files_at(MODELS):
		if file.get_extension() == "glb" and (wanted.is_empty() or file.get_basename() in wanted):
			_build(file.get_basename(), materials)
	quit(1 if _failed else 0)


func _build(model: String, materials: Dictionary) -> void:
	var source := (load(MODELS.path_join(model + ".glb")) as PackedScene).instantiate()
	var found := source.find_children("*", "MeshInstance3D", true, false)
	if found.is_empty():
		_fail("The model %s has no mesh." % model)
		source.free()
		return
	var mesh := (found[0] as MeshInstance3D).mesh.duplicate() as Mesh
	source.free()
	mesh.surface_set_material(0, null)
	_save(mesh, OUTPUT + "/%s_mesh.res" % model)
	var shape: Shape3D
	var center := Vector3.ZERO
	if BOXES.has(model):
		var box := BoxShape3D.new()
		box.size = BOXES[model]
		center.y = box.size.y * 0.5
		shape = box
	else:
		shape = mesh.create_trimesh_shape()
	_save(shape, OUTPUT + "/%s_shape.res" % model)
	for style: String in materials:
		var body := StaticBody3D.new()
		body.name = model.to_pascal_case()
		body.add_to_group("concrete", true)
		if model in BREAKABLE:
			body.add_to_group("breakable_stone", true)
			body.set_meta("stone_color", Color("c9c2b8"))
		var visual := MeshInstance3D.new()
		visual.name = "Mesh"
		visual.mesh = mesh
		visual.material_override = materials[style]
		visual.visibility_range_end = DRAW_ENDS.get(model, 0.0)
		body.add_child(visual)
		visual.owner = body
		var collision := CollisionShape3D.new()
		collision.name = "CollisionShape3D"
		collision.shape = shape
		collision.position = center
		body.add_child(collision)
		collision.owner = body
		var scene := PackedScene.new()
		scene.pack(body)
		_save(scene, OUTPUT + "/%s_%s.tscn" % [model, style])
		body.free()
	@warning_ignore("integer_division")
	print("Built ", model, " triangles: ", mesh.get_faces().size() / 3)


func _save(resource: Resource, path: String) -> void:
	var error := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		_fail("Could not save %s: %s" % [path, error_string(error)])
	resource.take_over_path(path)


func _fail(message: String) -> void:
	push_error(message)
	_failed = true

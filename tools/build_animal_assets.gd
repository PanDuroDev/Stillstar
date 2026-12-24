extends SceneTree
## Gives the animals their materials and saves them for scripts/world/wildlife.gd.
## 1. blender --background --factory-startup --python tools/build_animals.py
## 2. godot --headless --path . --import
## 3. godot --headless --path . --script res://tools/build_animal_assets.gd

const MODELS := "res://assets/models/animals"
const OUTPUT := "res://assets/animals"
const OUTLINE := preload("res://resources/shaders/wildlife_pet_outline.gdshader")
const FACE := preload("res://resources/shaders/wildlife_face.gdshader")
const PET := preload("res://resources/shaders/wildlife_pet.gdshader")
## Pet -> its coats, and the row of faces.png that each coat takes its eyes from.
const PETS := {
	"cat": {"orange": 0, "calico": 1, "tuxedo": 1, "grey": 0, "cream": 2},
	"dog": {"red": 3, "black": 3, "cream": 3},
	"rabbit": {"brown": 4, "white": 4, "dutch": 4},
}
const BIRDS := {
	"sparrow": {"folded_span": 0.74, "stand_lean": 0.5}, "bluebird": {"folded_span": 0.76, "stand_lean": 0.6},
	"dove": {"folded_span": 0.72, "stand_lean": 0.35}, "gull": {"folded_span": 0.58, "stand_lean": 0.2},
	"duck": {"folded_span": 0.66, "stand_lean": 0.12, "hides_legs": true},
}
const FISH := {"koi": 0.075, "darter": 0.085, "discus": 0.06}

var _failed := false


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for bird: String in BIRDS:
		_build_swarm(bird, "bird", BIRDS[bird].duplicate())
	for fish: String in FISH:
		_build_swarm(fish, "fish", {"swing": FISH[fish]})
	_build_ring()
	var line := ShaderMaterial.new()
	line.shader = OUTLINE
	line.set_shader_parameter("outline_color", Color(0.24, 0.15, 0.17))
	line.set_shader_parameter("width_per_metre", 0.0009)
	for pet: String in PETS:
		_build_pet(pet, line)
	quit(1 if _failed else 0)


## Birds and fish become one mesh each, drawn many times.
func _build_swarm(model: String, kind: String, settings: Dictionary) -> void:
	var source := (load(MODELS.path_join(model + ".glb")) as PackedScene).instantiate()
	var found := source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var facts: Dictionary = found.get_meta(&"extras", {})
	var paint := ShaderMaterial.new()
	paint.shader = load("res://resources/shaders/wildlife_%s.gdshader" % kind)
	paint.set_shader_parameter("coats", load(MODELS.path_join(model + ".png")))
	paint.set_shader_parameter("coat_count", float(facts["coats"]))
	var line := ShaderMaterial.new()
	line.shader = load("res://resources/shaders/wildlife_%s_outline.gdshader" % kind)
	for key: String in ["shoulder", "neck", "hip", "flank_center", "flank_radii"]:
		if facts.has(key):
			settings[key] = Vector3(facts[key][0], facts[key][1], facts[key][2])
	if facts.has("body_length"):
		settings["body_length"] = float(facts["body_length"])
	for key: String in settings:
		paint.set_shader_parameter(key, settings[key])
		line.set_shader_parameter(key, settings[key])
	paint.next_pass = line
	var mesh := found.mesh.duplicate() as ArrayMesh
	mesh.surface_set_material(0, paint)
	mesh.set_meta(&"coats", int(facts["coats"]))
	for key: String in ["shoulder", "hip", "stand_lean", "body_length"]:
		if settings.has(key):
			mesh.set_meta(key, settings[key])
	if facts.has("leg_length"):
		mesh.set_meta(&"leg_length", float(facts["leg_length"]))
	_save(mesh, "%s/%s.res" % [OUTPUT, model])
	source.free()


## A pet keeps its skeleton; its coats are materials to choose from.
func _build_pet(model: String, line: ShaderMaterial) -> void:
	var source := (load(MODELS.path_join(model + ".glb")) as PackedScene).instantiate()
	var skeleton := source.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var body := PackedScene.new()
	var root := Node3D.new()
	root.name = model.to_pascal_case()
	skeleton.owner = null
	skeleton.get_parent().remove_child(skeleton)
	skeleton.name = "Skeleton3D"
	root.add_child(skeleton)
	skeleton.owner = root
	for visual: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		visual.owner = root
		visual.name = "Face" if String(visual.name).ends_with("face") else "Coat"
		visual.mesh.surface_set_material(0, null)
		_save(visual.mesh, "%s/%s_%s.res" % [OUTPUT, model, String(visual.name).to_lower()])
		visual.mesh = load("%s/%s_%s.res" % [OUTPUT, model, String(visual.name).to_lower()])
		visual.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if visual.name == &"Face"
			else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		)
	for coat: String in PETS[model]:
		var paint := ShaderMaterial.new()
		paint.shader = PET
		paint.set_shader_parameter("coat", load("%s/%s_%s.png" % [MODELS, model, coat]))
		paint.next_pass = line
		_save(paint, "%s/%s_%s.tres" % [OUTPUT, model, coat])
		var face := ShaderMaterial.new()
		face.shader = FACE
		face.set_shader_parameter("faces", load(MODELS + "/faces.png"))
		face.set_shader_parameter("row", float(PETS[model][coat]))
		_save(face, "%s/%s_%s_face.tres" % [OUTPUT, model, coat])
	if body.pack(root) != OK:
		_fail("The pet %s could not be packed." % model)
	_save(body, "%s/%s.tscn" % [OUTPUT, model])
	root.free()
	source.free()


## A flat sheet for the ripples round a swimming duck.
func _build_ring() -> void:
	var ring := PlaneMesh.new()
	ring.size = Vector2(1.5, 1.9)
	ring.center_offset = Vector3(0.0, 0.0, 0.35)
	var material := ShaderMaterial.new()
	material.shader = load("res://resources/shaders/wildlife_ripple.gdshader")
	# Drawn over the water, which is transparent too.
	material.render_priority = 1
	ring.material = material
	_save(ring, OUTPUT + "/water_ring.res")


func _save(resource: Resource, path: String) -> void:
	if ResourceSaver.save(resource, path) != OK:
		_fail("Could not save %s." % path)


func _fail(message: String) -> void:
	_failed = true
	push_error(message)

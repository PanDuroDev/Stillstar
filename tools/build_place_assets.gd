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
## What tells a camp from afar stays as far as one sees it through the sniper's scope.
const DRAW_ENDS := {
	"tent_a": 800.0, "tent_b": 800.0, "tent_c": 800.0, "palisade_a": 800.0, "palisade_b": 800.0,
	"camp_wall_clay_a": 800.0, "camp_wall_clay_b": 800.0, "camp_wall_ice_a": 800.0, "camp_wall_ice_b": 800.0,
	"camp_wall_drift_a": 800.0, "camp_wall_drift_b": 800.0, "guard_post": 700.0, "gate_wreck": 500.0, "supply_cart": 500.0,
	"cover_wall": 500.0, "cover_bags": 500.0, "cover_snow": 500.0, "log_pile": 500.0,
	"barricade": 500.0, "crates_a": 500.0, "crates_b": 500.0, "camp_banner": 800.0, "leader_banner": 800.0,
	"camp_fire": 500.0, "brazier": 500.0, "weapon_rack": 260.0, "dummy": 260.0, "camp_table": 260.0,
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
	"camp_wall_clay_a": Vector3(4.05, 3.3, 0.8), "camp_wall_clay_b": Vector3(4.05, 3.3, 0.8), "camp_wall_ice_a": Vector3(4.05, 3.3, 0.8),
	"camp_wall_ice_b": Vector3(4.05, 3.3, 0.8), "camp_wall_drift_a": Vector3(4.05, 3.3, 0.5), "camp_wall_drift_b": Vector3(4.05, 3.3, 0.5),
	"cover_wall": Vector3(2.7, 1.3, 0.5), "cover_bags": Vector3(3.0, 1.1, 0.7), "cover_snow": Vector3(3.0, 1.1, 0.7),
	"log_pile": Vector3(3.0, 1.25, 1.5), "supply_cart": Vector3(2.2, 1.8, 2.9),
}
## A warm or cold lamp: model -> place, colour, reach.
const LAMPS := {
	"home": [Vector3(0, 2.7, 0.2), Color(1.0, 0.8, 0.56), 9.0], "camp_fire": [Vector3(0, 1.3, 0), Color(1.0, 0.6, 0.28), 13.0], "brazier": [Vector3(0, 1.9, 0), Color(1.0, 0.6, 0.28), 10.0],
	"stone_lantern": [Vector3(0, 1.5, 0), Color(1.0, 0.72, 0.4), 6.0], "camp_hut_a": [Vector3(0, 2.3, 0), Color(1.0, 0.7, 0.4), 7.0],
	"camp_hut_b": [Vector3(0, 2.3, 0), Color(1.0, 0.7, 0.4), 7.0], "barracks": [Vector3(0, 2.6, 0), Color(1.0, 0.7, 0.4), 9.0],
	"lighthouse_a": [Vector3(0, 21, 0), Color(1.0, 0.85, 0.6), 40.0], "lighthouse_b": [Vector3(0, 21, 0), Color(1.0, 0.85, 0.6), 40.0],
	"lighthouse_c": [Vector3(0, 21, 0), Color(1.0, 0.85, 0.6), 40.0], "glow_caps_a": [Vector3(0, 6, 0), Color(0.35, 0.9, 1.0), 18.0],
	"glow_caps_b": [Vector3(0, 6, 0), Color(0.9, 0.5, 1.0), 18.0], "fort_hall": [Vector3(0, 5, 2), Color(1.0, 0.62, 0.34), 22.0],
	"guard_post": [Vector3(0, 2.1, 0), Color(1.0, 0.7, 0.4), 8.0],
	"world_tree": [Vector3(0, 5, 0), Color(0.55, 0.88, 1.0), 26.0],
}
const WOODEN := ["home", "fence", "tent", "palisade", "crates", "barricade", "watchtower", "camp_hut", "garden_bench", "ship_wreck", "weapon_rack", "camp_table", "camp_wall_drift", "gate_wreck", "guard_post", "supply_cart", "log_pile", "cover_wall"]
## Model -> its flames, as foot and size in metres.
const FLAMES := {
	"camp_fire": [[Vector3(0, 0.2, 0), Vector2(1.5, 2.1)]], "brazier": [[Vector3(0, 1.2, 0), Vector2(1.0, 1.4)]],
	"camp_gate": GATE_FLAMES, "camp_gate_clay": GATE_FLAMES, "camp_gate_ice": GATE_FLAMES, "camp_gate_drift": GATE_FLAMES,
	"fort_tower": [[Vector3(0, 9.5, 0), Vector2(1.6, 2.2)]], "fort_hall": [[Vector3(3.6, 2.7, -9.3), Vector2(1.2, 1.7)], [Vector3(-3.6, 2.7, -9.3), Vector2(1.2, 1.7)]],
}
const GATE_FLAMES := [[Vector3(3.9, 1.15, 0.7), Vector2(0.8, 1.15)], [Vector3(-3.9, 1.15, 0.7), Vector2(0.8, 1.15)]]
const FLAME_SHADER = preload("res://resources/shaders/flame.gdshader")
const FLAME_END := 500.0
## Panes of the player's house: middle, size, and the axis that the wall runs along.
const PANES := {
	"home": [[Vector3(2.9, 1.85, 4.09), Vector2(2.5, 1.45), 0.0], [Vector3(-5.39, 1.85, -0.8), Vector2(2.5, 1.45), PI * 0.5], [Vector3(-2.6, 1.95, -4.09), Vector2(2.1, 1.25), 0.0],
		[Vector3(2.8, 1.95, -4.09), Vector2(2.1, 1.25), 0.0], [Vector3(5.39, 1.85, -2.0), Vector2(1.7, 1.45), PI * 0.5]],
}
## Doors: model of the leaf -> leaves, width and height of the opening, seconds, whether a gate, end of drawing.
const DOORS := {
	"door_home": [1, 1.78, 2.42, 0.55, false, 160.0], "door_camp": [2, 5.0, 3.3, 1.2, true, 800.0], "door_fort": [2, 6.0, 5.0, 1.8, true, 0.0],
}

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
	if DOORS.has(model):
		_build_door(model, mesh, material)
		return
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
	elif model == "camp_fire":
		shape = _hearth_shape(mesh)
	else:
		shape = mesh.create_trimesh_shape()
	_save(shape, OUTPUT + "/%s_shape.res" % model)
	collision.shape = shape
	body.add_child(collision)
	collision.owner = body
	if LAMPS.has(model):
		body.add_child(_lamp(LAMPS[model]))
		body.get_child(-1).owner = body
	for flame: Array in FLAMES.get(model, []):
		_add(body, "Flame", _flame(flame[1]), flame[0], 0.0, FLAME_END)
	for pane: Array in PANES.get(model, []):
		_add(body, "Pane", _pane(pane[1]), pane[0], pane[2], 120.0)
	var scene := PackedScene.new()
	scene.pack(body)
	_save(scene, OUTPUT + "/%s.tscn" % model)
	body.free()
	print("Built ", model)


## A low even block for the fire, on which a talk after the fight finds level ground, and the
## logs around it as they are.
func _hearth_shape(mesh: Mesh) -> Shape3D:
	const HEARTH := 1.4
	var block := BoxMesh.new()
	block.size = Vector3(1.9, 0.44, 1.9)
	var faces := block.get_faces()
	var around := mesh.get_faces()
	for index in range(0, around.size(), 3):
		var middle := (around[index] + around[index + 1] + around[index + 2]) / 3.0
		if Vector2(middle.x, middle.z).length() > HEARTH:
			faces.append_array(around.slice(index, index + 3))
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape


func _build_door(model: String, mesh: Mesh, material: ShaderMaterial) -> void:
	var facts: Array = DOORS[model]
	var door := WorldDoor.new()
	door.name = model.to_pascal_case()
	door.leaf = mesh
	door.paint = material
	door.leaves = facts[0]
	door.width = facts[1]
	door.height = facts[2]
	door.seconds = facts[3]
	door.is_gate = facts[4]
	door.draw_end = facts[5]
	var scene := PackedScene.new()
	scene.pack(door)
	_save(scene, OUTPUT + "/%s.tscn" % model)
	door.free()
	print("Built ", model)


func _add(body: Node3D, part: String, mesh: Mesh, at: Vector3, turn: float, end: float) -> void:
	var visual := MeshInstance3D.new()
	visual.name = part
	visual.mesh = mesh
	visual.position = at
	visual.rotation.y = turn
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.visibility_range_end = end
	body.add_child(visual, true)
	visual.owner = body


func _flame(size: Vector2) -> Mesh:
	var paint := ShaderMaterial.new()
	paint.shader = FLAME_SHADER
	var card := QuadMesh.new()
	card.size = size
	card.center_offset.y = size.y * 0.5
	card.material = paint
	# It turns to the camera, so its flat box would be culled from the side.
	card.custom_aabb = AABB(Vector3(-size.x * 0.5, 0.0, -size.x * 0.5), Vector3(size.x, size.y, size.x))
	return card


func _pane(size: Vector2) -> Mesh:
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.72, 0.88, 0.98, 0.16)
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.roughness = 0.08
	glass.metallic_specular = 0.7
	var card := QuadMesh.new()
	card.size = size
	card.material = glass
	return card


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
